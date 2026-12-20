#!/usr/bin/env bash
# Владелец применяет Advanced-конфиг NPM (forward-auth Authelia) СВОИМИ правами администратора:
#   скрытый ввод email/пароля/кода 2FA → сессия NPM (API) → PUT advanced_config для auth.ioainet.io и core.ioainet.io
#   → проверки scripts/ioainet-verify-core.sh.
# Пароль, код 2FA и сессионный токен не печатаются и не сохраняются на диск (только временный header 600 на сервере, удаляется).
# Альтернатива без скрипта: вставить те же блоки в NPM UI (Hosts → Edit → вкладка Advanced → Save).
# Запуск: bash scripts/ioainet-npm-owner-apply-advanced.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
export DOMAIN=${DOMAIN:-core.ioainet.io}
export AUTH_DOMAIN=${AUTH_DOMAIN:-auth.ioainet.io}
export INFRA_DOMAIN=${INFRA_DOMAIN:-infra.ioainet.io}
export DSH_DOMAIN=${DSH_DOMAIN:-dsh.ioainet.io}

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s npm-owner-advanced: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
umask 077
CORE_ADV="$(cat "$ROOT/infra/nginx/advanced/core.conf")"
AUTH_ADV="$(cat "$ROOT/infra/nginx/advanced/auth.conf")"
INFRA_ADV="$(cat "$ROOT/infra/nginx/advanced/infra.conf")"
DSH_ADV="$(cat "$ROOT/infra/nginx/advanced/dsh.conf")"
export CORE_ADV AUTH_ADV INFRA_ADV DSH_ADV

# --- вход администратора NPM (скрытый ввод; ничего не печатается)
read -r -p "Email администратора NPM [vdovets@gmail.com]: " EMAIL
EMAIL=${EMAIL:-vdovets@gmail.com}
printf 'Пароль администратора NPM (ввод скрыт): ' >&2; IFS= read -rs PW; printf '\n' >&2
[ -n "$PW" ] || { echo "пустой пароль — отменено" >&2; exit 1; }
LOGIN="$(EMAIL="$EMAIL" PW="$PW" node -e 'process.stdout.write(JSON.stringify({identity:process.env.EMAIL,secret:process.env.PW}))')"
unset PW
RESP="$(printf '%s' "$LOGIN" | ssh_run "umask 077; curl -sS -m 30 -X POST 'http://127.0.0.1:81/api/tokens' -H 'Content-Type: application/json' --data-binary @-")" || true
unset LOGIN
NEED2FA="$(printf '%s' "$RESP" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.log("err");process.exit(0)};console.log(d.requires_2fa?"yes":"no")})')"
if [ "$NEED2FA" = "yes" ]; then
  CHALLENGE="$(printf '%s' "$RESP" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);process.stdout.write(d.challenge_token||"")})')"
  printf 'Код 2FA NPM (ввод скрыт): ' >&2; IFS= read -rs CODE; printf '\n' >&2
  LOGIN2="$(CHALLENGE="$CHALLENGE" CODE="$CODE" node -e 'process.stdout.write(JSON.stringify({challenge_token:process.env.CHALLENGE,code:process.env.CODE}))')"
  unset CHALLENGE CODE
  RESP="$(printf '%s' "$LOGIN2" | ssh_run "umask 077; curl -sS -m 30 -X POST 'http://127.0.0.1:81/api/tokens/2fa' -H 'Content-Type: application/json' --data-binary @-")" || true
  unset LOGIN2
fi
TOKEN="$(printf '%s' "$RESP" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("NPM login: не JSON");process.exit(1)};if(!d.token){console.error("NPM login failed");process.exit(1)};process.stdout.write(d.token)})')" || { echo "Вход администратора NPM не выполнен (проверьте email/пароль/2FA)." >&2; exit 1; }
unset RESP
echo "Вход администратора NPM выполнен (токен не печатается)."

RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-npm.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
unset TOKEN
AUTH_APPLIED=0; CORE_APPLIED=0; INFRA_APPLIED=0; DSH_APPLIED=0; AUTH_OLD_PAYLOAD=""; CORE_OLD_PAYLOAD=""; INFRA_OLD_PAYLOAD=""; DSH_OLD_PAYLOAD=""; AUTH_ID=0; CORE_ID=0; INFRA_ID=0; DSH_ID=0

cleanup() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "Ошибка — возвращаю прежние Advanced-конфиги (если менял):" >&2
    if [ "$AUTH_APPLIED" = "1" ] && [ -n "$AUTH_OLD_PAYLOAD" ]; then api PUT "/nginx/proxy-hosts/$AUTH_ID" "$AUTH_OLD_PAYLOAD" >/dev/null 2>&1 || echo "restore auth: HTTP ${API_CODE:-нет}" >&2; fi
    if [ "$CORE_APPLIED" = "1" ] && [ -n "$CORE_OLD_PAYLOAD" ]; then api PUT "/nginx/proxy-hosts/$CORE_ID" "$CORE_OLD_PAYLOAD" >/dev/null 2>&1 || echo "restore core: HTTP ${API_CODE:-нет}" >&2; fi
    if [ "$INFRA_APPLIED" = "1" ] && [ -n "$INFRA_OLD_PAYLOAD" ]; then api PUT "/nginx/proxy-hosts/$INFRA_ID" "$INFRA_OLD_PAYLOAD" >/dev/null 2>&1 || echo "restore infra: HTTP ${API_CODE:-нет}" >&2; fi
    if [ "$DSH_APPLIED" = "1" ] && [ -n "$DSH_OLD_PAYLOAD" ]; then api PUT "/nginx/proxy-hosts/$DSH_ID" "$DSH_OLD_PAYLOAD" >/dev/null 2>&1 || echo "restore dsh: HTTP ${API_CODE:-нет}" >&2; fi
  fi
  ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
}
trap cleanup EXIT

api() { # api <method> <path> [payload-json] -> API_CODE, API_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  else
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/hdr' -w '\n%{http_code}' 'http://127.0.0.1:81/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
payload_from_host() { # payload_from_host <host-json> <advanced-config>
  printf '%s' "$1" | ADV="$2" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(JSON.stringify({
    domain_names:h.domain_names, forward_scheme:h.forward_scheme, forward_host:h.forward_host, forward_port:h.forward_port,
    certificate_id:h.certificate_id, ssl_forced:h.ssl_forced, hsts_enabled:h.hsts_enabled||false, hsts_subdomains:h.hsts_subdomains||false,
    http2_support:h.http2_support||false, block_exploits:h.block_exploits||false, caching_enabled:h.caching_enabled||false,
    allow_websocket_upgrade:h.allow_websocket_upgrade||false, access_list_id:h.access_list_id,
    advanced_config:process.env.ADV, meta:{}, locations:h.locations||[], enabled:h.enabled!==false
  }))})'
}

echo "[1/4] Читаю хосты NPM"
api GET /nginx/proxy-hosts
[ "$API_CODE" = "200" ] || { echo "GET proxy-hosts: HTTP ${API_CODE:-нет}" >&2; exit 1; }
AUTH_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const h=l.find(x=>(x.domain_names||[]).includes(process.env.AUTH_DOMAIN));process.stdout.write(h?String(h.id):"0")})')"
CORE_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const h=l.find(x=>(x.domain_names||[]).includes(process.env.DOMAIN));process.stdout.write(h?String(h.id):"0")})')"
[ "$AUTH_ID" != "0" ] && [ "$CORE_ID" != "0" ] || { echo "не найден хост auth или core (auth=$AUTH_ID core=$CORE_ID)" >&2; exit 1; }
INFRA_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const h=l.find(x=>(x.domain_names||[]).includes(process.env.INFRA_DOMAIN));process.stdout.write(h?String(h.id):"0")})')"
DSH_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const h=l.find(x=>(x.domain_names||[]).includes(process.env.DSH_DOMAIN));process.stdout.write(h?String(h.id):"0")})')"
echo "auth host id=$AUTH_ID; core host id=$CORE_ID; infra host id=$INFRA_ID; dsh host id=$DSH_ID"

echo "[2/4] Advanced-конфиг auth.ioainet.io"
api GET "/nginx/proxy-hosts/$AUTH_ID"
[ "$API_CODE" = "200" ] || { echo "GET auth host: HTTP ${API_CODE:-нет}" >&2; exit 1; }
AUTH_HOST_JSON="$API_BODY"
AUTH_OLD_PAYLOAD="$(payload_from_host "$AUTH_HOST_JSON" "$(printf '%s' "$AUTH_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(h.advanced_config||"")})')")"
if [ "$(printf '%s' "$AUTH_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write((h.advanced_config||"").trim()===process.env.AUTH_ADV.trim()?"same":"diff")})')" = "same" ]; then
  echo "auth: уже совпадает — пропускаю"
else
  AUTH_NEW_PAYLOAD="$(payload_from_host "$AUTH_HOST_JSON" "$AUTH_ADV")"
  api PUT "/nginx/proxy-hosts/$AUTH_ID" "$AUTH_NEW_PAYLOAD"
  case "$API_CODE" in 200|201) AUTH_APPLIED=1;; *) echo "PUT auth: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
  echo "auth: Advanced-конфиг применён"
fi

echo "[3/4] Advanced-конфиг core.ioainet.io (forward-auth Authelia + зеркало ACL)"
api GET "/nginx/proxy-hosts/$CORE_ID"
[ "$API_CODE" = "200" ] || { echo "GET core host: HTTP ${API_CODE:-нет}" >&2; exit 1; }
CORE_HOST_JSON="$API_BODY"
CORE_OLD_PAYLOAD="$(payload_from_host "$CORE_HOST_JSON" "$(printf '%s' "$CORE_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(h.advanced_config||"")})')")"
if [ "$(printf '%s' "$CORE_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write((h.advanced_config||"").trim()===process.env.CORE_ADV.trim()?"same":"diff")})')" = "same" ]; then
  echo "core: уже совпадает — пропускаю"
else
  CORE_NEW_PAYLOAD="$(payload_from_host "$CORE_HOST_JSON" "$CORE_ADV")"
  api PUT "/nginx/proxy-hosts/$CORE_ID" "$CORE_NEW_PAYLOAD"
  case "$API_CODE" in 200|201) CORE_APPLIED=1;; *) echo "PUT core: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
  echo "core: Advanced-конфиг применён"
fi

if [ "$INFRA_ID" != "0" ]; then
echo "[3b/4] Advanced-конфиг infra.ioainet.io (Portainer + Authelia, WebSocket)"
api GET "/nginx/proxy-hosts/$INFRA_ID"
[ "$API_CODE" = "200" ] || { echo "GET infra host: HTTP ${API_CODE:-нет}" >&2; exit 1; }
INFRA_HOST_JSON="$API_BODY"
INFRA_OLD_PAYLOAD="$(payload_from_host "$INFRA_HOST_JSON" "$(printf '%s' "$INFRA_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(h.advanced_config||"")})')")"
if [ "$(printf '%s' "$INFRA_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write((h.advanced_config||"").trim()===process.env.INFRA_ADV.trim()?"same":"diff")})')" = "same" ]; then
  echo "infra: уже совпадает — пропускаю"
else
  INFRA_NEW_PAYLOAD="$(payload_from_host "$INFRA_HOST_JSON" "$INFRA_ADV")"
  api PUT "/nginx/proxy-hosts/$INFRA_ID" "$INFRA_NEW_PAYLOAD"
  case "$API_CODE" in 200|201) INFRA_APPLIED=1;; *) echo "PUT infra: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
  echo "infra: Advanced-конфиг применён"
fi
fi

if [ "$DSH_ID" != "0" ]; then
echo "[3c/4] Advanced-конфиг dsh.ioainet.io (DSH Web UI + Authelia, WebSocket)"
api GET "/nginx/proxy-hosts/$DSH_ID"
[ "$API_CODE" = "200" ] || { echo "GET dsh host: HTTP ${API_CODE:-нет}" >&2; exit 1; }
DSH_HOST_JSON="$API_BODY"
DSH_OLD_PAYLOAD="$(payload_from_host "$DSH_HOST_JSON" "$(printf '%s' "$DSH_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(h.advanced_config||"")})')")"
if [ "$(printf '%s' "$DSH_HOST_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write((h.advanced_config||"").trim()===process.env.DSH_ADV.trim()?"same":"diff")})')" = "same" ]; then
  echo "dsh: уже совпадает — пропускаю"
else
  DSH_NEW_PAYLOAD="$(payload_from_host "$DSH_HOST_JSON" "$DSH_ADV")"
  api PUT "/nginx/proxy-hosts/$DSH_ID" "$DSH_NEW_PAYLOAD"
  case "$API_CODE" in 200|201) DSH_APPLIED=1;; *) echo "PUT dsh: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
  echo "dsh: Advanced-конфиг применён"
fi
fi

echo "[4/4] Проверки (verify-core, verify-infra)"
api GET "/nginx/proxy-hosts/$CORE_ID"
[ "$API_CODE" = "200" ] || { echo "GET core после обновления: HTTP ${API_CODE:-нет}" >&2; exit 1; }
printf '%s' "$API_BODY" | CORE_ADV="$CORE_ADV" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);if((h.advanced_config||"").trim()!==process.env.CORE_ADV.trim()){console.error("core advanced_config не совпал");process.exit(1)}console.log("core: advanced_config OK")})'

bash "$ROOT/scripts/ioainet-verify-core.sh"
if [ "$INFRA_ID" != "0" ]; then bash "$ROOT/scripts/ioainet-verify-infra.sh"; fi
if [ "$DSH_ID" != "0" ] && [ -x "$ROOT/scripts/ioainet-verify-dsh.sh" ]; then bash "$ROOT/scripts/ioainet-verify-dsh.sh"; fi
journal "owner applied advanced config via API: auth=$AUTH_ID core=$CORE_ID infra=$INFRA_ID dsh=$DSH_ID; verify passed"
echo "Готово: forward-auth включён (core, infra); откройте через тоннель (SOCKS 127.0.0.1:1080) https://core.ioainet.io или https://infra.ioainet.io → редирект на https://auth.ioainet.io; войдите и зарегистрируйте TOTP."
