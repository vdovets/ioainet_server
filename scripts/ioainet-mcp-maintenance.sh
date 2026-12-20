#!/usr/bin/env bash
# 4.2: обслуживание 1MCP (стек mcp-proxy): backup | restart | update-compose [file]
# backup         — tar.gz config/data/secrets + sha256 в /opt/backups/mcp-<label>-<TS>/ (600/700)
# restart        — restart контейнера mcp-proxy через Portainer API → healthy → health/ready 200
# update-compose — PUT stack-файла из infra/mcp-proxy/docker-compose.yml через Portainer API (бэкап →
#                  пересоздание → проверка host allowlist (Host: mcp-proxy) → healthy; при ошибке откат).
# Токен Portainer не печатается. Запуск: bash scripts/ioainet-mcp-maintenance.sh <mode> [label]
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
EP_NAME=${EP_NAME:-local}
COMPOSE_FILE=${COMPOSE_FILE:-$ROOT/infra/mcp-proxy/docker-compose.yml}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
TMPD="$(mktemp -d)"
umask 077

MODE="${1:-}"; LABEL="${2:-$MODE}"
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s mcp-maint: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; UPDATED=0; OLD_PAYLOAD=""
api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-mcp-maint-payload-$$.json"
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
  echo "Ошибка — ОТКАТ stack-файла mcp-proxy" >&2
  if [ -n "$OLD_PAYLOAD" ]; then
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$OLD_PAYLOAD"
    echo "ОТКАТ PUT: HTTP ${API_CODE:-нет}" >&2
    sleep 3; wait_healthy "$CONTAINER" 60 || true
  fi
  journal "rollback update-compose: stack=$STACK_ID put_http=${API_CODE:-нет}"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$UPDATED" = "1" ]; then rollback; fi
  unset PT_TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

backup() {
  local bk="/opt/backups/mcp-$LABEL-$TS"
  ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$bk\"; chmod 700 \"$bk\"'"
  ssh_run "$SUDO tar -C /opt/stacks -czf '$bk/mcp-proxy-data.tar.gz' mcp-proxy"
  ssh_run "$SUDO sh -c 'umask 077; sha256sum \"$bk/mcp-proxy-data.tar.gz\" > \"$bk/manifest.sha256\"'"
  echo "бэкап: $bk (mcp-proxy-data.tar.gz + sha256)"
}
resolve_stack() {
  api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
  EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
  api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
  STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$STACK_NAME")"
}

case "$MODE" in
  backup)
    backup
    journal "backup: /opt/backups/mcp-$LABEL-$TS"
    ;;
  restart)
    resolve_stack
    backup
    api_raw POST "/endpoints/$EP_ID/docker/containers/$CONTAINER/restart"
    case "$API_CODE" in 200|204) ;; *) echo "restart HTTP ${API_CODE:-нет}" >&2; exit 1 ;; esac
    sleep 2; wait_healthy "$CONTAINER" 60
    CODE="$(ssh_run "$SUDO docker exec '$CONTAINER' node -e \"fetch('http://127.0.0.1:3050/health/ready').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\" >/dev/null 2>&1 && echo 200 || echo ERR")"
    [ "$CODE" = "200" ] || { echo "health/ready после restart: $CODE" >&2; exit 1; }
    journal "restart: stack=$STACK_ID healthy, health/ready 200"
    echo "Готово: mcp-proxy перезапущен, healthy, health/ready 200."
    ;;
  update-compose)
    [ -s "$COMPOSE_FILE" ] || { echo "нет $COMPOSE_FILE" >&2; exit 1; }
    resolve_stack
    echo "[1/4] Бэкап mcp-proxy и текущего stack-файла"
    backup
    echo "[1.5/4] Раскладка nginx-конфига шлюза mcp-gateway (644, read-only)"
    ssh_run "$SUDO install -d -m 755 /opt/stacks/mcp-proxy/gateway"
    ssh_run "$SUDO sh -c 'umask 022; cat > /opt/stacks/mcp-proxy/gateway/nginx.conf; chmod 644 /opt/stacks/mcp-proxy/gateway/nginx.conf'" < "$ROOT/infra/mcp-proxy/gateway-nginx.conf"
    api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP ${API_CODE:-нет}" >&2; exit 1; }
    OLD_CONTENT="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{process.stdout.write(JSON.parse(s).StackFileContent||"")})')"
    [ -n "$OLD_CONTENT" ] || { echo "пустой stack-файл" >&2; exit 1; }
    api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP ${API_CODE:-нет}" >&2; exit 1; }
    printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);process.stdout.write(JSON.stringify(j.Env||[]))})' > "$TMPD/env.json"
    OLD_PAYLOAD="$(STACK_FILE="$OLD_CONTENT" ENV_FILE="$TMPD/env.json" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(fs.readFileSync(process.env.ENV_FILE,"utf8")),prune:false}))')"
    NEW_CONTENT="$(cat "$COMPOSE_FILE")"
    NEW_PAYLOAD="$(STACK_FILE="$NEW_CONTENT" ENV_FILE="$TMPD/env.json" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(fs.readFileSync(process.env.ENV_FILE,"utf8")),prune:false}))')"
    echo "[2/4] PUT stack $STACK_NAME (id=$STACK_ID)"
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$NEW_PAYLOAD"
    case "$API_CODE" in 200|201) ;; *) echo "PUT stack HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1 ;; esac
    UPDATED=1
    echo "[3/4] Ожидание пересоздания (новый ONE_MCP_EXTERNAL_URL) и healthy"
    RECREATED=0
    for i in $(seq 1 45); do
      if ssh_run "$SUDO docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' '$CONTAINER' 2>/dev/null" | grep -q '^ONE_MCP_EXTERNAL_URL=http://localhost:3050$'; then RECREATED=1; break; fi
      sleep 2
    done
    [ "$RECREATED" = 1 ] || { echo "контейнер не пересоздан с новым external URL" >&2; exit 1; }
    wait_healthy "$CONTAINER" 60
    echo "[4/4] Проверки: health/ready 200; mcp-gateway healthy; /mcp через шлюз без токена = 401; без портов"
    GWS="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' mcp-gateway 2>/dev/null" || echo none)"
    [ "$GWS" = "healthy" ] || { echo "mcp-gateway: $GWS (не healthy)" >&2; exit 1; }
    HCODE="$(ssh_run "$SUDO docker exec -i '$CONTAINER' sh -s" <<'SH'
curl -sS -o /dev/null -w '%{http_code}' -X POST http://mcp-gateway:3050/mcp -H 'Host: mcp-gateway:3050' -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' --data '{}'
SH
)"
    echo "gateway_mcp_unauth=$HCODE"
    [ "$HCODE" = "401" ] || { echo "gateway host-rewrite не работает (ожидали 401, получили $HCODE)" >&2; exit 1; }
    PORTS="$(ssh_run "$SUDO docker inspect -f '{{json .NetworkSettings.Ports}}' '$CONTAINER' 2>/dev/null" || true)"
    PUBLISHED="$(printf '%s' "$PORTS" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{const p=JSON.parse(s)||{};console.log(Object.entries(p).filter(([k,v])=>Array.isArray(v)&&v.length>0).map(([k])=>k).join(","))}catch(e){console.log("parse_error")}})')"
    [ -z "$PUBLISHED" ] || { echo "опубликованы порты: $PUBLISHED" >&2; exit 1; }
    UPDATED=0
    journal "update-compose OK: stack=$STACK_ID healthy, external URL http://localhost:3050 (host allowlist через nginx mcp-gateway OK), no published ports"
    echo "Готово: stack mcp-proxy обновлён (id=$STACK_ID), 1MCP+mcp-gateway healthy, шлюз переписывает Host."
    ;;
  *)
    echo "использование: $0 backup [label] | restart | update-compose" >&2; exit 2
    ;;
esac
