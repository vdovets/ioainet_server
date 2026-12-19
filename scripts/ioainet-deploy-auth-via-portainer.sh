#!/usr/bin/env bash
# Развернуть Authelia (стек auth) через Portainer API и подключить NPM-сниппеты (обновление стека nginx).
# Защита: бэкап stack-файла nginx и списка стеков; при провале — удаление auth-стека и откат стека nginx;
#         проверка core через тоннель (200) после обновления NPM и healthcheck Authelia.
# Секреты не печатаются: токен Portainer уходит curl на сервере через stdin (-H @-).
# Запуск: bash scripts/ioainet-deploy-auth-via-portainer.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
NGINX_STACK_NAME=${NGINX_STACK_NAME:-nginx}
AUTH_STACK_NAME=${AUTH_STACK_NAME:-auth}
AUTH_CONTAINER=${AUTH_CONTAINER:-authelia}
DOMAIN=${DOMAIN:-core.ioainet.io}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/auth-deploy-$TS"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s deploy-auth: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"
umask 077
[[ -s "$TOKEN_FILE" ]] || { echo "нет токена: $TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true

hdr() { printf 'X-API-Key: %s\n' "$TOKEN"; }
api_raw() { # api_raw <method> <path> [payload-string] -> API_CODE, API_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-auth-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(hdr | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(hdr | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api_ok() { case "$API_CODE" in 200|201|204) return 0;; *) return 1;; esac; }
wait_healthy() { # wait_healthy <container> <tries>
  local name="$1" tries="$2" i st
  for i in $(seq 1 "$tries"); do
    api_raw GET "/endpoints/$EP_ID/docker/containers/$name/json"
    if [ "$API_CODE" = "200" ]; then
      st="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const h=d.State&&d.State.Health;console.log((d.State&&d.State.Running?"running":"stopped")+"/"+(h?h.Status:"none"))})')"
      echo "$name attempt $i: $st"
      [ "$st" = "running/healthy" ] && return 0
    else
      echo "$name attempt $i: container api HTTP ${API_CODE:-нет}"
    fi
    sleep 3
  done
  return 1
}
core_via_tunnel() {
  local lp="$((23043 + RANDOM % 400))" pid code
  ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$lp:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
  pid=$!
  sleep 2
  code="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:$lp:127.0.0.1" "https://$DOMAIN:$lp/" 2>/dev/null || echo ERR)"
  kill "$pid" 2>/dev/null || true
  printf '%s' "$code"
}

NGINX_UPDATED=0; AUTH_STACK_ID=""; NGINX_OLD_JSON=""; NGINX_NEW_JSON=""; ROLLED_BACK=0; ROLLBACK_ARMED=1
rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат:" >&2
  if [ -n "$AUTH_STACK_ID" ]; then
    api_raw DELETE "/stacks/$AUTH_STACK_ID?endpointId=$EP_ID"
    case "$API_CODE" in 200|204) echo "auth-стек $AUTH_STACK_ID удалён";; *) echo "delete auth stack: HTTP ${API_CODE:-нет}" >&2;; esac
  fi
  if [ "$NGINX_UPDATED" = "1" ] && [ -n "$NGINX_OLD_JSON" ]; then
    api_raw PUT "/stacks/$NGINX_ID?endpointId=$EP_ID" "$NGINX_OLD_JSON"
    case "$API_CODE" in 200|201) echo "nginx-стек $NGINX_ID возвращён к прежнему файлу";; *) echo "restore nginx stack: HTTP ${API_CODE:-нет}" >&2;; esac
    wait_healthy npm 40 || true
  fi
  journal "rollback: auth=$AUTH_STACK_ID nginx_updated=$NGINX_UPDATED"
  set -e
}
on_exit() { local rc=$?; if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi; rm -rf "$TMPD"; }
trap on_exit EXIT

echo "[1/6] Preflight: Portainer API, endpoint, стеки $NGINX_STACK_NAME/$AUTH_STACK_NAME"
api_raw GET /endpoints
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name==="local");if(!e){console.error("endpoint not found");process.exit(1)}process.stdout.write(String(e.Id))})')"
api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACKS_BODY="$API_BODY"
NGINX_ID="$(printf '%s' "$STACKS_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const x=l.find(y=>y.Name===process.argv[1]);if(!x){console.error("stack not found");process.exit(1)}process.stdout.write(String(x.Id))})' "$NGINX_STACK_NAME")"
if printf '%s' "$STACKS_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);process.exit(l.some(x=>x.Name===process.argv[1])?0:1)})' "$AUTH_STACK_NAME"; then
  echo "стек $AUTH_STACK_NAME уже существует — не перезаписываю." >&2; exit 3
fi
echo "endpoint id=$EP_ID; stack $NGINX_STACK_NAME id=$NGINX_ID"
api_raw GET "/endpoints/$EP_ID/docker/containers/$AUTH_CONTAINER/json"
[ "$API_CODE" = "404" ] || { echo "контейнер $AUTH_CONTAINER уже существует (HTTP $API_CODE) — не перезаписываю." >&2; exit 3; }
ssh_run "$SUDO test -f /opt/stacks/auth/configuration.yml && $SUDO test -s /opt/stacks/auth/users_database.yml && $SUDO test -f /opt/stacks/nginx/snippets/authelia-location.conf && $SUDO test -f /opt/stacks/nginx/snippets/proxy.conf && $SUDO test -f /opt/stacks/nginx/snippets/authelia-authrequest.conf && $SUDO test -f /opt/stacks/nginx/snippets/tunnel-only.conf" || {
  echo "нет подготовленных файлов — сначала bash scripts/ioainet-auth-prepare.sh" >&2; exit 1;
}
ssh_run "$SUDO sh -c 'grep -qE \"^  [a-z][a-z0-9_-]+:$\" /opt/stacks/auth/users_database.yml'" || {
  echo "users_database.yml пуст — Authelia требует ≥1 пользователя; владелец: bash scripts/ioainet-auth-user.sh" >&2
  exit 3
}

echo "[2/6] Бэкап stack-файла $NGINX_STACK_NAME в $BK"
api_raw GET "/stacks/$NGINX_ID/file"
[ "$API_CODE" = "200" ] || { echo "GET stack file: HTTP ${API_CODE:-нет}" >&2; exit 1; }
NGINX_OLD_CONTENT="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);process.stdout.write(d.StackFileContent||"")})')"
[ -n "$NGINX_OLD_CONTENT" ] || { echo "пустой stack-файл nginx" >&2; exit 1; }
NGINX_OLD_JSON="$(printf '%s' "$NGINX_OLD_CONTENT" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>process.stdout.write(JSON.stringify({stackFileContent:s,env:[],prune:false})))')"
NGINX_NEW_JSON="$(COMPOSE="$ROOT/infra/nginx/docker-compose.yml" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:fs.readFileSync(process.env.COMPOSE,"utf8"),env:[],prune:false}))')"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"'"
printf '%s' "$NGINX_OLD_CONTENT" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/nginx-stack-file-before.yml\"'"
printf '%s' "$STACKS_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stacks-before.json\"'"

echo "[3/6] Обновление стека $NGINX_STACK_NAME (volume /snippets:ro) через Portainer API"
RCOMPOSE="/tmp/ioainet-nginx-compose-${TS}-$$.yml"
ssh_run "umask 077; cat > '$RCOMPOSE'" < "$ROOT/infra/nginx/docker-compose.yml"
if ! ssh_run "$SUDO docker compose -f '$RCOMPOSE' config -q"; then
  ssh_run "rm -f '$RCOMPOSE'" || true
  echo "compose nginx не валиден — стоп." >&2; exit 1
fi
ssh_run "rm -f '$RCOMPOSE'" || true
api_raw PUT "/stacks/$NGINX_ID?endpointId=$EP_ID" "$NGINX_NEW_JSON"
api_ok || { echo "PUT stack $NGINX_STACK_NAME: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1; }
NGINX_UPDATED=1
echo "Стек $NGINX_STACK_NAME обновлён; ждём healthy npm (стабилизация после пересоздания)"
sleep 4
wait_healthy npm 40 || { echo "npm не стал healthy — откат." >&2; exit 1; }
wait_healthy npm 15 || { echo "npm нестабилен — откат." >&2; exit 1; }
core_code=""
for i in $(seq 1 12); do
  core_code="$(core_via_tunnel)"
  echo "core через тоннель, попытка $i: $core_code (ожидаем 200 до forward-auth)"
  [ "$core_code" = "200" ] && break
  sleep 3
done
[ "$core_code" = "200" ] || { echo "core через тоннель не 200 — откат." >&2; exit 1; }

echo "[4/6] Создание стека $AUTH_STACK_NAME (Authelia) через Portainer API"
RCOMPOSE2="/tmp/ioainet-auth-compose-${TS}-$$.yml"
ssh_run "umask 077; cat > '$RCOMPOSE2'" < "$ROOT/infra/auth/docker-compose.yml"
if ! ssh_run "$SUDO docker compose -f '$RCOMPOSE2' config -q"; then
  ssh_run "rm -f '$RCOMPOSE2'" || true
  echo "compose auth не валиден — стоп." >&2; exit 1
fi
ssh_run "rm -f '$RCOMPOSE2'" || true
AUTH_PAYLOAD="$(COMPOSE="$ROOT/infra/auth/docker-compose.yml" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:process.argv[1],stackFileContent:fs.readFileSync(process.env.COMPOSE,"utf8"),env:[]}))' "$AUTH_STACK_NAME")"
api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$AUTH_PAYLOAD"
api_ok || { echo "POST stack $AUTH_STACK_NAME: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1; }
AUTH_STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(!d.Id){console.error("нет Id");process.exit(1)}process.stdout.write(String(d.Id))})')"
echo "Стек $AUTH_STACK_NAME создан: id=$AUTH_STACK_ID"

echo "[5/6] Ожидание healthy $AUTH_CONTAINER (до 120 с)"
wait_healthy "$AUTH_CONTAINER" 40 || { echo "$AUTH_CONTAINER не стал healthy — откат." >&2; exit 1; }

ROLLBACK_ARMED=0
journal "stack $AUTH_STACK_NAME id=$AUTH_STACK_ID created via Portainer API, healthy; stack $NGINX_STACK_NAME id=$NGINX_ID updated (snippets volume), npm healthy, core tunnel=200; backup=$BK"
echo "[6/6] Готово: auth id=$AUTH_STACK_ID healthy, nginx id=$NGINX_ID обновлён (snippets), бэкап $BK"
echo "Следующий шаг: bash scripts/ioainet-npm-auth-setup.sh; затем владелец: bash scripts/ioainet-auth-user.sh"
