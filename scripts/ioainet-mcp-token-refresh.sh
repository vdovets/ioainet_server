#!/usr/bin/env bash
# 4.2: ротация CLI-токена 1MCP (TTL 7 суток) для DSH.
# Что делает (бэкап + авто-откат):
#  1) preflight Portainer/стеки dsh и mcp-proxy/healthy шлюз;
#  2) новый CLI-токен внутри mcp-proxy (локальный эндпоинт, env CLI очищен, значение не печатается);
#  3) PUT стека dsh через Portainer API: stack-файл без изменений + stack env MCP_PROXY_TOKEN=новый;
#  4) ждём пересоздание контейнера dsh (StartedAt изменился) + healthy;
#  5) проверка MCP initialize из dsh через mcp-gateway; при ошибке — возврат прежнего stack env.
# Запуск: bash scripts/ioainet-mcp-token-refresh.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME=${STACK_NAME:-dsh}
CONTAINER=${CONTAINER:-dsh}
MCP_CONTAINER=${MCP_CONTAINER:-mcp-proxy}
MCP_URL=${MCP_URL:-http://mcp-gateway:3050/mcp}
EP_NAME=${EP_NAME:-local}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/dsh-mcp-token-$TS"
TMPD="$(mktemp -d)"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s mcp-token-refresh: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; UPDATED=0; TOKEN=""; OLD_PAYLOAD=""; OLD_STARTED=""
api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-mcp-refresh-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
container_health() { ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$1' 2>/dev/null" || echo none; }
wait_healthy() {
  local name="$1" tries="${2:-60}" i st="none"
  for i in $(seq 1 "$tries"); do
    st="$(container_health "$name")"
    [ "$st" = "healthy" ] && { echo "$name: healthy"; return 0; }
    sleep 2
  done
  echo "$name: $st (не healthy)" >&2; return 1
}
rollback() {
  set +e
  echo "Ошибка — ОТКАТ stack env DSH (старый токен)" >&2
  if [ -n "$OLD_PAYLOAD" ]; then
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$OLD_PAYLOAD"
    echo "ОТКАТ PUT: HTTP ${API_CODE:-нет}" >&2
    sleep 4; wait_healthy "$CONTAINER" 60 || true
  fi
  journal "rollback token-refresh: stack=$STACK_ID put_http=${API_CODE:-нет}"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$UPDATED" = "1" ]; then rollback; fi
  unset PT_TOKEN TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

echo "[1/6] Preflight: Portainer, mcp-proxy/шлюз healthy, стек $STACK_NAME"
[ "$(container_health portainer)" = "healthy" ] || { echo "portainer не healthy" >&2; exit 1; }
[ "$(container_health "$MCP_CONTAINER")" = "healthy" ] || { echo "$MCP_CONTAINER не healthy" >&2; exit 1; }
[ "$(container_health mcp-gateway)" = "healthy" ] || { echo "mcp-gateway не healthy" >&2; exit 1; }
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$STACK_NAME")"
echo "endpoint=$EP_ID stack=$STACK_NAME id=$STACK_ID"

echo "[2/6] Текущий stack-файл/env и бэкап → $BK"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACK_CONTENT="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{process.stdout.write(JSON.parse(s).StackFileContent||"")})')"
printf '%s' "$STACK_CONTENT" | grep -q 'MCP_PROXY_TOKEN' || { echo "стек dsh не содержит MCP_PROXY_TOKEN — сначала выполните ioainet-mcp-dsh-integrate.sh" >&2; exit 1; }
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP ${API_CODE:-нет}" >&2; exit 1; }
OLD_ENV_JSON="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);process.stdout.write(JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})')"
OLD_PAYLOAD="$(STACK_FILE="$STACK_CONTENT" STACK_ENV="$OLD_ENV_JSON" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(process.env.STACK_ENV||"[]"),prune:false}))')"
OLD_STARTED="$(ssh_run "$SUDO docker inspect -f '{{.State.StartedAt}}' '$CONTAINER' 2>/dev/null" || true)"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
printf '%s' "$STACK_CONTENT" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stack-before.yml\"; chmod 600 \"$BK/stack-before.yml\"'"
# env-бэкап без значений MCP_PROXY_TOKEN (маскировано), чтобы не плодить копии секрета
printf '%s' "$OLD_ENV_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s||"[]").map(x=>({name:x.name,value:x.name==="MCP_PROXY_TOKEN"?"***":x.value}));process.stdout.write(JSON.stringify(e))})' | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/env-before.masked.json\"'"

echo "[3/6] Новый CLI-токен 1MCP (7 суток; значение не печатается)"
ssh_run "$SUDO docker exec '$MCP_CONTAINER' env -u ONE_MCP_EXTERNAL_URL -u ONE_MCP_HOST -u ONE_MCP_PORT -u ONE_MCP_CONFIG -u ONE_MCP_CONFIG_DIR -u ONE_MCP_LOG_LEVEL -u TZ HOME=/data node index.js auth login --context local --config-dir /config </dev/null >/dev/null 2>&1 || true"
TOKEN="$(ssh_run "$SUDO docker exec -i '$MCP_CONTAINER' node -" <<'JS'
const fs = require('fs');
const j = JSON.parse(fs.readFileSync('/data/.config/1mcp/runtime-target-secrets.json', 'utf8'));
const c = j.credentials && j.credentials.local;
const k = c && Object.keys(c)[0];
const t = c && c[k] && c[k].oauth && c[k].oauth.token;
if (!t) process.exit(1);
process.stdout.write(t);
JS
)"
[ -n "$TOKEN" ] || { echo "не удалось получить новый CLI-токен" >&2; exit 1; }

echo "[4/6] PUT стека $STACK_NAME (тот же файл, новый MCP_PROXY_TOKEN в stack env)"
NEW_ENV_JSON="$(STACK_ENV="$OLD_ENV_JSON" TOKEN="$TOKEN" node -e 'const env=JSON.parse(process.env.STACK_ENV||"[]");const f=env.filter(e=>e.name!=="MCP_PROXY_TOKEN");f.push({name:"MCP_PROXY_TOKEN",value:process.env.TOKEN});process.stdout.write(JSON.stringify(f))')"
NEW_PAYLOAD="$(STACK_FILE="$STACK_CONTENT" STACK_ENV="$NEW_ENV_JSON" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(process.env.STACK_ENV||"[]"),prune:false}))')"
api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$NEW_PAYLOAD"
case "$API_CODE" in 200|201) ;; *) echo "PUT stack HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1 ;; esac
UPDATED=1

echo "[5/6] Ожидание пересоздания DSH (StartedAt изменился) и healthy"
NEW_STARTED="$OLD_STARTED"
for i in $(seq 1 45); do
  NEW_STARTED="$(ssh_run "$SUDO docker inspect -f '{{.State.StartedAt}}' '$CONTAINER' 2>/dev/null" || true)"
  if [ -n "$NEW_STARTED" ] && [ "$NEW_STARTED" != "$OLD_STARTED" ]; then break; fi
  sleep 2
done
[ "$NEW_STARTED" != "$OLD_STARTED" ] || { echo "DSH-контейнер не пересоздан после PUT" >&2; exit 1; }
wait_healthy "$CONTAINER" 60

echo "[6/6] Проверка MCP initialize из DSH (новый токен, через mcp-gateway)"
ssh_run "$SUDO docker exec -i '$CONTAINER' node -" <<'JS'
const token=process.env.MCP_PROXY_TOKEN;
const url="http://mcp-gateway:3050/mcp";
(async()=>{
  const r=await fetch(url,{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json","Accept":"application/json, text/event-stream"},body:JSON.stringify({jsonrpc:"2.0",id:1,method:"initialize",params:{protocolVersion:"2025-06-18",capabilities:{},clientInfo:{name:"token-refresh-verify",version:"1"}}})});
  const t=await r.text();
  if(r.status!==200||!t.includes('"result"')){console.error("mcp initialize failed: status="+r.status);process.exit(1)}
  console.log("mcp_from_dsh=initialize_ok status="+r.status);
})().catch(e=>{console.error("mcp fetch error:",e.message);process.exit(1)});
JS
UPDATED=0
journal "token refreshed: stack=$STACK_ID new MCP_PROXY_TOKEN (7d), DSH recreated+healthy, mcp initialize OK from dsh; backup=$BK"
echo "Готово: токен 1MCP ротирован, DSH пересоздан и подключён; бэкап: $BK."
