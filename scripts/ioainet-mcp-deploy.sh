#!/usr/bin/env bash
# 4.2: 1MCP Agent (стек mcp-proxy) — сборка ioainet/mcp-proxy:0.41.0 из официального образа pinnd digest
# + sequential-thinking@2.2.2; сеть ioainet_proxy_net (internal, клиенты) + отдельная egress-сеть
# ioainet_mcp_egress_net (только этот контейнер); порты наружу НЕ публикуются; non-root/cap_drop/no-new-privileges.
# Защита: бэкап Portainer (stacks/endpoints) → деплой стека через Portainer API → healthy → проверки
# (health, /mcp без токена 401, CLI-токен, MCP initialize, tool_list мета-инструменты, tool_invoke
# sequential-thinking) → при ошибке удаление стека и созданной нами egress-сети.
# Токен не печатается: генерируется локальным CLI внутри контейнера, проверяется внутри контейнера.
# Запуск: bash scripts/ioainet-mcp-deploy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME=${STACK_NAME:-mcp-proxy}
CONTAINER=${CONTAINER:-mcp-proxy}
IMAGE=${IMAGE:-ioainet/mcp-proxy:0.41.0}
EP_NAME=${EP_NAME:-local}
EGRESS_NET=${EGRESS_NET:-ioainet_mcp_egress_net}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/mcp-deploy-$TS"
TMPD="$(mktemp -d)"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s mcp-deploy: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
EP_ID=""; STACK_ID=""; CREATED=0; NET_CREATED=0; ROLLBACK_ARMED=0; ROLLED_BACK=0; API_CODE=""; API_BODY=""
TOKEN=""
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"

api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-mcp-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
container_health() { ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$CONTAINER' 2>/dev/null" || echo none; }
wait_healthy() {
  local i st="none"
  for i in $(seq 1 60); do
    st="$(container_health)"
    [ "$st" = "healthy" ] && { echo "$CONTAINER: healthy"; return 0; }
    sleep 2
  done
  echo "$CONTAINER: $st (не healthy)" >&2; return 1
}
masked_logs() { ssh_run "$SUDO docker logs --tail 80 '$CONTAINER' 2>&1" | sed -E 's/(token|authorization|api[_-]?key)([=: ]+)[^&"[:space:]]+/\1\2***/Ig' | tail -30 || true; }

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат..." >&2
  if [ "$CREATED" = "1" ] && [ -n "$STACK_ID" ]; then api_raw DELETE "/stacks/$STACK_ID?endpointId=$EP_ID"; fi
  ssh_run "$SUDO docker rm -f '$CONTAINER' >/dev/null 2>&1" || true
  if [ "$NET_CREATED" = "1" ]; then ssh_run "$SUDO docker network rm '$EGRESS_NET' >/dev/null 2>&1" || true; fi
  journal "rollback: stack=$STACK_ID delete_http=${API_CODE:-нет} egress_net_created=$NET_CREATED"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ] && [ "${KEEP_ON_FAILURE:-0}" != "1" ]; then rollback; fi
  unset TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

[[ -s "$ROOT/infra/mcp-proxy/Dockerfile" && -s "$ROOT/infra/mcp-proxy/docker-compose.yml" ]] || { echo "нет files infra/mcp-proxy" >&2; exit 1; }

echo "[1/8] Preflight: Portainer API, endpoint $EP_NAME, стек $STACK_NAME ещё не создан, сеть ioainet_proxy_net есть"
[ "$(container_health 2>/dev/null || true)" != "" ] || true
PORTAINER_H="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' portainer 2>/dev/null || echo none")"
[ "$PORTAINER_H" = "healthy" ] || { echo "portainer: $PORTAINER_H — стоп." >&2; exit 1; }
api_raw GET /endpoints
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
echo "endpoint $EP_NAME id=$EP_ID"
api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP ${API_CODE:-нет}" >&2; exit 1; }
if printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);process.exit(l.some(x=>x.Name===process.argv[1])?0:1)})' "$STACK_NAME"; then
  echo "стек $STACK_NAME уже существует — стоп (не перезаписываю)." >&2; exit 3
fi
ssh_run "$SUDO docker ps -a --format '{{.Names}}'" | grep -qx "$CONTAINER" && { echo "контейнер $CONTAINER уже существует — стоп." >&2; exit 3; }
ssh_run "$SUDO docker network inspect ioainet_proxy_net >/dev/null 2>&1" || { echo "нет сети ioainet_proxy_net — стоп." >&2; exit 1; }

echo "[2/8] Бэкап списков Portainer → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
api_raw GET /stacks; printf '%s' "$API_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stacks-before.json\"'"
api_raw GET /endpoints; printf '%s' "$API_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/endpoints-before.json\"'"

echo "[3/8] Egress-сеть $EGRESS_NET (отдельная, только mcp-proxy) и каталоги /opt/stacks/mcp-proxy"
if ! ssh_run "$SUDO docker network inspect '$EGRESS_NET' >/dev/null 2>&1"; then
  ssh_run "$SUDO docker network create --driver bridge --label ioainet.stack=mcp-proxy --label ioainet.role=mcp-egress '$EGRESS_NET' >/dev/null"
  NET_CREATED=1
  echo "egress-сеть создана (создана этим запуском)"
else
  OTHER="$(ssh_run "$SUDO docker network inspect '$EGRESS_NET' --format '{{range .Containers}}{{.Name}} {{end}}'" | tr -s ' ' | sed 's/^ *//;s/ *$//')"
  [ -z "$OTHER" ] || { echo "egress-сеть уже содержит контейнеры: $OTHER — стоп." >&2; exit 1; }
  echo "egress-сеть уже есть и пуста"
fi
ssh_run "$SUDO install -d -m 755 /opt/stacks/mcp-proxy"
ssh_run "$SUDO install -d -o 1000 -g 1000 -m 700 /opt/stacks/mcp-proxy/config /opt/stacks/mcp-proxy/data /opt/stacks/mcp-proxy/secrets"
for f in mcp.json config.toml presets.json; do
  ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/mcp-proxy/config/$f; chown 1000:1000 /opt/stacks/mcp-proxy/config/$f; chmod 600 /opt/stacks/mcp-proxy/config/$f'" < "$ROOT/infra/mcp-proxy/$f"
done
ssh_run "$SUDO chown 1000:1000 /opt/stacks/mcp-proxy/config /opt/stacks/mcp-proxy/data /opt/stacks/mcp-proxy/secrets"
echo "nginx-шлюз mcp-gateway: /opt/stacks/mcp-proxy/gateway/nginx.conf (644, read-only mount)"
ssh_run "$SUDO install -d -m 755 /opt/stacks/mcp-proxy/gateway"
ssh_run "$SUDO sh -c 'umask 022; cat > /opt/stacks/mcp-proxy/gateway/nginx.conf; chmod 644 /opt/stacks/mcp-proxy/gateway/nginx.conf'" < "$ROOT/infra/mcp-proxy/gateway-nginx.conf"

echo "[4/8] Сборка образа $IMAGE (официальный 1MCP pinned digest + sequential-thinking@2.2.2, --network host)"
RBDIR="/tmp/ioainet-mcp-build-$$"
ssh_run "umask 077; mkdir -p '$RBDIR'"
ssh_run "cat > '$RBDIR/Dockerfile'" < "$ROOT/infra/mcp-proxy/Dockerfile"
if ! ssh_run "$SUDO docker build --network host -t '$IMAGE' -f '$RBDIR/Dockerfile' '$RBDIR'" > "$TMPD/build.log" 2>&1; then
  tail -30 "$TMPD/build.log" >&2
  echo "docker build FAIL — стоп." >&2; exit 1
fi
tail -3 "$TMPD/build.log"
ssh_run "rm -rf '$RBDIR'" || true
VER="$(ssh_run "$SUDO docker run --rm --entrypoint sh '$IMAGE' -c 'node index.js --version 2>/dev/null | head -1; command -v mcp-server-sequential-thinking' 2>&1" | tr -d '\r')"
printf '%s\n' "$VER" | grep -q '0.41.0' || { echo "версия 1MCP не 0.41.0: [$VER] — стоп." >&2; exit 1; }
printf '%s\n' "$VER" | grep -q 'mcp-server-sequential-thinking' || { echo "нет mcp-server-sequential-thinking в образе: [$VER] — стоп." >&2; exit 1; }
echo "Образ собран: $IMAGE (1MCP 0.41.0 + sequential-thinking 2.2.2)"
# Снимаем возможный stale-claim прошлого неудачного запуска в /config (serve --stop безопасен, если рантайм не запущен).
ssh_run "$SUDO docker run --rm --user 1000:1000 -v /opt/stacks/mcp-proxy/config:/config -v /opt/stacks/mcp-proxy/data:/data -e HOME=/data -e ONE_MCP_CONFIG=/config/mcp.json -e ONE_MCP_CONFIG_DIR=/config -e DO_NOT_TRACK=1 --entrypoint sh '$IMAGE' -c 'node index.js serve --stop --config-dir /config >/dev/null 2>&1 || true'" || true

echo "[5/8] Деплой стека $STACK_NAME через Portainer API (ioainet_proxy_net + $EGRESS_NET, без публикации портов)"
PAYLOAD="$(COMPOSE="$ROOT/infra/mcp-proxy/docker-compose.yml" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:process.argv[1],stackFileContent:fs.readFileSync(process.env.COMPOSE,"utf8"),env:[]}))' "$STACK_NAME")"
api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PAYLOAD"
case "$API_CODE" in 200|201) ;; *) echo "POST stack $STACK_NAME: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(!d.Id)process.exit(1);process.stdout.write(String(d.Id))})')"
CREATED=1; ROLLBACK_ARMED=1
echo "Стек $STACK_NAME создан: id=$STACK_ID"
if ! wait_healthy; then masked_logs >&2; exit 1; fi

echo "[6/8] Проверки внутри контейнера: health, /mcp без токена=401, CLI-токен, initialize, мета-инструменты, tool_invoke"
cat > "$TMPD/inner-verify.sh" <<'INNER'
set -eu
# 1) readiness без авторизации (health-маршруты открыты)
node -e "fetch('http://127.0.0.1:3050/health/ready').then(async r=>{console.log('health_ready='+r.status);process.exit(r.ok?0:1)}).catch(e=>{console.log('health_err');process.exit(1)})"
# 2) /mcp без токена должен быть 401/403
CODE="$(curl -sS -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:3050/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"probe","version":"1"}}}')"
echo "mcp_unauth=$CODE"
case "$CODE" in 401|403) ;; *) echo "ОЖИДАЛИ 401/403 без токена" >&2; exit 1;; esac
# 3) локальный CLI-токен (все теги; живёт sessionTtl=7 суток), сохраняется в /data (не печатаем)
env -u ONE_MCP_EXTERNAL_URL -u ONE_MCP_HOST -u ONE_MCP_PORT -u ONE_MCP_CONFIG -u ONE_MCP_CONFIG_DIR -u ONE_MCP_LOG_LEVEL -u TZ HOME=/data node index.js auth login --context local --config-dir /config </dev/null >/dev/null 2>&1 || true
TOK="$(node -e 'const fs=require("fs");const j=JSON.parse(fs.readFileSync("/data/.config/1mcp/runtime-target-secrets.json","utf8"));const c=j.credentials&&j.credentials.local;const k=c&&Object.keys(c)[0];const t=c&&c[k]&&c[k].oauth&&c[k].oauth.token;if(!t)process.exit(1);process.stdout.write(t)')"
[ -n "$TOK" ] || { echo "CLI-токен не получен" >&2; exit 1; }
echo "cli_token=present"
# 4) MCP initialize с токеном (Streamable HTTP, session id из заголовка)
H="/tmp/probe-headers.$$"
curl -sS -m 30 -D "$H" -o /tmp/init.out -X POST http://127.0.0.1:3050/mcp -H "Authorization: Bearer $TOK" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"probe","version":"1"}}}'
grep -qi '^HTTP/.* 200' "$H" || { echo "initialize не 200" >&2; cat "$H" >&2; exit 1; }
SID="$(grep -i '^mcp-session-id:' "$H" | tail -1 | awk '{print $2}' | tr -d '\r')"
[ -n "$SID" ] || { echo "нет Mcp-Session-Id" >&2; exit 1; }
grep -q '"result"' /tmp/init.out || { echo "initialize без result" >&2; head -c 400 /tmp/init.out >&2; exit 1; }
echo "initialize=ok"
curl -sS -m 30 -o /dev/null -X POST http://127.0.0.1:3050/mcp -H "Authorization: Bearer $TOK" -H "Mcp-Session-Id: $SID" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{"jsonrpc":"2.0","method":"notifications/initialized"}' || true
# 5) tools/list: lazy-loading отдаёт только мета-инструменты
curl -sS -m 30 -o /tmp/list.out -X POST http://127.0.0.1:3050/mcp -H "Authorization: Bearer $TOK" -H "Mcp-Session-Id: $SID" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'
for t in tool_list tool_schema tool_invoke; do grep -q "\"$t\"" /tmp/list.out || { echo "нет мета-инструмента $t" >&2; head -c 600 /tmp/list.out >&2; exit 1; }; done
echo "lazy_tools=tool_list,tool_schema,tool_invoke"
# 6) tool_list: видны оба backend'а
curl -sS -m 30 -o /tmp/tl.out -X POST http://127.0.0.1:3050/mcp -H "Authorization: Bearer $TOK" -H "Mcp-Session-Id: $SID" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"tool_list","arguments":{}}}'
grep -q 'context7' /tmp/tl.out || { echo "tool_list без context7" >&2; head -c 600 /tmp/tl.out >&2; exit 1; }
grep -q 'sequential-thinking' /tmp/tl.out || { echo "tool_list без sequential-thinking" >&2; head -c 600 /tmp/tl.out >&2; exit 1; }
echo "tool_list=context7,sequential-thinking"
# 7) tool_invoke: последовательное мышление (локальный stdio, без сети)
curl -sS -m 60 -o /tmp/inv.out -X POST http://127.0.0.1:3050/mcp -H "Authorization: Bearer $TOK" -H "Mcp-Session-Id: $SID" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"tool_invoke","arguments":{"server":"sequential-thinking","toolName":"sequentialthinking","args":{"thought":"ping from verify","nextThoughtNeeded":false,"thoughtNumber":1,"totalThoughts":1}}}}'
grep -q '"result"' /tmp/inv.out || { echo "tool_invoke без result" >&2; head -c 600 /tmp/inv.out >&2; exit 1; }
echo "tool_invoke=ok"
rm -f "$H" /tmp/init.out /tmp/list.out /tmp/tl.out /tmp/inv.out 2>/dev/null || true
INNER
ssh_run "$SUDO docker exec -i '$CONTAINER' sh -s" < "$TMPD/inner-verify.sh"

# Проверки готовности и безопасности стека mcp-proxy (1MCP + nginx-шлюз)
# Порты наружу не публикуются (в inspect может быть exposed 3050/tcp: null — это не publish).
PORTS="$(ssh_run "$SUDO docker inspect -f '{{json .NetworkSettings.Ports}}' '$CONTAINER' 2>/dev/null" || true)"
PUBLISHED="$(printf '%s' "$PORTS" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{const p=JSON.parse(s)||{};const pub=Object.entries(p).filter(([k,v])=>Array.isArray(v)&&v.length>0).map(([k])=>k);console.log(pub.join(","))}catch(e){console.log("parse_error")}})')"
[ -z "$PUBLISHED" ] || { echo "$CONTAINER публикует порты: $PUBLISHED" >&2; exit 1; }
echo "published_ports=none (exposed-only: $PORTS)"
NETS="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}} {{end}}' '$CONTAINER'")"
echo "networks: $NETS"
printf '%s' "$NETS" | grep -q 'ioainet_proxy_net' || { echo "нет ioainet_proxy_net" >&2; exit 1; }
printf '%s' "$NETS" | grep -q "$EGRESS_NET" || { echo "нет $EGRESS_NET" >&2; exit 1; }
printf '%s' "$NETS" | grep -q 'ioainet_net' && { echo "WARN: mcp-proxy не должен быть в ioainet_net" >&2; exit 1; } || true
SEC="$(ssh_run "$SUDO docker inspect -f '{{.HostConfig.ReadonlyRootfs}}|{{.HostConfig.CapDrop}}|{{.Config.User}}|{{range .HostConfig.SecurityOpt}}{{.}},{{end}}' '$CONTAINER'")"
echo "security: $SEC"
printf '%s' "$SEC" | grep -q '|\[ALL\]|1000:1000|.*no-new-privileges:true' || { echo "security-конфиг не совпал (cap_drop/user/no-new-privileges): $SEC" >&2; exit 1; }
# nginx-шлюз: healthy, только ioainet_proxy_net (без egress/внутренних сервисов), без публикации портов.
GW_STATE="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' mcp-gateway 2>/dev/null" || echo none)"
[ "$GW_STATE" = "healthy" ] || { echo "mcp-gateway: $GW_STATE (не healthy)" >&2; exit 1; }
GW_NETS="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}} {{end}}' mcp-gateway")"
echo "gateway_networks: $GW_NETS"; printf '%s' "$GW_NETS" | grep -q 'ioainet_proxy_net' || { echo "mcp-gateway не в ioainet_proxy_net" >&2; exit 1; }
if printf '%s' "$GW_NETS" | grep -qE 'ioainet_net|ioainet_mcp_egress_net'; then echo "mcp-gateway лишняя сеть: $GW_NETS" >&2; exit 1; fi
GW_PORTS="$(ssh_run "$SUDO docker inspect -f '{{json .NetworkSettings.Ports}}' mcp-gateway 2>/dev/null" || true)"
GW_PUB="$(printf '%s' "$GW_PORTS" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{const p=JSON.parse(s)||{};console.log(Object.entries(p).filter(([k,v])=>Array.isArray(v)&&v.length>0).map(([k])=>k).join(","))}catch(e){console.log("parse_error")}})')"
[ -z "$GW_PUB" ] || { echo "mcp-gateway публикует порты: $GW_PUB" >&2; exit 1; }
GW_HCODE="$(ssh_run "$SUDO docker exec -i '$CONTAINER' sh -s" <<'SH'
curl -sS -o /dev/null -w '%{http_code}' -X POST http://mcp-gateway:3050/mcp -H 'Host: mcp-gateway:3050' -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{}'
SH
)"
echo "gateway_mcp_unauth=$GW_HCODE"
[ "$GW_HCODE" = "401" ] || { echo "gateway host-rewrite не работает (ожидали 401, получили $GW_HCODE)" >&2; exit 1; }
ROLLBACK_ARMED=0

echo "[8/8] Итог"
journal "stack $STACK_NAME id=$STACK_ID deployed via Portainer API; image=$IMAGE (1MCP 0.41.0 + sequential-thinking 2.2.2); networks=ioainet_proxy_net+$EGRESS_NET; no published ports; cap_drop ALL, user 1000:1000, no-new-privileges (read_only off: 1MCP writes at startup); auth+tag scopes+lazyLoading; nginx mcp-gateway healthy/only internal (Host localhost rewrite); verify: health ok, unauth 401, cli token, initialize, tool_list, tool_invoke ok; backup=$BK"
echo "Готово: mcp-proxy healthy, стек id=$STACK_ID; сеть $EGRESS_NET (created=$NET_CREATED); бэкап $BK."
echo "Дальше: подключить DSH (scripts/ioainet-mcp-dsh-integrate.sh) и проверить инструменты в DSH."
