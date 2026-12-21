#!/usr/bin/env bash
# 4.5: host-watchdog — замена контейнерного autoheal (у которого был широкий socket-proxy allowlist
# POST /containers/*/restart). Запускается systemd-таймером от root раз в 30с (Type=oneshot).
# Перезапускает ТОЛЬКО контейнеры, у которых ОДНОВРЕМЕННО:
#   1) label autoheal=true; 2) docker health = unhealthy (running); 3) имя в root-owned allowlist
#   /etc/ioainet/host-watchdog.allowlist.
# Защита от шторма: cooldown на контейнер + не более MAX_RESTARTS за окно WINDOW (state в /var/lib/ioainet-host-watchdog).
# Контейнеры в restarting/exited/paused/starting не трогает (health != unhealthy). При сбое docker ps — ненулевой rc.
# Установка: scripts/ioainet-host-watchdog-setup.sh; тест: scripts/ioainet-host-watchdog-test.sh.
set -euo pipefail

DOCKER=${WATCHDOG_DOCKER:-/usr/bin/docker}
ALLOW_FILE=${WATCHDOG_ALLOWLIST_FILE:-/etc/ioainet/host-watchdog.allowlist}
STATE_DIR=${WATCHDOG_STATE_DIR:-/var/lib/ioainet-host-watchdog}
COOLDOWN=${WATCHDOG_COOLDOWN:-120}
MAX_RESTARTS=${WATCHDOG_MAX_RESTARTS:-3}
WINDOW=${WATCHDOG_WINDOW:-1800}
DRY_RUN=${WATCHDOG_DRY_RUN:-0}
ALERT_FILE=${WATCHDOG_ALERT_FILE:-$STATE_DIR/last-alert}
STOP_TIMEOUT=${WATCHDOG_STOP_TIMEOUT:-10}

log() { local lvl="$1"; shift; printf '%s %s host-watchdog: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$lvl" "$*"; }

mkdir -p "$STATE_DIR"
exec 9>"$STATE_DIR/lock"
flock -n 9 || { log info "skip: previous run still active"; exit 0; }

[ -x "$DOCKER" ] || { log err "docker CLI не найден: $DOCKER"; exit 1; }
[ -r "$ALLOW_FILE" ] || { log err "allowlist не читается: $ALLOW_FILE"; exit 1; }

declare -A ALLOW=()
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%%#*}"
  line="$(printf '%s' "$line" | tr -d '[:space:]')"
  [ -n "$line" ] && ALLOW["$line"]=1
done < "$ALLOW_FILE"
[ "${#ALLOW[@]}" -gt 0 ] || { log err "allowlist пуст: $ALLOW_FILE"; exit 1; }

if ! list="$(timeout 10 "$DOCKER" ps --filter label=autoheal=true --filter health=unhealthy --format '{{.Names}}')"; then
  log err "docker ps не удался (daemon недоступен?) — ничего не перезапускаю"
  exit 1
fi

now="$(date +%s)"
rc=0
for name in $list; do
  if [ "${ALLOW[$name]:-0}" != "1" ]; then
    log info "skip $name: нет в allowlist"
    continue
  fi
  if ! info="$(timeout 10 "$DOCKER" inspect -f '{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}|{{.State.StartedAt}}' "$name" 2>/dev/null)"; then
    log err "inspect $name не удался"
    rc=1
    continue
  fi
  IFS='|' read -r status health started <<<"$info"
  if [ "$status" != "running" ] || [ "$health" != "unhealthy" ]; then
    log info "skip $name: status=$status health=$health"
    continue
  fi

  sf="$STATE_DIR/$name.restarts"
  keep=()
  count=0
  last=0
  if [ -f "$sf" ]; then
    while IFS= read -r ts || [ -n "$ts" ]; do
      case "$ts" in ''|*[!0-9]*) continue;; esac
      if [ $((now - ts)) -lt "$WINDOW" ]; then
        keep+=("$ts")
        count=$((count + 1))
        if [ "$ts" -gt "$last" ]; then last="$ts"; fi
      fi
    done < "$sf"
  fi

  if [ "$last" -gt 0 ] && [ $((now - last)) -lt "$COOLDOWN" ]; then
    log info "skip $name: cooldown $((now - last))s < ${COOLDOWN}s"
    if [ "${#keep[@]}" -gt 0 ]; then printf '%s\n' "${keep[@]}" > "$sf"; else rm -f "$sf"; fi
    continue
  fi

  if [ "$count" -ge "$MAX_RESTARTS" ]; then
    if [ "${#keep[@]}" -gt 0 ]; then printf '%s\n' "${keep[@]}" > "$sf"; fi
    log err "ALERT $name: лимит перезапусков исчерпан ($count за ${WINDOW}s) — не перезапускаю"
    printf '%s %s\n' "$now" "$name" > "$ALERT_FILE" 2>/dev/null || true
    continue
  fi

  if [ "$DRY_RUN" = "1" ]; then
    log info "DRY_RUN: перезапустил бы $name (unhealthy, в allowlist, перезапусков за окно: $count)"
    continue
  fi

  log warn "перезапуск $name (health=unhealthy, в allowlist, перезапусков за окно: $count)"
  if timeout $((STOP_TIMEOUT + 15)) "$DOCKER" restart -t "$STOP_TIMEOUT" "$name" >/dev/null 2>&1; then
    keep+=("$now")
    printf '%s\n' "${keep[@]}" > "$sf"
    log info "перезапущен $name OK (started=$started)"
  else
    log err "перезапуск $name FAILED"
    rc=1
  fi
done
exit "$rc"
