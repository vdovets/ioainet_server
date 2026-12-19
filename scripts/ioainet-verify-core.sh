#!/usr/bin/env bash
# Проверки core.ioainet.io: снаружи 403/301 (ACL), через тоннель 200 (forward + SOCKS),
# TLS валиден (Let's Encrypt), внешний скан портов (разрешены 2222/80/443). Секреты не нужны.
# Запуск: bash scripts/ioainet-verify-core.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
DOMAIN=${DOMAIN:-core.ioainet.io}
LOCAL_PORT=${LOCAL_PORT:-$((20443 + RANDOM % 500))}
SOCKS_PORT=${SOCKS_PORT:-$((21080 + RANDOM % 500))}
TMPD="$(mktemp -d)"; PIDS=()
cleanup() {
  local p
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null || true; done
  rm -rf "$TMPD"
}
trap cleanup EXIT

fail=0
check() { # check <name> <expected-regex> <actual>
  local name="$1" want="$2" got="$3"
  if printf '%s' "$got" | grep -Eq "$want"; then
    echo "OK   $name: $got"
  else
    echo "FAIL $name: $got (ожидалось $want)" >&2
    fail=1
  fi
}
http() { # http <url> [curl args...] -> HTTP_CODE (ERR при сбое сети/TLS)
  local url="$1"; shift
  local code=""
  if code="$(curl -sS -m 20 -o "$TMPD/last.html" -w '%{http_code}' "$@" "$url" 2>"$TMPD/curlerr")"; then
    HTTP_CODE="$code"
  else
    HTTP_CODE="ERR"
    cat "$TMPD/curlerr" >&2 || true
  fi
}

echo "[1/6] Снаружи: ACL должен закрыть core (HTTPS 403, HTTP → редирект)"
http "https://$DOMAIN/" --resolve "$DOMAIN:443:$SSH_HOST"
check "снаружи HTTPS" '^403$' "$HTTP_CODE"
http "http://$DOMAIN/" --resolve "$DOMAIN:80:$SSH_HOST"
check "снаружи HTTP → HTTPS" '^(301|308)$' "$HTTP_CODE"

echo "[2/6] Тоннель (forward 127.0.0.1:$LOCAL_PORT → сервер :443)"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LOCAL_PORT:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
PIDS+=($!)
sleep 2
http "https://$DOMAIN:$LOCAL_PORT/" --resolve "$DOMAIN:$LOCAL_PORT:127.0.0.1"
check "через тоннель (forward) HTTPS" '^200$' "$HTTP_CODE"
if grep -qi 'ioainet' "$TMPD/last.html"; then
  echo "OK   содержимое портала (ioainet)"
else
  echo "FAIL содержимое портала не похоже на core" >&2; fail=1
fi

echo "[3/6] Тоннель (SOCKS 127.0.0.1:$SOCKS_PORT → IP сервера)"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -D "127.0.0.1:$SOCKS_PORT" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
PIDS+=($!)
sleep 2
http "https://$DOMAIN/" --socks5-hostname "127.0.0.1:$SOCKS_PORT"
check "через тоннель (SOCKS, IP сервера)" '^200$' "$HTTP_CODE"

echo "[4/6] TLS через тоннель"
tls="$(echo | timeout 15 openssl s_client -connect "127.0.0.1:$LOCAL_PORT" -servername "$DOMAIN" -verify_hostname "$DOMAIN" 2>/dev/null || true)"
cert="$(printf '%s\n' "$tls" | openssl x509 -noout -subject -issuer -dates 2>/dev/null || true)"
if [ -n "$cert" ]; then
  echo "$cert" | sed 's/^/TLS: /'
else
  echo "FAIL TLS: сертификат не получен" >&2; fail=1
fi
verify_rc="$(printf '%s\n' "$tls" | grep -m1 'Verify return code' || true)"
check "TLS verify" 'Verify return code: 0' "$verify_rc"
if printf '%s\n' "$tls" | openssl x509 -noout -checkend 86400 >/dev/null 2>&1; then
  echo "OK   TLS: срок действия больше суток"
else
  echo "FAIL TLS: сертификат истекает/не читается" >&2; fail=1
fi

echo "[5/6] Внешний скан портов (разрешены 2222 80 443)"
if scan_out="$(HOST="$SSH_HOST" ALLOWED="2222 80 443" PORTS="22 2222 80 443 81 9443 3389 3000 3001 3080 8080 9000 8000 2375" bash "$ROOT/scripts/ioainet-portscan.sh" 2>&1)"; then
  echo "$scan_out"
else
  echo "$scan_out" >&2; fail=1
fi

echo "[6/6] IPv6"
v6="$(getent ahostsv6 "$DOMAIN" || true)"
if [ -n "$v6" ]; then
  echo "INFO IPv6 AAAA есть: $(printf '%s\n' "$v6" | head -1)"
else
  echo "INFO IPv6: AAAA у $DOMAIN нет — IPv6-скан не применим"
fi

if [ "$fail" = "0" ]; then
  echo "VERIFY OK: $DOMAIN снаружи закрыт (403), через тоннель 200, TLS валиден, порты 2222/80/443."
else
  echo "VERIFY FAIL: см. FAIL выше." >&2
  exit 1
fi
