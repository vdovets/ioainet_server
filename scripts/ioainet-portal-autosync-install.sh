#!/usr/bin/env bash
# Установить/обновить systemd-таймер автообновления портала (для ioinet.io и dev-сервера).
# Запуск из корня рабочего пространства: bash scripts/ioainet-portal-autosync-install.sh
# Требует: node в PATH (scripts/ioainet-host-node-setup.sh), право sudo -n.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo -n"
command -v node >/dev/null 2>&1 || { echo "нет node: сначала bash scripts/ioainet-host-node-setup.sh" >&2; exit 1; }
[ -d "$ROOT/ioainet_io_crm/.git" ] || { echo "нет CRM-репозитория: $ROOT/ioainet_io_crm (нужен для снимка)" >&2; exit 1; }
USER_NAME="${SERVICE_USER:-$(stat -c %U "$ROOT")}"
GROUP_NAME="${SERVICE_GROUP:-$(stat -c %G "$ROOT")}"
TMPD="$(mktemp -d)"
trap 'rm -f "$TMPD"/*.service "$TMPD"/*.timer 2>/dev/null || true; rmdir "$TMPD" 2>/dev/null || true' EXIT
sed -e "s|@ROOT@|$ROOT|g" -e "s|@USER@|$USER_NAME|g" -e "s|@GROUP@|$GROUP_NAME|g" \
  "$ROOT/infra/systemd/ioainet-portal-autosync.service.in" > "$TMPD/ioainet-portal-autosync.service"
cp "$ROOT/infra/systemd/ioainet-portal-autosync.timer" "$TMPD/ioainet-portal-autosync.timer"
$SUDO install -m 0644 "$TMPD/ioainet-portal-autosync.service" /etc/systemd/system/ioainet-portal-autosync.service
$SUDO install -m 0644 "$TMPD/ioainet-portal-autosync.timer" /etc/systemd/system/ioainet-portal-autosync.timer
$SUDO systemctl daemon-reload
$SUDO systemctl enable --now ioainet-portal-autosync.timer
mkdir -p "$ROOT/var"
printf '%s portal-autosync-install: root=%s user=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$ROOT" "$USER_NAME" >> "$ROOT/var/ops-journal.log" || true
echo "OK: ioainet-portal-autosync.timer enabled (root=$ROOT, user=$USER_NAME)"
