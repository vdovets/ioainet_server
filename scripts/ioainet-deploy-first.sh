#!/usr/bin/env bash
# Первый bootstrap стеков ioainet на Hostkey (212.108.82.12): portainer → nginx (NPM) → portal.
# Запуск ТОЛЬКО после: SSH-доступа, снапшота «clean-01» у провайдера, hardening по плану.
#   SSH_KEY=/root/ioainet_server_key bash scripts/ioainet-deploy-first.sh
# Переменные: SSH_HOST, SSH_PORT, SSH_USER, SSH_KEY.
# Защита: если контейнеры portainer/npm/portal уже есть — скрипт отказывается работать (не первый запуск);
#         перед копированием делает tar-бэкап существующих /opt/stacks/<стек> в /opt/backups;
#         при ошибке поднимает только остановленные им стеки (rollback).
set -euo pipefail

SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-22}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
STACKS=(portainer nginx portal)

ssh_run() {
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
    -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}" \
    -o ConnectTimeout=10 -o BatchMode=yes \
    "$SSH_USER@$SSH_HOST" "$@"
}

SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true

echo "[1/5] Preflight: docker, compose, пользователь"
ssh_run 'id -u; hostname; command -v docker >/dev/null || { echo "docker: не установлен"; exit 2; }; docker compose version'

if ssh_run "$SUDO docker ps -a --format '{{.Names}}' | grep -qxE 'portainer|npm|portal'"; then
  echo "Контейнеры portainer/npm/portal уже существуют — это не первый запуск; используйте Portainer/UI." >&2
  exit 3
fi

echo "[2/5] Бэкап существующих /opt/stacks (если есть)"
ssh_run "$SUDO sh -c 'ts=\$(date -u +%Y%m%dT%H%M%SZ); mkdir -p /opt/backups; for s in portainer nginx portal; do [ -d /opt/stacks/\$s ] && tar -C /opt/stacks -czf /opt/backups/\$s-\$ts.tar.gz \$s && echo \"backup: /opt/backups/\$s-\$ts.tar.gz\"; done; true'"

echo "[3/5] Копирование рабочих копий infra/{portainer,nginx,portal} в /opt/stacks"
tar -C infra -czf - "${STACKS[@]}" | ssh_run "$SUDO sh -c 'mkdir -p /opt/stacks && tar -C /opt/stacks -xzf - && chmod -R a+rX /opt/stacks/portal/html && chmod 644 /opt/stacks/*/docker-compose.yml'"

echo "[4/5] Валидация compose на сервере"
for s in "${STACKS[@]}"; do
  ssh_run "$SUDO docker compose -f /opt/stacks/$s/docker-compose.yml config -q && echo \"config OK: $s\""
done

STARTED=()
rollback() {
  echo "Ошибка запуска — rollback остановленных стеков: ${STARTED[*]:-нет}" >&2
  for s in "${STARTED[@]}"; do
    ssh_run "$SUDO docker compose -f /opt/stacks/$s/docker-compose.yml down" || true
  done
}
trap rollback ERR

echo "[5/5] Запуск: portainer → nginx (NPM, создаёт сеть ioainet_net) → portal"
for s in "${STACKS[@]}"; do
  ssh_run "$SUDO docker compose -f /opt/stacks/$s/docker-compose.yml up -d"
  STARTED+=("$s")
  sleep 5
  ssh_run "$SUDO docker compose -f /opt/stacks/$s/docker-compose.yml ps"
done
trap - ERR

echo "Готово. Проверьте: healthcheck контейнеров, 127.0.0.1:9443/81, script scripts/ioainet-portscan.sh, затем настройте Portainer (admin/2FA/API-токен) и NPM (admin/2FA/LE, хост core)."
