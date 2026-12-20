#!/usr/bin/env bash
# 3.1.3: Бэкап Authelia (SQLite online-backup, storage key, session secret, config/users, уведомления)
# и restore-drill в отдельный каталог:
#   1) бэкап /opt/stacks/auth → /opt/backups/authelia-<TS> (700/600) + манифест sha256;
#   2) проверка целостности бэкапа БД (PRAGMA integrity_check, наличие TOTP);
#   3) восстановление в отдельный каталог + validate-config + проверка storage encryption key;
#   4) временный контейнер Authelia без сети и портов: /api/health + /api/firstfactor
#      с заведомо неверным паролем (полный вход пароль+TOTP — только владелец);
#   5) проверка, что production не затронут: authelia healthy + verify-core + verify-infra.
# Ничего в production не меняется; бэкап остаётся на сервере. Секреты не печатаются.
# Запуск: bash scripts/ioainet-authelia-backup-drill.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
AUTH_STACK_NAME=${AUTH_STACK_NAME:-auth}
AUTH_CONTAINER=${AUTH_CONTAINER:-authelia}
AUTH_IMG="authelia/authelia:4.39.28@sha256:bd97cff4fcbf715b5ff1f9ae286afbe6033afce385302520b0368122d43a6f54"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/authelia-$TS"
DRILL="/tmp/ioainet-authelia-drill-$TS"
DRILL_CONTAINER="ioainet-authelia-drill-$TS"
TMPD="$(mktemp -d)"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s authelia-backup: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true

API_CODE=""; API_BODY=""
api_raw() { # api_raw <method> <path> → API_CODE, API_BODY (токен через stdin на сервере)
  local method="$1" path="$2" out=""
  out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}

cleanup() {
  ssh_run "$SUDO docker rm -f '$DRILL_CONTAINER' >/dev/null 2>&1" || true
  ssh_run "$SUDO rm -rf '$DRILL' >/dev/null 2>&1" || true
  rm -rf "$TMPD" || true
}
trap cleanup EXIT

echo "[1/6] Preflight: файлы Authelia на сервере"
for f in /opt/stacks/auth/data/db.sqlite3 /opt/stacks/auth/secrets/storage /opt/stacks/auth/secrets/session \
         /opt/stacks/auth/configuration.yml /opt/stacks/auth/users_database.yml; do
  ssh_run "$SUDO test -s '$f'" || { echo "нет/пуст $f — стоп." >&2; exit 1; }
done
ssh_run "$SUDO test ! -e '$BK'" || { echo "каталог бэкапа уже существует: $BK — стоп." >&2; exit 1; }
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK/secrets\"; chmod 700 \"$BK\" \"$BK/secrets\"'"

echo "[2/6] Бэкап Authelia → $BK (БД — online-backup SQLite; секреты/конфиг — копии 600)"
ssh_run "$SUDO python3 - '$BK/db.sqlite3'" <<'PY'
import os, sqlite3, sys
dst = sys.argv[1]
tmp = dst + ".tmp"
src = sqlite3.connect("file:/opt/stacks/auth/data/db.sqlite3?mode=ro", uri=True, timeout=30)
out = sqlite3.connect(tmp)
with out:
    src.backup(out)
out.close()
src.close()
os.replace(tmp, dst)
os.chmod(dst, 0o600)
PY
ssh_run "$SUDO sh -c 'umask 077
  cp -p /opt/stacks/auth/configuration.yml \"$BK/configuration.yml\"
  cp -p /opt/stacks/auth/users_database.yml \"$BK/users_database.yml\"
  if [ -f /opt/stacks/auth/data/notification.txt ]; then cp -p /opt/stacks/auth/data/notification.txt \"$BK/notification.txt\"; fi
  cp -p /opt/stacks/auth/secrets/session \"$BK/secrets/session\"
  cp -p /opt/stacks/auth/secrets/storage \"$BK/secrets/storage\"
  find \"$BK\" -type f -exec chmod 600 {} +
  chmod 700 \"$BK\" \"$BK/secrets\"'"

# Стек auth из Portainer (источник истины compose) — если токен жив; иначе предупреждение.
if [ -s "$PT_TOKEN_FILE" ]; then
  TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
  api_raw GET /stacks
  if [ "$API_CODE" = "200" ]; then
    AUTH_STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const x=l.find(y=>y.Name===process.argv[1]);if(!x)process.exit(0);process.stdout.write(String(x.Id))})' "$AUTH_STACK_NAME" 2>/dev/null || true)"
    if [ -n "$AUTH_STACK_ID" ]; then
      api_raw GET "/stacks/$AUTH_STACK_ID/file"
      if [ "$API_CODE" = "200" ]; then
        printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);process.stdout.write(d.StackFileContent||"")})' > "$TMPD/stack-file.yml" 2>/dev/null || true
        if [ -s "$TMPD/stack-file.yml" ]; then
          ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stack-file.yml\"; chmod 600 \"$BK/stack-file.yml\"'" < "$TMPD/stack-file.yml"
          echo "stack-file auth id=$AUTH_STACK_ID сохранён"
        fi
      else
        echo "WARN: stack-file auth: HTTP ${API_CODE:-нет}" >&2
      fi
    else
      echo "WARN: стек $AUTH_STACK_NAME не найден в Portainer" >&2
    fi
  else
    echo "WARN: GET /stacks: HTTP ${API_CODE:-нет}" >&2
  fi
  unset TOKEN
else
  echo "WARN: нет $PT_TOKEN_FILE — stack-file в бэкап не включён" >&2
fi

echo "[3/6] Манифест sha256 и целостность БД резервной копии"
ssh_run "$SUDO sh -c 'cd \"$BK\" && find . -type f ! -name manifest.sha256 -print0 | sort -z | xargs -0 sha256sum > manifest.sha256 && chmod 600 manifest.sha256 && sha256sum -c manifest.sha256 >/dev/null'"
ssh_run "$SUDO sh -c 'test -s \"$BK/secrets/storage\" && test -s \"$BK/secrets/session\" && test -s \"$BK/db.sqlite3\"'"
INTEGRITY="$(ssh_run "$SUDO python3 - '$BK/db.sqlite3'" <<'PY'
import sqlite3, sys
c = sqlite3.connect("file:" + sys.argv[1] + "?mode=ro", uri=True)
ic = c.execute("pragma integrity_check").fetchone()[0]
def cnt(t):
    try:
        return c.execute("select count(*) from " + t).fetchone()[0]
    except Exception:
        return "n/a"
print("integrity=%s totp=%s migrations=%s" % (ic, cnt("totp_configurations"), cnt("migrations")))
PY
)"
echo "БД резервной копии: $INTEGRITY"
case "$INTEGRITY" in integrity=ok*) ;; *) echo "integrity_check не ok — стоп." >&2; exit 1;; esac
ssh_run "$SUDO du -sh '$BK'"

echo "[4/6] Restore-drill в $DRILL: validate-config + сверка storage encryption key"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$DRILL/data\" \"$DRILL/secrets\"; chmod 700 \"$DRILL\" \"$DRILL/data\" \"$DRILL/secrets\"
  cp -p \"$BK/db.sqlite3\" \"$DRILL/data/db.sqlite3\"
  if [ -f \"$BK/notification.txt\" ]; then cp -p \"$BK/notification.txt\" \"$DRILL/data/notification.txt\"; fi
  cp -p \"$BK/configuration.yml\" \"$DRILL/configuration.yml\"
  cp -p \"$BK/users_database.yml\" \"$DRILL/users_database.yml\"
  cp -p \"$BK/secrets/session\" \"$DRILL/secrets/session\"
  cp -p \"$BK/secrets/storage\" \"$DRILL/secrets/storage\"
  chmod 600 \"$DRILL/data/db.sqlite3\" \"$DRILL/configuration.yml\" \"$DRILL/users_database.yml\" \"$DRILL/secrets/session\" \"$DRILL/secrets/storage\"'"
cat > "$TMPD/probe.sh" <<'SH'
#!/bin/sh
# Проверка API входа восстановленного экземпляра: заведомо неверный пароль → ожидаем 4xx.
u=$(sed -nE 's/^  ([A-Za-z0-9._-]+):$/\1/p' /config/users_database.yml | head -1)
wget -S -O /dev/null --header='Content-Type: application/json' \
  --post-data="{\"username\":\"$u\",\"password\":\"ioainet-drill-invalid\"}" \
  http://127.0.0.1:9091/api/firstfactor 2>&1 | sed -n 's/^  HTTP\/1.1 \([0-9][0-9][0-9]\).*/\1/p' | head -1
SH
ssh_run "$SUDO sh -c 'umask 077; cat > \"$DRILL/probe.sh\"; chmod 600 \"$DRILL/probe.sh\"'" < "$TMPD/probe.sh"

if ! ssh_run "$SUDO docker run --rm --network none --entrypoint /app/authelia \
  -e AUTHELIA_SESSION_SECRET_FILE=/config/secrets/session \
  -e AUTHELIA_STORAGE_ENCRYPTION_KEY_FILE=/config/secrets/storage \
  -v '$DRILL/configuration.yml:/config/configuration.yml:ro' \
  -v '$DRILL/users_database.yml:/config/users_database.yml:ro' \
  -v '$DRILL/secrets:/config/secrets:ro' \
  -v '$DRILL/data:/config/data' \
  '$AUTH_IMG' validate-config --config /config/configuration.yml" > "$TMPD/val.out" 2>&1; then
  tail -5 "$TMPD/val.out" >&2; echo "validate-config восстановленного конфига FAIL" >&2; exit 1
fi
echo "validate-config восстановленного конфига: OK"

if ! ssh_run "$SUDO docker run --rm --network none --entrypoint /app/authelia \
  -e AUTHELIA_SESSION_SECRET_FILE=/config/secrets/session \
  -e AUTHELIA_STORAGE_ENCRYPTION_KEY_FILE=/config/secrets/storage \
  -v '$DRILL/configuration.yml:/config/configuration.yml:ro' \
  -v '$DRILL/users_database.yml:/config/users_database.yml:ro' \
  -v '$DRILL/secrets:/config/secrets:ro' \
  -v '$DRILL/data:/config/data' \
  '$AUTH_IMG' storage encryption check --config /config/configuration.yml" > "$TMPD/enc.out" 2>&1; then
  tail -5 "$TMPD/enc.out" >&2; echo "storage encryption check восстановленной БД FAIL" >&2; exit 1
fi
if grep -q 'SUCCESS' "$TMPD/enc.out"; then
  echo "storage encryption key восстановленной БД: SUCCESS"
else
  tail -5 "$TMPD/enc.out" >&2; echo "storage encryption check: нет SUCCESS" >&2; exit 1
fi

echo "[5/6] Восстановленный экземпляр Authelia (--network none, без портов): health + firstfactor"
ssh_run "$SUDO docker run -d --name '$DRILL_CONTAINER' --network none \
  -e TZ=Europe/Moscow \
  -e AUTHELIA_SESSION_SECRET_FILE=/config/secrets/session \
  -e AUTHELIA_STORAGE_ENCRYPTION_KEY_FILE=/config/secrets/storage \
  -v '$DRILL/configuration.yml:/config/configuration.yml:ro' \
  -v '$DRILL/users_database.yml:/config/users_database.yml:ro' \
  -v '$DRILL/secrets:/config/secrets' \
  -v '$DRILL/data:/config/data' \
  -v '$DRILL/probe.sh:/tmp/probe.sh:ro' \
  '$AUTH_IMG' >/dev/null"

HEALTH=""
for i in $(seq 1 30); do
  HEALTH="$(ssh_run "$SUDO docker exec '$DRILL_CONTAINER' wget -q -O - http://127.0.0.1:9091/api/health 2>/dev/null" | tr -d '\r\n' || true)"
  printf '%s' "$HEALTH" | grep -Eq '"status":"OK"|^OK$' && break
  sleep 2
done
if ! printf '%s' "$HEALTH" | grep -Eq '"status":"OK"|^OK$'; then
  echo "health восстановленного экземпляра: [${HEALTH:-нет}] — FAIL" >&2
  ssh_run "$SUDO docker logs --tail 10 '$DRILL_CONTAINER' 2>&1" >&2 || true
  exit 1
fi
echo "health восстановленного экземпляра: OK"

FF_CODE="$(ssh_run "$SUDO docker exec '$DRILL_CONTAINER' sh /tmp/probe.sh 2>/dev/null" | tr -d '\r\n' || true)"
case "$FF_CODE" in
  400|401|403) echo "firstfactor восстановленного экземпляра (неверный пароль): HTTP $FF_CODE — API входа отвечает" ;;
  *) echo "firstfactor восстановленного экземпляра: неожиданный ответ [${FF_CODE:-нет}]" >&2; exit 1 ;;
esac

PROD_HEALTH="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$AUTH_CONTAINER' 2>/dev/null" || echo none)"
[ "$PROD_HEALTH" = "healthy" ] || { echo "production $AUTH_CONTAINER: $PROD_HEALTH — FAIL" >&2; exit 1; }
echo "production $AUTH_CONTAINER: healthy (не тронут)"

echo "[6/6] Проверки production (verify-core, verify-infra)"
bash "$ROOT/scripts/ioainet-verify-core.sh"
bash "$ROOT/scripts/ioainet-verify-infra.sh"

journal "backup OK: $BK (sqlite online backup + storage key + session secret + config/users + notification, manifest sha256; $INTEGRITY); restore-drill OK: encryption SUCCESS, temp container health OK, firstfactor HTTP $FF_CODE; production authelia healthy; verify-core+verify-infra OK"
echo "Готово: бэкап $BK; restore-drill OK (integrity ok, encryption SUCCESS, health OK, firstfactor HTTP $FF_CODE); production не тронут."
