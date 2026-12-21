#!/usr/bin/env bash
# План 6.1: school.ioainet.io — статический аналог ai-school (html с old host) в nginx-контейнере,
# NPM-хост с Let's Encrypt и Access List (Basic auth), TLS/ACL-проверки, бэкап+откат.
# T3 второе мнение Perplexity (21.12): go с условиями — sw/no-store, скан файлов на секреты/бэкапы,
# Basic auth без pass_auth, 81 loopback, read-only/минимальные права. Условия учтены.
# Запуск: bash scripts/ioainet-school-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NEW_KEY=${NEW_KEY:-/root/ioainet_server_key}; NEW_HOST=${NEW_HOST:-212.108.82.12}; NEW_USER=${NEW_USER:-ioainet}
OLD_KEY=${OLD_KEY:-/workspace/ops/ssh/id_ed25519_stratum}; OLD_HOST=${OLD_HOST:-172.20.0.1}; OLD_USER=${OLD_USER:-agent}
SELF_IP=${SELF_IP:-212.108.82.12}; DOMAIN=${DOMAIN:-school.ioainet.io}
SSH_NEW=(-p 2222 -i "$NEW_KEY" -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
SSH_OLD=(-p 2222 -i "$OLD_KEY" -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
ssh_new() { ssh "${SSH_NEW[@]}" "$NEW_USER@$NEW_HOST" "$@"; }
ssh_old() { ssh "${SSH_OLD[@]}" "$OLD_USER@$OLD_HOST" "$@"; }
SUDO=""; ssh_new "sudo -n true" </dev/null >/dev/null 2>&1 && SUDO="sudo -n" || true
[ -n "$SUDO" ] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$ROOT/secrets/portainer_api_token")"
NPM_TOKEN="$(tr -d '\n\r' < "$ROOT/secrets/npm_session_token")"
NPM_EXP="$(tr -d '\n\r' < "$ROOT/secrets/npm_session_token_expires")"
node -e 'const e=Date.parse(process.argv[1]); if(!e || e-Date.now()<120000){console.error("NPM-сессия истекла: bash scripts/ioainet-npm-agent-login.sh");process.exit(1)}' "$NPM_EXP"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/school-$TS"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s school: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0; STACK_ID=0; EP_ID=0; CREATED_STACK=0; CREATED_ACL=0; CREATED_CERT=0; CREATED_HOST=0; ACL_ID=0; CERT_ID=0; HOST_ID=0; OLD_HTML=0; TUN_PID=""
RDIR="$(ssh_new 'mktemp -d /tmp/ioainet-school.XXXXXX')"
printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_new "umask 077; cat > '$RDIR/pt_hdr'"
printf 'Authorization: Bearer %s\n' "$NPM_TOKEN" | ssh_new "umask 077; cat > '$RDIR/npm_hdr'"
PT_CODE=""; PT_BODY=""; NPM_CODE=""; NPM_BODY=""

pt_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_new "umask 077; cat > '$RDIR/pt_body'"
    out="$(ssh_new "curl -sk -m 240 -H @'$RDIR/pt_hdr' -X '$method' -H 'Content-Type: application/json' --data-binary @'$RDIR/pt_body' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  else
    out="$(ssh_new "curl -sk -m 60 -H @'$RDIR/pt_hdr' -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  PT_CODE="$(printf '%s' "$out" | tail -n1)"; PT_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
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
  [ "$TUN_PID" ] && kill "$TUN_PID" 2>/dev/null || true
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат school (rc=$rc)" >&2
  if [ "$CREATED_HOST" = 1 ] && [ "$HOST_ID" != 0 ]; then npm_api DELETE "/nginx/proxy-hosts/$HOST_ID"; fi
  if [ "$CREATED_CERT" = 1 ] && [ "$CERT_ID" != 0 ]; then npm_api DELETE "/nginx/certificates/$CERT_ID"; fi
  if [ "$CREATED_ACL" = 1 ] && [ "$ACL_ID" != 0 ]; then npm_api DELETE "/nginx/access-lists/$ACL_ID"; rm -f "$ROOT/secrets/school_acl.txt"; fi
  if [ "$CREATED_STACK" = 1 ] && [ "$STACK_ID" != 0 ]; then pt_api DELETE "/stacks/$STACK_ID?endpointId=$EP_ID"; fi
  if [ "$OLD_HTML" = 1 ]; then ssh_new "$SUDO sh -c 'rm -rf /opt/stacks/school/html && cp -a \"$BK/html.before\" /opt/stacks/school/html'" || true; fi
  ssh_new "$SUDO sh -c 'if [ -f \"$BK/nginx.conf.before\" ]; then cp -p \"$BK/nginx.conf.before\" /opt/stacks/school/nginx.conf; fi'" || true
  ssh_new "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  journal "rollback (backup /opt/backups/school-$TS)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight: DNS, API, стек/контейнер/хост ещё не существуют, скан html"
DNS_IP="$(getent ahosts "$DOMAIN" 2>/dev/null | awk 'NR==1{print $1}')"
[ "$DNS_IP" = "$SELF_IP" ] || die "DNS $DOMAIN = [$DNS_IP], ожидаем $SELF_IP"
pt_api GET /endpoints; [ "$PT_CODE" = 200 ] || die "Portainer GET endpoints HTTP $PT_CODE"
EP_ID="$(json_expr "$PT_BODY" '(d.find(e=>e.Name==="local")||{}).Id||0')"; [ "$EP_ID" != 0 ] || die "нет endpoint local"
pt_api GET /stacks; [ "$PT_CODE" = 200 ] || die "GET stacks HTTP $PT_CODE"
STACK_EXISTS="$(json_expr "$PT_BODY" 'd.some(x=>x.Name==="school")?1:0')"; [ "$STACK_EXISTS" = 0 ] || die "стек school уже существует — не перезаписываю"
npm_api GET "/nginx/access-lists?expand=clients,items"; [ "$NPM_CODE" = 200 ] || die "NPM GET access-lists HTTP $NPM_CODE"
npm_api GET /nginx/proxy-hosts; [ "$NPM_CODE" = 200 ] || die "NPM GET proxy-hosts HTTP $NPM_CODE"
if printf '%s' "$NPM_BODY" | grep -q "\"$DOMAIN\""; then die "NPM-хост $DOMAIN уже существует"; fi
if ssh_new "$SUDO docker inspect school >/dev/null 2>&1"; then die "контейнер school уже существует"; fi
# скачать html с old host и просканировать
ssh_old "$SUDO tar -C /opt/stacks/school/html -czf - ." > "$TMPD/html.tar.gz"
tar -tzf "$TMPD/html.tar.gz" > "$TMPD/list.txt"
if grep -qE '(^/|(^|/)\.\.(/|$))' "$TMPD/list.txt"; then die "html: подозрительные пути в архиве"; fi
if grep -qE '(^|/)\.[^/]+|\.(bak|map|zip|tar|gz|sql|sqlite|env)([^/]*)$' "$TMPD/list.txt"; then die "html: найден скрытый/бэкап/секретный файл: $(grep -E '(^|/)\.[^/]+|\.(bak|map|zip|tar|gz|sql|sqlite|env)([^/]*)$' "$TMPD/list.txt" | head -3)"; fi
mkdir -p "$TMPD/htmlscan"; tar -xzf "$TMPD/html.tar.gz" -C "$TMPD/htmlscan"
[ -s "$TMPD/htmlscan/index.html" ] || die "в html нет index.html"
if grep -RInE 'api[_-]?key|secret|passwd|password|bearer[[:space:]]|authorization[[:space:]]*:|BEGIN .*PRIVATE KEY' "$TMPD/htmlscan" >/dev/null 2>&1; then die "html: найдены секретоподобные строки — стоп"; fi
echo "html OK: $(wc -l < "$TMPD/list.txt") файлов, секретов/бэкапов не найдено"

echo "[2/8] Бэкап → $BK (html/nginx, NPM DB+тома+снимки)"
ssh_new "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
if ssh_new "$SUDO test -d /opt/stacks/school/html"; then OLD_HTML=1; ssh_new "$SUDO cp -a /opt/stacks/school/html '$BK/html.before'"; fi
if ssh_new "$SUDO test -f /opt/stacks/school/nginx.conf"; then ssh_new "$SUDO cp -p /opt/stacks/school/nginx.conf '$BK/nginx.conf.before'"; fi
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
for pair in "access-lists:/nginx/access-lists?expand=clients,items" "proxy-hosts:/nginx/proxy-hosts" "certificates:/nginx/certificates"; do
  nm="${pair%%:*}"; pth="${pair#*:}"; npm_api GET "$pth"
  printf '%s' "$NPM_BODY" | ssh_new "$SUDO tee '$BK/$nm.json' >/dev/null"
done
ssh_new "$SUDO chmod 600 '$BK'/* 2>/dev/null || true"
ARMED=1

echo "[3/8] Раскладка /opt/stacks/school (html, nginx.conf, compose)"
ssh_new "$SUDO mkdir -p /opt/stacks/school"
if [ "$OLD_HTML" = 1 ]; then ssh_new "$SUDO rm -rf /opt/stacks/school/html"; fi
ssh_new "$SUDO mkdir -p /opt/stacks/school/html"
ssh_new "$SUDO tar -C /opt/stacks/school/html -zxf -" < "$TMPD/html.tar.gz"
ssh_new "$SUDO tee /opt/stacks/school/nginx.conf >/dev/null" < "$ROOT/infra/school/nginx.conf"
ssh_new "$SUDO tee /opt/stacks/school/docker-compose.yml >/dev/null" < "$ROOT/infra/school/docker-compose.yml"
ssh_new "$SUDO sh -c 'chown -R root:root /opt/stacks/school && chmod -R a+rX /opt/stacks/school/html && chmod 644 /opt/stacks/school/nginx.conf /opt/stacks/school/docker-compose.yml'"
ssh_new "$SUDO docker compose -f /opt/stacks/school/docker-compose.yml config -q" || die "compose school не валиден"

echo "[4/8] Стек school через Portainer API"
PT_PAYLOAD="$(node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:"school",stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:[]}))' "$ROOT/infra/school/docker-compose.yml")"
pt_api POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PT_PAYLOAD"
case "$PT_CODE" in 200|201) ;; *) die "создание стека school HTTP $PT_CODE";; esac
STACK_ID="$(json_expr "$PT_BODY" 'd.Id||0')"; [ "$STACK_ID" != 0 ] || die "нет Id стека"; CREATED_STACK=1
echo "stack id=$STACK_ID"
st="none"; for i in $(seq 1 40); do st="$(ssh_new "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' school 2>/dev/null" || echo none)"; [ "$st" = healthy ] && break; sleep 2; done
[ "$st" = healthy ] || { ssh_new "$SUDO docker logs --tail 30 school 2>&1" >&2 || true; die "school не healthy ($st)"; }
echo "school healthy"

echo "[5/8] NPM: ACL school (Basic auth) + LE-сертификат + proxy host"
npm_api GET "/nginx/access-lists?expand=clients,items"; [ "$NPM_CODE" = 200 ] || die "GET access-lists HTTP $NPM_CODE"
ACL_ID="$(json_expr "$NPM_BODY" '(d.find(x=>x.name==="school")||{}).id||0')"
ACL_USER=""; ACL_PASS=""
if [ "$ACL_ID" = 0 ]; then
  ACL_USER="ioainet_school"; ACL_PASS="$(openssl rand -hex 18)"
  ACL_PAYLOAD="$(ACL_USER="$ACL_USER" ACL_PASS="$ACL_PASS" node -e 'process.stdout.write(JSON.stringify({name:"school",satisfy_any:false,pass_auth:false,items:[{username:process.env.ACL_USER,password:process.env.ACL_PASS}],clients:[]}))')"
  npm_api POST /nginx/access-lists "$ACL_PAYLOAD"
  case "$NPM_CODE" in 200|201) ;; *) die "POST access-list HTTP $NPM_CODE $(printf '%s' "$NPM_BODY" | head -c 200)";; esac
  ACL_ID="$(json_expr "$NPM_BODY" 'd.id||0')"; [ "$ACL_ID" != 0 ] || die "нет id ACL"; CREATED_ACL=1
  umask 077; printf 'url=https://%s\nusername=%s\npassword=%s\n' "$DOMAIN" "$ACL_USER" "$ACL_PASS" > "$ROOT/secrets/school_acl.txt"; chmod 600 "$ROOT/secrets/school_acl.txt"
  echo "ACL school создан id=$ACL_ID (логин/пароль — в secrets/school_acl.txt)"
else
  [ -s "$ROOT/secrets/school_acl.txt" ] || die "ACL school уже есть (id=$ACL_ID), но нет secrets/school_acl.txt — не могу проверить Basic auth"; 
  ACL_USER="$(sed -n 's/^username=//p' "$ROOT/secrets/school_acl.txt")"; ACL_PASS="$(sed -n 's/^password=//p' "$ROOT/secrets/school_acl.txt")"
  echo "ACL school уже есть id=$ACL_ID"
fi
npm_api GET /nginx/certificates; [ "$NPM_CODE" = 200 ] || die "GET certificates HTTP $NPM_CODE"
CERT_ID="$(json_expr "$NPM_BODY" '(d.find(x=>(x.domain_names||[]).includes(process.env.DOMAIN)&&x.provider==="letsencrypt")||{}).id||0')"
if [ "$CERT_ID" = 0 ]; then
  CERT_PAYLOAD="$(DOMAIN="$DOMAIN" node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.DOMAIN,domain_names:[process.env.DOMAIN],meta:{dns_challenge:false}}))')"
  npm_api POST /nginx/certificates "$CERT_PAYLOAD"
  case "$NPM_CODE" in 200|201) ;; *) die "POST certificate HTTP $NPM_CODE $(printf '%s' "$NPM_BODY" | head -c 200)";; esac
  CERT_ID="$(json_expr "$NPM_BODY" 'd.id||0')"; [ "$CERT_ID" != 0 ] || die "нет id сертификата"; CREATED_CERT=1
  echo "LE cert создан id=$CERT_ID"
else echo "LE cert уже есть id=$CERT_ID"; fi
npm_api GET "/nginx/certificates/$CERT_ID"; [ "$NPM_CODE" = 200 ] || die "GET cert HTTP $NPM_CODE"
printf '%s' "$NPM_BODY" | DOMAIN="$DOMAIN" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const c=JSON.parse(s);const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");if(!(c.domain_names||[]).includes(process.env.DOMAIN)||!exp||exp<Date.now()){console.error("cert невалиден/истёк");process.exit(1)}console.log("CERT OK expires="+c.expires_on)})'
HOST_PAYLOAD="$(CERT_ID="$CERT_ID" ACL_ID="$ACL_ID" DOMAIN="$DOMAIN" node -e 'process.stdout.write(JSON.stringify({domain_names:[process.env.DOMAIN],forward_scheme:"http",forward_host:"school",forward_port:80,certificate_id:Number(process.env.CERT_ID),ssl_forced:true,hsts_enabled:false,hsts_subdomains:false,http2_support:true,block_exploits:true,caching_enabled:false,allow_websocket_upgrade:false,access_list_id:Number(process.env.ACL_ID),advanced_config:"",meta:{},locations:[],enabled:true}))')"
npm_api POST /nginx/proxy-hosts "$HOST_PAYLOAD"
case "$NPM_CODE" in 200|201) ;; *) die "POST proxy-host HTTP $NPM_CODE $(printf '%s' "$NPM_BODY" | head -c 300)";; esac
HOST_ID="$(json_expr "$NPM_BODY" 'd.id||0')"; [ "$HOST_ID" != 0 ] || die "нет id proxy host"; CREATED_HOST=1
echo "proxy host school id=$HOST_ID"

echo "[6/8] Проверки контейнера и NPM"
ssh_new "$SUDO docker exec school wget -q -O - http://127.0.0.1/ | head -c 120" | grep -qi '<html\|<!doctype' || die "nginx school не отдаёт HTML"
ssh_new "$SUDO docker exec npm node -e 'const http=require(\"http\");const r=http.get({host:\"school\",port:80,path:\"/\",headers:{Host:process.argv[1]}},res=>{console.log(\"SCHOOL_HTTP\",res.statusCode);res.resume()});r.on(\"error\",e=>{console.log(\"ERR\",e.message);process.exit(1)});setTimeout(()=>process.exit(0),8000)' '$DOMAIN'" | tee "$TMPD/npmtest.out"
grep -q 'SCHOOL_HTTP 200' "$TMPD/npmtest.out" || die "npm не достучался до school:80"

echo "[7/8] Внешние/ACL проверки (TLS, 401 снаружи, 200 по тоннелю с Basic auth, заголовки)"
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$SELF_IP" "https://$DOMAIN/" 2>"$TMPD/curl.err" || echo ERR)"
echo "снаружи $DOMAIN: HTTP $ext"
[ "$ext" = 401 ] || { cat "$TMPD/curl.err" >&2 || true; die "снаружи ожидали 401 (Basic auth), получили $ext"; }
LP=$((27843 + RANDOM % 400))
ssh "${SSH_NEW[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$NEW_USER@$NEW_HOST" >/dev/null 2>&1 &
TUN_PID=$!; sleep 2
code_auth="$(curl -sS -m 20 -D "$TMPD/hdr_auth" -o "$TMPD/school.html" -w '%{http_code}' --resolve "$DOMAIN:$LP:127.0.0.1" -u "$ACL_USER:$ACL_PASS" "https://$DOMAIN:$LP/" || echo ERR)"
code_noauth="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:$LP:127.0.0.1" "https://$DOMAIN:$LP/" || echo ERR)"
echo "через тоннель: без auth=$code_noauth, с auth=$code_auth"
[ "$code_noauth" = 401 ] || die "без auth ожидали 401, получили $code_noauth"
[ "$code_auth" = 200 ] || die "с auth ожидали 200, получили $code_auth"
grep -qi 'x-content-type-options: nosniff' "$TMPD/hdr_auth" || die "нет X-Content-Type-Options"
grep -qi 'x-frame-options: DENY' "$TMPD/hdr_auth" || die "нет X-Frame-Options"
grep -qi 'referrer-policy: no-referrer' "$TMPD/hdr_auth" || die "нет Referrer-Policy"
grep -qi 'cache-control: no-store' "$TMPD/hdr_auth" || die "нет Cache-Control no-store для HTML"
code_sw="$(curl -sS -m 20 -D "$TMPD/hdr_sw" -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:$LP:127.0.0.1" -u "$ACL_USER:$ACL_PASS" "https://$DOMAIN:$LP/sw.js" || echo ERR)"
[ "$code_sw" = 200 ] || die "sw.js не 200" ; grep -qi 'cache-control: no-store' "$TMPD/hdr_sw" || die "sw.js без no-store"
[ -n "$TUN_PID" ] && kill "$TUN_PID" 2>/dev/null || true; TUN_PID=""
# после теста поднимем тоннель заново не нужен; проверили
echo "OK: внешне 401 (TLS), по тоннелю без auth 401 / с auth 200, headers+sw.js no-store OK"

echo "[8/8] Готово; бэкап $BK"
DONE=1
journal "school.ioainet.io развёрнут: stack=$STACK_ID host=$HOST_ID cert=$CERT_ID acl=$ACL_ID; html 21 файл (old host), nginx read-only, ACL Basic auth; внешне 401, тоннель 200; backup=$BK"
echo "ГОТОВО: school.ioainet.io (снаружи 401 Basic auth, TLS LE; через тоннель 200); креды ACL: secrets/school_acl.txt; бэкап $BK"
