#!/usr/bin/env bash
# 4.3+: e2e-проверка autoheal: временный контейнер с autoheal=true и падающим healthcheck должен быть перезапущен.
# Контейнер удаляется в конце (даже при ошибке). Запуск: bash scripts/ioainet-43-autoheal-test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
NAME="autoheal-selftest-$$"
echo "Создаю временный unhealthy-контейнер $NAME с меткой autoheal=true"
START="$(ssh_run "$SUDO docker logs --since 1s autoheal 2>/dev/null | wc -l" || echo 0)"
rc=0
ssh_run "$SUDO sh -s" "$NAME" <<'INNER' || rc=$?
set -eu
NAME="$1"
cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" --label autoheal=true \
  --health-cmd 'exit 1' --health-interval 2s --health-retries 1 --health-start-period 1s \
  --entrypoint sh willfarrell/autoheal@sha256:32c8af3a84e4fbdb71e6081d51725204aa357c53b0e2ef2c3b168ed79d34942e -c 'sleep 120' >/dev/null
# ждём unhealthy
for i in $(seq 1 20); do
  st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$NAME" 2>/dev/null || echo none)"
  [ "$st" = "unhealthy" ] && break
  sleep 1
done
[ "$st" = "unhealthy" ] || { echo "FAIL: тестовый контейнер не стал unhealthy ($st)" >&2; exit 1; }
before="$(docker inspect -f '{{.State.StartedAt}}' "$NAME")"
echo "test container unhealthy, StartedAt=$before; ждём autoheal (до 35с)"
ok=0
for i in $(seq 1 35); do
  after="$(docker inspect -f '{{.State.StartedAt}}' "$NAME" 2>/dev/null || echo "")"
  if [ -n "$after" ] && [ "$after" != "$before" ]; then ok=1; break; fi
  sleep 1
done
if [ "$ok" != "1" ]; then
  echo "FAIL: autoheal не перезапустил тестовый контейнер" >&2
  docker logs --tail 30 autoheal 2>&1 | tail -15 >&2 || true
  exit 1
fi
echo "OK: autoheal перезапустил $NAME (StartedAt изменился: $before -> $after)"
docker logs --since 2m autoheal 2>&1 | grep -F "$NAME" | tail -3 || true
INNER
if [ "$rc" != "0" ]; then echo "FAIL: autoheal e2e (rc=$rc)" >&2; exit 1; fi
echo "OK: autoheal e2e пройден; временный контейнер удалён"
journal() { mkdir -p "$ROOT/var"; printf '%s 43-autoheal-test: ok (temp unhealthy container restarted by autoheal; removed)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/var/ops-journal.log" || true; }
journal
