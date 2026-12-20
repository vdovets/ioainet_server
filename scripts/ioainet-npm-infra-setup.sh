#!/usr/bin/env bash
# Portainer через NPM на infra.ioainet.io — фаза агента:
#   1) бэкап NPM (sqlite + тома + снимки API) и файла стека nginx (Portainer API)
#   2) обновить стек nginx id=1 (Portainer API): подключить сеть portainer_default (npm → portainer:9443)
#   3) LE-сертификат infra.ioainet.io; proxy host infra.ioainet.io → https://portainer:9443
#      (WebSockets, ACL «Tunnel only», без advanced_config)
#   4) проверки: portainer резолвится из npm; снаружи infra 403; через тоннель — Portainer 200
# Advanced-конфиг (Authelia forward-auth) вносит ВЛАДЕЛЕЦ: NPM UI → infra.ioainet.io → Advanced = infra/nginx/advanced/infra.conf
# (NPM разрешает advanced_config только роли admin; агентская учётка не админ.)
# Откат: удалить созданные хост/сертификат и вернуть прежний stack-файл nginx.
# Запуск: bash scripts/ioainet-npm-infra-setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export INFRA_DOMAIN=${INFRA_DOMAIN:-infra.ioainet.io}
SELF_IP=${SELF_IP:-212.108.82.12}
NPM_TOKEN_FILE="${NPM_TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
NPM_EXP_FILE="${NPM_EXP_FILE:-$ROOT/secrets/npm_session_token_expires}"
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/infra-portainer-$TS"
umask 077

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s npm-infra: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"
RDIR=""; STACK_CHANGED=0; CERT_ID=0; HOST_ID=0; CREATED_CERT=0; CREATED_HOST=0; ROLLED_BACK=0; ROLLBACK_ARMED=0

# --- preflight: токены, DNS, утилиты
[[ -s "$NPM_TOKEN_FILE" && -s "$NPM_EXP_FILE" ]] || { echo "Нет сессионного токена NPM; выполните bash scripts/ioainet-npm-agent-login.sh" >&2; exit 1; }
[[ -s "$PT_TOKEN_FILE" ]] || { echo "Нет токена Portainer ($PT_TOKEN_FILE)" >&2; exit 1; }
NPM_TOKEN="$(tr -d '\n\r' < "$NPM_TOKEN_FILE")"
NPM_EXPIRES="$(tr -d '\n\r' < "$NPM_EXP_FILE")"
node -e 'const e=Date.parse(process.argv[1]); if(!e || e-Date.now()<120000){console.error("NPM-сессия истекла: bash scripts/ioainet-npm-agent-login.sh");process.exit(1)}' "$NPM_EXPIRES" || exit 1
PT_TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
DNS_IP="$(getent ahosts "$INFRA_DOMAIN" 2>/dev/null | awk 'NR==1{print $1}')"
[ "$DNS_IP" = "$SELF_IP" ] || { echo "FAIL DNS $INFRA_DOMAIN: [$DNS_IP], ожидаем $SELF_IP" >&2; exit 1; }
echo "DNS $INFRA_DOMAIN → $DNS_IP OK"

RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-infra.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$NPM_TOKEN" | ssh_run "umask 077; cat > '$RDIR/npm_hdr'"
printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "umask 077; cat > '$RDIR/pt_hdr'"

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
pt_api() { # pt_api <method> <path> [payload-json] -> PT_CODE, PT_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/pt_body'"
    out="$(ssh_run "curl -sk -m 240 -X '$method' -H @'$RDIR/pt_hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/pt_body' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  else
    out="$(ssh_run "curl -sk -m 60 -X '$method' -H @'$RDIR/pt_hdr' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  PT_CODE="$(printf '%s' "$out" | tail -n1)"; PT_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
expect_npm() { local what="$1"; shift; local c; for c in "$@"; do [ "$NPM_CODE" = "$c" ] && return 0; done; echo "FAIL $what: HTTP ${NPM_CODE:-нет} $(printf '%s' "$NPM_BODY" | head -c 300)" >&2; return 1; }
expect_pt()  { local what="$1"; shift; local c; for c in "$@"; do [ "$PT_CODE" = "$c" ] && return 0; done; echo "FAIL $what: HTTP ${PT_CODE:-нет} $(printf '%s' "$PT_BODY" | head -c 300)" >&2; return 1; }
json_node() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }

wait_npm() {
  local i st a=0
  for i in $(seq 1 90); do
    st="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' npm 2>/dev/null" || echo none)"
    if [ "$st" = "healthy" ]; then a=$((a+1)); [ "$a" -ge 2 ] && { npm_api GET /nginx/proxy-hosts; [ "$NPM_CODE" = "200" ] && return 0; }; else a=0; fi
    sleep 2
  done
  echo "FAIL: npm не поднялся healthy/API 200" >&2; return 1
}

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат сделанного в этом запуске:" >&2
  if [ "$CREATED_HOST" = "1" ] && [ "$HOST_ID" != "0" ]; then npm_api DELETE "/nginx/proxy-hosts/$HOST_ID"; echo "delete infra host $HOST_ID: HTTP ${NPM_CODE:-нет}" >&2; fi
  if [ "$CREATED_CERT" = "1" ] && [ "$CERT_ID" != "0" ]; then npm_api DELETE "/nginx/certificates/$CERT_ID"; echo "delete infra cert $CERT_ID: HTTP ${NPM_CODE:-нет}" >&2; fi
  if [ "$STACK_CHANGED" = "1" ]; then
    pt_api PUT "/stacks/1?endpointId=3" "$STACK_PAYLOAD_OLD"; echo "restore nginx stack: HTTP ${PT_CODE:-нет}" >&2
    wait_npm && echo "npm снова healthy (прежний stack-файл)" >&2
  fi
  journal "rollback: host=$HOST_ID cert=$CERT_ID stack_restored=$STACK_CHANGED"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi
  [ -n "$RDIR" ] && ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD"
}
trap on_exit EXIT

# --- [1/6] preflight API и текущее состояние
echo "[1/6] Preflight: Portainer stack 1 (nginx), NPM ACL, отсутствие хоста $INFRA_DOMAIN"
pt_api GET /stacks/1/file
expect_pt "GET stack 1 file" 200 || exit 1
STACK_CONTENT_OLD="$(json_node "$PT_BODY" 'd.StackFileContent || ""')"
grep -q 'portainer_default' <<<"$STACK_CONTENT_OLD" && { echo "FAIL: в стеке nginx уже есть portainer_default — проверьте, не применено ли уже" >&2; exit 1; }
grep -q '/snippets:/snippets:ro' <<<"$STACK_CONTENT_OLD" || { echo "FAIL: в стеке nginx нет тома /snippets — сначала deploy-auth" >&2; exit 1; }
STACK_PAYLOAD_OLD="$(STACK_FILE="$STACK_CONTENT_OLD" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:[],prune:false}))')"
grep -q 'portainer_default' "$ROOT/infra/nginx/docker-compose.yml" || { echo "FAIL: в $ROOT/infra/nginx/docker-compose.yml нет portainer_default" >&2; exit 1; }
STACK_PAYLOAD_NEW="$(STACK_FILE="$(cat "$ROOT/infra/nginx/docker-compose.yml")" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:[],prune:false}))')"

npm_api GET "/nginx/access-lists?expand=clients,items"
expect_npm "GET access-lists (токен)" 200 || exit 1
ACL_ID="$(json_node "$NPM_BODY" '(d.find(x => x.name === "Tunnel only") || {}).id || 0')"
[ "$ACL_ID" != "0" ] || { echo "FAIL: ACL «Tunnel only» не найден" >&2; exit 1; }
npm_api GET /nginx/proxy-hosts
expect_npm "GET proxy-hosts" 200 || exit 1
HOST_ID="$(json_node "$NPM_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.INFRA_DOMAIN)) || {}).id || 0')"
if [ "$HOST_ID" != "0" ]; then
  printf '%s' "$NPM_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const h=l.find(x=>(x.domain_names||[]).includes(process.env.INFRA_DOMAIN));console.log("INFO: хост уже есть id="+h.id+" adv_len="+((h.advanced_config||"").length))})'
  echo "Хост $INFRA_DOMAIN уже существует — скрипт создаёт только новый; дальнейшие шаги (сертификат/хост) пропущу, если он полон. Стоп для безопасности." >&2
  exit 1
fi
echo "ACL id=$ACL_ID; $INFRA_DOMAIN ещё не настроен — ок"
ROLLBACK_ARMED=1

# --- [2/6] бэкап NPM + stack-файла nginx
echo "[2/6] Бэкап в $BK"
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
printf '%s' "$STACK_CONTENT_OLD" | ssh_run "$SUDO tee '$BK/nginx-stack-file-before.yml' >/dev/null"
ssh_run "$SUDO chmod 600 '$BK/database.sqlite' '$BK/npm_data.tar.gz' '$BK/npm_letsencrypt.tar.gz' '$BK/nginx-stack-file-before.yml'"
for pair in "access-lists:/nginx/access-lists?expand=clients,items" "proxy-hosts:/nginx/proxy-hosts" "certificates:/nginx/certificates"; do
  name="${pair%%:*}"; path="${pair#*:}"
  npm_api GET "$path"; expect_npm "snapshot $name" 200 || exit 1
  printf '%s' "$NPM_BODY" | ssh_run "$SUDO tee '$BK/$name.json' >/dev/null"
  ssh_run "$SUDO chmod 600 '$BK/$name.json'"
done
echo "Бэкап готов: $BK"

# --- [3/6] сеть portainer_default для npm (через Portainer API)
echo "[3/6] Обновляю стек nginx (сеть portainer_default для npm)"
pt_api PUT "/stacks/1?endpointId=3" "$STACK_PAYLOAD_NEW"
expect_pt "PUT stack 1" 200 || exit 1
STACK_CHANGED=1
wait_npm || exit 1
echo "npm healthy; проверяю резолв portainer из npm"
host_ip="$(ssh_run "$SUDO docker exec npm node -e 'require(\"dns\").lookup(\"portainer\",{all:true},(e,a)=>{if(e){console.error(e.message);process.exit(1)};console.log(a.map(x=>x.address).join(\",\"))})'")" || { echo "FAIL: npm не резолвит portainer" >&2; exit 1; }
echo "portainer резолвится из npm: $host_ip"
# NPM-прокси после рестарта: core через тоннель должен по-прежнему отвечать (200 или 302 на auth)
LP2=$((25943 + RANDOM % 300)); CPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP2:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & CPID=$!
sleep 2
core_code="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "core.ioainet.io:$LP2:127.0.0.1" "https://core.ioainet.io:$LP2/" 2>/dev/null || echo ERR)"
auth_code="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "auth.ioainet.io:$LP2:127.0.0.1" "https://auth.ioainet.io:$LP2/" 2>/dev/null || echo ERR)"
[ -n "$CPID" ] && kill "$CPID" 2>/dev/null || true; CPID=""
echo "после обновления стека: core через тоннель=$core_code (ждём 302/200), auth=$auth_code (ждём 200)"
case "$core_code" in 200|302) ;; *) echo "FAIL: core через тоннель не отвечает ($core_code)" >&2; exit 1;; esac
[ "$auth_code" = "200" ] || { echo "FAIL: auth через тоннель не 200 ($auth_code)" >&2; exit 1; }

# --- [4/6] сертификат и прокси-хост infra.ioainet.io → https://portainer:9443
echo "[4/6] LE-сертификат и proxy host $INFRA_DOMAIN → https://portainer:9443 (ACL Tunnel only, WebSockets)"
npm_api GET /nginx/certificates
expect_npm "GET certificates" 200 || exit 1
CERT_ID="$(json_node "$NPM_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.INFRA_DOMAIN) && x.provider === "letsencrypt") || {}).id || 0')"
if [ "$CERT_ID" = "0" ]; then
  CERT_PAYLOAD="$(node -e 'process.stdout.write(JSON.stringify({provider:"letsencrypt",nice_name:process.env.INFRA_DOMAIN,domain_names:[process.env.INFRA_DOMAIN],meta:{dns_challenge:false}}))')"
  npm_api POST /nginx/certificates "$CERT_PAYLOAD"
  expect_npm "POST certificates (LE $INFRA_DOMAIN)" 201 200 || exit 1
  CERT_ID="$(json_node "$NPM_BODY" 'd.id')"
  CREATED_CERT=1
  echo "Сертификат создан: id=$CERT_ID"
else
  echo "Сертификат уже есть: id=$CERT_ID"
fi
npm_api GET "/nginx/certificates/$CERT_ID"
expect_npm "GET certificate $CERT_ID" 200 || exit 1
printf '%s' "$NPM_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const c=JSON.parse(s);const exp=Date.parse((c.expires_on||"").replace(" ","T")+"Z");if(!(c.domain_names||[]).includes(process.env.INFRA_DOMAIN)||!exp||exp<Date.now()){console.error("cert infra невалиден/истёк");process.exit(1)}console.log("CERT $INFRA_DOMAIN OK: id="+c.id+" expires="+c.expires_on)})'

HOST_PAYLOAD="$(CERT="$CERT_ID" ACL="$ACL_ID" node -e 'process.stdout.write(JSON.stringify({
  domain_names:[process.env.INFRA_DOMAIN], forward_scheme:"https", forward_host:"portainer", forward_port:9443,
  certificate_id:Number(process.env.CERT), ssl_forced:true, hsts_enabled:false, hsts_subdomains:false,
  http2_support:true, block_exploits:true, caching_enabled:false, allow_websocket_upgrade:true,
  access_list_id:Number(process.env.ACL), advanced_config:"", meta:{}, locations:[], enabled:true
}))')"
npm_api POST /nginx/proxy-hosts "$HOST_PAYLOAD"
expect_npm "POST proxy-hosts (infra)" 201 200 || exit 1
HOST_ID="$(json_node "$NPM_BODY" 'd.id')"
CREATED_HOST=1
echo "Proxy host infra создан: id=$HOST_ID"
npm_api GET "/nginx/proxy-hosts/$HOST_ID"
expect_npm "GET infra host" 200 || exit 1
printf '%s' "$NPM_BODY" | ACL="$ACL_ID" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);const ok=h.forward_scheme==="https"&&h.forward_host==="portainer"&&Number(h.forward_port)===9443&&Number(h.access_list_id)===Number(process.env.ACL)&&h.allow_websocket_upgrade;if(!ok){console.error("infra host: конфигурация не совпала");process.exit(1)}console.log("infra host: id="+h.id+" forward="+h.forward_scheme+"://"+h.forward_host+":"+h.forward_port+" acl="+h.access_list_id+" ws="+h.allow_websocket_upgrade+" advanced_config="+((h.advanced_config||"").trim()?"задан":"пуст (ждёт владельца)"));})'

# --- [5/6] проверки фазы агента
echo "[5/6] Проверки"
portainer_direct="$(ssh_run "$SUDO docker exec npm node -e 'const https=require(\"https\");const r=https.get({host:\"portainer\",port:9443,path:\"/\",rejectUnauthorized:false},res=>{console.log(\"PORTAINER_HTTP\",res.statusCode);res.resume()});r.on(\"error\",e=>{console.log(\"ERR\",e.message);process.exit(1)});setTimeout(()=>process.exit(0),8000)'" || true)"
echo "из npm к portainer:9443: $portainer_direct"
echo "$portainer_direct" | grep -q 'PORTAINER_HTTP' || { echo "FAIL: npm не достучался до portainer:9443" >&2; exit 1; }
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$INFRA_DOMAIN:443:$SSH_HOST" "https://$INFRA_DOMAIN/" 2>/dev/null || echo ERR)"
echo "Снаружи $INFRA_DOMAIN: $ext (ожидаем 403 — ACL)"
[ "$ext" = "403" ] || { echo "FAIL: снаружи $INFRA_DOMAIN не 403" >&2; exit 1; }
LP=$((26443 + RANDOM % 400)); TPID=""
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
infra_code="$(curl -sS -m 25 -o "$TMPD/infra.html" -w '%{http_code}' --resolve "$INFRA_DOMAIN:$LP:127.0.0.1" "https://$INFRA_DOMAIN:$LP/" 2>"$TMPD/err" || echo ERR)"
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true; TPID=""
echo "Через тоннель $INFRA_DOMAIN (без Advanced): HTTP $infra_code"
if [ "$infra_code" = "200" ] && grep -qi 'portainer' "$TMPD/infra.html"; then echo "OK: страница Portainer отдаётся через NPM"; else echo "WARN: ожидался 200 с Portainer; получено HTTP $infra_code" >&2; fi

# --- [6/6] успех фазы агента + инструкция владельцу
ROLLBACK_ARMED=0
journal "agent phase done: stack1 updated (portainer_default), cert=$CERT_ID host=$HOST_ID forward=https://portainer:9443 ws=true acl=$ACL_ID advanced_config pending owner; external infra=403 tunnel infra=$infra_code; backup=$BK"
INFRA_ADV="$(cat "$ROOT/infra/nginx/advanced/infra.conf")"
echo "[6/6] Готово (фаза агента): сертификат infra=$CERT_ID, хост infra=$HOST_ID, бэкап $BK"
cat <<EOF

========== ВЛАДЕЛЕЦ: NPM UI (через тоннель, http://127.0.0.1:8081) ==========
NPM разрешает Advanced config только администратору.
1) Hosts → $INFRA_DOMAIN → Edit → вкладка Advanced — вставить блок и Save:
----------8<----------
$INFRA_ADV
--------8<----------
После сохранения напишите «готово» — проверю: снаружи infra 403, через тоннель infra → 302 на auth.ioainet.io; после входа с 2FA — Portainer.
Альтернатива: bash scripts/ioainet-npm-owner-apply-advanced.sh (скрытый ввод админ-пароля и 2FA).
EOF
