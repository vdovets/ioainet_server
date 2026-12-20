#!/usr/bin/env bash
# Применить изменённый infra/auth/configuration.yml к работающему Authelia (без пересоздания стека):
#   auth-prepare (бэкап + копирование конфига/сниппетов + validate-config) → restart контейнера authelia
#   через Portainer API → ожидание healthy → verify-core + verify-infra.
# Запуск: bash scripts/ioainet-authelia-apply-config.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s authelia-apply: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
umask 077

echo "[1/4] Копирование конфига/сниппетов и validate-config (ioainet-auth-prepare.sh)"
bash "$ROOT/scripts/ioainet-auth-prepare.sh"

[ -s "$PT_TOKEN_FILE" ] || { echo "Нет токена Portainer ($PT_TOKEN_FILE)" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
echo "[2/4] Restart authelia через Portainer API (endpoint 3)"
out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -X POST -H @- -w '\n%{http_code}' 'https://127.0.0.1:9443/api/endpoints/3/docker/containers/authelia/restart'")" || true
code="$(printf '%s' "$out" | tail -n1)"; body="$(printf '%s\n' "$out" | sed '$d')"
unset TOKEN
case "$code" in 204|200) echo "restart: HTTP $code";; *) echo "FAIL restart authelia: HTTP ${code:-нет} $(printf '%s' "$body" | head -c 200)" >&2; exit 1;; esac

echo "[3/4] Ожидание healthy (authelia, npm)"
for c in authelia npm; do
  a=0
  for i in $(seq 1 60); do
    st="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null" || echo none)"
    if [ "$st" = "healthy" ]; then a=$((a+1)); [ "$a" -ge 2 ] && { echo "$c: healthy"; break; }; else a=0; fi
    sleep 2
  done
  [ "$a" -ge 2 ] || { echo "FAIL: $c не стал healthy" >&2; exit 1; }
done

echo "[4/4] Проверки"
sleep 2
bash "$ROOT/scripts/ioainet-verify-core.sh"
bash "$ROOT/scripts/ioainet-verify-infra.sh"
journal "config applied: configuration.yml synced+validated, authelia restarted via Portainer API, healthy; verify-core + verify-infra OK"
echo "Готово: конфиг Authelia применён; core и infra проверены."
