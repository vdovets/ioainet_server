#!/usr/bin/env bash
# Проверки core.ioainet.io и auth.ioainet.io после Authelia (forward-auth + SSO 2FA):
#   снаружи 403/301 (ACL), через тоннель: auth 200 (портал), core 302 → auth; TLS валиден; порты 2222/80/443.
# Секреты не печатаются (для сверки ACL берётся сессионный токен NPM, если он есть).
# Запуск: bash scripts/ioainet-verify-core.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
DOMAIN=${DOMAIN:-core.ioainet.io}
AUTH_DOMAIN=${AUTH_DOMAIN:-auth.ioainet.io}
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
LOCAL_PORT=${LOCAL_PORT:-$((25043 + RANDOM % 400))}
SOCKS_PORT=${SOCKS_PORT:-$((25543 + RANDOM % 400))}
TMPD="$(mktemp -d)"; PIDS=()
cleanup() {
  local p
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null || true; done
  rm -rf "$TMPD"
}
trap cleanup EXIT
umask 077

fail=0
check() { # check <name> <expected-regex> <actual>
  local name="$1" want="$2" got="$3"
  if printf '%s' "$got" | grep -Eq "$want"; then echo "OK   $name: $got"; else echo "FAIL $name: $got (ожидалось $want)" >&2; fail=1; fi
}
http() { # http <url> [curl args...] -> HTTP_CODE (ERR при сбое сети/TLS), -D <headers> in TMPD/hdr
  local url="$1"; shift
  local code=""
  rm -f "$TMPD/hdr"
  if code="$(curl -sS -m 20 -o "$TMPD/last.html" -D "$TMPD/hdr" -w '%{http_code}' "$@" "$url" 2>"$TMPD/curlerr")"; then
    HTTP_CODE="$code"
  else
    HTTP_CODE="ERR"; cat "$TMPD/curlerr" >&2 || true
  fi
}

echo "[1/7] DNS"
check "DNS $DOMAIN" '^212\.108\.82\.12$' "$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk 'NR==1{print $1}' || true)"
check "DNS $AUTH_DOMAIN" '^212\.108\.82\.12$' "$(getent ahostsv4 "$AUTH_DOMAIN" 2>/dev/null | awk 'NR==1{print $1}' || true)"

echo "[2/7] Снаружи: ACL закрывает хосты (HTTPS 403, HTTP → редирект)"
http "https://$DOMAIN/" --resolve "$DOMAIN:443:$SSH_HOST"
check "снаружи $DOMAIN HTTPS" '^403$' "$HTTP_CODE"
http "http://$DOMAIN/" --resolve "$DOMAIN:80:$SSH_HOST"
check "снаружи $DOMAIN HTTP → HTTPS" '^(301|308)$' "$HTTP_CODE"
http "https://$AUTH_DOMAIN/" --resolve "$AUTH_DOMAIN:443:$SSH_HOST"
check "снаружи $AUTH_DOMAIN HTTPS" '^403$' "$HTTP_CODE"
http "http://$AUTH_DOMAIN/" --resolve "$AUTH_DOMAIN:80:$SSH_HOST"
check "снаружи $AUTH_DOMAIN HTTP → HTTPS" '^(301|308)$' "$HTTP_CODE"

echo "[3/7] Тоннель (forward 127.0.0.1:$LOCAL_PORT → сервер :443)"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LOCAL_PORT:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
PIDS+=($!)
sleep 2
http "https://$AUTH_DOMAIN:$LOCAL_PORT/" --resolve "$AUTH_DOMAIN:$LOCAL_PORT:127.0.0.1"
check "через тоннель $AUTH_DOMAIN (портал Authelia)" '^200$' "$HTTP_CODE"
if grep -qi 'authelia' "$TMPD/last.html"; then echo "OK   содержимое $AUTH_DOMAIN (Authelia)"; else echo "FAIL содержимое $AUTH_DOMAIN не похоже на Authelia" >&2; fail=1; fi
http "https://$DOMAIN:$LOCAL_PORT/" --resolve "$DOMAIN:$LOCAL_PORT:127.0.0.1"
check "через тоннель $DOMAIN без сессии (редирект на auth)" '^302$' "$HTTP_CODE"
loc="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | tr -d '\r' | head -1 || true)"
if printf '%s' "$loc" | grep -qi "$AUTH_DOMAIN"; then echo "OK   $DOMAIN Location: $loc"; else echo "FAIL $DOMAIN Location не указывает на $AUTH_DOMAIN: ${loc:-нет}" >&2; fail=1; fi

echo "[4/7] Тоннель SOCKS (127.0.0.1:$SOCKS_PORT → IP сервера)"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -D "127.0.0.1:$SOCKS_PORT" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
PIDS+=($!)
sleep 2
http "https://$AUTH_DOMAIN/" --socks5-hostname "127.0.0.1:$SOCKS_PORT"
check "через SOCKS $AUTH_DOMAIN" '^200$' "$HTTP_CODE"
http "https://$DOMAIN/" --socks5-hostname "127.0.0.1:$SOCKS_PORT"
check "через SOCKS $DOMAIN без сессии" '^302$' "$HTTP_CODE"
loc2="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | tr -d '\r' | head -1 || true)"
if printf '%s' "$loc2" | grep -qi "$AUTH_DOMAIN"; then echo "OK   $DOMAIN (SOCKS) Location: $loc2"; else echo "FAIL $DOMAIN (SOCKS) Location не указывает на $AUTH_DOMAIN" >&2; fail=1; fi

echo "[5/7] TLS через тоннель ($DOMAIN и $AUTH_DOMAIN)"
for d in "$DOMAIN" "$AUTH_DOMAIN"; do
  tls="$(echo | timeout 15 openssl s_client -connect "127.0.0.1:$LOCAL_PORT" -servername "$d" -verify_hostname "$d" 2>/dev/null || true)"
  cert="$(printf '%s\n' "$tls" | openssl x509 -noout -subject -issuer -dates 2>/dev/null || true)"
  if [ -n "$cert" ]; then echo "$cert" | sed "s/^/TLS $d: /"; else echo "FAIL TLS $d: сертификат не получен" >&2; fail=1; fi
  check "TLS $d verify" 'Verify return code: 0' "$(printf '%s\n' "$tls" | grep -m1 'Verify return code' || true)"
  if printf '%s\n' "$tls" | openssl x509 -noout -checkend 86400 >/dev/null 2>&1; then echo "OK   TLS $d: срок > суток"; else echo "FAIL TLS $d: истекает/не читается" >&2; fail=1; fi
done

echo "[6/7] Сверка NPM ACL «Tunnel only» со сниппетом tunnel-only.conf"
if [ -s "$TOKEN_FILE" ]; then
  TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
  RDIR="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" 'mktemp -d /tmp/ioainet-npm.XXXXXX')"
  printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "umask 077; cat > '$RDIR/hdr'"
  out="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "curl -sS -m 30 -H @'$RDIR/hdr' 'http://127.0.0.1:81/api/nginx/access-lists?expand=clients,items'" 2>/dev/null || true)"
  ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  expect_addrs="$(grep -E '^allow ' "$ROOT/infra/nginx/snippets/tunnel-only.conf" | sed -E 's/^allow\s+([^;]+);.*/\1/' | sort | tr '\n' ',' )"
  got_addrs="$(printf '%s' "$out" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{const l=JSON.parse(s);const a=l.find(x=>x.name==="Tunnel only");if(!a){console.log("NO_ACL");process.exit(0)}console.log((a.clients||[]).filter(c=>c.directive==="allow").map(c=>c.address).sort().join(","))}catch(e){console.log("PARSE_ERR")}})' 2>/dev/null || true)"
  if [ "$expect_addrs" = "$got_addrs" ]; then echo "OK   ACL Tunnel only совпадает со сниппетом: $got_addrs"; else echo "WARN сверка ACL: сниппет=[$expect_addrs], NPM=[$got_addrs] (токен NPM мог истечь)" >&2; fi
else
  echo "WARN сверка ACL пропущена: нет $TOKEN_FILE"
fi

echo "[7/7] Внешний скан портов (разрешены 2222 80 443) и IPv6"
if scan_out="$(HOST="$SSH_HOST" ALLOWED="2222 80 443" PORTS="22 2222 80 443 81 9443 3389 3000 3001 3080 8080 9000 8000 2375" bash "$ROOT/scripts/ioainet-portscan.sh" 2>&1)"; then
  echo "$scan_out"
else
  echo "$scan_out" >&2; fail=1
fi
v6="$(getent ahostsv6 "$DOMAIN" || true)"
if [ -n "$v6" ]; then echo "INFO IPv6 AAAA для $DOMAIN есть: $(printf '%s\n' "$v6" | head -1)"; else echo "INFO IPv6: AAAA у $DOMAIN нет — IPv6-скан не применим"; fi

if [ "$fail" = "0" ]; then
  echo "VERIFY OK: $DOMAIN снаружи 403 / через тоннель 302→$AUTH_DOMAIN; $AUTH_DOMAIN через тоннель 200, снаружи 403; TLS валиден; порты 2222/80/443."
else
  echo "VERIFY FAIL: см. FAIL выше." >&2
  exit 1
fi
