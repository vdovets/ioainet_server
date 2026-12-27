#!/usr/bin/env bash
# Вариант A: один канонический workspace /workspace/ioainet_io.
# Образ DSH уже содержит симлинк /root/ioainet_io -> /workspace/ioainet_io.
# Запускать на хосте (root/sudo) при спокойной сессии:
# бэкап → stop dsh → слияние двух workspace в workspace.json → Portainer PUT
# нового compose (working_dir /workspace/ioainet_io, без mount /root) → healthy →
# проверка symlink/workspace/сессий/HTTP; при ошибке откат stack и workspace.json.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DSH_HOME="${DSH_HOME:-/opt/stacks/dsh/home}"
SESSIONS_DIR="$DSH_HOME/sessions"
COMPOSE="$ROOT/infra/dsh/docker-compose.yml"
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME="${STACK_NAME:-dsh}"
CONTAINER="${CONTAINER:-dsh}"
DSH_IP="${DSH_IP:-172.19.0.50}"
DSH_DOMAIN="${DSH_DOMAIN:-dsh.ioainet.io}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP="/opt/backups/dsh-workspace-merge-$TS"
STATUS="$ROOT/var/dsh-workspace-merge.status"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
umask 077
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo -n"
PATCHED=0
UPDATED=0
ROLLED=0
ROLLBACK_ARMED=0

journal() { mkdir -p "$ROOT/var"; printf '%s dsh-workspace-merge: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
status() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" > "$STATUS"; chmod 600 "$STATUS" 2>/dev/null || true; chown 1000:1000 "$STATUS" 2>/dev/null || true; }
fail() { status "FAIL: $1"; journal "FAIL: $1"; echo "ОШИБКА: $1" >&2; exit 1; }

[[ -s "$PT_TOKEN_FILE" ]] || fail "нет токена Portainer"
[[ -s "$COMPOSE" ]] || fail "нет $COMPOSE"
grep -q 'working_dir: /workspace/ioainet_io' "$COMPOSE" || fail "в compose нет working_dir: /workspace/ioainet_io"
grep -q '/srv/ioainet/volume:/workspace' "$COMPOSE" || fail "в compose нет mount /srv/ioainet/volume:/workspace"
if grep -q '/srv/ioainet/volume:/root' "$COMPOSE"; then fail "в compose всё ещё есть mount /srv/ioainet/volume:/root"; fi
grep -q 'ln -s /workspace/ioainet_io /root/ioainet_io' "$ROOT/infra/dsh/Dockerfile" || fail "в Dockerfile нет symlink /root/ioainet_io"
[[ "$(find "$SESSIONS_DIR/--root-ioainet_io--" -type f -name 'session.v4.jsonl.zstd' 2>/dev/null | wc -l)" = "14" ]] || fail "в старом каталоге не 14 сессий"
[[ -r "$DSH_HOME/AGENTS.md" ]] || fail "нет $DSH_HOME/AGENTS.md"
IMAGE="$(sed -n 's/^[[:space:]]*image:[[:space:]]*//p' "$COMPOSE" | head -1 | tr -d '[:space:]')"
[[ -n "$IMAGE" ]] || fail "не найден image в compose"
$SUDO docker image inspect "$IMAGE" >/dev/null 2>&1 || fail "нет образа $IMAGE"
if ! $SUDO docker run --rm --user 1000:1000 --entrypoint node \
  -v /srv/ioainet/volume:/workspace:ro "$IMAGE" -e '
    const fs=require("node:fs");
    const a=fs.realpathSync("/root/ioainet_io"), b=fs.realpathSync("/workspace/ioainet_io");
    if (a!==b || a!=="/workspace/ioainet_io") { console.error(JSON.stringify({a,b})); process.exit(1) }
    if (!fs.existsSync("/root/ioainet_io/AGENTS.md")) process.exit(2);
    console.log("symlink-ok", a);
  ' >/dev/null 2>&1; then
  fail "образ $IMAGE не даёт симлинк /root/ioainet_io -> /workspace/ioainet_io"
fi

TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
printf 'X-API-Key: %s\n' "$TOKEN" > "$TMPD/hdr"
API="https://127.0.0.1:9443/api"
api_get() { curl -sk -m 30 -H @"$TMPD/hdr" -o "$TMPD/body" -w '%{http_code}' "$API$1"; }
api_put_file() { curl -sk -m 180 -X PUT -H @"$TMPD/hdr" -H 'Content-Type: application/json' --data-binary @"$2" -o "$TMPD/out" -w '%{http_code}' "$API$1" > "$TMPD/code"; }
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
make_payload() { # make_payload <stack.json> <compose> <output.json>
  node - "$1" "$2" "$3" <<'NODE'
const fs = require('fs')
const [, , stackPath, composePath, out] = process.argv
const stack = JSON.parse(fs.readFileSync(stackPath, 'utf8'))
if (!Array.isArray(stack.Env) || stack.Env.length === 0) throw new Error('в stack нет Env — отказ')
fs.writeFileSync(out, JSON.stringify({
  stackFileContent: fs.readFileSync(composePath, 'utf8'),
  env: stack.Env,
  prune: false,
  repullImageAndRedeploy: false,
}), { mode: 0o600 })
NODE
}
restore_workspace() {
  $SUDO cp "$BACKUP/workspace-before.json" "$DSH_HOME/storages/workspace.json" || true
  $SUDO chown 1000:1000 "$DSH_HOME/storages/workspace.json" || true
  $SUDO chmod 600 "$DSH_HOME/storages/workspace.json" || true
}
rollback() {
  [ "$ROLLBACK_ARMED" = 1 ] || return 0
  [ "$ROLLED" = 1 ] && return 0
  ROLLED=1
  set +e
  echo "[rollback] возвращаю прежний stack и workspace.json" >&2
  if [ "$PATCHED" = 1 ]; then restore_workspace; fi
  if [ "$UPDATED" = 1 ]; then
    make_payload "$TMPD/stack.json" "$TMPD/old-compose.yml" "$TMPD/old-payload.json"
    api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/old-payload.json"
    echo "[rollback] PUT старого stack: HTTP $(cat "$TMPD/code")" >&2
    sleep 3
    wait_healthy || true
  else
    $SUDO docker start "$CONTAINER" >/dev/null 2>&1 || true
    wait_healthy || true
  fi
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = 1 ]; then rollback; fi
  unset TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

echo "[1/8] Preflight Portainer"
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

echo "[2/8] Бэкап: $BACKUP"
$SUDO mkdir -p "$BACKUP" && $SUDO chmod 700 "$BACKUP"
$SUDO cp "$TMPD/old-compose.yml" "$BACKUP/stack-before.yml"
$SUDO cp "$TMPD/stack.json" "$BACKUP/stack-before.json"
$SUDO cp "$DSH_HOME/storages/workspace.json" "$BACKUP/workspace-before.json"
$SUDO tar -C /opt/stacks/dsh -czf "$BACKUP/home.tar.gz" home
$SUDO chmod 600 "$BACKUP/stack-before.yml" "$BACKUP/stack-before.json" "$BACKUP/workspace-before.json" "$BACKUP/home.tar.gz"

echo "[3/8] Остановка $CONTAINER и слияние workspace"
ROLLBACK_ARMED=1
$SUDO docker stop -t 30 "$CONTAINER" >/dev/null
PATCHED=1
PATCH_OUT="$($SUDO node "$ROOT/scripts/ioainet-dsh-workspace-merge.mjs" "$DSH_HOME/storages/workspace.json" "$SESSIONS_DIR")" || fail "workspace-merge не выполнен"
echo "workspace.json: $PATCH_OUT"
$SUDO chown 1000:1000 "$DSH_HOME/storages/workspace.json"
$SUDO chmod 600 "$DSH_HOME/storages/workspace.json"

echo "[4/8] PUT стека $STACK_NAME (пересоздание)"
make_payload "$TMPD/stack.json" "$COMPOSE" "$TMPD/payload.json"
api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/payload.json"
code="$(cat "$TMPD/code")"
[[ "$code" = 200 || "$code" = 201 ]] || fail "PUT stack HTTP $code"
UPDATED=1
echo "PUT stack HTTP $code; ждём healthy"
sleep 3
wait_healthy || fail "новый контейнер не healthy"

echo "[5/8] Проверка контейнера и symlink"
WD="$($SUDO docker inspect -f '{{.Config.WorkingDir}}' "$CONTAINER")"
[[ "$WD" = "/workspace/ioainet_io" ]] || fail "WorkingDir=$WD"
MOUNTS="$($SUDO docker inspect -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}' "$CONTAINER")"
printf '%s' "$MOUNTS" | grep -q '^/srv/ioainet/volume -> /workspace$' || fail "нет mount volume -> /workspace"
if printf '%s' "$MOUNTS" | grep -q '^/srv/ioainet/volume -> /root$'; then fail "остался mount volume -> /root"; fi
$SUDO docker exec -u 1000 "$CONTAINER" sh -c 'test -r /root/ioainet_io/AGENTS.md && test -r /workspace/ioainet_io/AGENTS.md && test "$(readlink -f /root/ioainet_io)" = "/workspace/ioainet_io" && test "$(readlink -f /workspace/ioainet_io)" = "/workspace/ioainet_io"' || fail "symlink/AGENTS в контейнере не сходятся"

echo "[6/8] Проверка workspace.json"
$SUDO node -e 'const fs=require("fs");const s=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));const list=Object.values(s.tables.workspaces);const target=list.filter(x=>x.path==="/workspace/ioainet_io");const rootws=list.filter(x=>x.path==="/root/ioainet_io");if(list.length!==1||target.length!==1||rootws.length!==0||target[0].sessionIds.length<15)process.exit(1);console.log("workspace sessions="+target[0].sessionIds.length)' "$DSH_HOME/storages/workspace.json" || fail "workspace.json не содержит один /workspace/ioainet_io с 15 сессиями"

echo "[7/8] HTTP, launch URL и проверка списка сессий"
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
$SUDO node "$ROOT/scripts/ioainet-dsh-verify-sessions.cjs" "$ROOT" 14 1 || fail "DSH session/list не подтвердил видимость сессий"

echo "[8/8] Итог"
status "OK: one workspace=/workspace/ioainet_io sessions=15 working_dir=$WD http=$CODE backup=$BACKUP"
journal "OK: workspace=/workspace/ioainet_io sessions=15 http=$CODE backup=$BACKUP"
UPDATED=0
PATCHED=0
ROLLBACK_ARMED=0
echo "Готово: два workspace объединены в /workspace/ioainet_io; бэкап $BACKUP"
