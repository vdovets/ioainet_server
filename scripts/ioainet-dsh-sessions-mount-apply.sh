#!/usr/bin/env bash
# Постоянная часть переезда DSH ioinet (запускать на хосте, root/sudo, при спокойной сессии):
# 1) бэкап Portainer stack + DSH home; 2) остановка dsh; 3) привязка 14 сессий к
#    workspace /root/ioainet_io в workspace.json; 4) Portainer PUT стека dsh с новым
#    compose (working_dir=/root/ioainet_io, volume /srv/ioainet/volume:/root);
# 5) healthy/HTTP/права/сессии/AGENTS; откат stack + workspace.json при ошибке.
# Source of truth compose: infra/dsh/docker-compose.yml (в нём уже должны быть mount/working_dir).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DSH_HOME="${DSH_HOME:-/opt/stacks/dsh/home}"
SESSIONS_DIR="$DSH_HOME/sessions"
TARGET_NAME="--root-ioainet_io--"
COMPOSE="$ROOT/infra/dsh/docker-compose.yml"
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME="${STACK_NAME:-dsh}"
CONTAINER="${CONTAINER:-dsh}"
DSH_IP="${DSH_IP:-172.19.0.50}"
DSH_DOMAIN="${DSH_DOMAIN:-dsh.ioainet.io}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP="/opt/backups/dsh-sessions-mount-$TS"
STATUS="$ROOT/var/dsh-mount-apply.status"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
umask 077
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo -n"

journal() { mkdir -p "$ROOT/var"; printf '%s dsh-sessions-mount-apply: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
status() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" > "$STATUS"; chmod 600 "$STATUS" 2>/dev/null || true; chown 1000:1000 "$STATUS" 2>/dev/null || true; }
fail() { status "FAIL: $1"; journal "FAIL: $1"; echo "ОШИБКА: $1" >&2; exit 1; }

[[ -s "$PT_TOKEN_FILE" ]] || fail "нет токена Portainer"
[[ -s "$COMPOSE" ]] || fail "нет $COMPOSE"
grep -q 'working_dir: /root/ioainet_io' "$COMPOSE" || fail "в compose нет working_dir: /root/ioainet_io"
grep -q '/srv/ioainet/volume:/root' "$COMPOSE" || fail "в compose нет mount /srv/ioainet/volume:/root"
[[ "$(find "$SESSIONS_DIR/$TARGET_NAME" -type f -name 'session.v4.jsonl.zstd' 2>/dev/null | wc -l)" = "14" ]] || fail "в $SESSIONS_DIR/$TARGET_NAME не 14 сессий"
[[ -r "$DSH_HOME/AGENTS.md" ]] || fail "нет $DSH_HOME/AGENTS.md"
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
printf 'X-API-Key: %s\n' "$TOKEN" > "$TMPD/hdr"
API="https://127.0.0.1:9443/api"
api_get() { curl -sk -m 30 -H @"$TMPD/hdr" -o "$TMPD/body" -w '%{http_code}' "$API$1"; }
api_put_file() { # api_put_file <path> <json-file> -> code in $TMPD/code
  curl -sk -m 180 -X PUT -H @"$TMPD/hdr" -H 'Content-Type: application/json' \
    --data-binary @"$2" -o "$TMPD/out" -w '%{http_code}' "$API$1" > "$TMPD/code"
}
container_health() { $SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$CONTAINER" 2>/dev/null || echo none; }
wait_healthy() {
  local i st
  for i in $(seq 1 90); do
    st="$(container_health)"
    [ "$st" = "healthy" ] && return 0
    sleep 2
  done
  echo "последнее состояние: $st" >&2
  return 1
}

echo "[1/7] Preflight Portainer"
code="$(api_get /stacks)"
[[ "$code" = 200 ]] || fail "GET /stacks HTTP $code"
STACK_ID="$(node -e 'const fs=require("fs");const d=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));const s=d.find(x=>x.Name===process.argv[2]);if(!s)process.exit(1);console.log(s.Id)' "$TMPD/body" "$STACK_NAME")" || fail "стек $STACK_NAME не найден"
code="$(api_get "/stacks/$STACK_ID")"
[[ "$code" = 200 ]] || fail "GET /stacks/$STACK_ID HTTP $code"
cp "$TMPD/body" "$TMPD/stack.json"
EP_ID="$(node -e 'const fs=require("fs");const s=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));console.log(s.EndpointId)' "$TMPD/stack.json")"
code="$(api_get "/stacks/$STACK_ID/file")"
[[ "$code" = 200 ]] || fail "GET /stacks/$STACK_ID/file HTTP $code"
node -e 'const fs=require("fs");const d=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));if(!d.StackFileContent)process.exit(1);fs.writeFileSync(process.argv[2],d.StackFileContent)' "$TMPD/body" "$TMPD/old-compose.yml" || fail "пустой старый compose"
[[ -s "$TMPD/old-compose.yml" ]] || fail "пустой старый compose"

echo "[2/7] Бэкап: $BACKUP"
$SUDO mkdir -p "$BACKUP" && $SUDO chmod 700 "$BACKUP"
$SUDO cp "$TMPD/old-compose.yml" "$BACKUP/stack-before.yml"
$SUDO cp "$TMPD/stack.json" "$BACKUP/stack-before.json"
$SUDO cp "$DSH_HOME/storages/workspace.json" "$BACKUP/workspace-before.json"
$SUDO tar -C /opt/stacks/dsh -czf "$BACKUP/home.tar.gz" home
$SUDO chmod 600 "$BACKUP/stack-before.yml" "$BACKUP/stack-before.json" "$BACKUP/workspace-before.json" "$BACKUP/home.tar.gz"

echo "[3/7] Остановка $CONTAINER и привязка сессий к workspace /root/ioainet_io"
$SUDO docker stop -t 30 "$CONTAINER" >/dev/null
PATCH_OUT="$($SUDO node "$ROOT/scripts/ioainet-dsh-workspace-patch.mjs" "$DSH_HOME/storages/workspace.json" "$SESSIONS_DIR/$TARGET_NAME")" || { $SUDO docker start "$CONTAINER" >/dev/null || true; fail "workspace-patch не выполнен"; }
echo "workspace.json: $PATCH_OUT"
$SUDO chown 1000:1000 "$DSH_HOME/storages/workspace.json"
$SUDO chmod 600 "$DSH_HOME/storages/workspace.json"

echo "[4/7] PUT стека $STACK_NAME (пересоздание контейнера)"
node - "$TMPD/stack.json" "$COMPOSE" "$TMPD/payload.json" <<'NODE'
const fs = require('fs')
const [, , stackPath, composePath, out] = process.argv
const stack = JSON.parse(fs.readFileSync(stackPath, 'utf8'))
const content = fs.readFileSync(composePath, 'utf8')
if (!Array.isArray(stack.Env) || stack.Env.length === 0) throw new Error('в stack нет Env — отказ')
fs.writeFileSync(out, JSON.stringify({
  stackFileContent: content,
  env: stack.Env,
  prune: false,
  repullImageAndRedeploy: false,
}), { mode: 0o600 })
NODE
api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/payload.json"
code="$(cat "$TMPD/code")"
[[ "$code" = 200 || "$code" = 201 ]] || {
  $SUDO cp "$BACKUP/workspace-before.json" "$DSH_HOME/storages/workspace.json" || true
  $SUDO chown 1000:1000 "$DSH_HOME/storages/workspace.json" || true
  $SUDO docker start "$CONTAINER" >/dev/null 2>&1 || true
  fail "PUT stack HTTP $code"
}
echo "PUT stack HTTP $code; ждём healthy"
sleep 3
if ! wait_healthy; then
  echo "[rollback] новый контейнер не healthy — возвращаем stack и workspace.json" >&2
  node - "$TMPD/stack.json" "$TMPD/old-compose.yml" "$TMPD/old-payload.json" <<'NODE'
const fs = require('fs')
const [, , stackPath, composePath, out] = process.argv
const stack = JSON.parse(fs.readFileSync(stackPath, 'utf8'))
fs.writeFileSync(out, JSON.stringify({
  stackFileContent: fs.readFileSync(composePath, 'utf8'),
  env: stack.Env,
  prune: false,
  repullImageAndRedeploy: false,
}), { mode: 0o600 })
NODE
  api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/old-payload.json" || true
  $SUDO cp "$BACKUP/workspace-before.json" "$DSH_HOME/storages/workspace.json" || true
  $SUDO chown 1000:1000 "$DSH_HOME/storages/workspace.json" || true
  wait_healthy || true
  fail "новый контейнер не healthy; откат выполнен"
fi

echo "[5/7] Проверки контейнера"
WD="$($SUDO docker inspect -f '{{.Config.WorkingDir}}' "$CONTAINER")"
[[ "$WD" = "/root/ioainet_io" ]] || fail "WorkingDir=$WD (ожидалось /root/ioainet_io)"
MOUNTS="$($SUDO docker inspect -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}' "$CONTAINER")"
printf '%s' "$MOUNTS" | grep -q '^/srv/ioainet/volume -> /root$' || fail "нет mount /srv/ioainet/volume -> /root"
printf '%s' "$MOUNTS" | grep -q '^/srv/ioainet/volume -> /workspace$' || fail "нет mount /srv/ioainet/volume -> /workspace"
$SUDO docker exec -u 1000 "$CONTAINER" sh -c 'test -r /root/ioainet_io/AGENTS.md && test -d /root/ioainet_io/.git' || fail "контейнер не читает /root/ioainet_io"
[[ "$(find "$SESSIONS_DIR/$TARGET_NAME" -type f -name 'session.v4.jsonl.zstd' | wc -l)" = "14" ]] || fail "после рестарта не 14 сессий"
$SUDO node -e 'const fs=require("fs");const s=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));const w=s.tables.workspaces;const t=Object.values(w).find(x=>x.path==="/root/ioainet_io");if(!t||t.sessionIds.length<14)process.exit(1);console.log("workspace sessions="+t.sessionIds.length)' "$DSH_HOME/storages/workspace.json" || fail "workspace.json не содержит 14 сессий /root/ioainet_io"

echo "[6/7] HTTP и launch URL"
CODE="$(curl -sS -m 15 -o /dev/null -w '%{http_code}' -H "Host: $DSH_DOMAIN" "http://$DSH_IP:3080/" 2>/dev/null || echo ERR)"
case "$CODE" in 2??|3??|4??) echo "HTTP $CODE — отвечает" ;; *) fail "HTTP $CODE" ;; esac
URL="$($SUDO docker logs "$CONTAINER" 2>&1 | sed -E 's/\x1B\[[0-9;]*[mK]//g' | grep -oE 'https?://[^[:space:]"]+' | grep -i 'token=' | tail -1 || true)"
if [ -n "$URL" ]; then
  printf '%s\n' "$URL" | $SUDO tee /root/dsh-launch-url.txt >/dev/null
  $SUDO chmod 600 /root/dsh-launch-url.txt
  printf '%s\n' "$URL" > "$ROOT/var/dsh-login-url.txt"
  chmod 600 "$ROOT/var/dsh-login-url.txt"
  chown 1000:1000 "$ROOT/var/dsh-login-url.txt"
  echo "launch URL обновлён (значение не печатается)"
else
  echo "WARN: launch URL в логах не найден" >&2
fi

echo "[7/7] Итог"
status "OK: stack=$STACK_ID working_dir=$WD sessions=14 workspace=/root/ioainet_io http=$CODE backup=$BACKUP"
journal "OK: stack=$STACK_ID working_dir=$WD sessions=14 http=$CODE backup=$BACKUP"
echo "Готово: DSH пересоздан; 14 сессий привязаны к /root/ioainet_io; бэкап $BACKUP"
