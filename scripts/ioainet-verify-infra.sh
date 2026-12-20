#!/usr/bin/env bash
# Проверка infra.ioainet.io (Portainer за NPM + Authelia forward-auth):
#   снаружи 403 (ACL «Tunnel only»), через тоннель без сессии 302 → auth.ioainet.io, TLS валиден, npm→portainer:9443 отвечает.
# До вставки Advanced-конфига владельцем шаг [3/5] вернёт FAIL (через тоннель будет 200 Portainer) — это ожидаемо.
# Запуск: bash scripts/ioainet-verify-infra.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
DOMAIN=${DOMAIN:-infra.ioainet.io}
AUTH_DOMAIN=${AUTH_DOMAIN:-auth.ioainet.io}

fails=0
ok()   { echo "OK   $1"; }
fail() { echo "FAIL $1" >&2; fails=$((fails + 1)); }
TMPD="$(mktemp -d)"; PID=""
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null || true; rm -rf "$TMPD"; }
trap cleanup EXIT
LP=$((26643 + RANDOM % 400))

echo "[1/5] DNS"
ip="$(getent ahosts "$DOMAIN" 2>/dev/null | awk 'NR==1{print $1}')"
if [ "$ip" = "$SSH_HOST" ]; then ok "DNS $DOMAIN: $ip"; else fail "DNS $DOMAIN: [$ip], ожидали $SSH_HOST"; fi

echo "[2/5] Снаружи: ACL закрывает хост (HTTPS 403, HTTP → редирект)"
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$SSH_HOST" "https://$DOMAIN/" 2>/dev/null || echo ERR)"
if [ "$ext" = "403" ]; then ok "снаружи $DOMAIN HTTPS: 403"; else fail "снаружи $DOMAIN HTTPS: $ext (ожидали 403)"; fi
exth="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:80:$SSH_HOST" "http://$DOMAIN/" 2>/dev/null || echo ERR)"
case "$exth" in 301|302|308) ok "снаружи $DOMAIN HTTP → HTTPS: $exth";; *) fail "снаружи $DOMAIN HTTP: $exth";; esac

echo "[3/5] Тоннель (forward 127.0.0.1:$LP → сервер :443)"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & PID=$!
sleep 2
code="$(curl -sS -m 25 -D "$TMPD/hdr" -o "$TMPD/body" -w '%{http_code}' --resolve "$DOMAIN:$LP:127.0.0.1" "https://$DOMAIN:$LP/" 2>"$TMPD/err" || echo ERR)"
loc="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | head -1 | tr -d '\r' || true)"
echo "через тоннель $DOMAIN: HTTP $code; $loc"
if [ "$code" = "302" ] && grep -qi "$AUTH_DOMAIN" "$TMPD/hdr"; then ok "без сессии редирект на $AUTH_DOMAIN (Authelia)"; else fail "ожидали 302 → $AUTH_DOMAIN (Advanced-конфиг infra владельцем ещё не вставлен?)"; fi
tls="$(echo | openssl s_client -connect "127.0.0.1:$LP" -servername "$DOMAIN" -verify_hostname "$DOMAIN" 2>&1 || true)"
if echo "$tls" | grep -q "Verify return code: 0 (ok)"; then ok "TLS $DOMAIN verify ok"; else fail "TLS $DOMAIN не прошёл проверку"; fi
if echo "$tls" | grep -qi "subject=.*$DOMAIN"; then ok "TLS subject содержит $DOMAIN"; else fail "TLS subject не содержит $DOMAIN"; fi

echo "[4/5] NPM → Portainer (из контейнера npm)"
res="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "sudo -n docker exec npm node -e 'const https=require(\"https\");const r=https.get({host:\"portainer\",port:9443,path:\"/\",rejectUnauthorized:false},res=>{console.log(\"PORTAINER_HTTP\",res.statusCode);res.resume()});r.on(\"error\",e=>{console.log(\"ERR\",e.message);process.exit(1)});setTimeout(()=>process.exit(0),8000)'" 2>/dev/null || true)"
if echo "$res" | grep -q 'PORTAINER_HTTP'; then ok "npm → portainer:9443: $res"; else fail "npm → portainer:9443: $res"; fi

echo "[5/5] Итог"
if [ "$fails" -eq 0 ]; then
  echo "VERIFY-INFRA OK: $DOMAIN снаружи 403; через тоннель 302 → $AUTH_DOMAIN; TLS валиден; Portainer доступен из npm."
else
  echo "VERIFY-INFRA FAIL: $fails проверок не прошло." >&2; exit 1
fi
