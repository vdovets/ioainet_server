#!/usr/bin/env bash
# 3.3: установка и настройка restic-бэкапов на сервере:
#   apt restic+rclone; rclone remote `yd` (Яндекс Диск) из /root/yandex-token (600, без печати токена);
#   скрипты /usr/local/sbin/ioainet-backup-restic.sh и ioainet-restic-restore-drill.sh;
#   systemd-юниты и таймеры (ежедневный бэкап 03:30, restore-drill ежемесячно 1-го 04:30);
#   init локального репозитория /opt/backups/restic и offsite rclone:yd:ioainet-backups/restic.
# Защита: бэкап существующих скриптов/юнитов/rclone.conf в /opt/backups/restic-setup-<TS>.
# Запуск: bash scripts/ioainet-restic-setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/restic-setup-$TS"
UNITS=(ioainet-restic-backup.service ioainet-restic-backup.timer ioainet-restic-restore-drill.service ioainet-restic-restore-drill.timer)

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s restic-setup: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
umask 077

for f in "$ROOT/scripts/ioainet-backup-restic.sh" "$ROOT/scripts/ioainet-restic-restore-drill.sh" "${UNITS[@]/#/$ROOT/infra/restic/}"; do
  [[ -s "$f" ]] || { echo "нет файла $f" >&2; exit 1; }
done

echo "[1/7] Preflight: секреты на сервере"
for f in /root/.restic-pass /root/yandex-token; do
  ssh_run "$SUDO test -s '$f'" || { echo "нет/пуст $f — сначала scripts/ioainet-restic-owner-secrets.sh" >&2; exit 1; }
done

echo "[2/7] apt: restic + rclone (если ещё не установлены)"
if ! ssh_run "command -v restic >/dev/null 2>&1 && command -v rclone >/dev/null 2>&1"; then
  ssh_run "$SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq"
  ssh_run "$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq restic rclone"
fi
ssh_run "restic version | head -1; rclone version | head -1"

echo "[3/7] Бэкап существующих скриптов/юнитов/rclone.conf → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO sh -c 'for f in /usr/local/sbin/ioainet-backup-restic.sh /usr/local/sbin/ioainet-restic-restore-drill.sh /etc/systemd/system/ioainet-restic-backup.service /etc/systemd/system/ioainet-restic-backup.timer /etc/systemd/system/ioainet-restic-restore-drill.service /etc/systemd/system/ioainet-restic-restore-drill.timer /etc/ioainet/rclone.conf; do [ -e \"\$f\" ] && cp -a \"\$f\" \"$BK/\"; done; true'"

echo "[4/7] rclone remote yd (Яндекс Диск) из /root/yandex-token (600)"
ssh_run "$SUDO python3 -" <<'PY'
import json, os
tok = open("/root/yandex-token").read().strip()
if not tok:
    raise SystemExit("empty token")
extra = ""
for path, key in (("/root/yandex-client-id", "client_id"), ("/root/yandex-client-secret", "client_secret")):
    if os.path.isfile(path):
        val = open(path).read().strip()
        if val:
            extra += key + " = " + val + "\n"
conf = "[yd]\ntype = yandex\n" + extra + "token = " + json.dumps({"access_token": tok, "token_type": "OAuth", "refresh_token": "unused", "expiry": "2099-01-01T00:00:00Z"}) + "\n"
os.makedirs("/etc/ioainet", exist_ok=True)
fd = os.open("/etc/ioainet/rclone.conf", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as f:
    f.write(conf)
os.chmod("/etc/ioainet/rclone.conf", 0o600)
PY
echo "Проверка rclone → yd:"
ssh_run "$SUDO rclone --config /etc/ioainet/rclone.conf lsd yd:"
ssh_run "$SUDO rclone --config /etc/ioainet/rclone.conf lsd yd:ioainet-backups"

echo "[5/7] Установка скриптов и systemd-юнитов"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p /usr/local/sbin; cat > /usr/local/sbin/ioainet-backup-restic.sh; chmod 700 /usr/local/sbin/ioainet-backup-restic.sh'" < "$ROOT/scripts/ioainet-backup-restic.sh"
ssh_run "$SUDO sh -c 'umask 077; cat > /usr/local/sbin/ioainet-restic-restore-drill.sh; chmod 700 /usr/local/sbin/ioainet-restic-restore-drill.sh'" < "$ROOT/scripts/ioainet-restic-restore-drill.sh"
for u in "${UNITS[@]}"; do
  ssh_run "$SUDO sh -c 'umask 077; cat > /etc/systemd/system/$u; chmod 644 /etc/systemd/system/$u'" < "$ROOT/infra/restic/$u"
done

echo "[6/7] Init репозиториев restic: локальный и offsite"
ssh_run "$SUDO install -d -m 700 /opt/backups/restic"
if ! ssh_run "$SUDO env RESTIC_PASSWORD_FILE=/root/.restic-pass restic -r /opt/backups/restic cat config >/dev/null 2>&1"; then
  ssh_run "$SUDO env RESTIC_PASSWORD_FILE=/root/.restic-pass restic -r /opt/backups/restic init"
else
  echo "локальный репозиторий уже инициализирован"
fi
if ! ssh_run "$SUDO env RESTIC_PASSWORD_FILE=/root/.restic-pass RCLONE_CONFIG=/etc/ioainet/rclone.conf restic -r rclone:yd:ioainet-backups/restic cat config >/dev/null 2>&1"; then
  ssh_run "$SUDO env RESTIC_PASSWORD_FILE=/root/.restic-pass RCLONE_CONFIG=/etc/ioainet/rclone.conf restic -r rclone:yd:ioainet-backups/restic init"
else
  echo "offsite-репозиторий уже инициализирован"
fi

echo "[7/7] Таймеры systemd"
ssh_run "$SUDO systemctl daemon-reload"
ssh_run "$SUDO systemctl enable --now ioainet-restic-backup.timer ioainet-restic-restore-drill.timer"
ssh_run "$SUDO systemctl list-timers --all --no-pager" | grep -E 'NEXT|ioainet-restic' || true

journal "restic setup OK: restic+rclone installed, rclone remote yd configured from /root/yandex-token, scripts/units installed, local+remote repos initialized, timers enabled; backup=$BK"
echo "Готово: restic+rclone настроены; таймеры включены; бэкап существующих файлов $BK"
echo "Дальше: запустить бэкап (systemctl start ioainet-restic-backup.service) и restore-drill (systemctl start ioainet-restic-restore-drill.service)."
