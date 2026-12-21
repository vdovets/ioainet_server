#!/usr/bin/env bash
# План 6.2 (этап 2): после смены владельцем A-записи spiral.stratum.is → 212.108.82.12
# выпустить LE-сертификат, включить SSL forced + HTTP/2 на NPM-хосте spiral.stratum.is, проверить TLS/страницы.
# Бэкап NPM → LE cert → PUT host (cert+ssl_forced+http2) → проверки HTTPS 200/редирект/headers → откат при ошибке.
# Если DNS ещё старый — выходим без изменений (ждём владельца).
# Запуск: bash scripts/ioainet-spiral-tls-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NEW_KEY=${NEW_KEY:-/root/ioainet_server_key}; NEW_HOST=${NEW_HOST:-212.108.82.12}; NEW_USER=${NEW_USER:-ioainet}
SELF_IP=${SELF_IP:-212.108.82.12}; DOMAIN=${DOMAIN:-spiral.stratum.is}
export DOMAIN
SSH_NEW=(-p 2222 -i "$NEW_KEY" -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
ssh_new() { ssh "${SSH_NEW[@]}" "$NEW_USER@$NEW_HOST" "$@"; }
SUDO=""; ssh_new "sudo -n true" </dev/null >/dev/null 2>&1 && SUDO="sudo -n" || true
[ -n "$SUDO" ] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
NPM_TOKEN="$(tr -d '\n\r' < "$ROOT/secrets/npm_session_token")"
NPM_EXP="$(tr -d '\n\r' < "$ROOT/secrets/npm_session_token_expires")"
node -e 'const e=Date.parse(process.argv[1]); if(!e || e-Date.now()<120000){console.error("NPM-сессия истекла: bash scripts/ioainet-npm-agent-login.sh");process.exit(1)}' "$NPM_EXP"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/spiral-tls-$TS"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s spiral-tls: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0; CREATED_CERT=0; CERT_ID=0; HOST_ID=0; OLD_HOST_PAYLOAD=""
RDIR="$(ssh_new 'mktemp -d /tmp/ioainet-spiraltls.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$NPM_TOKEN" | ssh_new "umask 077; cat > '$RDIR/npm_hdr'"
NPM_CODE=""; NPM_BODY=""
npm_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_new "umask 077; cat > '$RDIR/npm_body'"
    out="$(ssh_new "curl -sS -m 240 -H @'$RDIR/npm_hdr' -X '$method' -H 'Content-Type: application/json' --data-binary @'$RDIR/npm_body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  else
    out="$(ssh_new "curl -sS -m 60 -H @'$RDIR/npm_hdr' -X '$method' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  fi
  NPM_CODE="$(printf '%s' "$out" | tail -n1)"; NPM_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
json_expr() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }
rollback() {
  local rc=$?; set +e
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат spiral-tls (rc=$rc)" >&2
  if [ -n "$OLD_HOST_PAYLOAD" ] && [ "$HOST_ID" != 0 ]; then npm_api PUT "/nginx/proxy-hosts/$HOST_ID" "$OLD_HOST_PAYLOAD"; fi
  if [ "$CREATED_CERT" = 1 ] && [ "$CERT_ID" != 0 ]; then npm_api DELETE "/nginx/certificates/$CERT_ID"; fi
  ssh_new "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  journal "rollback (backup /opt/backups/spiral-tls-$TS)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

DNS_IP="$(getent ahosts "$DOMAIN" 2>/dev/null | awk 'NR==1{print $1}')"
if [ "$DNS_IP" != "$SELF_IP" ]; then
  echo "ОЖИДАНИЕ: A-запись $DOMAIN = [$DNS_IP], нужен $SELF_IP; SSL не включаю (сайт на новом VPS готов к переключению)."
  DONE=1; exit 0
fi
echo "[1/6] DNS указывает на новый VPS ($DNS_IP); ищу NPM-хост и сертификат"
npm_api GET /nginx/proxy-hosts; [ "$NPM_CODE" = 200 ] || die "GET proxy-hosts HTTP $NPM_CODE"
HOST_ID="$(DOMAIN="$DOMAIN" json_expr "$NPM_BODY" '(d.find(x=>(x.domain_names||[]).includes(process.env.DOMAIN))||{}).id||0')"
[ "$HOST_ID" != 0 ] || die "NPM-хост $DOMAIN не найден"
OLD_HOST_PAYLOAD="$(DOMAIN="$DOMAIN" json_expr "$NPM_BODY" '(()=>{const h=d.find(x=>(x.domain_names||[]).includes(process.env.DOMAIN));return {domain_names:h.domain_names,forward_scheme:h.forward_scheme,forward_host:h.forward_host,forward_port:h.forward_port,certificate_id:h.certificate_id,ssl_forced:h.ssl_forced,hsts_enabled:h.hsts_enabled,hsts_subdomains:h.hsts_subdomains,http2_support:h.http2_support,block_exploits:h.block_exploits,caching_enabled:h.caching_enabled,allow_websocket_upgrade:h.allow_websocket_upgrade,access_list_id:h.access_list_id,advanced_config:h.advanced_config||"",meta:h.meta||{},locations:h.locations||[],enabled:h.enabled})()')"
npm_api GET /nginx/certificates; [ "$NPM_CODE" = 200 ] || die "GET certificates HTTP $NPM_CODE"
CERT_ID="$(DOMAIN="$DOMAIN" json_expr "$NPM_BODY" '(d.find(x=>(x.domain_names||[]).includes(process.env.DOMAIN)&&x.provider==="letsencrypt")||{}).id||0')"

echo "[2/6] Бэкап NPM → $BK"
ssh_new "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
ssh_new "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
if ! ssh_new "$SUDO docker exec -i npm node" > "$TMPD/vacuum.out" 2>&1 <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite", sqlite3.OPEN_READONLY);
db.exec("VACUUM INTO '/tmp/ioainet-db-backup.sqlite'", (err) => {
  if (err) { console.error("VACUUM_ERR " + err.message); process.exit(1); }
  db.close(() => { console.log("VACUUM_OK"); process.exit(0); });
});
NODE
then cat "$TMPD/vacuum.out" >&2; die "бэкап NPM DB не удался"; fi
grep -q '^VACUUM_OK$' "$TMPD/vacuum.out" || die "VACUUM не OK"
ssh_new "$SUDO docker cp npm:/tmp/ioainet-db-backup.sqlite '$BK/database.sqlite'"
ssh_new "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
ssh_new "$SUDO tar -C /var/lib/docker/volumes/npm_data/_data -czf '$BK/npm_data.tar.gz' ."
ssh_new "$SUDO tar -C /var/lib/docker/volumes/npm_letsencrypt/_data -czf '$BK/npm_letsencrypt.tar.gz' ."
ssh_new "$SUDO chmod 600 '$BK'/* 2>/dev/null || true"
printf '%s' "$OLD_HOST_PAYLOAD" | ssh_new "$SUDO tee '$BK/host.before.json' >/dev/null"
ARMED=1

echo "[3/6] LE-сертификат $DOMAIN"
if [ "$CERT_ID" = 0 ]; then
  CERT_PAYLOAD="$(DOMAIN="$DOMAIN" node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.DOMAIN,domain_names:[process.env.DOMAIN],meta:{dns_challenge:false}}))')"
  npm_api POST /nginx/certificates "$CERT_PAYLOAD"
  case "$NPM_CODE" in 200|201) ;; *) die "POST certificate HTTP $NPM_CODE $(printf '%s' "$NPM_BODY" | head -c 200)";; esac
  CERT_ID="$(json_expr "$NPM_BODY" 'd.id||0')"; [ "$CERT_ID" != 0 ] || die "нет id сертификата"; CREATED_CERT=1
else echo "LE-сертификат уже есть id=$CERT_ID"; fi
npm_api GET "/nginx/certificates/$CERT_ID"; [ "$NPM_CODE" = 200 ] || die "GET cert HTTP $NPM_CODE"
printf '%s' "$NPM_BODY" | DOMAIN="$DOMAIN" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const c=JSON.parse(s);const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");if(!(c.domain_names||[]).includes(process.env.DOMAIN)||!exp||exp<Date.now()){console.error("cert невалиден");process.exit(1)}console.log("CERT OK expires="+c.expires_on)})'

echo "[4/6] Обновление proxy host: cert=$CERT_ID, ssl_forced=true, http2=true"
NEW_PAYLOAD="$(OLD="$OLD_HOST_PAYLOAD" CERT_ID="$CERT_ID" node -e 'const fs=require("fs");const h=JSON.parse(process.env.OLD);h.certificate_id=Number(process.env.CERT_ID);h.ssl_forced=true;h.http2_support=true;process.stdout.write(JSON.stringify(h))')"
npm_api PUT "/nginx/proxy-hosts/$HOST_ID" "$NEW_PAYLOAD"
case "$NPM_CODE" in 200|201) ;; *) die "PUT host HTTP $NPM_CODE $(printf '%s' "$NPM_BODY" | head -c 300)";; esac
npm_api GET "/nginx/proxy-hosts/$HOST_ID"; [ "$NPM_CODE" = 200 ] || die "GET host HTTP $NPM_CODE"
printf '%s' "$NPM_BODY" | CERT_ID="$CERT_ID" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);if(Number(h.certificate_id)!==Number(process.env.CERT_ID)||!h.ssl_forced||!h.http2_support){console.error("host не обновился");process.exit(1)}console.log("host OK: ssl_forced=true cert="+h.certificate_id)})'

echo "[5/6] Проверки HTTPS/редиректа/страниц"
https_code="$(curl -sS -m 20 -o "$TMPD/page.html" -w '%{http_code}' --resolve "$DOMAIN:443:$SELF_IP" "https://$DOMAIN/" || echo ERR)"
[ "$https_code" = 200 ] || die "HTTPS ожидали 200, получили $https_code"
grep -qi '<html' "$TMPD/page.html" || die "ответ не HTML"
for p in /en/ /history.html; do c="$(curl -sS -m 15 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$SELF_IP" "https://$DOMAIN$p" || echo ERR)"; echo "HTTPS $p = $c"; [ "$c" = 200 ] || die "HTTPS $p не 200"; done
redir="$(curl -sS -m 15 -o /dev/null -w '%{http_code} %{redirect_url}' --resolve "$DOMAIN:80:$SELF_IP" "http://$DOMAIN/" || echo ERR)"
echo "HTTP redirect: $redir"
printf '%s' "$redir" | grep -q '^301 ' || printf '%s' "$redir" | grep -q '^308 ' || die "HTTP не редиректит на HTTPS"
headers="$(curl -sS -m 15 -D - -o /dev/null --resolve "$DOMAIN:443:$SELF_IP" "https://$DOMAIN/" || true)"
printf '%s' "$headers" | grep -qi 'x-content-type-options: nosniff' || die "нет security headers"

echo "[6/6] Готово; бэкап $BK"
DONE=1
journal "spiral.stratum.is TLS включён: LE cert=$CERT_ID host=$HOST_ID ssl_forced+http2; HTTPS 200, HTTP redirect, headers OK; backup=$BK"
echo "ГОТОВО: spiral.stratum.is HTTPS 200 (LE cert=$CERT_ID), HTTP→HTTPS редирект; бэкап $BK"
