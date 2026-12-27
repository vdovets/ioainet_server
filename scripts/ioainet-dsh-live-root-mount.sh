#!/usr/bin/env bash
# Временно (до пересоздания контейнера) сделать /root/ioainet_io доступным в DSH:
# bind-mount рабочего тома /workspace на /root в mount namespace работающего dsh.
# Нужно, потому что в образе /root = 700 root, а DSH работает как 1000:1000.
# Запуск на хосте ioinet: sudo bash scripts/ioainet-dsh-live-root-mount.sh [--rollback]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONTAINER=${CONTAINER:-dsh}
ACTION="${1:-apply}"
journal() { mkdir -p "$ROOT/var"; printf '%s dsh-live-root-mount: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
[[ "$(id -u)" -eq 0 ]] || { echo "нужен root (sudo)" >&2; exit 1; }
PID="$(docker inspect -f '{{.State.Pid}}' "$CONTAINER")"
[[ "$PID" =~ ^[0-9]+$ && "$PID" -gt 0 ]] || { echo "контейнер $CONTAINER не запущен" >&2; exit 1; }
in_ns() { nsenter -t "$PID" -m -- sh -c "$1"; }
DEV_ROOT="$(in_ns 'stat -c "%d:%i" /root')"
DEV_WS="$(in_ns 'stat -c "%d:%i" /workspace')"
if [ "$ACTION" = "rollback" ]; then
  if [ "$DEV_ROOT" = "$DEV_WS" ]; then
    in_ns 'umount /root'
  fi
  echo "rollback: /root возвращён к исходному (проверка: $(in_ns 'stat -c "%d:%i" /root'))"
  journal "rollback by=$USER"
  exit 0
fi
if [ "$DEV_ROOT" = "$DEV_WS" ]; then
  echo "уже смонтировано: /root == /workspace"
else
  in_ns 'mount --bind /workspace /root'
  echo "bind-mount выполнен: /workspace -> /root"
fi
in_ns 'test -r /root/ioainet_io/AGENTS.md' || { echo "FAIL: /root/ioainet_io/AGENTS.md недоступен" >&2; exit 1; }
in_ns 'test -d /root/ioainet_io/.git' || { echo "FAIL: /root/ioainet_io — не проект" >&2; exit 1; }
echo "OK: /root/ioainet_io доступен"
journal "apply: /workspace -> /root (dsh pid=$PID)"
