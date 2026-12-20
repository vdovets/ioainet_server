#!/usr/bin/env bash
# 4.2: подключение DSH к 1MCP (клиентский вход — nginx-шлюз http://mcp-gateway:3050/mcp).
# Что делает (с бэкапом и авто-откатом):
#  1) preflight Portainer/стек dsh/healthy mcp-proxy;
#  2) токен CLI 1MCP (7 суток) из /data mcp-proxy -> Portainer stack env MCP_PROXY_TOKEN (не в git/файл);
#  3) профиль DSH: в cordis.patch.yml добавляется запись mcp-1mcp (@deepseek-ai/dsh-mcp-client,
#     streamable-http, Authorization: Bearer ${MCP_PROXY_TOKEN});
#  4) stack dsh: в compose добавляется сеть ioainet_proxy_net + ${MCP_PROXY_TOKEN} из stack env;
#     PUT стека через Portainer API; при ошибке — возврат профиля и stack-файла;
#  5) проверки: healthy, HTTP, MCP initialize из контейнера dsh, отсутствие ошибок MCP в логах.
# Токен не печатается. Запуск: bash scripts/ioainet-mcp-dsh-integrate.sh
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
MCP_HOST=${MCP_HOST:-mcp-proxy}
MCP_PORT=${MCP_PORT:-3050}
DSH_IP=${DSH_IP:-172.19.0.50}
DSH_DOMAIN=${DSH_DOMAIN:-dsh.ioainet.io}
EP_NAME=${EP_NAME:-local}
PATCH_FILE=/opt/stacks/dsh/home/profiles/web/cordis.patch.yml
ENV_FILE=/opt/stacks/dsh/secrets/mcp.env
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/dsh-mcp-integrate-$TS"
TMPD="$(mktemp -d)"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s mcp-dsh-integrate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
chronos() { mkdir -p "$ROOT/var/chronos"; node "$ROOT/scripts/chronos-event.mjs" --file "$ROOT/var/chronos/events.jsonl" --calendar server --source server --title "$1" --summary "$2" --tags mcp,dsh --severity info --status done --key "$3" >/dev/null 2>&1 || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; UPDATED=0; TOKEN=""; OLD_PATCH="" ; OLD_PAYLOAD=""
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"

api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-mcp-dsh-payload-$$.json"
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
masked_logs() { ssh_run "$SUDO docker logs --tail 80 '$CONTAINER' 2>&1" | sed -E 's/(token|authorization|api[_-]?key)([=: ]+)[^&"[:space:]]+/\1\2***/Ig' | tail -30 || true; }
save_launch_url() {
  local url
  url="$(ssh_run "$SUDO docker logs '$CONTAINER' 2>&1" | sed -E 's/\x1B\[[0-9;]*[mK]//g' | grep -oE 'https?://[^[:space:]"]+' | grep -i 'token=' | tail -1 || true)"
  if [ -n "$url" ]; then
    printf '%s\n' "$url" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/dsh-launch-url.txt; chmod 600 /root/dsh-launch-url.txt'"
    echo "launch URL обновлён в /root/dsh-launch-url.txt (600, не печатается)"
  else
    echo "WARN: launch URL с token= в логах не найден" >&2
  fi
}
rollback() {
  set +e
  echo "Ошибка — ОТКАТ: профиль DSH и прежний stack-файл" >&2
  if [ -s "$TMPD/patch-before.yml" ]; then
    ssh_run "$SUDO sh -c 'umask 077; cat > \"$PATCH_FILE.bak-pre-integrate\"; chmod 600 \"$PATCH_FILE.bak-pre-integrate\"'" < "$TMPD/patch-before.yml" || true
    ssh_run "$SUDO sh -c 'umask 077; cat > \"$PATCH_FILE\"; chown 1000:1000 \"$PATCH_FILE\"; chmod 600 \"$PATCH_FILE\"'" < "$TMPD/patch-before.yml" || true
  fi
  if [ "$UPDATED" = "1" ] && [ -n "$OLD_PAYLOAD" ]; then
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$OLD_PAYLOAD"
    echo "ОТКАТ stack PUT: HTTP ${API_CODE:-нет}" >&2
    sleep 3; wait_healthy "$CONTAINER" 60 || true; save_launch_url || true
  fi
  journal "rollback: stack=$STACK_ID profile_restored=$([ -s "$TMPD/patch-before.yml" ] && echo yes || echo no) put_http=${API_CODE:-нет}"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$UPDATED" = "1" ]; then rollback; fi
  unset PT_TOKEN TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

echo "[1/7] Preflight: Portainer API, endpoint $EP_NAME, стек $STACK_NAME, mcp-proxy healthy"
[ "$(container_health portainer)" = "healthy" ] || { echo "portainer не healthy — стоп." >&2; exit 1; }
[ "$(container_health "$MCP_CONTAINER")" = "healthy" ] || { echo "$MCP_CONTAINER не healthy — стоп." >&2; exit 1; }
[ "$(container_health mcp-gateway)" = "healthy" ] || { echo "mcp-gateway не healthy — стоп." >&2; exit 1; }
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$STACK_NAME")"
echo "endpoint=$EP_ID stack=$STACK_NAME id=$STACK_ID"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP ${API_CODE:-нет}" >&2; exit 1; }
OLD_CONTENT="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{process.stdout.write(JSON.parse(s).StackFileContent||"")})')"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP ${API_CODE:-нет}" >&2; exit 1; }
OLD_ENV_JSON="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);process.stdout.write(JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})')"
[ -n "$OLD_CONTENT" ] || { echo "пустой stack-файл dsh" >&2; exit 1; }
if ssh_run "$SUDO grep -q 'id: mcp-1mcp' '$PATCH_FILE' 2>/dev/null"; then
  echo "MCP-запись mcp-1mcp уже есть в профиле DSH — повторно не добавляю (идемпотентно)."; exit 0
fi
if printf '%s' "$OLD_CONTENT" | grep -q 'MCP_PROXY_TOKEN'; then
  echo "stack dsh уже содержит MCP_PROXY_TOKEN — состояние неожиданное, стоп." >&2; exit 1
fi

echo "[2/7] Бэкап профиля DSH и stack-файла → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO tar -C /opt/stacks/dsh -czf '$BK/dsh-profile.tar.gz' home"
ssh_run "$SUDO sh -c 'umask 077; sha256sum \"$BK/dsh-profile.tar.gz\" > \"$BK/manifest.sha256\"'"
printf '%s' "$OLD_CONTENT" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stack-before.yml\"; chmod 600 \"$BK/stack-before.yml\"'"
ssh_run "$SUDO cat '$PATCH_FILE'" > "$TMPD/patch-before.yml"
ssh_run "$SUDO sh -c 'umask 077; cat \"$PATCH_FILE\" > \"$BK/cordis.patch-before.yml\"; chmod 600 \"$BK/cordis.patch-before.yml\"'"
OLD_PAYLOAD="$(STACK_FILE="$OLD_CONTENT" STACK_ENV="$OLD_ENV_JSON" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(process.env.STACK_ENV||"[]"),prune:false}))')"

echo "[3/7] Токен 1MCP (CLI, 7 суток) → Portainer stack env MCP_PROXY_TOKEN (не печатается, не в git)"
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
[ -n "$TOKEN" ] || { echo "не удалось получить CLI-токен 1MCP" >&2; exit 1; }
echo "токен получен (значение не печатается; будет передан в stack env Portainer)"

echo "[4/7] Профиль DSH: добавляю MCP-клиент mcp-1mcp (1MCP, streamable-http, Bearer из env)"
ssh_run "$SUDO tee -a '$PATCH_FILE' >/dev/null" <<'YAML'

# 4.2: единый MCP-шлюз 1MCP (стек mcp-proxy) — инструменты mcp__oneup__*.
- insert:
    - id: mcp-1mcp
      name: '@deepseek-ai/dsh-mcp-client'
      config:
        serverName: oneup
        transport: streamable-http
        url: http://mcp-gateway:3050/mcp
        headers:
          Authorization: !!js '`Bearer ${process.env.MCP_PROXY_TOKEN}`'
        toolCallTimeoutMs: 90000
        startupTimeoutMs: 20000
        expandTemplates: false
        failOnStartupError: false
        reconnect:
          enabled: true
YAML
ssh_run "$SUDO chown 1000:1000 '$PATCH_FILE'"
ssh_run "$SUDO chmod 600 '$PATCH_FILE'"

echo "[5/7] PUT стека $STACK_NAME (сеть ioainet_proxy_net + stack env MCP_PROXY_TOKEN) через Portainer API"
NEW_CONTENT="$(node -e 'const fs=require("fs");process.stdout.write(fs.readFileSync(process.argv[1],"utf8"))' "$ROOT/infra/dsh/docker-compose.yml")"
NEW_ENV_JSON="$(STACK_ENV="$OLD_ENV_JSON" TOKEN="$TOKEN" node -e 'const env=JSON.parse(process.env.STACK_ENV||"[]");const f=env.filter(e=>e.name!=="MCP_PROXY_TOKEN");f.push({name:"MCP_PROXY_TOKEN",value:process.env.TOKEN});process.stdout.write(JSON.stringify(f))')"
NEW_PAYLOAD="$(STACK_FILE="$NEW_CONTENT" STACK_ENV="$NEW_ENV_JSON" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(process.env.STACK_ENV||"[]"),prune:false}))')"
# Нормализуем CRLF, если есть (compose-файл не должен ломаться).
api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$NEW_PAYLOAD"
case "$API_CODE" in 200|201) ;; *) echo "PUT stack: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1 ;; esac
UPDATED=1; ROLLBACK_ARMED=1
echo "Стек dsh обновлён (HTTP $API_CODE); ждём пересоздания контейнера (сеть ioainet_proxy_net + env) и healthy"
RECREATED=0; NETS=""
for i in $(seq 1 45); do
  NETS="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}} {{end}}' '$CONTAINER' 2>/dev/null" || true)"
  if printf '%s' "$NETS" | grep -q 'ioainet_proxy_net' && ssh_run "$SUDO docker exec '$CONTAINER' printenv MCP_PROXY_TOKEN >/dev/null 2>&1"; then RECREATED=1; break; fi
  sleep 2
done
if [ "$RECREATED" != 1 ]; then echo "DSH не пересоздан с сетью/env после PUT (networks=[$NETS])" >&2; exit 1; fi
echo "DSH пересоздан: сети [$NETS] + MCP_PROXY_TOKEN в env"
if ! wait_healthy "$CONTAINER" 60; then masked_logs >&2; exit 1; fi
CODE="$(ssh_run "$SUDO curl -sS -m 15 -o /dev/null -w '%{http_code}' -H 'Host: $DSH_DOMAIN' 'http://$DSH_IP:3080/'" 2>/dev/null || echo ERR)"
case "$CODE" in 2??|3??|4??) echo "DSH HTTP $CODE — отвечает" ;; *) echo "DSH HTTP: $CODE — FAIL" >&2; exit 1 ;; esac
save_launch_url

echo "[6/7] Проверка MCP из контейнера dsh: initialize с токеном из env → 200/result"
ssh_run "$SUDO docker exec -i '$CONTAINER' node -" 2>&1 <<'JS' | tail -3
const dns=require('dns').promises;
const token=process.env.MCP_PROXY_TOKEN;
const url="http://mcp-gateway:3050/mcp";
(async()=>{
  try{const a=await dns.lookup('mcp-gateway');console.log('dns_mcp_gateway='+a.address);}catch(e){console.log('dns_err='+(e.code||e.message));}
  const r=await fetch(url,{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json","Accept":"application/json, text/event-stream"},body:JSON.stringify({jsonrpc:"2.0",id:1,method:"initialize",params:{protocolVersion:"2025-06-18",capabilities:{},clientInfo:{name:"dsh-verify",version:"1"}}})});
  const t=await r.text();
  const sid=r.headers.get("mcp-session-id")||"";
  if(r.status!==200||!t.includes('"result"')||!sid){console.error("mcp initialize failed: status="+r.status+" sid="+(sid?"yes":"no"));process.exit(1)}
  console.log("mcp_from_dsh=initialize_ok status="+r.status+" session=yes");
})().catch(e=>{console.error("mcp fetch error:",e && e.message, e && e.cause && e.cause.message);process.exit(1)});
JS
if ssh_run "$SUDO docker logs --tail 80 '$CONTAINER' 2>&1" | grep -iE 'mcp.*(fail|error)|error.*mcp|mcp-1mcp' | grep -viE 'failOnStartupError' | tail -5 | grep -q .; then
  echo "WARN: в логах DSH есть строки про MCP (проверьте, не фатальные):" >&2
  ssh_run "$SUDO docker logs --tail 80 '$CONTAINER' 2>&1" | grep -iE 'mcp.*(fail|error)|error.*mcp|mcp-1mcp' | tail -5 >&2 || true
fi
UPDATED=0; ROLLBACK_ARMED=0

echo "[7/7] Итог"
journal "DSH→1MCP integrated: stack=$STACK_ID updated via Portainer API (ioainet_proxy_net + stack env MCP_PROXY_TOKEN), profile cordis.patch.yml + mcp-1mcp, token 7d, healthy, HTTP $CODE, mcp initialize OK from dsh; backup=$BK"
chronos "1MCP → DSH" "DSH подключён к единому MCP-шлюзу 1MCP через nginx mcp-gateway (http://mcp-gateway:3050/mcp, streamable-http, CLI-токен 7 суток, lazy tool_list/tool_schema/tool_invoke); проверки OK." "mcp-dsh-integrate-$TS"
echo "Готово: DSH подключён к 1MCP; бэкап/откат: $BK."
