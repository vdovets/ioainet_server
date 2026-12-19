#!/usr/bin/env bash
# Bootstrap ТОЛЬКО Portainer на ioainet после точки 0.
# ВАЖНО: НЕ создаёт администратора и НЕ создаёт API-токен — регистрация за владельцем.
# Запуск: SSH_PORT=2222 SSH_USER=ioainet KNOWN_HOSTS=/root/ioainet_io/var/known_hosts \
#         bash scripts/ioainet-bootstrap-portainer.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}

ssh_run() {
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
    -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" \
    -o ConnectTimeout=10 -o BatchMode=yes \
    "$SSH_USER@$SSH_HOST" "$@"
}

SUDO=""
ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true

journal() {
  local f="$ROOT/var/ops-journal.log"
  mkdir -p "$(dirname "$f")"
  printf '%s bootstrap-portainer: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$f" || true
}

echo "[1/5] Preflight: SSH, docker, compose"
ssh_run 'id -u; hostname; command -v docker >/dev/null || { echo "docker: не установлен"; exit 2; }; docker compose version'

if ssh_run "$SUDO docker ps -a --format '{{.Names}}' | grep -qx portainer"; then
  echo "portainer уже существует — это не первый запуск; выход." >&2
  exit 3
fi
if ssh_run "$SUDO docker volume ls --format '{{.Name}}' | grep -qx portainer_data"; then
  echo "том portainer_data уже существует (не точка 0); выход." >&2
  exit 3
fi

echo "[2/5] Копирование infra/portainer → /opt/stacks/portainer"
tar -C "$ROOT/infra" -czf - portainer | ssh_run "$SUDO sh -c 'mkdir -p /opt/stacks && tar -C /opt/stacks -xzf - && chmod 644 /opt/stacks/portainer/docker-compose.yml'"

echo "[3/5] Валидация compose"
ssh_run "$SUDO docker compose -f /opt/stacks/portainer/docker-compose.yml config -q && echo 'config OK'"

echo "[4/5] Запуск Portainer"
ssh_run "$SUDO docker compose -f /opt/stacks/portainer/docker-compose.yml up -d"

echo "[5/5] Ожидание healthy и loopback https://127.0.0.1:9443"
ok=0
for i in $(seq 1 30); do
  st=$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' portainer 2>/dev/null || echo unknown")
  code=$(ssh_run "curl -sk -m 5 -o /dev/null -w '%{http_code}' https://127.0.0.1:9443/api/system/status" || true)
  echo "attempt $i: health=$st http=$code"
  if [ "$st" = "healthy" ] && [ "$code" = "200" ]; then ok=1; break; fi
  sleep 5
done
if [ "$ok" != "1" ]; then
  echo "Portainer не стал healthy/200 — проверьте docker logs portainer" >&2
  ssh_run "$SUDO docker ps -a --filter name=portainer --format '{{.Names}} {{.Status}}'" || true
  exit 1
fi

ssh_run "$SUDO docker ps --filter name=portainer --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"
journal "bootstrap portainer done (no admin created)"
echo "Готово: Portainer поднят, администратор НЕ создан."
echo "Владельцу: открыть https://127.0.0.1:9443 через тоннель и зарегистрироваться; затем создать API-токен и передать агенту."
