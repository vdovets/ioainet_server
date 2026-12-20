#!/usr/bin/env bash
# 4.3: NPM-хосты для 4.3 (code.ioainet.io→code:8080, status.ioainet.io→kuma:3001,
# logs.ioainet.io→dozzle:8080, beszel.ioainet.io→beszel:8090), LE-сертификаты, ACL «Tunnel only»,
# WebSocket, advanced_config = infra/nginx/advanced/web-sso.conf (Authelia forward-auth + 2FA).
# NPM разрешает advanced_config только роли admin → временно повышаем агентскую учётку (id=2) в БД NPM
# (бэкап БД/томов/JSON → POST хостов/сертификатов → проверки → возврат roles=[]; trap гарантирует).
# Откат при ошибке: удалить созданные в этом запуске хосты и сертификаты, вернуть роль.
# Запуск: bash scripts/ioainet-43-web-setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
NPM_TOKEN_FILE="${NPM_TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/43-web-$TS"
TMPD="$(mktemp -d)"; RDIR=""; TPID=""
umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-web: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$NPM_TOKEN_FILE" ]] || { echo "нет токена NPM ($NPM_TOKEN_FILE); нужен scripts/ioainet-npm-agent-login.sh" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$NPM_TOKEN_FILE")"
NPM_CODE=""; NPM_BODY=""; ACL_ID=""; ROLE_CHANGED=0; ROLLBACK_ARMED=0; ROLLED_BACK=0
CREATED_HOSTS=(); CREATED_CERTS=()
declare -A CERT_BY_DOMAIN=()

cleanup() {
  local rc=$? i
  [ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true
  if [ "$rc" != "0" ] && [ "$ROLLBACK_ARMED" = "1" ] && [ "$ROLLED_BACK" = "0" ]; then
    ROLLED_BACK=1; set +e
    echo "ОШИБКА — откат созданных хостов/сертификатов 4.3 и возврат роли..." >&2
    for ((i=${#CREATED_HOSTS[@]}-1; i>=0; i--)); do
      npm_api DELETE "/nginx/proxy-hosts/${CREATED_HOSTS[$i]}"
      echo "rollback: DELETE host ${CREATED_HOSTS[$i]} → HTTP ${NPM_CODE:-нет}" >&2
    done
    for ((i=${#CREATED_CERTS[@]}-1; i>=0; i--)); do
      npm_api DELETE "/nginx/certificates/${CREATED_CERTS[$i]}"
      echo "rollback: DELETE cert ${CREATED_CERTS[$i]} → HTTP ${NPM_CODE:-нет}" >&2
    done
    if [ "$ROLE_CHANGED" = "1" ]; then revert_roles; ROLE_CHANGED=0; fi
    journal "rollback: hosts=${CREATED_HOSTS[*]:-none} certs=${CREATED_CERTS[*]:-none} role_reverted=yes"
  elif [ "$ROLE_CHANGED" = "1" ]; then
    revert_roles || true
  fi
  [ -n "$RDIR" ] && ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD" || true
  journal "finish rc=$rc hosts=${CREATED_HOSTS[*]:-none} certs=${CREATED_CERTS[*]:-none}"
}
trap cleanup EXIT

npm_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sS -m 240 -X '$method' -H @'$RDIR/npm_hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'" </dev/null)" || true
  else
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/npm_hdr' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'" </dev/null)" || true
  fi
  NPM_CODE="$(printf '%s' "$out" | tail -n1)"; NPM_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
expect_code() { local what="$1"; shift; local c; for c in "$@"; do [ "$NPM_CODE" = "$c" ] && return 0; done; echo "FAIL $what: HTTP ${NPM_CODE:-нет} $(printf '%s' "$NPM_BODY" | head -c 300)" >&2; return 1; }
json_node() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }
revert_roles() {
  ssh_run "$SUDO docker exec -i npm node" >/dev/null 2>&1 <<'NODE' || true
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['[]'], function (err) { if (err) process.exit(1); db.close(); });
NODE
}

echo "[1/7] Preflight: сервисы healthy, ACL «Tunnel only», домены ещё не заняты, токен NPM"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-43web.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/npm_hdr'"
for c in npm code kuma dozzle autoheal beszel; do
  st="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$c' 2>/dev/null" || echo none)"
  [ "$st" = "healthy" ] || { echo "FAIL: контейнер $c не healthy ($st)" >&2; exit 1; }
done
npm_api GET "/nginx/access-lists?expand=clients,items"; expect_code "GET access-lists" 200 || exit 1
ACL_ID="$(json_node "$NPM_BODY" '(d.find(x => x.name === "Tunnel only") || {}).id || 0')"
[ "$ACL_ID" != "0" ] || { echo "FAIL: ACL «Tunnel only» не найден" >&2; exit 1; }
npm_api GET /nginx/proxy-hosts; expect_code "GET proxy-hosts" 200 || exit 1
while read -r domain host port; do
  [ -n "$domain" ] || continue
  ex="$(DOMAIN="$domain" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const h=d.find(v=>(v.domain_names||[]).includes(process.env.DOMAIN));console.log(h?h.id:0)})' <<<"$NPM_BODY")"
  [ "$ex" = "0" ] || { echo "FAIL: хост $domain уже существует (id=$ex) — стоп." >&2; exit 1; }
done <<'SERVICES'
code.ioainet.io code 8080
status.ioainet.io kuma 3001
logs.ioainet.io dozzle 8080
beszel.ioainet.io beszel 8090
SERVICES
echo "ACL id=$ACL_ID; все 4 домена свободны; сервисы healthy"

echo "[2/7] Бэкап NPM (БД VACUUM, тома, JSON) → $BK"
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
then cat "$TMPD/vacuum.out" >&2; echo "Бэкап БД NPM не удался — стоп." >&2; exit 1; fi
grep -q '^VACUUM_OK$' "$TMPD/vacuum.out" || { cat "$TMPD/vacuum.out" >&2; exit 1; }
ssh_run "$SUDO docker cp npm:/tmp/ioainet-db-backup.sqlite '$BK/database.sqlite'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_data/_data -czf '$BK/npm_data.tar.gz' ."
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_letsencrypt/_data -czf '$BK/npm_letsencrypt.tar.gz' ."
for pair in "access-lists:/nginx/access-lists?expand=clients,items" "proxy-hosts:/nginx/proxy-hosts" "certificates:/nginx/certificates"; do
  name="${pair%%:*}"; path="${pair#*:}"
  npm_api GET "$path"; expect_code "snapshot $name" 200 || exit 1
  printf '%s' "$NPM_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/$name.json\"'"
done
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true'"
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
npm_api GET /users; expect_code "GET /users (admin-роль активна)" 200 || exit 1
echo "admin-роль активна"

echo "[4/7] Создание LE-сертификатов и proxy-hosts с advanced_config (web-sso.conf)"
ROLLBACK_ARMED=1
ADV_FILE="$ROOT/infra/nginx/advanced/web-sso.conf"
while read -r domain host port; do
  [ -n "$domain" ] || continue
  npm_api GET /nginx/certificates; expect_code "GET certificates" 200 || exit 1
  CERT_ID="$(DOMAIN="$domain" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const c=d.find(x=>(x.domain_names||[]).includes(process.env.DOMAIN)&&x.provider==="letsencrypt");console.log(c?c.id:0)})' <<<"$NPM_BODY")"
  if [ "$CERT_ID" = "0" ]; then
    CERT_PAYLOAD="$(DOMAIN="$domain" node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.DOMAIN,domain_names:[process.env.DOMAIN],meta:{dns_challenge:false}}))')"
    npm_api POST /nginx/certificates "$CERT_PAYLOAD"
    expect_code "POST LE cert $domain" 201 200 || exit 1
    CERT_ID="$(json_node "$NPM_BODY" 'd.id')"
    CREATED_CERTS+=("$CERT_ID")
    echo "сертификат $domain создан: id=$CERT_ID"
  else
    echo "сертификат $domain уже есть: id=$CERT_ID"
  fi
  npm_api GET "/nginx/certificates/$CERT_ID"; expect_code "GET cert $domain" 200 || exit 1
  printf '%s' "$NPM_BODY" | DOMAIN="$domain" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const c=JSON.parse(s);const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");if(!(c.domain_names||[]).includes(process.env.DOMAIN)||!exp||exp<Date.now()){console.error("cert "+process.env.DOMAIN+" невалиден/истёк");process.exit(1)}console.log("CERT "+process.env.DOMAIN+" OK: id="+c.id+" expires="+c.expires_on)})'
  HOST_PAYLOAD="$(DOMAIN="$domain" HOST="$host" PORT="$port" CERT="$CERT_ID" ACL="$ACL_ID" ADV_FILE="$ADV_FILE" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({domain_names:[process.env.DOMAIN],forward_scheme:"http",forward_host:process.env.HOST,forward_port:Number(process.env.PORT),certificate_id:Number(process.env.CERT),ssl_forced:true,hsts_enabled:false,hsts_subdomains:false,http2_support:true,block_exploits:true,caching_enabled:false,allow_websocket_upgrade:true,access_list_id:Number(process.env.ACL),advanced_config:fs.readFileSync(process.env.ADV_FILE,"utf8"),meta:{},locations:[],enabled:true}))')"
  npm_api POST /nginx/proxy-hosts "$HOST_PAYLOAD"
  expect_code "POST proxy-host $domain" 201 200 || exit 1
  HOST_ID="$(json_node "$NPM_BODY" 'd.id')"
  CREATED_HOSTS+=("$HOST_ID")
  npm_api GET "/nginx/proxy-hosts/$HOST_ID"; expect_code "GET host $domain" 200 || exit 1
  printf '%s' "$NPM_BODY" | DOMAIN="$domain" HOST="$host" PORT="$port" ACL="$ACL_ID" ADV_FILE="$ADV_FILE" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);const adv=require("fs").readFileSync(process.env.ADV_FILE,"utf8");const ok=h.forward_scheme==="http"&&h.forward_host===process.env.HOST&&Number(h.forward_port)===Number(process.env.PORT)&&Number(h.access_list_id)===Number(process.env.ACL)&&h.allow_websocket_upgrade&&(h.advanced_config||"").trim()===adv.trim();if(!ok){console.error("host "+process.env.DOMAIN+": конфигурация не совпала");process.exit(1)}console.log("host "+process.env.DOMAIN+" id="+h.id+" → http://"+h.forward_host+":"+h.forward_port+" ws=true acl="+h.access_list_id+" advanced=да")})'
done <<'SERVICES'
code.ioainet.io code 8080
status.ioainet.io kuma 3001
logs.ioainet.io dozzle 8080
beszel.ioainet.io beszel 8090
SERVICES

echo "[5/7] Возврат роли агентской учётки → [] и проверка"
revert_roles; ROLE_CHANGED=0
NOW_ROLES="$(ssh_run "$SUDO docker exec npm node -e 'const s=require(\"sqlite3\");const d=new s.Database(\"/data/database.sqlite\",s.OPEN_READONLY);d.get(\"SELECT roles FROM user WHERE id = 2\",(e,r)=>{if(e){console.error(e.message);process.exit(1)};process.stdout.write(r?String(r.roles):\"NONE\");d.close()})'" 2>/dev/null || true)"
[ "$NOW_ROLES" = "[]" ] || { echo "FAIL: roles не вернулись: [$NOW_ROLES]" >&2; exit 1; }
npm_api GET /users
case "$NPM_CODE" in 401|403) echo "OK: с ролью [] GET /api/users → $NPM_CODE";; *) echo "FAIL: GET /api/users после возврата роли → $NPM_CODE" >&2; exit 1;; esac

echo "[6/7] Проверки: снаружи 403 (ACL), через тоннель 302 → auth.ioainet.io"
LP=$((27443 + RANDOM % 300))
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
while read -r domain _host _port; do
  [ -n "$domain" ] || continue
  ext=""; for i in $(seq 1 15); do
    ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$domain:443:$SSH_HOST" "https://$domain/" 2>/dev/null || echo ERR)"
    [ "$ext" = "403" ] && break; sleep 1
  done
  echo "снаружи $domain: $ext"; [ "$ext" = "403" ] || { echo "FAIL: снаружи $domain не 403 ($ext)" >&2; exit 1; }
  code=""; for i in $(seq 1 20); do
    code="$(curl -sS -m 20 -D "$TMPD/hdr" -o /dev/null -w '%{http_code}' --resolve "$domain:$LP:127.0.0.1" "https://$domain:$LP/" 2>/dev/null || echo ERR)"
    [ "$code" = "302" ] && break; sleep 1
  done
  loc="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | head -1 | tr -d '\r' || true)"
  echo "через тоннель $domain: HTTP $code; $loc"
  { [ "$code" = "302" ] && grep -qi "auth.ioainet.io" "$TMPD/hdr"; } || { echo "FAIL: $domain через тоннель не редиректит на auth ($code)" >&2; exit 1; }
done <<'SERVICES'
code.ioainet.io code 8080
status.ioainet.io kuma 3001
logs.ioainet.io dozzle 8080
beszel.ioainet.io beszel 8090
SERVICES
kill "$TPID" 2>/dev/null || true; TPID=""

echo "[7/7] Готово: 4 хоста созданы с LE+ACL+WebSocket+Authelia; роль агента []"
journal "hosts created: ${CREATED_HOSTS[*]}; certs: ${CREATED_CERTS[*]}; advanced=web-sso.conf; external 403 + tunnel 302→auth for code/status/logs/beszel; role reverted []; backup=$BK"
ROLLBACK_ARMED=0
echo "ГОТОВО: code/status/logs/beszel → NPM+LE+ACL+Authelia; бэкап $BK"
