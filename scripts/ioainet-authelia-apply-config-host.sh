#!/usr/bin/env bash
# Применить infra/auth/configuration.yml к Authelia НА САМОМ СЕРВЕРЕ (host-local, без SSH).
# Запуск на ioinet: sudo bash scripts/ioainet-authelia-apply-config-host.sh
# Контур: бэкап configuration.yml → запись в тот же inode (одиночный bind-mount!) →
# validate-config → restart authelia → wait healthy → проверки (health, значения в
# контейнере, dsh/core 302 → auth, auth 200). При провале validate/health — автооткат.
# Ручной откат: cp <backup>/configuration.yml в /opt/stacks/auth/configuration.yml
# (in-place, не mv) и docker restart authelia.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/infra/auth/configuration.yml"
DST="/opt/stacks/auth/configuration.yml"
AUTH_IMG="authelia/authelia:4.39.28@sha256:bd97cff4fcbf715b5ff1f9ae286afbe6033afce385302520b0368122d43a6f54"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/authelia-config-$TS"
journal() { mkdir -p "$ROOT/var"; printf '%s authelia-config-host: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }

[ "$(id -u)" -eq 0 ] || { echo "Нужен root: sudo bash $0" >&2; exit 1; }
[ -s "$SRC" ] && [ -s "$DST" ] || { echo "Нет $SRC или $DST" >&2; exit 1; }
umask 077
mkdir -p "$BK"
cp -p "$DST" "$BK/configuration.yml"
sha256sum "$DST" > "$BK/configuration.yml.sha256"
chmod 700 "$BK"; chmod 600 "$BK/configuration.yml" "$BK/configuration.yml.sha256"

wait_healthy() {
  local st
  for _ in $(seq 1 60); do
    st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' authelia 2>/dev/null || echo none)"
    [ "$st" = "healthy" ] && return 0
    sleep 2
  done
  return 1
}
restore() {
  echo "Откат: восстановление $BK/configuration.yml" >&2
  cat "$BK/configuration.yml" > "$DST"
  chmod 644 "$DST"
  docker restart authelia >/dev/null 2>&1 || true
  if wait_healthy; then echo "Откат выполнен: authelia healthy (старый конфиг)." >&2; else echo "ВНИМАНИЕ: authelia не healthy после отката!" >&2; fi
}

echo "[1/5] Запись конфига (in-place, чтобы сохранить inode bind-mount)"
if cmp -s "$SRC" "$DST"; then
  echo "Конфиг уже совпадает — перезапуск не нужен."
  journal "config already synced; no restart"
  exit 0
fi
cat "$SRC" > "$DST"
chmod 644 "$DST"

echo "[2/5] validate-config"
if ! docker run --rm --entrypoint /app/authelia \
  -e AUTHELIA_SESSION_SECRET_FILE=/config/secrets/session \
  -e AUTHELIA_STORAGE_ENCRYPTION_KEY_FILE=/config/secrets/storage \
  -v "$DST":/config/configuration.yml:ro \
  -v /opt/stacks/auth/users_database.yml:/config/users_database.yml:ro \
  -v /opt/stacks/auth/secrets:/config/secrets:ro \
  -v /opt/stacks/auth/data:/config/data \
  "$AUTH_IMG" validate-config --config /config/configuration.yml; then
  echo "validate-config не прошёл — откат." >&2
  restore
  exit 1
fi

echo "[3/5] Restart authelia + ожидание healthy"
docker restart authelia >/dev/null
if ! wait_healthy; then
  echo "authelia не стал healthy — откат." >&2
  restore
  exit 1
fi
echo "authelia: healthy"

echo "[4/5] Проверки конфига и маршрутов (NPM с 127.0.0.1)"
vals="$(docker exec authelia sh -c "grep -E '^  (inactivity|expiration|remember_me):' /config/configuration.yml" 2>/dev/null || true)"
echo "$vals"
printf '%s\n' "$vals" | grep -q "inactivity: '1h'" || { echo "FAIL: inactivity не 1h" >&2; restore; exit 1; }
printf '%s\n' "$vals" | grep -q "expiration: '12h'" || { echo "FAIL: expiration не 12h" >&2; restore; exit 1; }
health="$(docker exec authelia wget -qO- http://127.0.0.1:9091/api/health 2>/dev/null || true)"
printf '%s' "$health" | grep -q '"status":"OK"' || { echo "FAIL: health $health" >&2; restore; exit 1; }
for pair in "dsh.ioainet.io:302" "core.ioainet.io:302" "auth.ioainet.io:200"; do
  h="${pair%%:*}"; want="${pair##*:}"
  got="$(curl -sk -m 10 -o /dev/null -w '%{http_code}' --resolve "$h:443:127.0.0.1" "https://$h/" || echo ERR)"
  if [ "$got" = "$want" ]; then echo "OK   $h -> $got"; else echo "FAIL $h: $got (ожидалось $want)" >&2; restore; exit 1; fi
done

echo "[5/5] Готово"
journal "config applied: inactivity=1h expiration=12h remember_me=1M; backup=$BK; validate OK; authelia healthy; dsh/core 302→auth, auth 200"
echo "Готово: конфиг Authelia применён; бэкап $BK."
