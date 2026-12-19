#!/usr/bin/env bash
# Развернуть NPM стеком «nginx» через Portainer API (endpoint local, id определяется на лету).
# ВАЖНО: НЕ создаёт администратора NPM и НЕ настраивает ACL/хосты/сертификаты — это за владельцем.
# Токен берётся из secrets/portainer_api_token (600), передаётся curl на сервере через stdin (-H @-).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME=${STACK_NAME:-nginx}
COMPOSE_FILE="$ROOT/infra/nginx/docker-compose.yml"
ENDPOINT_NAME=${ENDPOINT_NAME:-local}

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true

[[ -s "$TOKEN_FILE" ]] || { echo "нет токена: $TOKEN_FILE" >&2; exit 1; }
[[ -r "$COMPOSE_FILE" ]] || { echo "нет compose: $COMPOSE_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
hdr() { printf 'X-API-Key: %s\n' "$TOKEN"; }

api_raw() { # api_raw <method> <path> [payload-file]
  local method="$1" path="$2" payload="${3:-}"
  if [ -n "$payload" ]; then
    hdr | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$payload' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'"
  else
    hdr | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'"
  fi
}
split_code() { # split_code <raw>: sets API_CODE/API_BODY
  API_CODE="$(printf '%s' "$1" | tail -n1)"
  API_BODY="$(printf '%s\n' "$1" | sed '$d')"
}

echo "[1/5] Endpoint Portainer"
out="$(api_raw GET /endpoints)"; split_code "$out"
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP $API_CODE $API_BODY" >&2; exit 1; }
EP_ID="$(node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name===process.argv[1]);if(!e){console.error("endpoint not found");process.exit(1)}process.stdout.write(String(e.Id))})' "$ENDPOINT_NAME" <<<"$API_BODY")"
echo "endpoint: $ENDPOINT_NAME id=$EP_ID"

echo "[2/5] Проверка, что стека $STACK_NAME ещё нет"
out="$(api_raw GET /stacks)"; split_code "$out"
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP $API_CODE $API_BODY" >&2; exit 1; }
if node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);process.exit(l.some(x=>x.Name===process.argv[1])?0:1)})' "$STACK_NAME" <<<"$API_BODY"; then
  echo "стек $STACK_NAME уже существует — не перезаписываю." >&2
  exit 3
fi

echo "[3/5] Payload стека из $COMPOSE_FILE"
TMPL="$(mktemp)"; REMOTE_PAYLOAD="/tmp/ioainet-npm-stack-$(date +%s).json"
trap 'rm -f "$TMPL"' EXIT
node -e '
const fs=require("fs");
const stackFileContent=fs.readFileSync(process.argv[1],"utf8");
fs.writeFileSync(process.argv[2], JSON.stringify({name:process.argv[3], stackFileContent, env:[]}));
' "$COMPOSE_FILE" "$TMPL" "$STACK_NAME"
ssh_run "umask 077; cat > '$REMOTE_PAYLOAD'" < "$TMPL"

echo "[4/5] POST /stacks/create/standalone/string (Portainer API)"
out="$(api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$REMOTE_PAYLOAD")"; split_code "$out"
ssh_run "find '$REMOTE_PAYLOAD' -delete 2>/dev/null || true" || true
if [ "$API_CODE" != "200" ] && [ "$API_CODE" != "201" ]; then
  echo "Создание стека: HTTP $API_CODE $API_BODY" >&2
  exit 1
fi
node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);console.log(JSON.stringify({Id:d.Id,Name:d.Name,EndpointId:d.EndpointId}))})' <<<"$API_BODY"
echo "Стек $STACK_NAME создан"

echo "[5/5] Ожидание NPM healthy и loopback :81"
ok=0
for i in $(seq 1 40); do
  st=$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' npm 2>/dev/null || echo missing")
  code=$(ssh_run "curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:81/" || true)
  echo "attempt $i: health=$st http81=$code"
  if [ "$st" = "healthy" ] && [ "$code" = "200" ]; then ok=1; break; fi
  sleep 5
done
if [ "$ok" != "1" ]; then
  echo "NPM не стал healthy/200 — проверьте Portainer UI/логи" >&2
  ssh_run "$SUDO docker ps -a --filter name=npm --format '{{.Names}} {{.Status}}'" || true
  exit 1
fi
ssh_run "$SUDO docker ps --filter name=npm --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"
printf '%s deploy-npm-via-portainer: stack %s created on endpoint %s, NPM healthy (no NPM admin created)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$STACK_NAME" "$EP_ID" >> "$ROOT/var/ops-journal.log" || true
echo "Готово: NPM развёрнут через Portainer, администратор NPM НЕ создан."
echo "Владельцу: открыть http://127.0.0.1:8081 через тоннель и зарегистрировать администратора NPM."
