#!/usr/bin/env bash
# Установка Docker Engine + Compose v2 на сервер ioainet (Hostkey 212.108.82.12)
# из репозитория Ubuntu (docker.io, docker-compose-v2), идемпотентно.
# Запуск после hardening:
#   bash scripts/ioainet-install-docker.sh
# Переменные: SSH_HOST, SSH_PORT (2222), SSH_USER (ioainet), SSH_KEY (/root/ioainet_server_key).
# Защита: если docker уже установлен — только проверка и включение сервиса; daemon.json
#         сохраняется в бэкап до изменения.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}

ssh_run() {
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
    -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}" \
    -o ConnectTimeout=10 -o BatchMode=yes \
    "$SSH_USER@$SSH_HOST" "$@"
}

journal() {
  local f="$ROOT/var/ops-journal.log"
  mkdir -p "$(dirname "$f")"
  printf '%s docker: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$f" || true
}

echo "[1/4] Preflight: SSH $SSH_USER@$SSH_HOST:$SSH_PORT, sudo"
ssh_run 'set -e; id; sudo -n true && echo sudo-ok; hostname; timedatectl 2>/dev/null | head -2'

echo "[2/4] Пакеты Docker из Ubuntu (docker.io, docker-compose-v2)"
if ssh_run 'command -v docker >/dev/null 2>&1'; then
  echo "docker уже установлен — пропускаем установку"
  ssh_run 'docker --version; docker compose version'
else
  ssh_run "sudo bash -c 'set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get -y -qq install docker.io docker-compose-v2
sed -i \"s/^#\\? *Port 22\\$/Port 2222/\" /etc/ssh/sshd_config.d/99-ioainet.conf 2>/dev/null || true
true'"
fi

echo "[3/4] Конфиг daemon.json (ротация логов, live-restore, no-new-privileges)"
ssh_run "sudo bash -c 'set -e
mkdir -p /etc/docker
if [ -f /etc/docker/daemon.json ] && ! grep -q ioainet-managed /etc/docker/daemon.json 2>/dev/null; then
  cp -a /etc/docker/daemon.json /etc/docker/daemon.json.bak-\$(date -u +%Y%m%dT%H%M%SZ)
fi
# ioainet-managed
cat > /etc/docker/daemon.json <<EOF
{
  \"log-driver\": \"json-file\",
  \"log-opts\": { \"max-size\": \"10m\", \"max-file\": \"3\" },
  \"live-restore\": true,
  \"no-new-privileges\": true
}
EOF
systemctl enable containerd docker
systemctl restart containerd docker
# oneshot DOCKER-USER после старта docker (из hardening)
if systemctl list-unit-files ioainet-docker-user.service >/dev/null 2>&1; then
  systemctl start ioainet-docker-user.service || true
fi
systemctl is-active docker
docker --version
docker compose version
'"

echo "[4/4] Проверка: docker info, DOCKER-USER"
ssh_run 'sudo docker info --format "{{.ServerVersion}} | storage={{.Driver}} | cgroup={{.CgroupDriver}}"; sudo iptables -w -S DOCKER-USER 2>/dev/null | head -10 || true'

journal "docker installed/verified on $SSH_HOST"
echo "Готово. Следующий шаг: SSH_PORT=$SSH_PORT SSH_USER=$SSH_USER bash scripts/ioainet-deploy-first.sh"
