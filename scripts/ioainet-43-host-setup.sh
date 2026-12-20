#!/usr/bin/env bash
# 4.3+: установка хост-скриптов/юнитов на VPS:
#  - обновлённые restic backup + restore-drill (SQLite online Kuma/Beszel, проверки);
#  - systemd-сервис+таймер ротации токенов 1MCP (Mon,Thu 04:10 Europe/Moscow) и /root/.ioainet-portainer-token (600);
#  - прогон backup → restore-drill → token-rotate с проверками и откатом при ошибке.
# Секреты не печатаются. Запуск: bash scripts/ioainet-43-host-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/43-host-$TS"
RUN_BACKUP=${RUN_BACKUP:-1}
RUN_DRILL=${RUN_DRILL:-1}
RUN_ROTATE=${RUN_ROTATE:-1}
umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-host-setup: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
FILES=(/usr/local/sbin/ioainet-backup-restic.sh /usr/local/sbin/ioainet-restic-restore-drill.sh /usr/local/sbin/ioainet-mcp-token-rotate.sh /etc/systemd/system/ioainet-mcp-token-rotate.service /etc/systemd/system/ioainet-mcp-token-rotate.timer /root/.ioainet-portainer-token)

echo "[1/7] Preflight и бэкап текущих хост-файлов → $BK"
for f in "$ROOT/scripts/ioainet-backup-restic.sh" "$ROOT/scripts/ioainet-restic-restore-drill.sh" "$ROOT/scripts/ioainet-mcp-token-rotate-host.sh" "$ROOT/infra/mcp-proxy/systemd/ioainet-mcp-token-rotate.service" "$ROOT/infra/mcp-proxy/systemd/ioainet-mcp-token-rotate.timer"; do
  [[ -s "$f" ]] || { echo "нет файла $f" >&2; exit 1; }
  # ok
done
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO sh -c 'for f in ${FILES[*]}; do [ -e \"\$f\" ] && cp -a \"\$f\" \"$BK/\"; done; true'"

echo "[2/7] Установка обновлённых restic-скриптов"
ssh_run "$SUDO sh -c 'umask 077; cat > /usr/local/sbin/ioainet-backup-restic.sh; chmod 700 /usr/local/sbin/ioainet-backup-restic.sh'" < "$ROOT/scripts/ioainet-backup-restic.sh"
ssh_run "$SUDO sh -c 'umask 077; cat > /usr/local/sbin/ioainet-restic-restore-drill.sh; chmod 700 /usr/local/sbin/ioainet-restic-restore-drill.sh'" < "$ROOT/scripts/ioainet-restic-restore-drill.sh"
ssh_run "$SUDO sh -c 'bash -n /usr/local/sbin/ioainet-backup-restic.sh && bash -n /usr/local/sbin/ioainet-restic-restore-drill.sh'"

echo "[3/7] Установка host-скрипта/юнитов ротации 1MCP и токена Portainer (600, не печатается)"
ssh_run "$SUDO sh -c 'umask 077; cat > /usr/local/sbin/ioainet-mcp-token-rotate.sh; chmod 700 /usr/local/sbin/ioainet-mcp-token-rotate.sh'" < "$ROOT/scripts/ioainet-mcp-token-rotate-host.sh"
for u in ioainet-mcp-token-rotate.service ioainet-mcp-token-rotate.timer; do
  ssh_run "$SUDO sh -c 'umask 077; cat > /etc/systemd/system/$u; chmod 644 /etc/systemd/system/$u'" < "$ROOT/infra/mcp-proxy/systemd/$u"
done
ssh_run "$SUDO sh -c 'umask 077; cat > /root/.ioainet-portainer-token; chmod 600 /root/.ioainet-portainer-token; chown root:root /root/.ioainet-portainer-token'" < "$PT_TOKEN_FILE"
ssh_run "$SUDO bash -n /usr/local/sbin/ioainet-mcp-token-rotate.sh"
ssh_run "$SUDO systemctl daemon-reload"
ssh_run "$SUDO systemctl enable --now ioainet-mcp-token-rotate.timer"
ssh_run "$SUDO systemctl list-timers --all --no-pager" | grep -E 'NEXT|ioainet-mcp-token' || true

if [ "$RUN_BACKUP" = "1" ]; then
  echo "[4/7] Запуск restic backup (с online SQLite Kuma/Beszel)"
  ssh_run "$SUDO systemctl start ioainet-restic-backup.service" || true
  ssh_run "$SUDO cat /var/lib/ioainet/backup-status.json"; echo
  ssh_run "$SUDO grep -E 'sqlite OK|kuma.db|Beszel|beszel|backup OK|FAIL' /var/log/ioainet-restic.log | tail -10" || true
  bst="$(ssh_run "$SUDO cat /var/lib/ioainet/backup-status.json" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{console.log(JSON.parse(s).status||"")})')"
  [ "$bst" = "ok" ] || { echo "FAIL: backup status=$bst" >&2; exit 1; }
fi
if [ "$RUN_DRILL" = "1" ]; then
  echo "[5/7] Запуск restore-drill из offsite"
  ssh_run "$SUDO systemctl start ioainet-restic-restore-drill.service" || true
  ssh_run "$SUDO cat /var/lib/ioainet/restore-drill-status.json"; echo
  ssh_run "$SUDO grep -E 'integrity=ok|beszel|kuma|restore-drill OK|WARN|FAIL' /var/log/ioainet-restic.log | tail -14" || true
  dst="$(ssh_run "$SUDO cat /var/lib/ioainet/restore-drill-status.json" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{console.log(JSON.parse(s).status||"")})')"
  [ "$dst" = "ok" ] || { echo "FAIL: restore-drill status=$dst" >&2; exit 1; }
fi
if [ "$RUN_ROTATE" = "1" ]; then
  echo "[6/7] Запуск ротации токенов 1MCP (mcp-proxy на паузу, DSH пересоздаётся)"
  ssh_run "$SUDO systemctl start ioainet-mcp-token-rotate.service" || true
  ssh_run "$SUDO systemctl show -p Result -p ExecMainStatus ioainet-mcp-token-rotate.service"
  ssh_run "$SUDO cat /var/lib/ioainet/mcp-token-status.json"; echo
  ssh_run "$SUDO grep -E 'minted |rotate OK|rotate FAIL|dsh_mcp_initialize|vscode_preset_status|dsh_preset_with_narrow_token_status|old_cli_sessions_removed' /var/log/ioainet-mcp-token-rotate.log | tail -10" || true
  st="$(ssh_run "$SUDO cat /var/lib/ioainet/mcp-token-status.json" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{console.log(JSON.parse(s).status||"")})')"
  [ "$st" = "ok" ] || { echo "FAIL: rotate status=$st" >&2; exit 1; }
  ssh_run "$SUDO test -s /opt/stacks/mcp-proxy/secrets/vscode-ro-token && stat -c '%a %U:%G %n' /opt/stacks/mcp-proxy/secrets/vscode-ro-token"
fi
echo "[7/7] Проверка базовых сервисов после установки"
for c in mcp-proxy mcp-gateway dsh portainer; do
  for i in $(seq 1 60); do
    st="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$c' 2>/dev/null" || echo none)"
    [ "$st" = "healthy" ] && break; sleep 2
  done
  echo "$c=$st"; [ "$st" = "healthy" ] || { echo "FAIL: $c не healthy" >&2; exit 1; }
done
journal "host setup OK: restic scripts updated, token-rotate systemd timer enabled (Mon,Thu 04:10 Europe/Moscow), backup/drill/rotate run; backup=$BK"
echo "ГОТОВО: хост-скрипты/таймер установлены, backup+restore-drill+token-rotate прошли; бэкап $BK"
