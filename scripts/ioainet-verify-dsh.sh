#!/usr/bin/env bash
# Проверки dsh.ioainet.io после NPM-хоста + Advanced-конфига (Authelia forward-auth):
#   DNS; снаружи HTTPS 403 / HTTP 301; через тоннель dsh → 302 на auth.ioainet.io; auth 200;
#   TLS валиден (срок > суток); контейнер dsh healthy, портов наружу нет; npm → dsh:3080 (Host dsh.ioainet.io).
# Не требует входа/пароля владельца. Запуск: bash scripts/ioainet-verify-dsh.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
DSH_DOMAIN=${DSH_DOMAIN:-dsh.ioainet.io}
AUTH_DOMAIN=${AUTH_DOMAIN:-auth.ioainet.io}
LOCAL_PORT=${LOCAL_PORT:-$((27443 + RANDOM % 300))}
TMPD="$(mktemp -d)"; PID=""
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null || true; rm -rf "$TMPD"; }
trap cleanup EXIT
umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
fail=0
check() { local name="$1" want="$2" got="$3"; if printf '%s' "$got" | grep -Eq "$want"; then echo "OK   $name: $got"; else echo "FAIL $name: $got (ожидалось $want)" >&2; fail=1; fi; }
http() { # http <url> [curl args...] -> HTTP_CODE; headers in TMPD/hdr
  local url="$1"; shift; local code=""
  rm -f "$TMPD/hdr"
  if code="$(curl -sS -m 20 -o "$TMPD/last.html" -D "$TMPD/hdr" -w '%{http_code}' "$@" "$url" 2>"$TMPD/curlerr")"; then HTTP_CODE="$code"; else HTTP_CODE="ERR"; cat "$TMPD/curlerr" >&2 || true; fi
}

echo "[1/6] DNS"
check "DNS $DSH_DOMAIN" '^212\.108\.82\.12$' "$(getent ahostsv4 "$DSH_DOMAIN" 2>/dev/null | awk 'NR==1{print $1}' || true)"

echo "[2/6] Снаружи: ACL закрывает dsh (HTTPS 403, HTTP → редирект)"
http "https://$DSH_DOMAIN/" --resolve "$DSH_DOMAIN:443:$SSH_HOST"
check "снаружи $DSH_DOMAIN HTTPS" '^403$' "$HTTP_CODE"
http "http://$DSH_DOMAIN/" --resolve "$DSH_DOMAIN:80:$SSH_HOST"
check "снаружи $DSH_DOMAIN HTTP → HTTPS" '^301$' "$HTTP_CODE"

echo "[3/6] Контейнер dsh: healthy, портов наружу нет, npm → dsh:3080"
st="$(ssh_run "sudo -n docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' dsh 2>/dev/null" || echo none)"
check "dsh status" '^healthy$' "$st"
pub="$(ssh_run "sudo -n docker inspect -f '{{range \$p, \$v := .NetworkSettings.Ports}}{{if \$v}}{{\$p}}->{{range \$v}}{{.HostIp}}:{{.HostPort}} {{end}}{{end}}{{end}}' dsh 2>/dev/null" || true)"
if [ -z "$pub" ]; then echo "OK   dsh портов наружу: нет"; else echo "FAIL dsh портов наружу: $pub" >&2; fail=1; fi
direct="$(ssh_run "sudo -n docker exec npm node -e 'const http=require(\"http\");const r=http.get({host:\"dsh\",port:3080,path:\"/\",headers:{Host:\"dsh.ioainet.io\"}},res=>{console.log(\"DSH_HTTP\",res.statusCode);res.resume()});r.on(\"error\",e=>{console.log(\"ERR\",e.message);process.exit(1)});setTimeout(()=>process.exit(0),8000)'" 2>/dev/null || true)"
check "npm → dsh:3080 (Host dsh.ioainet.io)" '^DSH_HTTP [234]' "$direct"

echo "[4/6] Тоннель: dsh → 302 на auth.ioainet.io (Authelia), auth 200"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LOCAL_PORT:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & PID=$!
sleep 2
http "https://$DSH_DOMAIN:$LOCAL_PORT/" --resolve "$DSH_DOMAIN:$LOCAL_PORT:127.0.0.1"
check "через тоннель $DSH_DOMAIN" '^302$' "$HTTP_CODE"
loc="$(grep -i '^location:' "$TMPD/hdr" 2>/dev/null | head -1 | tr -d '\r' || true)"
check "$DSH_DOMAIN Location → $AUTH_DOMAIN" "https://$AUTH_DOMAIN/" "$loc"
http "https://$AUTH_DOMAIN:$LOCAL_PORT/" --resolve "$AUTH_DOMAIN:$LOCAL_PORT:127.0.0.1"
check "через тоннель $AUTH_DOMAIN" '^200$' "$HTTP_CODE"

echo "[5/6] TLS через тоннель ($DSH_DOMAIN)"
tls="$(timeout 15 openssl s_client -connect "127.0.0.1:$LOCAL_PORT" -servername "$DSH_DOMAIN" </dev/null 2>/dev/null || true)"
printf '%s' "$tls" | grep -q "subject=.*CN *= *$DSH_DOMAIN\|subject=.*CN=$DSH_DOMAIN" && echo "OK   TLS subject $DSH_DOMAIN" || { echo "FAIL TLS subject" >&2; fail=1; }
printf '%s' "$tls" | grep -q 'Verify return code: 0 (ok)' && echo "OK   TLS verify: 0 (ok)" || { echo "FAIL TLS verify" >&2; fail=1; }
nb="$(printf '%s' "$tls" | sed -n 's/.*notAfter=//p' | head -1)"
if [ -n "$nb" ]; then
  end="$(date -d "$nb" +%s 2>/dev/null || echo 0)"; now="$(date +%s)"
  [ "$end" -gt $((now + 86400)) ] && echo "OK   TLS срок > суток ($nb)" || { echo "FAIL TLS срок: $nb" >&2; fail=1; }
fi

echo "[6/6] Итог"
if [ "$fail" -eq 0 ]; then
  echo "VERIFY-DSH OK: $DSH_DOMAIN снаружи 403; через тоннель 302 → $AUTH_DOMAIN; auth 200; TLS валиден; dsh healthy, портов наружу нет."
else
  echo "VERIFY-DSH FAIL: есть непройденные проверки (см. выше)." >&2; exit 1
fi
