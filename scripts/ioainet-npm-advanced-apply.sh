#!/usr/bin/env bash
# УНИВЕРСАЛЬНЫЙ: применить/обновить Advanced-конфиг для любого NPM-хоста через временную роль
# admin агентской учётки NPM. Запуск:
#   DSH_DOMAIN=foo.ioainet.io ADV_FILE=infra/nginx/advanced/web-sso.conf [VERIFY_CMD=scripts/ioainet-verify-dsh.sh] \
#     bash scripts/ioainet-npm-advanced-apply.sh
# Нужна активная сессия агента NPM: bash scripts/ioainet-npm-agent-login.sh
# Бэкап БД NPM → PUT → проверки (302 через тоннель на auth.ioainet.io, снаружи 403) → возврат roles=[] → verify.
# При любой ошибке до подтверждения конфига — откат advanced_config в "" и возврат роли.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export DSH_DOMAIN=${DSH_DOMAIN:?set DSH_DOMAIN}
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
EXP_FILE="${EXP_FILE:-$ROOT/secrets/npm_session_token_expires}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/npm-tempadmin-$TS"
AGENT_USER_ID=2
TMPD="$(mktemp -d)"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s npm-tempadmin-dsh: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
RDIR=""; HOST_ID=""; NPM_CODE=""; NPM_BODY=""; OLD_PAYLOAD=""; ROLE_CHANGED=0; HOST_CHANGED=0

npm_api() { # npm_api <method> <path> [payload]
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
revert_roles() {
  ssh_run "$SUDO docker exec -i npm node" >/dev/null 2>&1 <<'NODE' || true
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['[]'], function (err) { if (err) process.exit(1); db.close(); });
NODE
}
cleanup() {
  local rc=$?
  set +e
  if [ "$HOST_CHANGED" = "1" ] && [ -n "$OLD_PAYLOAD" ]; then
    echo "ОТКАТ: возвращаю advanced_config dsh в пустое значение (рабочее состояние до forward-auth)..." >&2
    npm_api PUT "/nginx/proxy-hosts/$HOST_ID" "$OLD_PAYLOAD"
    echo "ОТКАТ хоста: HTTP ${NPM_CODE:-нет}" >&2
    journal "rollback: host $HOST_ID advanced_config cleared (HTTP ${NPM_CODE:-нет})"
  fi
  if [ "$ROLE_CHANGED" = "1" ]; then
    echo "Возвращаю роли агентской учётки NPM → [] ..." >&2
    revert_roles
    journal "rollback: roles back to [] (rc=$rc)"
  fi
  if [ -n "$RDIR" ]; then ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true; fi
  rm -rf "$TMPD"
  exit "$rc"
}
trap cleanup EXIT

[[ -s "$TOKEN_FILE" && -s "$EXP_FILE" ]] || { echo "Нет сессионного токена NPM (bash scripts/ioainet-npm-agent-login.sh)" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
node -e 'const e=Date.parse(process.argv[1]); if(!e||e-Date.now()<120000){console.error("NPM-сессия истекла: bash scripts/ioainet-npm-agent-login.sh");process.exit(1)}' "$(tr -d '\n\r' < "$EXP_FILE")" || exit 1
DSH_ADV="$(cat "${ADV_FILE:?set ADV_FILE}")"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-npm.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"; unset TOKEN

echo "[1/7] Preflight: роль агента, хост $DSH_DOMAIN"
OLD_ROLES="$(ssh_run "$SUDO docker exec npm node -e 'const s=require(\"sqlite3\");const d=new s.Database(\"/data/database.sqlite\",s.OPEN_READONLY);d.get(\"SELECT roles FROM user WHERE id = 2\",(e,r)=>{if(e){console.error(e.message);process.exit(1)};process.stdout.write(r?String(r.roles):\"NONE\");d.close()})'" 2>/dev/null || true)"
echo "roles агентской учётки (id=$AGENT_USER_ID): [$OLD_ROLES]"
[ "$OLD_ROLES" = "[]" ] || { echo "FAIL: ожидали roles='[]' — состояние нестандартное, стоп." >&2; exit 1; }
npm_api GET /nginx/proxy-hosts; expect_code "GET proxy-hosts" 200 || exit 1
HOST_ID="$(printf '%s' "$NPM_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const m=l.filter(x=>(x.domain_names||[]).includes(process.env.DSH_DOMAIN));if(process.env.NPM_HOST_ID){process.stdout.write(String(process.env.NPM_HOST_ID));return}if(m.length!==1){console.error("MATCH_COUNT="+m.length+" ids="+m.map(x=>x.id).join(",")+(m.length===0?" (хост не найден)":" (дубли в NPM — укажите NPM_HOST_ID)"));process.exit(2)}process.stdout.write(String(m[0].id))})' 2>&1)" || { echo "FAIL хост $DSH_DOMAIN: $HOST_ID" >&2; exit 1; }
[ "$HOST_ID" != "0" ] || { echo "FAIL: хост $DSH_DOMAIN не найден" >&2; exit 1; }
npm_api GET "/nginx/proxy-hosts/$HOST_ID"; expect_code "GET dsh host" 200 || exit 1
HOST_JSON="$NPM_BODY"
ADV_LEN="$(printf '%s' "$HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(String((h.advanced_config||"").length))})')"
echo "dsh host id=$HOST_ID; текущий advanced_config len=$ADV_LEN"
OLD_PAYLOAD="$(payload_from_host "$HOST_JSON" "")"
NEW_PAYLOAD="$(payload_from_host "$HOST_JSON" "$DSH_ADV")"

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
printf '%s' "$HOST_JSON" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/dsh-host-before.json\" && chmod 600 \"$BK/dsh-host-before.json\"'"
echo "Бэкап готов: $BK"

echo "[3/7] Временное повышение роли агентской учётки → [\"admin\"]"
ssh_run "$SUDO docker exec -i npm node" <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['["admin"]'], function (err) {
  if (err) { console.error("DB_ERR " + err.message); process.exit(1); }
  if (this.changes !== 1) { console.error("DB_ERR changes=" + this.changes); process.exit(1); }
  console.log("ROLES_SET_OK"); db.close();
});
NODE
ROLE_CHANGED=1
npm_api GET /users; expect_code "GET /api/users (admin-роль активна)" 200 || exit 1
echo "admin-роль активна (GET /api/users 200)"

echo "[4/7] PUT advanced_config dsh.ioainet.io (forward-auth + WebSocket)"
npm_api PUT "/nginx/proxy-hosts/$HOST_ID" "$NEW_PAYLOAD"; expect_code "PUT dsh advanced_config" 200 201 || exit 1
HOST_CHANGED=1
npm_api GET "/nginx/proxy-hosts/$HOST_ID"; expect_code "GET dsh host после PUT" 200 || exit 1
printf '%s' "$NPM_BODY" | DSH_ADV="$DSH_ADV" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);if((h.advanced_config||"").trim()!==process.env.DSH_ADV.trim()){console.error("advanced_config dsh не совпал");process.exit(1)}console.log("dsh host: advanced_config совпал ("+h.advanced_config.length+" символов)")})'

echo "[5/7] Проверки через тоннель/снаружи (пока роль admin; до 20 сек на reload NPM)"
LP=$((27243 + RANDOM % 300)); TPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
code=""; i=0
for i in $(seq 1 20); do
  code="$(curl -sS -m 20 -D "$TMPD/hdr" -o /dev/null -w '%{http_code}' --resolve "$DSH_DOMAIN:$LP:127.0.0.1" "https://$DSH_DOMAIN:$LP/" 2>/dev/null || echo ERR)"
  [ "$code" = "302" ] && break
  sleep 1
done
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true; TPID=""
loc="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | head -1 | tr -d '\r' || true)"
echo "через тоннель $DSH_DOMAIN: HTTP $code; $loc"
[ "$code" = "302" ] && grep -qi "auth.ioainet.io" "$TMPD/hdr" || { echo "FAIL: dsh через тоннель не редиректит на auth ($code)" >&2; exit 1; }
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DSH_DOMAIN:443:$SSH_HOST" "https://$DSH_DOMAIN/" 2>/dev/null || echo ERR)"
echo "снаружи $DSH_DOMAIN: $ext"
[ "$ext" = "403" ] || { echo "FAIL: снаружи dsh не 403 ($ext)" >&2; exit 1; }
HOST_CHANGED=0

echo "[6/7] Возврат роли агентской учётки → [] и проверка"
revert_roles
ROLE_CHANGED=0
NOW_ROLES="$(ssh_run "$SUDO docker exec npm node -e 'const s=require(\"sqlite3\");const d=new s.Database(\"/data/database.sqlite\",s.OPEN_READONLY);d.get(\"SELECT roles FROM user WHERE id = 2\",(e,r)=>{if(e){console.error(e.message);process.exit(1)};process.stdout.write(r?String(r.roles):\"NONE\");d.close()})'" 2>/dev/null || true)"
[ "$NOW_ROLES" = "[]" ] || { echo "FAIL: roles не вернулись: [$NOW_ROLES]" >&2; exit 1; }
npm_api GET /users
case "$NPM_CODE" in 401|403) echo "OK: с возвращённой ролью GET /api/users → $NPM_CODE (агент снова не админ)";; *) echo "FAIL: GET /api/users после возврата роли → $NPM_CODE" >&2; exit 1;; esac

echo "[7/7] Полная проверка verify-dsh"
if [ -n "${VERIFY_CMD:-}" ]; then bash "$VERIFY_CMD"; else echo "verify: пропущено (VERIFY_CMD не задан)"; fi
journal "applied advanced config via temp roles=[\"admin\"] (user id=2), host=$HOST_ID domain=$DSH_DOMAIN len=${#DSH_ADV}; role reverted []; backup=$BK"
echo "ГОТОВО: $DSH_DOMAIN → Authelia (302 через тоннель, 403 снаружи); роль агента возвращена []; бэкап $BK"
