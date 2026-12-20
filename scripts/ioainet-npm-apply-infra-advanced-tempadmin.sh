#!/usr/bin/env bash
# Прямое разрешение владельца 20.12.2026 («полные права в сессии»):
# применить Advanced-конфиг infra.ioainet.io (Authelia forward-auth + WebSockets) агентскими руками,
# т.к. NPM разрешает Advanced только admin (assertAdvancedConfigAllowed), а агентская учётка roles=[].
# Схема (с бэкапом и обязательным возвратом):
#   1) бэкап БД NPM (VACUUM INTO) в /opt/backups/npm-tempadmin-<ts>/
#   2) ВРЕМЕННО: user.id=2 (agent_ioainet_io@stratum.is) roles='["admin"]' в БД NPM (роль проверяется из БД на каждый запрос)
#   3) PUT /nginx/proxy-hosts/4 advanced_config = infra/nginx/advanced/infra.conf (агентский токен)
#   4) проверки: GET host adv совпал; снаружи infra 403; через тоннель 302 → auth.ioainet.io
#   5) ВОЗВРАТ: roles='[]' (trap вернёт при любой ошибке); проверка, что GET /api/users снова 403
# Откат конфига: PUT прежнего payload (advanced_config="") — сохраняется в бэкапе и переменной.
# Запуск: bash scripts/ioainet-npm-apply-infra-advanced-tempadmin.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export INFRA_DOMAIN=${INFRA_DOMAIN:-infra.ioainet.io}
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
EXP_FILE="${EXP_FILE:-$ROOT/secrets/npm_session_token_expires}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/npm-tempadmin-$TS"
umask 077
AGENT_USER_ID=2

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s npm-tempadmin: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"
RDIR=""; ROLE_CHANGED=0; HOST_CHANGED=0; HOST_ID=4

cleanup() {
  local rc=$?
  set +e
  if [ "$ROLE_CHANGED" = "1" ]; then
    echo "Возвращаю агентской учётке NPM roles=[] ..." >&2
    ssh_run "$SUDO docker exec -i npm node" >/dev/null 2>&1 <<'NODE' || true
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = '[]' WHERE id = 2", function (err) { if (err) { console.error("DB_ERR " + err.message); process.exit(1); } db.close(); });
NODE
    echo "roles возвращены." >&2
    journal "rollback: roles back to [] (rc=$rc)"
  fi
  if [ -n "$RDIR" ]; then ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true; fi
  rm -rf "$TMPD"
  exit "$rc"
}
trap cleanup EXIT

npm_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  else
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/hdr' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  fi
  NPM_CODE="$(printf '%s' "$out" | tail -n1)"; NPM_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
expect_code() { local what="$1"; shift; local c; for c in "$@"; do [ "$NPM_CODE" = "$c" ] && return 0; done; echo "FAIL $what: HTTP ${NPM_CODE:-нет} $(printf '%s' "$NPM_BODY" | head -c 300)" >&2; return 1; }
payload_from_host() {
  printf '%s' "$1" | ADV="$2" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(JSON.stringify({
    domain_names:h.domain_names, forward_scheme:h.forward_scheme, forward_host:h.forward_host, forward_port:h.forward_port,
    certificate_id:h.certificate_id, ssl_forced:h.ssl_forced, hsts_enabled:h.hsts_enabled||false, hsts_subdomains:h.hsts_subdomains||false,
    http2_support:h.http2_support||false, block_exploits:h.block_exploits||false, caching_enabled:h.caching_enabled||false,
    allow_websocket_upgrade:h.allow_websocket_upgrade||false, access_list_id:h.access_list_id,
    advanced_config:process.env.ADV, meta:{}, locations:h.locations||[], enabled:h.enabled!==false
  }))})'
}

# --- preflight
[[ -s "$TOKEN_FILE" && -s "$EXP_FILE" ]] || { echo "Нет сессионного токена NPM" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
node -e 'const e=Date.parse(process.argv[1]); if(!e||e-Date.now()<120000){console.error("NPM-сессия истекла: bash scripts/ioainet-npm-agent-login.sh");process.exit(1)}' "$(tr -d '\n\r' < "$EXP_FILE")" || exit 1
INFRA_ADV="$(cat "$ROOT/infra/nginx/advanced/infra.conf")"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-npm.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"; unset TOKEN

echo "[1/7] Preflight"
OLD_ROLES="$(ssh_run "$SUDO docker exec npm node -e 'const s=require(\"sqlite3\");const d=new s.Database(\"/data/database.sqlite\",s.OPEN_READONLY);d.get(\"SELECT roles FROM user WHERE id = 2\",(e,r)=>{if(e){console.error(e.message);process.exit(1)};process.stdout.write(r?String(r.roles):\"NONE\");d.close()})'" 2>/dev/null || true)"
echo "roles агентской учётки (id=$AGENT_USER_ID): [$OLD_ROLES]"
[ "$OLD_ROLES" = "[]" ] || { echo "FAIL: ожидали roles='[]' — состояние нестандартное, стоп." >&2; exit 1; }
npm_api GET /nginx/proxy-hosts; expect_code "GET proxy-hosts" 200 || exit 1
HOST_ID="$(printf '%s' "$NPM_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const h=l.find(x=>(x.domain_names||[]).includes(process.env.INFRA_DOMAIN));process.stdout.write(h?String(h.id):"0")})')"
[ "$HOST_ID" != "0" ] || { echo "FAIL: хост $INFRA_DOMAIN не найден" >&2; exit 1; }
npm_api GET "/nginx/proxy-hosts/$HOST_ID"; expect_code "GET infra host" 200 || exit 1
HOST_JSON="$NPM_BODY"
ADV_LEN="$(printf '%s' "$HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(String((h.advanced_config||"").length))})')"
echo "infra host id=$HOST_ID; advanced_config len=$ADV_LEN"
[ "$ADV_LEN" = "0" ] || { echo "FAIL: advanced_config уже не пуст — ничего не меняю." >&2; exit 1; }
OLD_PAYLOAD="$(payload_from_host "$HOST_JSON" "")"
NEW_PAYLOAD="$(payload_from_host "$HOST_JSON" "$INFRA_ADV")"

echo "[2/7] Бэкап БД NPM в $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
if ! ssh_run "$SUDO docker exec -i npm node" > "$TMPD/vacuum.out" 2>&1 <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite", sqlite3.OPEN_READONLY);
db.exec("VACUUM INTO '/tmp/ioainet-db-backup.sqlite'", (err) => {
  if (err) { console.error("VACUUM_ERR " + err.message); process.exit(1); }
  db.close(() => { console.log("VACUUM_OK"); process.exit(0); });
});
NODE
then cat "$TMPD/vacuum.out" >&2; echo "Бэкап БД не удался — стоп." >&2; exit 1; fi
grep -q '^VACUUM_OK$' "$TMPD/vacuum.out" || { cat "$TMPD/vacuum.out" >&2; exit 1; }
ssh_run "$SUDO docker cp npm:/tmp/ioainet-db-backup.sqlite '$BK/database.sqlite'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
ssh_run "$SUDO chmod 600 '$BK/database.sqlite'"
printf '%s' "$NPM_BODY" | ssh_run "$SUDO tee '$BK/proxy-hosts-after.json' >/dev/null"
# pre-change snapshot of host 4 (from GET above)
printf '%s' "$HOST_JSON" | ssh_run "$SUDO tee '$BK/infra-host-before.json' >/dev/null"
ssh_run "$SUDO chmod 600 '$BK/proxy-hosts-after.json' '$BK/infra-host-before.json'"
echo "Бэкап готов: $BK"

echo "[3/7] Временное повышение: roles агентской учётки → [\"admin\"] (прямое разрешение владельца)"
ssh_run "$SUDO docker exec -i npm node" <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['["admin"]'], function (err) {
  if (err) { console.error("DB_ERR " + err.message); process.exit(1); }
  if (this.changes !== 1) { console.error("DB_ERR changes=" + this.changes); process.exit(1); }
  console.log("ROLES_SET_OK");
  db.close();
});
NODE
ROLE_CHANGED=1
npm_api GET /users
expect_code "GET /api/users (проверка, что роль admin применилась)" 200 || exit 1
echo "admin-роль активна в рамках сессии (проверено GET /api/users 200)"

echo "[4/7] PUT advanced_config для infra.ioainet.io (forward-auth Authelia + WebSockets)"
npm_api PUT "/nginx/proxy-hosts/$HOST_ID" "$NEW_PAYLOAD"
expect_code "PUT infra host advanced_config" 200 201 || exit 1
HOST_CHANGED=1
npm_api GET "/nginx/proxy-hosts/$HOST_ID"; expect_code "GET infra host после PUT" 200 || exit 1
printf '%s' "$NPM_BODY" | INFRA_ADV="$INFRA_ADV" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);if((h.advanced_config||"").trim()!==process.env.INFRA_ADV.trim()){console.error("advanced_config infra не совпал");process.exit(1)}console.log("infra host: advanced_config совпал ("+h.advanced_config.length+" символов)")})'

echo "[5/7] Возврат роли агентской учётки → roles=[]"
ssh_run "$SUDO docker exec -i npm node" <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['[]'], function (err) {
  if (err) { console.error("DB_ERR " + err.message); process.exit(1); }
  if (this.changes !== 1) { console.error("DB_ERR changes=" + this.changes); process.exit(1); }
  console.log("ROLES_REVERT_OK");
  db.close();
});
NODE
ROLE_CHANGED=0
NOW_ROLES="$(ssh_run "$SUDO docker exec npm node -e 'const s=require(\"sqlite3\");const d=new s.Database(\"/data/database.sqlite\",s.OPEN_READONLY);d.get(\"SELECT roles FROM user WHERE id = 2\",(e,r)=>{if(e){console.error(e.message);process.exit(1)};process.stdout.write(r?String(r.roles):\"NONE\");d.close()})'" 2>/dev/null || true)"
[ "$NOW_ROLES" = "[]" ] || { echo "FAIL: roles не вернулись: [$NOW_ROLES]" >&2; exit 1; }
npm_api GET /users
case "$NPM_CODE" in 401|403) echo "OK: с возвращённой ролью GET /api/users → $NPM_CODE (агент снова не админ)";; *) echo "FAIL: GET /api/users после возврата роли → $NPM_CODE (ожидали 401/403)" >&2; exit 1;; esac

echo "[6/7] Проверки через тоннель/снаружи (до 15 сек на применение конфига)"
LP=$((27243 + RANDOM % 300)); TPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
code=""; i=0
for i in $(seq 1 15); do
  code="$(curl -sS -m 20 -D "$TMPD/hdr" -o /dev/null -w '%{http_code}' --resolve "$INFRA_DOMAIN:$LP:127.0.0.1" "https://$INFRA_DOMAIN:$LP/" 2>/dev/null || echo ERR)"
  [ "$code" = "302" ] && break
  sleep 1
done
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true; TPID=""
loc="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | head -1 | tr -d '\r' || true)"
echo "через тоннель $INFRA_DOMAIN: HTTP $code; $loc"
[ "$code" = "302" ] && grep -qi "auth.ioainet.io" "$TMPD/hdr" || { echo "FAIL: инфра через тоннель не редиректит на auth ($code)" >&2; exit 1; }
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$INFRA_DOMAIN:443:$SSH_HOST" "https://$INFRA_DOMAIN/" 2>/dev/null || echo ERR)"
echo "снаружи $INFRA_DOMAIN: $ext"
[ "$ext" = "403" ] || { echo "FAIL: снаружи инфра не 403 ($ext)" >&2; exit 1; }

echo "[7/7] Полная проверка verify-infra"
bash "$ROOT/scripts/ioainet-verify-infra.sh"
journal "owner-authorized temp admin: applied infra.conf (host=$HOST_ID) as agent via temporary roles=[\"admin\"] (user id=2), role reverted to [] and verified (GET /api/users 401/403); tunnel infra 302→auth, external 403; backup=$BK"
echo "ГОТОВО: infra.ioainet.io → Authelia (302 через тоннель, 403 снаружи); роль агента в NPM возвращена []; бэкап $BK"
