#!/usr/bin/env bash
# Восстанавливает кэш проекций заголовков для сессий без кэша (12 Untitled),
# затем перезапускает DSH и проверяет, что у всех сессий проекта есть title.
# Запуск на хосте (root/sudo) при спокойной сессии; бэкап → stop → rebuild в
# контейнере Node 24 (zstd-многофреймовые журналы) → start → healthy → titles.
# При ошибке — откат кэша из бэкапа и перезапуск.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DSH_HOME="${DSH_HOME:-/opt/stacks/dsh/home}"
COMPOSE="$ROOT/infra/dsh/docker-compose.yml"
CONTAINER="${CONTAINER:-dsh}"
DSH_IP="${DSH_IP:-172.19.0.50}"
DSH_DOMAIN="${DSH_DOMAIN:-dsh.ioainet.io}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP="/opt/backups/dsh-titles-cache-$TS"
STATUS="$ROOT/var/dsh-titles-cache.status"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
umask 077
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo -n"
CHANGED=0
ROLLBACK_ARMED=0
ROLLED=0

journal() { mkdir -p "$ROOT/var"; printf '%s dsh-titles-cache: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
status() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" > "$STATUS"; chmod 600 "$STATUS" 2>/dev/null || true; chown 1000:1000 "$STATUS" 2>/dev/null || true; }
fail() { status "FAIL: $1"; journal "FAIL: $1"; echo "ОШИБКА: $1" >&2; exit 1; }

[[ -d "$DSH_HOME/storages/session_projcache/sessions" ]] || fail "нет каталога session_projcache"
[[ -s "$COMPOSE" ]] || fail "нет $COMPOSE"
IMAGE="$(sed -n 's/^[[:space:]]*image:[[:space:]]*//p' "$COMPOSE" | head -1 | tr -d '[:space:]')"
[[ -n "$IMAGE" ]] || fail "не найден image в compose"
$SUDO docker image inspect "$IMAGE" >/dev/null 2>&1 || fail "нет образа $IMAGE"
[[ -r "$DSH_HOME/AGENTS.md" ]] || fail "нет $DSH_HOME/AGENTS.md"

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
restore_cache() {
  $SUDO rm -rf "$DSH_HOME/storages/session_projcache" || true
  $SUDO tar -C "$DSH_HOME/storages" -xzf "$BACKUP/session_projcache-before.tar.gz" || true
  $SUDO chown -R 1000:1000 "$DSH_HOME/storages/session_projcache" || true
  $SUDO chmod 700 "$DSH_HOME/storages/session_projcache" || true
}
rollback() {
  [ "$ROLLBACK_ARMED" = 1 ] || return 0
  [ "$ROLLED" = 1 ] && return 0
  ROLLED=1
  set +e
  echo "[rollback] возвращаю кэш из $BACKUP и перезапускаю DSH" >&2
  if [ "$CHANGED" = 1 ]; then restore_cache; fi
  $SUDO docker restart -t 30 "$CONTAINER" >/dev/null 2>&1 || true
  wait_healthy || true
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = 1 ]; then rollback; fi
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

echo "[1/6] Бэкап кэша: $BACKUP"
$SUDO mkdir -p "$BACKUP" && $SUDO chmod 700 "$BACKUP"
$SUDO tar -C "$DSH_HOME/storages" -czf "$BACKUP/session_projcache-before.tar.gz" session_projcache
$SUDO cp "$DSH_HOME/storages/workspace.json" "$BACKUP/workspace-before.json" 2>/dev/null || true
$SUDO chmod 600 "$BACKUP/session_projcache-before.tar.gz" "$BACKUP/workspace-before.json" 2>/dev/null || true

echo "[2/6] Остановка $CONTAINER"
ROLLBACK_ARMED=1
$SUDO docker stop -t 30 "$CONTAINER" >/dev/null

echo "[3/6] Сборка кэша заголовков (Node 24 образа, multi-frame zstd)"
if ! $SUDO docker run --rm --user 1000:1000 --entrypoint node \
  -v "$DSH_HOME":/home/node/.dsh -v "$ROOT":/workspace/ioainet_io:ro \
  "$IMAGE" /workspace/ioainet_io/scripts/ioainet-dsh-titles-cache-rebuild.mjs \
  /home/node/.dsh/sessions /home/node/.dsh/storages/session_projcache --apply \
  > "$TMPD/build.json" 2> "$TMPD/build.err"; then
  tail -20 "$TMPD/build.err" >&2 || true
  fail "rebuild кэша заголовков не выполнен"
fi
CHANGED=1
node -e '
  const fs=require("fs"); const j=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
  console.log(JSON.stringify({total:j.total,written:j.written,already:j.already,noTitle:j.noTitle}));
  if (j.noTitle > 0) process.exit(1);
' "$TMPD/build.json" || fail "не у всех сессий есть исходный title"

echo "[4/6] Запуск $CONTAINER и ожидание healthy"
$SUDO docker start "$CONTAINER" >/dev/null
wait_healthy || fail "контейнер не healthy после перезапуска"

echo "[5/6] Обновление launch URL и проверка заголовков"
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
$SUDO node "$ROOT/scripts/ioainet-dsh-verify-titles.cjs" "$ROOT/var/dsh-login-url.txt" "$DSH_IP" 3080 "https://$DSH_DOMAIN" > "$TMPD/verify.json" 2> "$TMPD/verify.err" || {
  cat "$TMPD/verify.err" >&2 || true
  fail "проверка title после перезапуска не прошла"
}
node -e 'const fs=require("fs");const j=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));console.log(JSON.stringify({projectSessions:j.projectSessions,titled:j.titled,untitled:j.untitled.length}))' "$TMPD/verify.json"

echo "[6/6] Итог"
status "OK: titles restored, backup=$BACKUP"
journal "OK: titles restored, backup=$BACKUP"
CHANGED=0
ROLLBACK_ARMED=0
echo "Готово: кэш заголовков восстановлен; бэкап $BACKUP"
