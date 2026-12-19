#!/usr/bin/env bash
# Развернуть стек «portal» через Portainer API (endpoint local) и разложить статику портала.
# Зачем: core.ioainet.io отдаётся NPM → http://portal:80 внутри сети ioainet_net; порт наружу не публикуется.
# Защита: бэкап прежней статики (3 последних html.bak-*), проверка compose, откат стека при провале.
# Секреты не печатаются: токен Portainer уходит curl на сервере через stdin (-H @-).
# Запуск: bash scripts/ioainet-deploy-portal-via-portainer.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME=${STACK_NAME:-portal}
CONTAINER_NAME=${CONTAINER_NAME:-portal}
ENDPOINT_NAME=${ENDPOINT_NAME:-local}
COMPOSE_FILE="$ROOT/infra/portal/docker-compose.yml"
HTML_SRC="$ROOT/infra/portal/html"
HTML_DST=/opt/stacks/portal/html
TS="$(date -u +%Y%m%dT%H%M%SZ)"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s deploy-portal: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
umask 077

[[ -s "$TOKEN_FILE" ]] || { echo "нет токена: $TOKEN_FILE" >&2; exit 1; }
[[ -r "$COMPOSE_FILE" && -s "$HTML_SRC/index.html" ]] || { echo "нет compose или html: $COMPOSE_FILE / $HTML_SRC" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true

hdr() { printf 'X-API-Key: %s\n' "$TOKEN"; }
api_raw() { # api_raw <method> <path> [payload-string] -> API_CODE, API_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-portal-payload-$$.json"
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

echo "[1/6] Preflight: Portainer API, endpoint $ENDPOINT_NAME, отсутствие стека/контейнера $STACK_NAME"
api_raw GET /endpoints
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name===process.argv[1]);if(!e){console.error("endpoint not found");process.exit(1)}process.stdout.write(String(e.Id))})' "$ENDPOINT_NAME")"
echo "endpoint: $ENDPOINT_NAME id=$EP_ID"

api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACKS_BODY="$API_BODY"
if node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);process.exit(l.some(x=>x.Name===process.argv[1])?0:1)})' "$STACK_NAME" <<<"$STACKS_BODY"; then
  echo "стек $STACK_NAME уже существует — не перезаписываю." >&2; exit 3
fi
api_raw GET "/endpoints/$EP_ID/docker/containers/$CONTAINER_NAME/json"
if [ "$API_CODE" != "404" ]; then
  echo "контейнер $CONTAINER_NAME уже существует (HTTP $API_CODE) или Docker API недоступен — не перезаписываю." >&2; exit 3
fi

echo "[2/6] Бэкап статики и раскладка $HTML_DST"
HTML_BAK=""
if ssh_run "$SUDO test -d '$HTML_DST'"; then
  HTML_BAK="$HTML_DST.bak-$TS"
  ssh_run "$SUDO cp -a '$HTML_DST' '$HTML_BAK'"
  # Держим не больше 3 копий html.bak-* (portal-rules / security §6).
  ssh_run "$SUDO sh -c 'ls -1dt /opt/stacks/portal/html.bak-* 2>/dev/null | tail -n +4 | while IFS= read -r d; do rm -rf -- \"\$d\"; done'"
fi
ssh_run "$SUDO mkdir -p '/opt/stacks/portal' '$HTML_DST'"
tar -C "$HTML_SRC" -cf - . | ssh_run "$SUDO tar -C '$HTML_DST' -xf -"
ssh_run "$SUDO sh -c 'chown -R root:root /opt/stacks/portal && chmod -R a+rX /opt/stacks/portal'"
RCOMPOSE="/tmp/ioainet-portal-compose-${TS}-$$.yml"
ssh_run "umask 077; cat > '$RCOMPOSE'" < "$COMPOSE_FILE"
ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/portal/docker-compose.yml; chmod 644 /opt/stacks/portal/docker-compose.yml'" < "$COMPOSE_FILE"
# Снимок списка стеков до изменения (для разбора/отката).
printf '%s' "$STACKS_BODY" | ssh_run "$SUDO sh -c 'umask 077; mkdir -p /opt/backups/portal-$TS && chmod 700 /opt/backups/portal-$TS && cat > /opt/backups/portal-$TS/stacks-before.json && chmod 600 /opt/backups/portal-$TS/stacks-before.json'"

echo "[3/6] Валидация compose (docker compose config -q на сервере, без применения)"
if ! ssh_run "$SUDO docker compose -f '$RCOMPOSE' config -q"; then
  echo "compose не валиден — стоп (стек не создан)." >&2
  exit 1
fi
ssh_run "rm -f '$RCOMPOSE'" || true

echo "[4/6] Создание стека $STACK_NAME через Portainer API"
PAYLOAD="$(COMPOSE_FILE="$COMPOSE_FILE" STACK_NAME="$STACK_NAME" node -e '
const fs=require("fs");
const stackFileContent=fs.readFileSync(process.env.COMPOSE_FILE,"utf8");
process.stdout.write(JSON.stringify({name:process.env.STACK_NAME, stackFileContent, env:[]}));
')"
api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PAYLOAD"
api_ok || { echo "Создание стека: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1; }
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(!d.Id){console.error("нет Id в ответе");process.exit(1)}process.stdout.write(String(d.Id))})')"
CREATED_STACK=1
echo "Стек $STACK_NAME создан: id=$STACK_ID"

rollback() {
  [ "${ROLLED_BACK:-0}" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Провал — откат: удаляю стек $STACK_NAME (id=${STACK_ID:-нет})" >&2
  if [ -n "${STACK_ID:-}" ]; then
    api_raw DELETE "/stacks/$STACK_ID?endpointId=$EP_ID"
    case "$API_CODE" in 200|204) echo "Стек удалён";; *) echo "DELETE stack: HTTP ${API_CODE:-нет}" >&2;; esac
  fi
  if [ -n "${HTML_BAK:-}" ]; then
    ssh_run "$SUDO sh -c 'rm -rf -- \"$HTML_DST\" && mv \"$HTML_BAK\" \"$HTML_DST\"'"
  else
    ssh_run "$SUDO rm -rf -- '$HTML_DST'"
  fi
  journal "rollback: стек $STACK_NAME id=${STACK_ID:-} удалён после ошибки; статика возвращена"
  set -e
}
on_exit() { local rc=$?; if [ "$rc" -ne 0 ] && [ "${CREATED_STACK:-0}" = "1" ]; then rollback; fi; rm -rf "$TMPD"; }
trap on_exit EXIT

echo "[5/6] Ожидание healthy (Portainer Docker API, до 120 с)"
ok=0
for i in $(seq 1 40); do
  api_raw GET "/endpoints/$EP_ID/docker/containers/$CONTAINER_NAME/json"
  if [ "$API_CODE" = "200" ]; then
    st="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const h=d.State&&d.State.Health;console.log((d.State&&d.State.Running?"running":"stopped")+"/"+(h?h.Status:"none"))})')"
    echo "attempt $i: $st"
    if [ "$st" = "running/healthy" ]; then ok=1; break; fi
  else
    echo "attempt $i: container api HTTP ${API_CODE:-нет}"
  fi
  sleep 3
done
[ "$ok" = "1" ] || { echo "portal не стал healthy за 120 с — откат." >&2; exit 1; }

echo "[6/6] Готово: стек $STACK_NAME id=$STACK_ID, контейнер $CONTAINER_NAME healthy"
journal "stack $STACK_NAME id=$STACK_ID created via Portainer API, healthy; html at $HTML_DST; backup: /opt/backups/portal-$TS"
echo "Следующий шаг: bash scripts/ioainet-npm-core-setup.sh (ACL/LE/proxy host), затем bash scripts/ioainet-verify-core.sh"
