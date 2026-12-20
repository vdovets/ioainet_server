#!/usr/bin/env bash
# 4.1: NPM-хост dsh.ioainet.io → http://dsh:3080 (ACL «Tunnel only», LE-сертификат, WebSockets) — фаза агента.
# Сертификат LE (HTTP-01), proxy host с allow_websocket_upgrade=true, БЕЗ advanced_config (его ставит владелец:
# NPM UI → dsh.ioainet.io → Advanced = infra/nginx/advanced/dsh.conf, или scripts/ioainet-npm-owner-apply-advanced.sh).
# Защита: бэкап NPM (БД VACUUM INTO + тома + JSON снимки), откат — удаление созданных хоста/сертификата.
# Запуск: bash scripts/ioainet-npm-dsh-setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export DSH_DOMAIN=${DSH_DOMAIN:-dsh.ioainet.io}
SELF_IP=${SELF_IP:-212.108.82.12}
NPM_TOKEN_FILE="${NPM_TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
NPM_EXP_FILE="${NPM_EXP_FILE:-$ROOT/secrets/npm_session_token_expires}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/npm-dsh-$TS"
TMPD="$(mktemp -d)"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s npm-dsh: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
NPM_CODE=""; NPM_BODY=""
RDIR=""; CERT_ID=0; HOST_ID=0; CREATED_CERT=0; CREATED_HOST=0; ROLLED_BACK=0; ROLLBACK_ARMED=0

npm_api() { # npm_api <method> <path> [payload-json] -> NPM_CODE, NPM_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/npm_body'"
    out="$(ssh_run "curl -sS -m 240 -X '$method' -H @'$RDIR/npm_hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/npm_body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  else
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/npm_hdr' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  fi
  NPM_CODE="$(printf '%s' "$out" | tail -n1)"; NPM_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
expect_npm() { local what="$1"; shift; local c; for c in "$@"; do [ "$NPM_CODE" = "$c" ] && return 0; done; echo "FAIL $what: HTTP ${NPM_CODE:-нет} $(printf '%s' "$NPM_BODY" | head -c 300)" >&2; return 1; }
json_node() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат сделанного в этом запуске:" >&2
  if [ "$CREATED_HOST" = "1" ] && [ "$HOST_ID" != "0" ]; then npm_api DELETE "/nginx/proxy-hosts/$HOST_ID"; echo "delete dsh host $HOST_ID: HTTP ${NPM_CODE:-нет}" >&2; fi
  if [ "$CREATED_CERT" = "1" ] && [ "$CERT_ID" != "0" ]; then npm_api DELETE "/nginx/certificates/$CERT_ID"; echo "delete dsh cert $CERT_ID: HTTP ${NPM_CODE:-нет}" >&2; fi
  journal "rollback: host=$HOST_ID cert=$CERT_ID"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi
  unset NPM_TOKEN 2>/dev/null || true
  [ -n "$RDIR" ] && ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

[[ -s "$NPM_TOKEN_FILE" && -s "$NPM_EXP_FILE" ]] || { echo "Нет сессионного токена NPM; выполните bash scripts/ioainet-npm-agent-login.sh" >&2; exit 1; }
NPM_TOKEN="$(tr -d '\n\r' < "$NPM_TOKEN_FILE")"
NPM_EXPIRES="$(tr -d '\n\r' < "$NPM_EXP_FILE")"
node -e 'const e=Date.parse(process.argv[1]); if(!e || e-Date.now()<120000){console.error("NPM-сессия истекла: bash scripts/ioainet-npm-agent-login.sh");process.exit(1)}' "$NPM_EXPIRES" || exit 1
DNS_IP="$(getent ahosts "$DSH_DOMAIN" 2>/dev/null | awk 'NR==1{print $1}')"
[ "$DNS_IP" = "$SELF_IP" ] || { echo "FAIL DNS $DSH_DOMAIN: [$DNS_IP], ожидаем $SELF_IP" >&2; exit 1; }
echo "DNS $DSH_DOMAIN → $DNS_IP OK"

echo "[1/5] Preflight: ACL, отсутствие хоста $DSH_DOMAIN, контейнер dsh healthy"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-npm-dsh.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$NPM_TOKEN" | ssh_run "umask 077; cat > '$RDIR/npm_hdr'"
npm_api GET "/nginx/access-lists?expand=clients,items"
expect_npm "GET access-lists (токен)" 200 || exit 1
ACL_ID="$(json_node "$NPM_BODY" '(d.find(x => x.name === "Tunnel only") || {}).id || 0')"
[ "$ACL_ID" != "0" ] || { echo "FAIL: ACL «Tunnel only» не найден" >&2; exit 1; }
npm_api GET /nginx/proxy-hosts
expect_npm "GET proxy-hosts" 200 || exit 1
HOST_ID="$(json_node "$NPM_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DSH_DOMAIN)) || {}).id || 0')"
[ "$HOST_ID" = "0" ] || { echo "FAIL: хост $DSH_DOMAIN уже существует (id=$HOST_ID) — стоп." >&2; exit 1; }
st="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' dsh 2>/dev/null" || echo none)"
[ "$st" = "healthy" ] || { echo "FAIL: контейнер dsh не healthy: $st" >&2; exit 1; }
echo "ACL id=$ACL_ID; хоста $DSH_DOMAIN ещё нет; dsh healthy — ок"
ROLLBACK_ARMED=1

echo "[2/5] Бэкап NPM → $BK"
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
  cat "$TMPD/vacuum.out" >&2; echo "Бэкап БД NPM не удался — стоп." >&2; exit 1
fi
grep -q '^VACUUM_OK$' "$TMPD/vacuum.out" || { cat "$TMPD/vacuum.out" >&2; exit 1; }
ssh_run "$SUDO docker cp npm:/tmp/ioainet-db-backup.sqlite '$BK/database.sqlite'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_data/_data -czf '$BK/npm_data.tar.gz' ."
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_letsencrypt/_data -czf '$BK/npm_letsencrypt.tar.gz' ."
for pair in "access-lists:/nginx/access-lists?expand=clients,items" "proxy-hosts:/nginx/proxy-hosts" "certificates:/nginx/certificates"; do
  name="${pair%%:*}"; path="${pair#*:}"
  npm_api GET "$path"; expect_npm "snapshot $name" 200 || exit 1
  printf '%s' "$NPM_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/$name.json\"'"
done
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true'"
echo "Бэкап готов: $BK"

echo "[3/5] LE-сертификат для $DSH_DOMAIN"
npm_api GET /nginx/certificates
expect_npm "GET certificates" 200 || exit 1
CERT_ID="$(json_node "$NPM_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DSH_DOMAIN) && x.provider === "letsencrypt") || {}).id || 0')"
if [ "$CERT_ID" = "0" ]; then
  CERT_PAYLOAD="$(node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.DSH_DOMAIN,domain_names:[process.env.DSH_DOMAIN],meta:{dns_challenge:false}}))')"
  npm_api POST /nginx/certificates "$CERT_PAYLOAD"
  expect_npm "POST certificates (LE $DSH_DOMAIN)" 201 200 || exit 1
  CERT_ID="$(json_node "$NPM_BODY" 'd.id')"
  CREATED_CERT=1
  echo "Сертификат создан: id=$CERT_ID"
else
  echo "Сертификат уже есть: id=$CERT_ID"
fi
npm_api GET "/nginx/certificates/$CERT_ID"
expect_npm "GET certificate $CERT_ID" 200 || exit 1
printf '%s' "$NPM_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const c=JSON.parse(s);const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");if(!(c.domain_names||[]).includes(process.env.DSH_DOMAIN)||!exp||exp<Date.now()){console.error("cert dsh невалиден/истёк");process.exit(1)}console.log("CERT $DSH_DOMAIN OK: id="+c.id+" expires="+c.expires_on)})'

echo "[4/5] Proxy host $DSH_DOMAIN → http://dsh:3080 (ACL Tunnel only, WebSockets, без advanced_config)"
HOST_PAYLOAD="$(CERT="$CERT_ID" ACL="$ACL_ID" node -e 'process.stdout.write(JSON.stringify({
  domain_names:[process.env.DSH_DOMAIN], forward_scheme:"http", forward_host:"dsh", forward_port:3080,
  certificate_id:Number(process.env.CERT), ssl_forced:true, hsts_enabled:false, hsts_subdomains:false,
  http2_support:true, block_exploits:true, caching_enabled:false, allow_websocket_upgrade:true,
  access_list_id:Number(process.env.ACL), advanced_config:"", meta:{}, locations:[], enabled:true
}))')"
npm_api POST /nginx/proxy-hosts "$HOST_PAYLOAD"
expect_npm "POST proxy-hosts (dsh)" 201 200 || exit 1
HOST_ID="$(json_node "$NPM_BODY" 'd.id')"
CREATED_HOST=1
echo "Proxy host dsh создан: id=$HOST_ID"
npm_api GET "/nginx/proxy-hosts/$HOST_ID"
expect_npm "GET dsh host" 200 || exit 1
printf '%s' "$NPM_BODY" | ACL="$ACL_ID" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);const ok=h.forward_scheme==="http"&&h.forward_host==="dsh"&&Number(h.forward_port)===3080&&Number(h.access_list_id)===Number(process.env.ACL)&&h.allow_websocket_upgrade;if(!ok){console.error("dsh host: конфигурация не совпала");process.exit(1)}console.log("dsh host: id="+h.id+" forward="+h.forward_scheme+"://"+h.forward_host+":"+h.forward_port+" acl="+h.access_list_id+" ws="+h.allow_websocket_upgrade+" advanced_config="+((h.advanced_config||"").trim()?"задан":"пуст (ждёт владельца)"));})'

echo "[5/5] Проверки"
dsh_direct="$(ssh_run "$SUDO docker exec npm node -e 'const http=require(\"http\");const r=http.get({host:\"dsh\",port:3080,path:\"/\",headers:{Host:\"dsh.ioainet.io\"}},res=>{console.log(\"DSH_HTTP\",res.statusCode);res.resume()});r.on(\"error\",e=>{console.log(\"ERR\",e.message);process.exit(1)});setTimeout(()=>process.exit(0),8000)'" || true)"
echo "из npm к dsh:3080 (Host dsh.ioainet.io): $dsh_direct"
echo "$dsh_direct" | grep -q 'DSH_HTTP' || { echo "FAIL: npm не достучался до dsh:3080" >&2; exit 1; }
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DSH_DOMAIN:443:$SSH_HOST" "https://$DSH_DOMAIN/" 2>/dev/null || echo ERR)"
echo "Снаружи $DSH_DOMAIN: $ext (ожидаем 403 — ACL)"
[ "$ext" = "403" ] || { echo "FAIL: снаружи $DSH_DOMAIN не 403" >&2; exit 1; }
LP=$((26843 + RANDOM % 400)); TPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
dsh_code="$(curl -sS -m 25 -o "$TMPD/dsh.html" -w '%{http_code}' --resolve "$DSH_DOMAIN:$LP:127.0.0.1" "https://$DSH_DOMAIN:$LP/" 2>"$TMPD/err" || echo ERR)"
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true; TPID=""
echo "Через тоннель $DSH_DOMAIN (без Advanced): HTTP $dsh_code"
ROLLBACK_ARMED=0
journal "agent phase done: cert=$CERT_ID host=$HOST_ID forward=http://dsh:3080 ws=true acl=$ACL_ID advanced_config pending owner; external dsh=403 tunnel dsh=$dsh_code; backup=$BK"
echo "[5/5] Готово (фаза агента): сертификат=$CERT_ID, хост=$HOST_ID, бэкап $BK"
cat <<EOF

========== ВЛАДЕЛЕЦ: NPM UI (через тоннель, http://127.0.0.1:8081) ==========
NPM разрешает Advanced config только администратору.
1) Hosts → $DSH_DOMAIN → Edit → вкладка Advanced — вставить блок и Save:
----------8<----------
$(cat "$ROOT/infra/nginx/advanced/dsh.conf")
--------8<----------
После сохранения напишите «готово» — проверю: снаружи dsh 403, через тоннель dsh → 302 на auth.ioainet.io; после входа с 2FA — DSH.
Альтернатива: bash scripts/ioainet-npm-owner-apply-advanced.sh (скрытый ввод админ-пароля и 2FA).
EOF
