#!/usr/bin/env bash
# Read-only инвентаризация нового сервера ioainet (Hostkey 212.108.82.12).
# Секреты, env и ключи не печатает. Запуск:
#   SSH_KEY=/root/ioainet_server_key bash scripts/ioainet-inventory.sh > docs/snapshots/ioainet-inventory-YYYY-MM-DD.md
# Переменные: SSH_HOST (212.108.82.12), SSH_PORT (22), SSH_USER (ioainet).
# Требуется: ssh по ключу; команды с sudo выполняются, только если оно доступно без пароля.
set -euo pipefail

SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-22}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}

ssh_run() {
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
    -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}" \
    -o ConnectTimeout=10 -o BatchMode=yes \
    "$SSH_USER@$SSH_HOST" "$1"
}

SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true

echo "# Инвентаризация ioainet"
echo
echo "Дата снимка (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "Хост: \`$SSH_HOST:$SSH_PORT\`, пользователь: \`$SSH_USER\`"
echo
echo "> Скрипт только читает: ОС, ресурсы, порты, sshd, ufw, Docker. Секреты и env не выводятся."
echo
echo '## Базовое'
ssh_run 'hostname; id; uname -a; cat /etc/os-release | head -4; uptime; date'
echo
echo '## Ресурсы'
ssh_run 'nproc; free -h; df -h / /var/lib/docker 2>/dev/null || df -h /; timedatectl 2>/dev/null | head -5'
echo
echo '## Сеть и порты'
ssh_run "$SUDO ss -tulpn 2>/dev/null | head -40 || ss -tulpn 2>/dev/null | head -40"
echo
echo '## SSH (эффективный конфиг)'
ssh_run "$SUDO sshd -T 2>/dev/null | grep -E '^(port|permitrootlogin|passwordauthentication|pubkeyauthentication|allowusers|gatewayports|permitlisten|kbdinteractiveauthentication) ' | sort || sshd -T 2>/dev/null | grep -E '^(port|permitrootlogin|passwordauthentication|pubkeyauthentication|allowusers) ' | sort"
echo
echo '## UFW'
ssh_run "$SUDO ufw status verbose 2>/dev/null || true"
echo
echo '## Docker'
ssh_run 'docker --version 2>/dev/null || echo "docker: нет"; docker compose version 2>/dev/null || echo "compose: нет"; docker ps -a --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || true'
echo
echo '## Занятые порты (кратко)'
ssh_run "$SUDO ss -tlnH 2>/dev/null | awk '{print \$4}' | sort -u || true"
