#!/usr/bin/env bash
# План 6.2 (этап 1, без смены DNS): перенести статику spiral.stratum.is с old host на new VPS,
# поднять стек spiral-site (read-only, без портов), создать NPM-хост spiral.stratum.is → spiral-site:80
# без SSL (DNS пока на старом хосте; LE-сертификат/SSL включаются после смены A-записи владельцем).
# Бэкап → перенос → Portainer → NPM host → проверки по Host-заголовку → откат при ошибке.
# Запуск: bash scripts/ioainet-spiral-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NEW_KEY=${NEW_KEY:-/root/ioainet_server_key}; NEW_HOST=${NEW_HOST:-212.108.82.12}; NEW_USER=${NEW_USER:-ioainet}
OLD_KEY=${OLD_KEY:-/workspace/ops/ssh/id_ed25519_stratum}; OLD_HOST=${OLD_HOST:-172.20.0.1}; OLD_USER=${OLD_USER:-agent}
SELF_IP=${SELF_IP:-212.108.82.12}; DOMAIN=${DOMAIN:-spiral.stratum.is}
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
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/spiral-site-$TS"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s spiral-site: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0; EP_ID=0; STACK_ID=0; CREATED_STACK=0; CREATED_HOST=0; HOST_ID=0; OLD_HTML=0
RDIR="$(ssh_new 'mktemp -d /tmp/ioainet-spiral.XXXXXX')"
printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_new "umask 077; cat > '$RDIR/pt_hdr'"
printf 'Authorization: Bearer %s\n' "$NPM_TOKEN" | ssh_new "umask 077; cat > '$RDIR/npm_hdr'"
PT_CODE=""; PT_BODY=""; NPM_CODE=""; NPM_BODY=""
pt_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_new "umask 077; cat > '$RDIR/pt_body'"
    out="$(ssh_new "curl -sk -m 120 -H @'$RDIR/pt_hdr' -X '$method' -H 'Content-Type: application/json' --data-binary @'$RDIR/pt_body' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  else
    out="$(ssh_new "curl -sk -m 60 -H @'$RDIR/pt_hdr' -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  PT_CODE="$(printf '%s' "$out" | tail -n1)"; PT_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
npm_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_new "umask 077; cat > '$RDIR/npm_body'"
    out="$(ssh_new "curl -sS -m 120 -H @'$RDIR/npm_hdr' -X '$method' -H 'Content-Type: application/json' --data-binary @'$RDIR/npm_body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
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
  echo "FAIL: откат spiral-site (rc=$rc)" >&2
  if [ "$CREATED_HOST" = 1 ] && [ "$HOST_ID" != 0 ]; then npm_api DELETE "/nginx/proxy-hosts/$HOST_ID"; fi
  if [ "$CREATED_STACK" = 1 ] && [ "$STACK_ID" != 0 ]; then pt_api DELETE "/stacks/$STACK_ID?endpointId=$EP_ID"; fi
  if [ "$OLD_HTML" = 1 ]; then ssh_new "$SUDO sh -c 'rm -rf /opt/stacks/spiral-site/html && cp -a \"$BK/html.before\" /opt/stacks/spiral-site/html'" || true; fi
  ssh_new "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  journal "rollback (backup /opt/backups/spiral-site-$TS)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/7] Preflight + перенос/скан html spiral с old host"
ssh_new "$SUDO test -d /opt/stacks/monitor/kuma-data" || true
pt_api GET /endpoints; [ "$PT_CODE" = 200 ] || die "GET endpoints HTTP $PT_CODE"
EP_ID="$(json_expr "$PT_BODY" '(d.find(e=>e.Name==="local")||{}).Id||0')"; [ "$EP_ID" != 0 ] || die "нет endpoint local"
pt_api GET /stacks; [ "$PT_CODE" = 200 ] || die "GET stacks HTTP $PT_CODE"
EXISTS="$(json_expr "$PT_BODY" 'd.some(x=>x.Name==="spiral-site")?1:0')"; [ "$EXISTS" = 0 ] || die "стек spiral-site уже есть — не перезаписываю"
if ssh_new "$SUDO docker inspect spiral-site >/dev/null 2>&1"; then die "контейнер spiral-site уже есть"; fi
npm_api GET /nginx/proxy-hosts; [ "$NPM_CODE" = 200 ] || die "NPM GET proxy-hosts HTTP $NPM_CODE"
if printf '%s' "$NPM_BODY" | grep -q "\"$DOMAIN\""; then die "NPM-хост $DOMAIN уже существует"; fi
ssh_old "$SUDO tar -C /opt/stacks/spiral-site/html -czf - ." > "$TMPD/html.tar.gz"
tar -tzf "$TMPD/html.tar.gz" > "$TMPD/list.txt"
if grep -qE '(^/|(^|/)\.\.(/|$))' "$TMPD/list.txt"; then die "html: подозрительные пути"; fi
if grep -qE '(^|/)\.[^/]+|\.(bak|map|zip|tar|gz|sql|sqlite|env)([^/]*)$' "$TMPD/list.txt"; then die "html: скрытый/бэкап/секретный файл"; fi
mkdir -p "$TMPD/htmlscan"; tar -xzf "$TMPD/html.tar.gz" -C "$TMPD/htmlscan"
[ -s "$TMPD/htmlscan/index.html" ] || die "нет index.html"
if grep -RIniE '(api[_-]?key|secret|passwd|password|token)[[:space:]]*[:=]|bearer[[:space:]]+[a-z0-9._~+/=-]{20,}|authorization[[:space:]]*:|BEGIN [A-Z ]*PRIVATE KEY' "$TMPD/htmlscan" >/dev/null 2>&1; then die "html: найдены секретоподобные строки — стоп"; fi
echo "html OK: $(wc -l < "$TMPD/list.txt") записей tar"

echo "[2/7] Бэкап → $BK"
ssh_new "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
if ssh_new "$SUDO test -d /opt/stacks/spiral-site/html"; then OLD_HTML=1; ssh_new "$SUDO cp -a /opt/stacks/spiral-site/html '$BK/html.before'"; fi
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
ARMED=1

echo "[3/7] Раскладка /opt/stacks/spiral-site"
ssh_new "$SUDO mkdir -p /opt/stacks/spiral-site/html"
ssh_new "$SUDO tar -C /opt/stacks/spiral-site/html -zxf -" < "$TMPD/html.tar.gz"
ssh_new "$SUDO tee /opt/stacks/spiral-site/nginx.conf >/dev/null" < "$ROOT/infra/spiral/nginx.conf"
ssh_new "$SUDO tee /opt/stacks/spiral-site/docker-compose.yml >/dev/null" < "$ROOT/infra/spiral/docker-compose.yml"
ssh_new "$SUDO sh -c 'chown -R root:root /opt/stacks/spiral-site && chmod -R a+rX /opt/stacks/spiral-site/html && chmod 644 /opt/stacks/spiral-site/nginx.conf /opt/stacks/spiral-site/docker-compose.yml'"
ssh_new "$SUDO docker compose -f /opt/stacks/spiral-site/docker-compose.yml config -q" || die "compose spiral-site не валиден"

echo "[4/7] Стек spiral-site через Portainer"
PT_PAYLOAD="$(node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:"spiral-site",stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:[]}))' "$ROOT/infra/spiral/docker-compose.yml")"
pt_api POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PT_PAYLOAD"
case "$PT_CODE" in 200|201) ;; *) die "создание стека HTTP $PT_CODE";; esac
STACK_ID="$(json_expr "$PT_BODY" 'd.Id||0')"; [ "$STACK_ID" != 0 ] || die "нет Id стека"; CREATED_STACK=1
st="none"; for i in $(seq 1 40); do st="$(ssh_new "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' spiral-site 2>/dev/null" || echo none)"; [ "$st" = healthy ] && break; sleep 2; done
[ "$st" = healthy ] || { ssh_new "$SUDO docker logs --tail 30 spiral-site 2>&1" >&2 || true; die "spiral-site не healthy ($st)"; }
echo "stack id=$STACK_ID healthy"

echo "[5/7] NPM-хост $DOMAIN → http://spiral-site:80 (HTTP, без SSL до смены DNS)"
HOST_PAYLOAD="$(DOMAIN="$DOMAIN" node -e 'process.stdout.write(JSON.stringify({domain_names:[process.env.DOMAIN],forward_scheme:"http",forward_host:"spiral-site",forward_port:80,certificate_id:0,ssl_forced:false,hsts_enabled:false,hsts_subdomains:false,http2_support:false,block_exploits:true,caching_enabled:false,allow_websocket_upgrade:false,access_list_id:0,advanced_config:"",meta:{},locations:[],enabled:true}))')"
npm_api POST /nginx/proxy-hosts "$HOST_PAYLOAD"
case "$NPM_CODE" in 200|201) ;; *) die "POST proxy-host HTTP $NPM_CODE $(printf '%s' "$NPM_BODY" | head -c 300)";; esac
HOST_ID="$(json_expr "$NPM_BODY" 'd.id||0')"; [ "$HOST_ID" != 0 ] || die "нет id host"; CREATED_HOST=1
echo "host id=$HOST_ID"

echo "[6/7] Проверки: контейнер, NPM по Host-заголовку на новом VPS (DNS старого хоста не трогаем)"
ssh_new "$SUDO docker exec spiral-site wget -q -O - http://127.0.0.1/ | grep -qi '<html'" || die "контейнер не отдаёт HTML"
code="$(curl -sS -m 15 -o "$TMPD/page.html" -w '%{http_code}' --resolve "$DOMAIN:80:$SELF_IP" "http://$DOMAIN/" || echo ERR)"
echo "новый VPS по Host $DOMAIN: HTTP $code"
[ "$code" = 200 ] || die "ожидали 200 по Host-заголовку, получили $code"
grep -qi '<html' "$TMPD/page.html" || die "ответ не HTML"
code_en="$(curl -sS -m 15 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:80:$SELF_IP" "http://$DOMAIN/en/" || echo ERR)"
code_hist="$(curl -sS -m 15 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:80:$SELF_IP" "http://$DOMAIN/history.html" || echo ERR)"
echo "en/=$code_en history=$code_hist"; [ "$code_en" = 200 ] && [ "$code_hist" = 200 ] || die "страницы сайта не все 200"
curl -sS -m 15 -D "$TMPD/hdr" -o /dev/null --resolve "$DOMAIN:80:$SELF_IP" "http://$DOMAIN/" | true
grep -qi 'x-content-type-options: nosniff' "$TMPD/hdr" || die "нет security headers"

echo "[7/7] Готово (DNS/SSL ждут владельца); бэкап $BK"
DONE=1
journal "spiral-site deployed (этап 1, DNS старый не тронут): stack=$STACK_ID host=$HOST_ID HTTP; html 8 файлов с old host; ожидает A-запись $DOMAIN→$SELF_IP от владельца и затем LE+SSL; backup=$BK"
echo "ГОТОВО: spiral-site на новом VPS (HTTP по Host-заголовку 200); DNS $DOMAIN пока старый (82.23.177.216); владельцу сменить A-запись → $SELF_IP, затем выпустить LE/SSL; бэкап $BK"
