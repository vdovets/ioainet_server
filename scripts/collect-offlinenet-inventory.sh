#!/usr/bin/env bash
# Read-only снимок живого сервера offlinenet (stratum). Секреты не печатает.
# Запуск:
#   SSH_KEY=~/.ssh/id_ed25519_stratum KNOWN_HOSTS=~/.ssh/known_hosts \
#     bash scripts/collect-offlinenet-inventory.sh > docs/snapshots/offlinenet-YYYY-MM-DD.md
# Переменные: SSH_HOST (82.23.177.216), SSH_PORT (2222), SSH_USER (agent).
# Требуется: ssh по ключу и sudo без пароля для пользователя SSH_USER.
set -euo pipefail

SSH_HOST=${SSH_HOST:-82.23.177.216}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-agent}
SSH_KEY=${SSH_KEY:-$HOME/.ssh/id_ed25519_stratum}
KNOWN_HOSTS=${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}

ssh_base() {
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
    -o UserKnownHostsFile="$KNOWN_HOSTS" -o ConnectTimeout=10 -o BatchMode=yes \
    "$SSH_USER@$SSH_HOST" "$@"
}

echo "# Снимок живого сервера offlinenet.io"
echo
echo "Дата снимка (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "Хост: \`$SSH_HOST:$SSH_PORT\`, пользователь: \`$SSH_USER\`"
echo
echo "> Скрипт только читает: контейнеры, сети, монтирования, порты, таймеры. Секреты и env не выводятся."
echo

echo "## Сервер"
echo '```'
ssh_base 'hostnamectl 2>/dev/null | sed -n "1,12p" | grep -viE "machine id|boot id"; nproc; free -h | head -2; df -h / | tail -1' | sed 's/^/  /'
echo '```'
echo

echo "## Контейнеры (docker ps)"
echo '```'
ssh_base 'sudo -n docker ps --format "{{.Names}}|{{.Image}}|{{.Status}}|{{.Ports}}"' | sed 's/^/  /'
echo '```'
echo

echo "## Сети и тома Docker"
echo '```'
ssh_base 'sudo -n docker network ls --format "{{.Name}}|{{.Driver}}"; echo ---; sudo -n docker volume ls --format "{{.Name}}"' | sed 's/^/  /'
echo '```'
echo

echo "## Монтирования и сети контейнеров (источник -> назначение)"
echo '```'
ssh_base 'sudo -n docker ps -q | xargs sudo -n docker inspect --format "{{.Name}}|{{index .Config.Labels \"com.docker.compose.project\"}}|net={{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}} {{end}}|{{range .Mounts}}{{.Type}}:{{.Source}}->{{.Destination}} {{end}}" | sed "s#/opt/stacks/##g; s#/var/lib/docker/volumes/##g" | sort' | sed 's/^/  /'
echo '```'
echo

echo "## Слушающие порты"
echo '```'
ssh_base 'sudo -n ss -ltnH | awk "{print \$4}" | sort -u' | sed 's/^/  /'
echo '```'
echo

echo "## UFW"
echo '```'
ssh_base 'sudo -n ufw status' | sed 's/^/  /'
echo '```'
echo

echo "## Docker daemon.json"
echo '```json'
ssh_base 'sudo -n cat /etc/docker/daemon.json' | sed 's/^/  /'
echo '```'
echo

echo "## systemd-таймеры"
echo '```'
ssh_base 'systemctl list-timers --all --no-pager --no-legend | awk "{print \$NF}" | sort' | sed 's/^/  /'
echo '```'
echo

echo "## Каталоги стеков"
echo '```'
ssh_base 'sudo -n du -sh /opt/stacks/* 2>/dev/null | sort -h' | sed 's/^/  /'
echo '```'
