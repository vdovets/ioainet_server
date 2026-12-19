#!/usr/bin/env bash
# Настройка Portainer и Nginx Proxy Manager (NPM) на сервере ioainet + хост core.ioainet.io.
# Запуск после scripts/ioainet-deploy-first.sh (portainer/npm/portal подняты, порты loopback).
#   bash scripts/ioainet-setup-pm.sh
# Что делает (идемпотентно):
#   1) Portainer: admin (пароль в secrets/portainer_admin_password, 600), API-токен агенту
#      (secrets/portainer_api_token, 600); 2FA включает владелец в UI через тоннель.
#   2) NPM: смена дефолтного admin@example.com/changeme на info@ioainet.io + свой пароль
#      (secrets/npm_admin_password, 600), Access List «Tunnel only» (127.0.0.1/32 + 172.16.0.0/12),
#      Let's Encrypt для core.ioainet.io, proxy host → http://portal:80, ssl_forced.
#   3) Проверка: извне 443/80 → 403/301, через тоннель → 200; loopback-порты снаружи закрыты.
# Секреты не печатаются; логин-токены живут только в /tmp (600) и удаляются.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SEC="$ROOT/secrets"
DOMAIN=${DOMAIN:-core.ioainet.io}
LE_EMAIL=${LE_EMAIL:-info@ioainet.io}
mkdir -p "$SEC"; chmod 700 "$SEC"; umask 077

ssh_run() {
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
    -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}" \
    -o ConnectTimeout=10 -o BatchMode=yes \
    "$SSH_USER@$SSH_HOST" "$@"
}

journal() {
  local f="$ROOT/var/ops-journal.log"
  mkdir -p "$(dirname "$f")"
  printf '%s setup-pm: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$f" || true
}

TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"; [ -n "${TUNNEL_PID:-}" ] && kill "$TUNNEL_PID" 2>/dev/null || true' EXIT
genpw() { node -e 'process.stdout.write(require("crypto").randomBytes(16).toString("hex"))'; }

# api_call <base> <method> <path> <auth-header-value|""> <json-payload|"">
# Результат: API_CODE, API_BODY (тело); curl выполняется на сервере (loopback-порты).
api_call() {
  local base="$1" method="$2" path="$3" auth="$4" payload="$5"
  local cmd="umask 077; curl -sk -m 240 -sS -X '$method' '$base$path' -H 'Content-Type: application/json' -w '\\n%{http_code}'"
  [ -n "$auth" ] && cmd="$cmd -H 'Authorization: $auth'"
  out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" > "$TMPD/payload.json"
    out=$(ssh_run "$cmd --data-binary @-" < "$TMPD/payload.json")
  else
    out=$(ssh_run "$cmd")
  fi
  API_CODE=$(printf '%s' "$out" | tail -n1)
  API_BODY=$(printf '%s\n' "$out" | sed '$d')
}

json_get() { # json_get '<json>' '<node js expression on d>'
  local input="$1"
  node -e '
let s=""; process.stdin.on("data", c => s += c).on("end", () => {
  const d = JSON.parse(s);
  const v = eval(process.argv[1]);
  console.log(typeof v === "object" ? JSON.stringify(v) : v);
});' "$2" <<<"$input"
}

echo "[0/5] Ожидание Portainer :9443 и NPM :81 (loopback)"
ok=0
for i in $(seq 1 60); do
  a=$(ssh_run "curl -sk -m 5 -o /dev/null -w '%{http_code}' https://127.0.0.1:9443/api/system/status" || true)
  b=$(ssh_run "curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:81/api/ || true" || true)
  if [ "$a" = 200 ] && [ "$b" != 000 ] && [ -n "$b" ]; then ok=1; break; fi
  sleep 5
done
[ "$ok" = 1 ] || { echo "Portainer/NPM не отвечают на loopback" >&2; exit 1; }
echo "Portainer и NPM отвечают"

echo "[1/5] Portainer: admin + API-токен агента"
P_BASE="https://127.0.0.1:9443/api"
PT_PW_FILE="$SEC/portainer_admin_password"
PT_TOK_FILE="$SEC/portainer_api_token"
[ -s "$PT_PW_FILE" ] || { genpw > "$PT_PW_FILE"; chmod 600 "$PT_PW_FILE"; }
PT_PW="$(cat "$PT_PW_FILE")"
init_payload="$(PT_PW="$PT_PW" node -e 'console.log(JSON.stringify({Username:"admin",Password:process.env.PT_PW}))')"
api_call "$P_BASE" POST /users/admin/init "" "$init_payload"
if [ "$API_CODE" = 200 ] || [ "$API_CODE" = 201 ]; then
  echo "Portainer admin создан"
elif [ "$API_CODE" = 409 ]; then
  echo "Portainer admin уже создан — продолжаем"
elif [ "$API_CODE" = 403 ] || [ "$API_CODE" = 400 ]; then
  # Новые версии Portainer требуют X-Setup-Token из лога контейнера при первой инициализации.
  # Portainer >=2.43 печатает в лог строку «setup_token=<hex>» (или --no-setup-token).
  SETUP_TOK=$(ssh_run "sudo docker logs portainer 2>&1 | grep -oE 'setup_token=[A-Za-z0-9_-]+' | tail -1 | cut -d= -f2" || true)
  if [ -n "$SETUP_TOK" ]; then
    cmd="umask 077; curl -sk -m 30 -sS -X POST '$P_BASE/users/admin/init' -H 'Content-Type: application/json' -H 'X-Setup-Token: $SETUP_TOK' -w '\\n%{http_code}'"
    out=$(printf '%s' "$init_payload" | ssh_run "$cmd --data-binary @-")
    API_CODE=$(printf '%s' "$out" | tail -n1); API_BODY=$(printf '%s' "$out" | sed '$d')
    [ "$API_CODE" = 200 ] || [ "$API_CODE" = 201 ] || [ "$API_CODE" = 409 ] || { echo "Portainer init: $API_CODE $API_BODY" >&2; exit 1; }
    echo "Portainer admin создан (с setup-токеном)"
  else
    echo "Portainer init: $API_CODE $API_BODY (нужен X-Setup-Token?)" >&2; exit 1
  fi
else
  echo "Portainer init: $API_CODE $API_BODY" >&2; exit 1
fi

api_call "$P_BASE" POST /auth "" "$init_payload"
[ "$API_CODE" = 200 ] || { echo "Portainer auth: $API_CODE $API_BODY" >&2; exit 1; }
JWT="$(json_get "$API_BODY" 'd.jwt')"
tok_payload="$(PT_PW="$PT_PW" node -e 'console.log(JSON.stringify({description:"ioainet-agent",password:process.env.PT_PW}))')"
api_call "$P_BASE" POST /users/1/tokens "Bearer $JWT" "$tok_payload"
if [ "$API_CODE" = 200 ]; then
  PT_TOKEN="$(json_get "$API_BODY" 'd.rawAPIKey')"
  printf '%s' "$PT_TOKEN" > "$PT_TOK_FILE"; chmod 600 "$PT_TOK_FILE"
  echo "Portainer API-токен сохранён в secrets/portainer_api_token"
elif [ -s "$PT_TOK_FILE" ]; then
  PT_TOKEN="$(cat "$PT_TOK_FILE")"
  echo "Portainer API-токен уже был сохранён — используем его"
else
  echo "Portainer token: $API_CODE $API_BODY" >&2; exit 1
fi
api_call "$P_BASE" GET /users/me "Bearer $JWT" ""
[ "$API_CODE" = 200 ] || { echo "Portainer me: $API_CODE $API_BODY" >&2; exit 1; }
# Проверка API-токена (заголовок X-API-Key) через отдельный вызов.
cmd="umask 077; curl -sk -m 20 -sS -o /dev/null -w '%{http_code}' -H 'X-API-Key: $PT_TOKEN' '$P_BASE/users/me'"
code=$(ssh_run "$cmd")
[ "$code" = 200 ] && echo "Portainer API-токен работает (X-API-Key)" || { echo "Portainer API-токен не работает: $code" >&2; exit 1; }

echo "[2/5] NPM: смена дефолтной учётки на info@ioainet.io"
N_BASE="http://127.0.0.1:81/api"
N_PW_FILE="$SEC/npm_admin_password"
NEW_NPW_FILE="$SEC/.npm_admin_password.new"
[ -s "$N_PW_FILE" ] || { genpw > "$N_PW_FILE"; chmod 600 "$N_PW_FILE"; }
N_PW="$(cat "$N_PW_FILE")"
N_TOKEN=""
login_npm() { # login_npm <email> <password>
  local payload
  payload="$(ID="$1" SECRET="$2" node -e 'console.log(JSON.stringify({identity:process.env.ID,secret:process.env.SECRET}))')"
  api_call "$N_BASE" POST /tokens "" "$payload"
}
# 1) Уже настроенная учётка info@ioainet.io.
login_npm "$LE_EMAIL" "$N_PW"
if [ "$API_CODE" = 200 ] && [[ "$API_BODY" == *'"token"'* ]]; then
  N_TOKEN="$(json_get "$API_BODY" 'd.token')"
  echo "NPM: вход настроенной учёткой $LE_EMAIL"
else
  # 2) Новый NPM (>=2.17): мастер первого запуска — POST /api/users в setup-режиме.
  setup_payload="$(EMAIL="$LE_EMAIL" NEW="$N_PW" node -e 'console.log(JSON.stringify({name:"ioainet admin",nickname:"ioainet",email:process.env.EMAIL,auth:{type:"password",secret:process.env.NEW}}))')"
  api_call "$N_BASE" POST /users "" "$setup_payload"
  if [ "$API_CODE" = 201 ] || [ "$API_CODE" = 200 ]; then
    echo "NPM: первичный администратор создан (setup-режим)"
    login_npm "$LE_EMAIL" "$N_PW"
    [ "$API_CODE" = 200 ] || { echo "NPM login new email: $API_CODE $API_BODY" >&2; exit 1; }
    N_TOKEN="$(json_get "$API_BODY" 'd.token')"
  else
    # 3) Старый NPM с дефолтной учёткой admin@example.com / changeme.
    login_npm "admin@example.com" "changeme"
    if [ "$API_CODE" = 200 ] && [[ "$API_BODY" == *'"token"'* ]]; then
      echo "NPM: вход дефолтной учёткой — меняем пароль/почту"
      N_TOKEN="$(json_get "$API_BODY" 'd.token')"
      auth_payload="$(NEW="$N_PW" node -e 'console.log(JSON.stringify({type:"password",current:"changeme",secret:process.env.NEW}))')"
      api_call "$N_BASE" PUT /users/me/auth "Bearer $N_TOKEN" "$auth_payload"
      [ "$API_CODE" = 200 ] || { echo "NPM auth change: $API_CODE $API_BODY" >&2; exit 1; }
      login_npm "admin@example.com" "$N_PW"
      [ "$API_CODE" = 200 ] || { echo "NPM login new pw: $API_CODE $API_BODY" >&2; exit 1; }
      N_TOKEN="$(json_get "$API_BODY" 'd.token')"
      upd="$(EMAIL="$LE_EMAIL" node -e 'console.log(JSON.stringify({email:process.env.EMAIL,name:"ioainet admin"}))')"
      api_call "$N_BASE" PUT /users/me "Bearer $N_TOKEN" "$upd"
      [ "$API_CODE" = 200 ] || { echo "NPM user update: $API_CODE $API_BODY" >&2; exit 1; }
      login_npm "$LE_EMAIL" "$N_PW"
      [ "$API_CODE" = 200 ] || { echo "NPM login new email: $API_CODE $API_BODY" >&2; exit 1; }
      N_TOKEN="$(json_get "$API_BODY" 'd.token')"
    else
      echo "NPM: не удалось войти и создать первого администратора: $API_CODE $API_BODY" >&2; exit 1
    fi
  fi
fi

echo "[3/5] NPM: Access List «Tunnel only»"
api_call "$N_BASE" GET /nginx/access-lists "Bearer $N_TOKEN" ""
[ "$API_CODE" = 200 ] || { echo "NPM access-lists: $API_CODE $API_BODY" >&2; exit 1; }
ACL_ID="$(json_get "$API_BODY" '(d.find(x => x.name === "Tunnel only") || {}).id || 0')"
if [ "$ACL_ID" = 0 ]; then
  acl_payload='{"name":"Tunnel only","satisfy_any":false,"pass_auth":false,"items":[],"clients":[{"directive":"allow","address":"127.0.0.1/32"},{"directive":"allow","address":"172.16.0.0/12"}]}'
  api_call "$N_BASE" POST /nginx/access-lists "Bearer $N_TOKEN" "$acl_payload"
  [ "$API_CODE" = 201 ] || [ "$API_CODE" = 200 ] || { echo "NPM acl create: $API_CODE $API_BODY" >&2; exit 1; }
  ACL_ID="$(json_get "$API_BODY" 'd.id')"
  echo "Access List создан: id=$ACL_ID (allow 127.0.0.1/32, 172.16.0.0/12; deny all)"
else
  echo "Access List уже есть: id=$ACL_ID"
fi

echo "[4/5] NPM: сертификат Let's Encrypt + proxy host $DOMAIN → http://portal:80"
api_call "$N_BASE" GET /nginx/certificates "Bearer $N_TOKEN" ""
[ "$API_CODE" = 200 ] || { echo "NPM certificates: $API_CODE $API_BODY" >&2; exit 1; }
CERT_ID="$(DOM="$DOMAIN" json_get "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DOM)) || {}).id || 0')"
if [ "$CERT_ID" = 0 ]; then
  cert_payload="$(DOM="$DOMAIN" node -e 'console.log(JSON.stringify({provider:"letsencrypt",domain_names:[process.env.DOM],meta:{dns_challenge:false}}))')"
  echo "Запрос Let's Encrypt для $DOMAIN (может занять до минуты)…"
  api_call "$N_BASE" POST /nginx/certificates "Bearer $N_TOKEN" "$cert_payload"
  if [ "$API_CODE" != 201 ] && [ "$API_CODE" != 200 ]; then
    echo "NPM cert: $API_CODE $API_BODY" >&2; exit 1
  fi
  CERT_ID="$(json_get "$API_BODY" 'd.id')"
  echo "Сертификат создан: id=$CERT_ID"
else
  echo "Сертификат для $DOMAIN уже есть: id=$CERT_ID"
fi

api_call "$N_BASE" GET /nginx/proxy-hosts "Bearer $N_TOKEN" ""
[ "$API_CODE" = 200 ] || { echo "NPM proxy-hosts: $API_CODE $API_BODY" >&2; exit 1; }
HOST_ID="$(DOM="$DOMAIN" json_get "$API_BODY" '(d.find(x => (x.domain_names||[]).includes(process.env.DOM)) || {}).id || 0')"
host_payload="$(DOM="$DOMAIN" CERT="$CERT_ID" ACL="$ACL_ID" node -e 'console.log(JSON.stringify({
  domain_names:[process.env.DOM], forward_scheme:"http", forward_host:"portal", forward_port:80,
  certificate_id:Number(process.env.CERT), ssl_forced:true, hsts_enabled:false, hsts_subdomains:false,
  http2_support:true, block_exploits:true, caching_enabled:false, allow_websocket_upgrade:false,
  access_list_id:Number(process.env.ACL), advanced_config:"", meta:{}, locations:[], enabled:true
}))')"
if [ "$HOST_ID" = 0 ]; then
  api_call "$N_BASE" POST /nginx/proxy-hosts "Bearer $N_TOKEN" "$host_payload"
  [ "$API_CODE" = 201 ] || [ "$API_CODE" = 200 ] || { echo "NPM proxy host: $API_CODE $API_BODY" >&2; exit 1; }
  HOST_ID="$(json_get "$API_BODY" 'd.id')"
  echo "Proxy host создан: id=$HOST_ID"
else
  api_call "$N_BASE" PUT "/nginx/proxy-hosts/$HOST_ID" "Bearer $N_TOKEN" "$host_payload"
  [ "$API_CODE" = 200 ] || { echo "NPM proxy host update: $API_CODE $API_BODY" >&2; exit 1; }
  echo "Proxy host обновлён: id=$HOST_ID"
fi

echo "[5/5] Проверка: снаружи 403 (ACL) / 301, через тоннель 200, порты"
sleep 3
ext_https=$(curl -s -m 15 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$SSH_HOST" "https://$DOMAIN/" || true)
ext_http=$(curl -s -m 15 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:80:$SSH_HOST" "http://$DOMAIN/" || true)
echo "Снаружи: https=$ext_https http=$ext_http (ожидаем https=403, http=301/308)"
[[ "$ext_https" == "403" ]] || { echo "ОШИБКА: снаружи не 403 (ACL не сработал?)" >&2; exit 1; }

# Тоннель к NPM :443 на сервере (127.0.0.1) — как у владельца.
ssh -p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}" \
  -o ExitOnForwardFailure=yes -o BatchMode=yes -N -L 127.0.0.1:18443:127.0.0.1:443 "$SSH_USER@$SSH_HOST" &
TUNNEL_PID=$!
sleep 2
tun_code=$(curl -s -m 15 -o "$TMPD/core.html" -w '%{http_code}' --resolve "$DOMAIN:18443:127.0.0.1" "https://$DOMAIN:18443/" || true)
echo "Через тоннель: https=$tun_code (ожидаем 200)"
[[ "$tun_code" == "200" ]] || { echo "ОШИБКА: через тоннель не 200" >&2; exit 1; }
grep -qi "core" "$TMPD/core.html" || { echo "ОШИБКА: страница core не похожа на портал" >&2; exit 1; }
kill "$TUNNEL_PID" 2>/dev/null || true; unset TUNNEL_PID

# TLS-сертификат (issuer/срок) через тоннель — повторно поднимаем короткий тоннель.
ssh -p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}" \
  -o ExitOnForwardFailure=yes -o BatchMode=yes -N -L 127.0.0.1:18443:127.0.0.1:443 "$SSH_USER@$SSH_HOST" &
TUNNEL_PID=$!
sleep 2
cert_info=$(echo | timeout 15 openssl s_client -connect 127.0.0.1:18443 -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -subject -issuer -dates 2>/dev/null || true)
echo "$cert_info" | sed 's/^/TLS: /'
kill "$TUNNEL_PID" 2>/dev/null || true; unset TUNNEL_PID

bash "$ROOT/scripts/ioainet-portscan.sh" >/dev/null 2>&1 || true
HOST="$SSH_HOST" ALLOWED="2222 80 443" PORTS="22 2222 80 443 81 9443 3389 3000 3080 8080 9000 2375" bash "$ROOT/scripts/ioainet-portscan.sh" || true

journal "setup-pm done: portainer token, NPM admin, ACL=$ACL_ID cert=$CERT_ID host=$HOST_ID, $DOMAIN external=$ext_https tunnel=$tun_code"
echo "Готово. Владельцу: включить 2FA в Portainer/NPM через тоннель; пароли — secrets/portainer_admin_password, secrets/npm_admin_password (600)."
