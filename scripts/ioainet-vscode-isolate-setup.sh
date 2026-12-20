#!/usr/bin/env bash
# 4.5: VS Code staged-контур, шаг 1 (по второму мнению docs/sessions/2026-12-20-second-opinion-vscode-all-tools.md):
# отрезать code-server от Portainer API :9443 → вывести code из portainer_default в выделенную сеть
# ioainet_code_net (только NPM + code; egress для будущих расширений/LLM, без Portainer).
# Бэкап stack-файлов nginx/code → создание сети → PUT nginx (NPM в новой сети) → PUT code → проверки
# (code НЕ видит portainer/уходит; npm→code 200; egress code живой; снаружи code 403; тоннель 302→auth; verify-core/infra/dsh) →
# откат при ошибке (старые stack-файлы, удаление созданной сети).
# Запуск: bash scripts/ioainet-vscode-isolate-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}; NET="ioainet_code_net"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/45-vscode-isolate-$TS"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 45-vscode-isolate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; NET_CREATED=0
NGINX_ID=""; CODE_ID=""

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
api_put_file() {
  ssh_run "umask 077; cat > '$RDIR/body'" < "$2"
  local out; out="$(ssh_run "curl -sk -m 120 -X PUT -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$1'" </dev/null)" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
wait_healthy() { local c="$1" tries="${2:-90}" st="none" i; for i in $(seq 1 "$tries"); do st="$(health_of "$c")"; [ "$st" = "healthy" ] && { echo "$c: healthy"; return 0; }; sleep 2; done; echo "FAIL: $c не healthy ($st)" >&2; return 1; }
get_stack() { # get_stack <name> <id-var> <prefix>
  local name="$1" var="$2" pre="$3" id
  id="$(printf '%s' "$STACKS_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.argv[1]);if(!x)process.exit(1);process.stdout.write(String(x.Id))})' "$name")"
  eval "$var=$id"
  api_raw GET "/stacks/$id/file"; [ "$API_CODE" = "200" ] || { echo "GET $name file HTTP $API_CODE" >&2; exit 1; }
  printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/$pre-old.yml"
  api_raw GET "/stacks/$id"; [ "$API_CODE" = "200" ] || { echo "GET $name HTTP $API_CODE" >&2; exit 1; }
  printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/$pre-env.json"
  node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/$pre-old.yml" "$TMPD/$pre-env.json" "$TMPD/$pre-old-payload.json"
  node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$ROOT/infra/$pre/docker-compose.yml" "$TMPD/$pre-env.json" "$TMPD/$pre-new-payload.json"
}
rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат VS Code isolate..." >&2
  if [ -n "$CODE_ID" ] && [ -f "$TMPD/code-old-payload.json" ]; then
    for i in 1 2 3 4 5 6 7 8; do api_put_file "/stacks/$CODE_ID?endpointId=$EP_ID" "$TMPD/code-old-payload.json"; case "$API_CODE" in 200|201) break;; 409|503) sleep 3;; esac; done; echo "откат code PUT: HTTP ${API_CODE:-нет}" >&2
  fi
  if [ -n "$NGINX_ID" ] && [ -f "$TMPD/nginx-old-payload.json" ]; then
    for i in 1 2 3 4 5 6 7 8; do api_put_file "/stacks/$NGINX_ID?endpointId=$EP_ID" "$TMPD/nginx-old-payload.json"; case "$API_CODE" in 200|201) break;; 409|503) sleep 3;; esac; done; echo "откат nginx PUT: HTTP ${API_CODE:-нет}" >&2
  fi
  sleep 3
  wait_healthy npm 90 || true; wait_healthy code 90 || true
  if [ "$NET_CREATED" = "1" ]; then ssh_run "$SUDO docker network rm '$NET' >/dev/null 2>&1" || true; fi
  journal "rollback: stacks restored net_removed=$NET_CREATED"
}
cleanup() {
  local rc=$?
  set +e
  [ "$rc" != "0" ] && rollback
  if [ -n "$RDIR" ]; then ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true; fi
  rm -rf "$TMPD"
  exit "$rc"
}
trap cleanup EXIT

echo "[1/7] Preflight"
for f in "$ROOT/infra/nginx/docker-compose.yml" "$ROOT/infra/code/docker-compose.yml"; do [[ -s "$f" ]] || { echo "нет $f" >&2; exit 1; }; done
grep -q 'ioainet_code_net' "$ROOT/infra/nginx/docker-compose.yml" || { echo "FAIL: nginx compose без ioainet_code_net" >&2; exit 1; }
grep -q 'ioainet_code_net' "$ROOT/infra/code/docker-compose.yml" || { echo "FAIL: code compose без ioainet_code_net" >&2; exit 1; }
if grep -qE '^[[:space:]]+portainer_default:' "$ROOT/infra/code/docker-compose.yml"; then echo "FAIL: code compose всё ещё подключает portainer_default"; exit 1; fi
for c in npm code portainer portal authelia dsh kuma; do [ "$(health_of "$c")" = "healthy" ] || { echo "FAIL: $c не healthy" >&2; exit 1; }; done
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-45vs.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACKS_JSON="$API_BODY"
echo "endpoint=$EP_ID"

echo "[2/7] Бэкап stack-файлов nginx/code → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
get_stack nginx NGINX_ID nginx
get_stack code CODE_ID code
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/nginx-stack-before.yml\"'" < "$TMPD/nginx-old.yml"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/code-stack-before.yml\"'" < "$TMPD/code-old.yml"
ssh_run "$SUDO sh -c 'umask 077; docker inspect code > \"$BK/code-inspect-before.json\" 2>/dev/null || true'"
echo "nginx stack id=$NGINX_ID; code stack id=$CODE_ID"

echo "[3/7] Сеть $NET (bridge; только NPM + code)"
if ssh_run "$SUDO docker network inspect '$NET' >/dev/null 2>&1"; then
  echo "сеть уже существует"
  intl="$(ssh_run "$SUDO docker network inspect -f '{{.Internal}}' '$NET'")"
  [ "$intl" = "false" ] || { echo "FAIL: $NET internal, а нужен egress для code" >&2; exit 1; }
else
  ssh_run "$SUDO docker network create --driver bridge --label ioainet.stack=code --label ioainet.role=code-npm-isolated '$NET' >/dev/null"
  NET_CREATED=1
  echo "сеть $NET создана"
fi

echo "[4/7] PUT nginx (NPM в ioainet_code_net) и code (из portainer_default в ioainet_code_net)"
cn_now() { ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' '$1'" 2>/dev/null | sort | tr '\n' ','; }
code_already=0; npm_already=0
if echo "$(cn_now code)" | grep -q 'ioainet_code_net' && ! echo "$(cn_now code)" | grep -q 'portainer_default' && echo "$(cn_now npm)" | grep -q 'ioainet_code_net'; then code_already=1; npm_already=1; fi
if [ "$code_already" = "1" ]; then
  echo "уже применено: code в ioainet_code_net (без portainer_default), npm в ioainet_code_net — PUT пропущен"
else
  ROLLBACK_ARMED=1
  if ! echo "$(cn_now npm)" | grep -q 'ioainet_code_net'; then
    api_put_file "/stacks/$NGINX_ID?endpointId=$EP_ID" "$TMPD/nginx-new-payload.json"
    case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT nginx: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
    echo "nginx PUT HTTP $API_CODE"
    for i in $(seq 1 60); do echo "$(cn_now npm)" | grep -q 'ioainet_code_net' && break; sleep 2; done
    echo "$(cn_now npm)" | grep -q 'ioainet_code_net' || { echo "FAIL: npm не пересоздан в ioainet_code_net" >&2; exit 1; }
  fi
  if ! echo "$(cn_now code)" | grep -q 'ioainet_code_net' || echo "$(cn_now code)" | grep -q 'portainer_default'; then
    api_put_file "/stacks/$CODE_ID?endpointId=$EP_ID" "$TMPD/code-new-payload.json"
    case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT code: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
    echo "code PUT HTTP $API_CODE"
    for i in $(seq 1 60); do c_now="$(cn_now code)"; echo "$c_now" | grep -q 'ioainet_code_net' && ! echo "$c_now" | grep -q 'portainer_default' && break; sleep 2; done
    c_now="$(cn_now code)"
    echo "$c_now" | grep -q 'ioainet_code_net' && ! echo "$c_now" | grep -q 'portainer_default' || { echo "FAIL: code не пересоздан в ioainet_code_net (сети: $c_now)" >&2; exit 1; }
  fi
  wait_healthy npm 90
  wait_healthy code 90
fi

echo "[5/7] Проверки сетей и доступа"
cnets="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' code" | sort | tr '\n' ',')"
nnets="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' npm" | sort | tr '\n' ',')"
echo "code networks: $cnets"; echo "npm networks: $nnets"
echo "$cnets" | grep -q 'portainer_default' && { echo "FAIL: code всё ещё в portainer_default" >&2; exit 1; }
echo "$cnets" | grep -q 'ioainet_code_net' || { echo "FAIL: code нет в ioainet_code_net" >&2; exit 1; }
echo "$cnets" | grep -q 'ioainet_proxy_net' || { echo "FAIL: code нет в ioainet_proxy_net" >&2; exit 1; }
echo "$nnets" | grep -q 'ioainet_code_net' || { echo "FAIL: npm нет в ioainet_code_net" >&2; exit 1; }
code_http="$(ssh_run "$SUDO docker exec npm curl -s -m 10 -o /dev/null -w '%{http_code}' -H 'Host: code.ioainet.io' http://code:8080/healthz" 2>/dev/null || echo ERR)"
echo "npm → code:8080/healthz: $code_http"; [ "$code_http" = "200" ] || { echo "FAIL: npm не достаёт code:8080 ($code_http)" >&2; exit 1; }
port_code="$(ssh_run "$SUDO docker exec code curl -sk -m 5 -o /dev/null -w '%{http_code}' https://portainer:9443/" 2>/dev/null || echo ERR)"
echo "code → portainer:9443: $port_code"; case "$port_code" in *000*|ERR*) ;; *) echo "FAIL: code достаёт Portainer API ($port_code)" >&2; exit 1;; esac
egress_code="$(ssh_run "$SUDO docker exec code curl -s -m 10 -o /dev/null -w '%{http_code}' https://mcp.context7.com/mcp" 2>/dev/null || echo ERR)"
echo "code → интернет (mcp.context7.com): $egress_code"; case "$egress_code" in *000*|ERR*) echo "FAIL: у code нет egress для расширений/LLM ($egress_code)" >&2; exit 1;; *) ;; esac
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "code.ioainet.io:443:$SSH_HOST" "https://code.ioainet.io/" 2>/dev/null || echo ERR)"
echo "снаружи code.ioainet.io: $ext"; [ "$ext" = "403" ] || { echo "FAIL: снаружи code не 403 ($ext)" >&2; exit 1; }
LP=$((28443 + RANDOM % 300)); TPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
th="$(curl -sS -m 20 -D "$TMPD/th" -o /dev/null -w '%{http_code}' --resolve "code.ioainet.io:$LP:127.0.0.1" "https://code.ioainet.io:$LP/" 2>/dev/null || echo ERR)"
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true
loc="$(grep -i '^location:' "$TMPD/th" 2>/dev/null | head -1 | tr -d '\r' || true)"
echo "через тоннель code.ioainet.io: HTTP $th; $loc"
[ "$th" = "302" ] && grep -qi 'auth.ioainet.io' "$TMPD/th" || { echo "FAIL: code через тоннель не 302 на auth ($th)" >&2; exit 1; }

echo "[6/7] Базовые проверки (verify-core/infra/dsh)"
bash "$ROOT/scripts/ioainet-verify-core.sh" | tail -2
bash "$ROOT/scripts/ioainet-verify-infra.sh" | tail -2
bash "$ROOT/scripts/ioainet-verify-dsh.sh" | tail -2

echo "[7/7] Итог"
ROLLBACK_ARMED=0
journal "vscode-isolate OK: code removed from portainer_default → ioainet_code_net (NPM+code only, egress kept); code cannot reach portainer:9443; npm→code 200; tunnel 302→auth; outside 403; verify-core/infra/dsh OK; backup=$BK"
echo "ГОТОВО: code-server отрезан от Portainer API :9443 (выделенная сеть $NET); бэкап $BK"
