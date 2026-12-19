#!/usr/bin/env bash
# Фаза «агент» для Authelia в NPM (без учётки владельца):
#   бэкап NPM → LE-сертификат auth.ioainet.io → прокси-хост auth.ioainet.io → Authelia (ACL Tunnel only, DEFAULT location).
# ВНИМАНИЕ: NPM разрешает задавать/менять Advanced config (custom nginx) только роли admin.
# Агентская учётка не админ, поэтому advanced_config для auth/core вносит ВЛАДЕЛЕЦ в NPM UI:
#   auth.ioainet.io → Advanced = infra/nginx/advanced/auth.conf
#   core.ioainet.io → Advanced = infra/nginx/advanced/core.conf
# После вставок — проверки scripts/ioainet-verify-core.sh.
# Секреты не печатаются: сессионный токен NPM передаётся curl на сервере файлом-заголовком (600).
# Запуск: bash scripts/ioainet-npm-auth-setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export DOMAIN=${DOMAIN:-core.ioainet.io}
export AUTH_DOMAIN=${AUTH_DOMAIN:-auth.ioainet.io}
SELF_IP=${SELF_IP:-212.108.82.12}
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
EXP_FILE="${EXP_FILE:-$ROOT/secrets/npm_session_token_expires}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/npm-$TS"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s npm-auth: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"

# --- preflight: токен и срок
[[ -s "$TOKEN_FILE" && -s "$EXP_FILE" ]] || { echo "Нет сессионного токена NPM; выполните bash scripts/ioainet-npm-agent-login.sh" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
EXPIRES="$(tr -d '\n\r' < "$EXP_FILE")"
node -e '
const exp = Date.parse(process.argv[1]);
if (!exp || exp - Date.now() < 120000) { console.error("NPM-сессия истекла или истекает: выполните bash scripts/ioainet-npm-agent-login.sh"); process.exit(1); }
' "$EXPIRES" || exit 1

RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-npm.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
CORE_ADV="$(cat "$ROOT/infra/nginx/advanced/core.conf")"
AUTH_ADV="$(cat "$ROOT/infra/nginx/advanced/auth.conf")"

api() { # api <method> <path> [payload-json] -> API_CODE, API_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sS -m 240 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  else
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/hdr' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
expect_code() { local what="$1"; shift; local c; for c in "$@"; do [ "$API_CODE" = "$c" ] && return 0; done; echo "FAIL $what: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; return 1; }
json_node() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }

ACL_ID=0; CERT_ID=0; AUTH_HOST_ID=0; CORE_HOST_ID=0
CREATED_CERT=0; CREATED_HOST=0; ROLLED_BACK=0; ROLLBACK_ARMED=0

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат созданного в этом запуске:" >&2
  if [ "$CREATED_HOST" = "1" ] && [ "$AUTH_HOST_ID" != "0" ]; then
    api DELETE "/nginx/proxy-hosts/$AUTH_HOST_ID"; echo "delete auth host $AUTH_HOST_ID: HTTP ${API_CODE:-нет}" >&2
  fi
  if [ "$CREATED_CERT" = "1" ] && [ "$CERT_ID" != "0" ]; then
    api DELETE "/nginx/certificates/$CERT_ID"; echo "delete auth cert $CERT_ID: HTTP ${API_CODE:-нет}" >&2
  fi
  journal "rollback: host=$AUTH_HOST_ID cert=$CERT_ID acl=$ACL_ID"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi
  ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD"
}
trap on_exit EXIT

# --- [1/6] preflight
echo "[1/6] Preflight: NPM API, ACL «Tunnel only», сниппеты, хост core"
api GET "/nginx/access-lists?expand=clients,items"
expect_code "GET access-lists (проверка токена)" 200 || { echo "NPM API недоступен или токен не принят." >&2; exit 1; }
ROLLBACK_ARMED=1
ACL_ID="$(json_node "$API_BODY" '(d.find(x => x.name === "Tunnel only") || {}).id || 0')"
[ "$ACL_ID" != "0" ] || { echo "ACL «Tunnel only» не найден" >&2; exit 1; }
REQUIRED_JSON="$(node -e 'process.stdout.write(JSON.stringify(["127.0.0.1/32","172.16.0.0/12",process.argv[1]+"/32"]))' "$SELF_IP")"
printf '%s' "$API_BODY" | node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const a=l.find(x=>x.id===Number(process.argv[2]));const req=JSON.parse(process.argv[1]);const cl=(a&&a.clients)||[];const ok=req.every(addr=>cl.some(c=>c.directive==="allow"&&c.address===addr));if(!ok){console.error("ACL: не хватает разрешённых адресов");process.exit(1)}console.log("ACL id="+process.argv[2]+" OK");})' "$REQUIRED_JSON" "$ACL_ID"
ssh_run "$SUDO test -f /opt/stacks/nginx/snippets/authelia-location.conf && $SUDO test -f /opt/stacks/nginx/snippets/proxy.conf && $SUDO test -f /opt/stacks/nginx/snippets/authelia-authrequest.conf && $SUDO test -f /opt/stacks/nginx/snippets/tunnel-only.conf" || {
  echo "нет /opt/stacks/nginx/snippets/* — сначала deploy-auth"; exit 1;
}
api GET "/nginx/proxy-hosts"
expect_code "GET proxy-hosts" 200 || exit 1
CORE_HOST_ID="$(json_node "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DOMAIN)) || {}).id || 0')"
[ "$CORE_HOST_ID" != "0" ] || { echo "хост $DOMAIN не найден" >&2; exit 1; }
AUTH_HOST_ID="$(json_node "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.AUTH_DOMAIN)) || {}).id || 0')"
echo "ACL id=$ACL_ID; core host id=$CORE_HOST_ID; auth host id=${AUTH_HOST_ID:-0}"

# --- [2/6] backup NPM
echo "[2/6] Бэкап NPM в $BK"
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
then
  cat "$TMPD/vacuum.out" >&2; echo "Бэкап БД не удался — стоп." >&2; exit 1
fi
grep -q '^VACUUM_OK$' "$TMPD/vacuum.out" || { cat "$TMPD/vacuum.out" >&2; exit 1; }
ssh_run "$SUDO docker cp npm:/tmp/ioainet-db-backup.sqlite '$BK/database.sqlite'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_data/_data -czf '$BK/npm_data.tar.gz' ."
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_letsencrypt/_data -czf '$BK/npm_letsencrypt.tar.gz' ."
ssh_run "$SUDO chmod 600 '$BK/database.sqlite' '$BK/npm_data.tar.gz' '$BK/npm_letsencrypt.tar.gz'"
for pair in "access-lists:/nginx/access-lists?expand=clients,items" "proxy-hosts:/nginx/proxy-hosts" "certificates:/nginx/certificates"; do
  name="${pair%%:*}"; path="${pair#*:}"
  api GET "$path"; expect_code "snapshot $name" 200 || exit 1
  printf '%s' "$API_BODY" | ssh_run "$SUDO tee '$BK/$name.json' >/dev/null"
  ssh_run "$SUDO chmod 600 '$BK/$name.json'"
done
echo "Бэкап готов: $BK"

# --- [3/6] сертификат auth.ioainet.io
echo "[3/6] Let's Encrypt для $AUTH_DOMAIN"
api GET /nginx/certificates
expect_code "GET certificates" 200 || exit 1
CERT_ID="$(json_node "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.AUTH_DOMAIN) && x.provider === "letsencrypt") || {}).id || 0')"
if [ "$CERT_ID" = "0" ]; then
  CERT_PAYLOAD="$(node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.AUTH_DOMAIN,domain_names:[process.env.AUTH_DOMAIN],meta:{dns_challenge:false}}))')"
  api POST /nginx/certificates "$CERT_PAYLOAD"
  expect_code "POST certificates (LE $AUTH_DOMAIN)" 201 200 || exit 1
  CERT_ID="$(json_node "$API_BODY" 'd.id')"
  CREATED_CERT=1
  echo "Сертификат создан: id=$CERT_ID"
else
  echo "Сертификат уже есть: id=$CERT_ID"
fi
api GET "/nginx/certificates/$CERT_ID"
expect_code "GET certificate $CERT_ID" 200 || exit 1
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const c=JSON.parse(s);const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");if(!(c.domain_names||[]).includes(process.env.AUTH_DOMAIN)||!exp||exp<Date.now()){console.error("cert auth невалиден/истёк");process.exit(1)}console.log("CERT $AUTH_DOMAIN OK: id="+c.id+" expires="+c.expires_on);})'

# --- [4/6] прокси-хост auth.ioainet.io (без advanced_config: его ставит владелец — NPM разрешает Advanced только admin)
echo "[4/6] Proxy host $AUTH_DOMAIN → http://authelia:9091 (ACL Tunnel only)"
if [ "$AUTH_HOST_ID" = "0" ]; then
  AUTH_PAYLOAD="$(CERT="$CERT_ID" ACL="$ACL_ID" node -e 'process.stdout.write(JSON.stringify({
    domain_names:[process.env.AUTH_DOMAIN], forward_scheme:"http", forward_host:"authelia", forward_port:9091,
    certificate_id:Number(process.env.CERT), ssl_forced:true, hsts_enabled:false, hsts_subdomains:false,
    http2_support:true, block_exploits:true, caching_enabled:false, allow_websocket_upgrade:false,
    access_list_id:Number(process.env.ACL), advanced_config:"", meta:{}, locations:[], enabled:true
  }))')"
  api POST /nginx/proxy-hosts "$AUTH_PAYLOAD"
  expect_code "POST proxy-hosts (auth)" 201 200 || exit 1
  AUTH_HOST_ID="$(json_node "$API_BODY" 'd.id')"
  CREATED_HOST=1
  echo "Proxy host auth создан: id=$AUTH_HOST_ID"
else
  echo "Proxy host auth уже есть: id=$AUTH_HOST_ID"
fi
api GET "/nginx/proxy-hosts/$AUTH_HOST_ID"
expect_code "GET auth host" 200 || exit 1
AUTH_HOST_JSON="$API_BODY"
printf '%s' "$AUTH_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);const ok=h.forward_host==="authelia"&&Number(h.forward_port)===9091&&Number(h.access_list_id)===Number(process.argv[1]);if(!ok){console.error("auth host: конфигурация не совпала");process.exit(1)}console.log("auth host: id="+h.id+" acl="+h.access_list_id+" advanced_config="+((h.advanced_config||"").trim()?"задан":"пуст (ждёт владельца)"));})' "$ACL_ID"

# --- [5/6] проверки, которые агент может сделать сам
echo "[5/6] Проверки фазы агента"
ext_auth="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$AUTH_DOMAIN:443:$SSH_HOST" "https://$AUTH_DOMAIN/" 2>/dev/null || echo ERR)"
echo "Снаружи $AUTH_DOMAIN: $ext_auth (ожидаем 403 — ACL)"
[ "$ext_auth" = "403" ] || { echo "FAIL: снаружи $AUTH_DOMAIN не 403" >&2; exit 1; }
LP=$((26043 + RANDOM % 400)); TPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
auth_code="$(curl -sS -m 25 -o "$TMPD/auth.html" -w '%{http_code}' --resolve "$AUTH_DOMAIN:$LP:127.0.0.1" "https://$AUTH_DOMAIN:$LP/" 2>"$TMPD/err" || echo ERR)"
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true; TPID=""
echo "Через тоннель $AUTH_DOMAIN (без Advanced): HTTP $auth_code"
if grep -qi 'authelia' "$TMPD/auth.html" 2>/dev/null; then echo "OK: страница auth отвечает (Authelia)"; fi

# --- [6/6] успех фазы агента + инструкция владельцу
ROLLBACK_ARMED=0
journal "agent phase done: cert=$CERT_ID auth_host=$AUTH_HOST_ID (access list $ACL_ID, advanced_config pending owner); external auth=403 tunnel auth=$auth_code; backup=$BK"
echo "[6/6] Готово (фаза агента): сертификат auth=$CERT_ID, хост auth=$AUTH_HOST_ID, бэкап $BK"
cat <<EOF

========== ВЛАДЕЛЕЦ: NPM UI (через тоннель, http://127.0.0.1:8081) ==========
NPM разрешает Advanced config только администратору (агентская учётка не админ).
1) Hosts → $AUTH_DOMAIN → Edit → вкладка Advanced — вставить блок и Save:
----------8<----------
$AUTH_ADV
--------8<----------
2) Hosts → $DOMAIN → Edit → вкладка Advanced — вставить блок и Save:
----------8<----------
$CORE_ADV
--------8<----------
После обоих сохранений напишите «готово» — запущу проверки: bash scripts/ioainet-verify-core.sh
EOF
