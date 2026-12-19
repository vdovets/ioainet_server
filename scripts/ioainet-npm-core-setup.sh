#!/usr/bin/env bash
# Настройка core.ioainet.io в NPM через агентскую сессию (без учётки владельца и без 2FA владельца).
# Шаги: бэкап NPM (sqlite VACUUM INTO + тома + снимок конфигурации API) →
#       ACL «Tunnel only» (127.0.0.1/32, 172.16.0.0/12, 212.108.82.12/32) →
#       Let's Encrypt core.ioainet.io (HTTP-01 через webroot NPM) →
#       proxy host core.ioainet.io → http://portal:80 (ACL, SSL forced, HTTP/2).
# Идемпотентно (повтор не дублирует объекты); при ошибке — откат созданного в этом запуске.
# Секреты не печатаются: сессионный токен NPM передаётся curl на сервере файлом-заголовком (600).
# Запуск: bash scripts/ioainet-npm-core-setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export DOMAIN=${DOMAIN:-core.ioainet.io}
SELF_IP=${SELF_IP:-212.108.82.12}
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
EXP_FILE="${EXP_FILE:-$ROOT/secrets/npm_session_token_expires}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/npm-$TS"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s npm-core: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"

# --- preflight: токен и срок
[[ -s "$TOKEN_FILE" && -s "$EXP_FILE" ]] || { echo "Нет сессионного токена NPM; выполните bash scripts/ioainet-npm-agent-login.sh" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
EXPIRES="$(tr -d '\n\r' < "$EXP_FILE")"
node -e '
const now = Date.now();
const exp = Date.parse(process.argv[1]);
if (!exp || exp - now < 120000) { console.error("NPM-сессия истекла или истекает: выполните bash scripts/ioainet-npm-agent-login.sh"); process.exit(1); }
' "$EXPIRES" || exit 1

RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-npm.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"

ACL_ID=0; CERT_ID=0; HOST_ID=0
CREATED_ACL=0; CREATED_CERT=0; CREATED_HOST=0; ROLLED_BACK=0
ROLLBACK_ARMED=0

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
expect_code() { # expect_code <what> <allowed codes...>
  local what="$1"; shift
  local c
  for c in "$@"; do [ "$API_CODE" = "$c" ] && return 0; done
  echo "FAIL $what: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2
  return 1
}
json_node() { # json_node <json-string> <js-expr using d>
  printf '%s' "$1" | node -e '
let s = "";
process.stdin.on("data", c => s += c).on("end", () => {
  let d;
  try { d = JSON.parse(s); } catch (e) { console.error("не JSON"); process.exit(1); }
  const v = eval(process.argv[1]);
  process.stdout.write(typeof v === "object" ? JSON.stringify(v) : String(v));
});' "$2"
}

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат созданного в этом запуске:" >&2
  if [ "$CREATED_HOST" = "1" ] && [ "$HOST_ID" != "0" ]; then
    api DELETE "/nginx/proxy-hosts/$HOST_ID"; echo "delete host $HOST_ID: HTTP ${API_CODE:-нет}" >&2
  fi
  if [ "$CREATED_CERT" = "1" ] && [ "$CERT_ID" != "0" ]; then
    api DELETE "/nginx/certificates/$CERT_ID"; echo "delete cert $CERT_ID: HTTP ${API_CODE:-нет}" >&2
  fi
  if [ "$CREATED_ACL" = "1" ] && [ "$ACL_ID" != "0" ]; then
    api DELETE "/nginx/access-lists/$ACL_ID"; echo "delete acl $ACL_ID: HTTP ${API_CODE:-нет}" >&2
  fi
  journal "rollback after error: host=$HOST_ID cert=$CERT_ID acl=$ACL_ID (created flags $CREATED_HOST/$CREATED_CERT/$CREATED_ACL)"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi
  ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD"
}
trap on_exit EXIT

# --- [1/7] preflight API + бэкап
echo "[1/7] Preflight и бэкап NPM в $BK"
api GET "/nginx/access-lists?expand=clients,items"
expect_code "GET access-lists (проверка токена)" 200 || { echo "NPM API недоступен или токен не принят." >&2; exit 1; }
ROLLBACK_ARMED=1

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
for pair in "access-lists:/nginx/access-lists?expand=clients,items" "proxy-hosts:/nginx/proxy-hosts?expand=access_list,certificate" "certificates:/nginx/certificates"; do
  name="${pair%%:*}"; path="${pair#*:}"
  api GET "$path"
  expect_code "snapshot $name" 200 || exit 1
  printf '%s' "$API_BODY" | ssh_run "$SUDO tee '$BK/$name.json' >/dev/null"
  ssh_run "$SUDO chmod 600 '$BK/$name.json'"
done
ssh_run "$SUDO sh -c 'cd \"$BK\" && sha256sum database.sqlite npm_data.tar.gz npm_letsencrypt.tar.gz access-lists.json proxy-hosts.json certificates.json > SHA256SUMS && chmod 600 SHA256SUMS'"
echo "Бэкап готов: $BK (database.sqlite [VACUUM INTO], тома, снимок конфигурации)"
journal "backup: $BK (database VACUUM INTO, npm_data/npm_letsencrypt tar, config snapshot)"

# --- [2/7] ACL «Tunnel only»
echo "[2/7] ACL «Tunnel only»"
REQUIRED_JSON="$(node -e 'process.stdout.write(JSON.stringify(["127.0.0.1/32","172.16.0.0/12",process.argv[1]+"/32"]))' "$SELF_IP")"
api GET "/nginx/access-lists?expand=clients,items"
expect_code "GET access-lists" 200 || exit 1
ACL_ID="$(json_node "$API_BODY" '(d.find(x => x.name === "Tunnel only") || {}).id || 0')"
if [ "$ACL_ID" = "0" ]; then
  ACL_PAYLOAD="$(node -e 'const req=JSON.parse(process.argv[1]); process.stdout.write(JSON.stringify({name:"Tunnel only",satisfy_any:false,pass_auth:false,items:[],clients:req.map(a=>({directive:"allow",address:a}))}))' "$REQUIRED_JSON")"
  api POST /nginx/access-lists "$ACL_PAYLOAD"
  expect_code "POST access-lists" 201 200 || exit 1
  ACL_ID="$(json_node "$API_BODY" 'd.id')"
  CREATED_ACL=1
  echo "ACL создан: id=$ACL_ID"
else
  echo "ACL уже есть: id=$ACL_ID (проверяю адреса, не перезаписываю)"
fi
api GET "/nginx/access-lists/$ACL_ID?expand=clients,items"
expect_code "GET ACL $ACL_ID" 200 || exit 1
printf '%s' "$API_BODY" | node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{
  const a=JSON.parse(s); const req=JSON.parse(process.argv[1]);
  const cl=a.clients||[];
  console.log("ACL clients: " + cl.map(c=>c.directive+" "+c.address).join(", "));
  const ok=req.every(addr=>cl.some(c=>c.directive==="allow"&&c.address===addr));
  if(!ok){console.error("ACL: не хватает разрешённых адресов (нужно: "+req.join(", ")+")");process.exit(1);}
  console.log("ACL VERIFY OK");
});' "$REQUIRED_JSON"

# --- [3/7] Let's Encrypt
echo "[3/7] Let's Encrypt для $DOMAIN (HTTP-01; может занять до минуты)"
api GET /nginx/certificates
expect_code "GET certificates" 200 || exit 1
CERT_ID="$(json_node "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DOMAIN) && x.provider === "letsencrypt") || {}).id || 0')"
if [ "$CERT_ID" = "0" ]; then
  CERT_PAYLOAD="$(node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.DOMAIN,domain_names:[process.env.DOMAIN],meta:{dns_challenge:false}}))')"
  api POST /nginx/certificates "$CERT_PAYLOAD"
  expect_code "POST certificates (LE)" 201 200 || exit 1
  CERT_ID="$(json_node "$API_BODY" 'd.id')"
  CREATED_CERT=1
  echo "Сертификат создан: id=$CERT_ID"
else
  echo "Сертификат для $DOMAIN уже есть: id=$CERT_ID"
fi
api GET "/nginx/certificates/$CERT_ID"
expect_code "GET certificate $CERT_ID" 200 || exit 1
printf '%s' "$API_BODY" | node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{
  const c=JSON.parse(s);
  const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");
  if(!(c.domain_names||[]).includes(process.env.DOMAIN)){console.error("cert: домен не совпадает");process.exit(1);}
  if(!exp||exp<Date.now()){console.error("cert: срок истёк/неизвестен: "+(c.expires_on||"?"));process.exit(1);}
  const le=(c.meta&&c.meta.letsencrypt_certificate)||{};
  console.log("CERT VERIFY OK: id="+c.id+" expires="+(c.expires_on||"?")+" issuer="+(le.issuer||"?"));
});'

# --- [4/7] Proxy host
echo "[4/7] Proxy host $DOMAIN → http://portal:80"
api GET "/nginx/proxy-hosts?expand=access_list,certificate"
expect_code "GET proxy-hosts" 200 || exit 1
HOST_ID="$(json_node "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DOMAIN)) || {}).id || 0')"
HOST_PAYLOAD="$(node -e 'process.stdout.write(JSON.stringify({
  domain_names:[process.env.DOMAIN], forward_scheme:"http", forward_host:"portal", forward_port:80,
  certificate_id:Number(process.argv[1]), ssl_forced:true, hsts_enabled:false, hsts_subdomains:false,
  http2_support:true, block_exploits:true, caching_enabled:false, allow_websocket_upgrade:false,
  access_list_id:Number(process.argv[2]), advanced_config:"", meta:{}, locations:[], enabled:true
}))' "$CERT_ID" "$ACL_ID")"
if [ "$HOST_ID" = "0" ]; then
  api POST /nginx/proxy-hosts "$HOST_PAYLOAD"
  expect_code "POST proxy-hosts" 201 200 || exit 1
  HOST_ID="$(json_node "$API_BODY" 'd.id')"
  CREATED_HOST=1
  echo "Proxy host создан: id=$HOST_ID"
else
  echo "Proxy host уже есть: id=$HOST_ID (проверяю конфигурацию, не перезаписываю)"
fi
api GET "/nginx/proxy-hosts/$HOST_ID"
expect_code "GET proxy-host $HOST_ID" 200 || exit 1
printf '%s' "$API_BODY" | node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{
  const h=JSON.parse(s);
  const want={forward_scheme:"http",forward_host:"portal",forward_port:80,ssl_forced:true};
  const ok=Object.entries(want).every(([k,v])=>h[k]===v) &&
    Number(h.access_list_id)===Number(process.argv[1]) && Number(h.certificate_id)===Number(process.argv[2]) &&
    (h.domain_names||[]).includes(process.env.DOMAIN) && h.enabled!==false;
  console.log("HOST id="+h.id+" acl="+h.access_list_id+" cert="+h.certificate_id+" ssl_forced="+h.ssl_forced+" enabled="+h.enabled);
  if(!ok){console.error("host: конфигурация не совпадает с ожидаемой");process.exit(1);}
  console.log("HOST VERIFY OK");
});' "$ACL_ID" "$CERT_ID"

ROLLBACK_ARMED=0
journal "core configured: ACL=$ACL_ID cert=$CERT_ID host=$HOST_ID; backup=$BK"
echo "[5/7] Готово: ACL=$ACL_ID, cert=$CERT_ID, host=$HOST_ID; бэкап $BK"
echo "Следующие шаги: bash scripts/ioainet-verify-core.sh; обновить план/журнал; коммит+push."
