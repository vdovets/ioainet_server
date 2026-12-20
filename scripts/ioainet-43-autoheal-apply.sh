#!/usr/bin/env bash
# 4.3+: метка autoheal=true существующим стекам (nginx/portal/auth/dsh/mcp-proxy) и portainer.
# Защита: бэкап stack-файлов/env (env маскирован), PUT через Portainer API с сохранением env,
# ожидание пересоздания+healthy, проверка метки; при ошибке — возврат старых stack-файлов/env.
# Portainer обновляется последним (docker compose в /opt/stacks/portainer, с бэкапом и откатом).
# Запуск: bash scripts/ioainet-43-autoheal-apply.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/43-autoheal-$TS"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
trap 'rm -rf "$TMPD"; [ -n "$RDIR" ] && ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "rm -rf '"'"'$RDIR'"'"'" >/dev/null 2>&1 || true' EXIT
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-autoheal: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0
declare -a UPDATED_IDS=() UPDATED_NAMES=() UPDATED_CONTAINERS=()
PORTAINER_CHANGED=0
CONTAINERS_BY_STACK() { case "$1" in nginx) echo "npm";; portal) echo "portal";; auth) echo "authelia";; dsh) echo "dsh";; mcp-proxy) echo "mcp-proxy mcp-gateway";; esac; }
COMPOSE_BY_STACK() { case "$1" in nginx) echo "$ROOT/infra/nginx/docker-compose.yml";; portal) echo "$ROOT/infra/portal/docker-compose.yml";; auth) echo "$ROOT/infra/auth/docker-compose.yml";; dsh) echo "$ROOT/infra/dsh/docker-compose.yml";; mcp-proxy) echo "$ROOT/infra/mcp-proxy/docker-compose.yml";; esac; }
started_of() { ssh_run "$SUDO docker inspect -f '{{.State.StartedAt}}' '$1' 2>/dev/null" || true; }
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
wait_recreated_healthy() { # wait_recreated_healthy <stack> ; uses OLD_STARTED associative vars
  local stack="$1" c i st old new all
  local cs; cs="$(CONTAINERS_BY_STACK "$stack")"
  for c in $cs; do
    old="${OLD_STARTED[$c]:-}"
    for i in $(seq 1 90); do
      new="$(started_of "$c")"
      if [ -n "$new" ] && [ "$new" != "$old" ]; then break; fi
      sleep 1
    done
    [ -n "$new" ] && [ "$new" != "$old" ] || { echo "FAIL: $c не пересоздан" >&2; return 1; }
    for i in $(seq 1 90); do st="$(health_of "$c")"; [ "$st" = "healthy" ] && break; sleep 1; done
    [ "$st" = "healthy" ] || { echo "FAIL: $c не healthy ($st)" >&2; return 1; }
    echo "$c: healthy (пересоздан)"
  done
}
rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0; ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат обновлённых стеков..." >&2
  local i name id
  for ((i=${#UPDATED_IDS[@]}-1; i>=0; i--)); do
    name="${UPDATED_NAMES[$i]}"; id="${UPDATED_IDS[$i]}"
    api_put_file "/stacks/$id?endpointId=$EP_ID" "$TMPD/$name-old-payload.json"
    echo "rollback PUT $name (id=$id): HTTP ${API_CODE:-нет}" >&2
    sleep 2
  done
  if [ "$PORTAINER_CHANGED" = "1" ] && [ -f "$TMPD/portainer-old-compose.yml" ]; then
    echo "rollback: возврат compose Portainer" >&2
    ssh_run "$SUDO sh -c 'cat > /opt/stacks/portainer/docker-compose.yml'" < "$TMPD/portainer-old-compose.yml"
    ssh_run "cd /opt/stacks/portainer && $SUDO docker compose up -d" >/dev/null 2>&1 || true
  fi
  journal "rollback: stacks=${UPDATED_NAMES[*]:-none} portainer_restored=$PORTAINER_CHANGED"
}
cleanup() {
  local rc=$?
  [ "$rc" != "0" ] && rollback
  journal "finish rc=$rc updated=${UPDATED_NAMES[*]:-none} portainer_updated=$PORTAINER_CHANGED"
}
trap cleanup EXIT

api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sk -m 120 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  else
    out="$(ssh_run "curl -sk -m 60 -X '$method' -H @'$RDIR/hdr' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api_put_file() { # api_put_file <path> <local-json-file>
  ssh_run "umask 077; cat > '$RDIR/body'" < "$2"
  local out; out="$(ssh_run "curl -sk -m 120 -X PUT -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$1'" </dev/null)" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}

echo "[1/6] Preflight: Portainer, endpoint, стеки, контейнеры healthy"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-43ah.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACKS_JSON="$API_BODY"
for c in npm portal authelia dsh mcp-proxy mcp-gateway portainer; do
  [ "$(health_of "$c")" = "healthy" ] || { echo "FAIL: $c не healthy" >&2; exit 1; }
done
echo "endpoint=$EP_ID; контейнеры healthy"

echo "[2/6] Бэкап текущих stack-файлов/env (env маскирован) → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
for name in nginx portal auth dsh mcp-proxy; do
  id="$(STACK="$name" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.env.STACK);if(!x)process.exit(1);console.log(x.Id)})' <<<"$STACKS_JSON")"
  api_raw GET "/stacks/$id/file"; [ "$API_CODE" = "200" ] || { echo "GET file $name HTTP $API_CODE" >&2; exit 1; }
  printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/$name-old.yml"
  api_raw GET "/stacks/$id"; [ "$API_CODE" = "200" ] || { echo "GET stack $name HTTP $API_CODE" >&2; exit 1; }
  printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/$name-old-env.json"
  ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/$name-stack-before.yml\"'" < "$TMPD/$name-old.yml"
  node -e 'const fs=require("fs");const e=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).map(x=>({name:x.name,value:/TOKEN|SECRET|KEY|PASSWORD/i.test(x.name)?"***":x.value}));fs.writeFileSync(process.argv[2],JSON.stringify(e))' "$TMPD/$name-old-env.json" "$TMPD/$name-env-masked.json"
  ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/$name-env-before.masked.json\"'" < "$TMPD/$name-env-masked.json"
done
ssh_run "$SUDO cat /opt/stacks/portainer/docker-compose.yml" > "$TMPD/portainer-old-compose.yml"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/portainer-compose-before.yml\"'" < "$TMPD/portainer-old-compose.yml"
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true'"
echo "Бэкап готов: $BK"

echo "[3/6] PUT автообновлённых compose (с сохранением env) и пересоздание"
ROLLBACK_ARMED=1
declare -A OLD_STARTED=()
for name in nginx portal auth dsh mcp-proxy; do
  id="$(STACK="$name" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.env.STACK);if(!x)process.exit(1);console.log(x.Id)})' <<<"$STACKS_JSON")"
  cs="$(CONTAINERS_BY_STACK "$name")"
  for c in $cs; do OLD_STARTED[$c]="$(started_of "$c")"; done
  # old payload (old stack file + старый env) — для отката
  node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/$name-old.yml" "$TMPD/$name-old-env.json" "$TMPD/$name-old-payload.json"
  node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$(COMPOSE_BY_STACK "$name")" "$TMPD/$name-old-env.json" "$TMPD/$name-new-payload.json"
  api_put_file "/stacks/$id?endpointId=$EP_ID" "$TMPD/$name-new-payload.json"
  case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT $name: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 200)" >&2; exit 1;; esac
  UPDATED_IDS+=("$id"); UPDATED_NAMES+=("$name")
  echo "стек $name (id=$id): PUT HTTP $API_CODE — ожидание пересоздания"
  wait_recreated_healthy "$name"
done

echo "[4/6] Проверка меток autoheal=true у обновлённых контейнеров"
for c in npm authelia portal dsh mcp-proxy mcp-gateway; do
  lbl="$(ssh_run "$SUDO docker inspect -f '{{index .Config.Labels \"autoheal\"}}' '$c'")"
  echo "$c autoheal=$lbl"; [ "$lbl" = "true" ] || { echo "FAIL: $c без метки autoheal" >&2; exit 1; }
done

echo "[5/6] Portainer: метка autoheal=true через host docker compose (последним; бэкап есть)"
ssh_run "$SUDO sh -c 'cat > /opt/stacks/portainer/docker-compose.yml.new'" < "$ROOT/infra/portainer/docker-compose.yml"
PORTAINER_CHANGED=1
ssh_run "$SUDO sh -c 'cd /opt/stacks/portainer && docker compose -f docker-compose.yml.new config -q && mv docker-compose.yml.new docker-compose.yml && docker compose up -d'" > "$TMPD/portainer-up.log" 2>&1 || { tail -20 "$TMPD/portainer-up.log" >&2; echo "FAIL: portainer compose up" >&2; exit 1; }
for i in $(seq 1 90); do st="$(health_of portainer)"; [ "$st" = "healthy" ] && break; sleep 1; done
[ "$st" = "healthy" ] || { echo "FAIL: portainer не healthy ($st)" >&2; exit 1; }
code="$(ssh_run "$SUDO curl -sk -m 10 -o /dev/null -w '%{http_code}' https://127.0.0.1:9443/" || echo ERR)"
echo "Portainer :9443 HTTP $code"; case "$code" in 200|302|303|401) ;; *) echo "FAIL: Portainer API недоступен ($code)" >&2; exit 1;; esac
lbl="$(ssh_run "$SUDO docker inspect -f '{{index .Config.Labels \"autoheal\"}}' 'portainer'")"
echo "portainer autoheal=$lbl"; [ "$lbl" = "true" ] || { echo "FAIL: portainer без метки autoheal" >&2; exit 1; }
api_raw GET "/stacks" </dev/null; [ "$API_CODE" = "200" ] || { echo "FAIL: Portainer API после пересоздания HTTP $API_CODE" >&2; exit 1; }

echo "[6/6] Готово: метки autoheal=true на npm, authelia, portal, dsh, mcp-proxy, mcp-gateway, portainer"
ROLLBACK_ARMED=0
journal "autoheal labels applied: nginx(npm), portal, auth(authelia), dsh, mcp-proxy(mcp-proxy+mcp-gateway), portainer (host compose); stacks recreated+healthy; backup=$BK"
echo "ГОТОВО: метки autoheal=true расставлены; бэкап $BK"
