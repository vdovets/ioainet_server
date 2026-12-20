#!/usr/bin/env bash
# 4.5: 1MCP egress-allowlist по доменам. Второе мнение Perplexity — docs/sessions/2026-12-20-second-opinion-egress-allowlist.md.
# Что делает: preflight → бэкап stack/data → раскладка egress-proxy.mjs → внутренняя сеть ioainet_mcp_egress_ctl_net →
# обновление allowlist host-watchdog (egress-proxy) → Portainer PUT стека mcp-proxy (mcp-proxy БЕЗ egress-сети,
# env HTTPS_PROXY/HTTP_PROXY/NODE_USE_ENV_PROXY, новый сервис egress-proxy) → проверки:
#   mcp-proxy networks = proxy_net + egress_ctl_net (прямого интернета нет), прямой fetch наружу блокируется,
#   CONNECT allow/deny (context7/yandex 200; example.com/IP/port80/127.0.0.1/plain GET 403),
#   все 8 MCP-серверов/инструменты через DSH-токен, egress-proxy healthy; при ошибке — откат стека/allowlist/сети.
# Запуск: bash scripts/ioainet-egress-allowlist-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}; STACK_NAME=${STACK_NAME:-mcp-proxy}
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/45-egress-$TS"
CTL_NET="ioainet_mcp_egress_ctl_net"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 45-egress-allowlist: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; NET_CREATED=0; HOST_FILES=0; ALLOW_CHANGED=0

api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sk -m 120 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  else
    out="$(ssh_run "curl -sk -m 60 -X '$method' -H @'$RDIR/hdr' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api_put_file() {
  ssh_run "umask 077; cat > '$RDIR/body'" < "$2"
  local out; out="$(ssh_run "curl -sk -m 120 -X PUT -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$1'" </dev/null)" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
wait_healthy() { local c="$1" tries="${2:-90}" st="none" i; for i in $(seq 1 "$tries"); do st="$(health_of "$c")"; [ "$st" = "healthy" ] && { echo "$c: healthy"; return 0; }; sleep 2; done; echo "FAIL: $c не healthy ($st)" >&2; return 1; }

rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат egress-allowlist..." >&2
  if [ -f "$TMPD/old-payload.json" ] && [ -n "$STACK_ID" ]; then
    api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/old-payload.json"
    echo "откат PUT stack: HTTP ${API_CODE:-нет}" >&2
  fi
  ssh_run "$SUDO docker rm -f egress-proxy egress-dns >/dev/null 2>&1" || true
  if [ "$ALLOW_CHANGED" = "1" ] && [ -f "$TMPD/allowlist-old" ]; then
    ssh_run "$SUDO sh -c 'cat > /etc/ioainet/host-watchdog.allowlist'" < "$TMPD/allowlist-old" || true
  fi
  if [ "$HOST_FILES" = "1" ]; then
    ssh_run "$SUDO rm -f /opt/stacks/mcp-proxy/egress/egress-proxy.mjs /opt/stacks/mcp-proxy/egress/egress-dns-proxy.mjs" >/dev/null 2>&1 || true
  fi
  if [ "$NET_CREATED" = "1" ]; then
    ssh_run "$SUDO docker network rm '$CTL_NET' >/dev/null 2>&1" || true
  fi
  wait_healthy mcp-proxy 90 || true
  journal "rollback: stack_restored=1 net_removed=$NET_CREATED"
}
cleanup() {
  local rc=$?
  set +e
  [ "$rc" != "0" ] && rollback
  if [ -n "$RDIR" ]; then ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true; fi
  rm -rf "$TMPD"
  exit "$rc"
}
trap cleanup EXIT

echo "[1/9] Preflight: файлы, Portainer, стек $STACK_NAME, контейнеры"
for f in "$ROOT/infra/mcp-proxy/egress-proxy.mjs" "$ROOT/infra/mcp-proxy/egress-dns-proxy.mjs" "$ROOT/infra/mcp-proxy/docker-compose.yml" "$ROOT/infra/host-watchdog/host-watchdog.allowlist"; do
  [[ -s "$f" ]] || { echo "нет файла $f" >&2; exit 1; }
done
grep -q 'ioainet_mcp_egress_ctl_net' "$ROOT/infra/mcp-proxy/docker-compose.yml" || { echo "FAIL: compose без ctl-сети" >&2; exit 1; }
grep -q '^egress-proxy$' "$ROOT/infra/host-watchdog/host-watchdog.allowlist" || { echo "FAIL: allowlist без egress-proxy" >&2; exit 1; }
grep -q '^egress-dns$' "$ROOT/infra/host-watchdog/host-watchdog.allowlist" || { echo "FAIL: allowlist без egress-dns" >&2; exit 1; }
for c in mcp-proxy mcp-gateway perplexity-relay dsh; do [ "$(health_of "$c")" = "healthy" ] || { echo "FAIL: $c не healthy" >&2; exit 1; }; done
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-45eg.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.argv[1]);if(!x)process.exit(1);process.stdout.write(String(x.Id))})' "$STACK_NAME")"
echo "endpoint=$EP_ID stack=$STACK_NAME id=$STACK_ID"

echo "[2/9] Бэкап stack-файла/env и /opt/stacks/mcp-proxy → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/old.yml"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/env.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/old.yml" "$TMPD/env.json" "$TMPD/old-payload.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$ROOT/infra/mcp-proxy/docker-compose.yml" "$TMPD/env.json" "$TMPD/new-payload.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/mcp-proxy-stack-before.yml\"'" < "$TMPD/old.yml"
node -e 'const fs=require("fs");const e=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).map(x=>({name:x.name,value:/TOKEN|SECRET|KEY|PASSWORD/i.test(x.name)?"***":x.value}));fs.writeFileSync(process.argv[2],JSON.stringify(e))' "$TMPD/env.json" "$TMPD/env-masked.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/mcp-proxy-env-before.masked.json\"'" < "$TMPD/env-masked.json"
ssh_run "$SUDO tar -C /opt/stacks -czf '$BK/mcp-proxy-data.tar.gz' mcp-proxy"
ssh_run "$SUDO sh -c 'cat /etc/ioainet/host-watchdog.allowlist 2>/dev/null'" > "$TMPD/allowlist-old" || true
if [ -s "$TMPD/allowlist-old" ]; then ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/host-watchdog.allowlist.before\"'" < "$TMPD/allowlist-old"; fi
echo "Бэкап готов: $BK"

echo "[3/9] Раскладка egress-proxy.mjs и обновление allowlist host-watchdog"
ssh_run "$SUDO install -d -m 755 /opt/stacks/mcp-proxy/egress"
ssh_run "$SUDO sh -c 'umask 022; cat > /opt/stacks/mcp-proxy/egress/egress-proxy.mjs; chmod 644 /opt/stacks/mcp-proxy/egress/egress-proxy.mjs; chown root:root /opt/stacks/mcp-proxy/egress/egress-proxy.mjs'" < "$ROOT/infra/mcp-proxy/egress-proxy.mjs"
ssh_run "$SUDO sh -c 'umask 022; cat > /opt/stacks/mcp-proxy/egress/egress-dns-proxy.mjs; chmod 644 /opt/stacks/mcp-proxy/egress/egress-dns-proxy.mjs; chown root:root /opt/stacks/mcp-proxy/egress/egress-dns-proxy.mjs'" < "$ROOT/infra/mcp-proxy/egress-dns-proxy.mjs"
HOST_FILES=1
ssh_run "$SUDO docker run --rm -v /opt/stacks/mcp-proxy/egress/egress-proxy.mjs:/app/egress-proxy.mjs:ro -v /opt/stacks/mcp-proxy/egress/egress-dns-proxy.mjs:/app/egress-dns-proxy.mjs:ro --entrypoint node ioainet/mcp-proxy:0.41.0 --check /app/egress-proxy.mjs && $SUDO docker run --rm -v /opt/stacks/mcp-proxy/egress/egress-dns-proxy.mjs:/app/egress-dns-proxy.mjs:ro --entrypoint node ioainet/mcp-proxy:0.41.0 --check /app/egress-dns-proxy.mjs"
ssh_run "$SUDO sh -c 'cat /etc/ioainet/host-watchdog.allowlist'" > "$TMPD/allowlist-old"
if ! cmp -s "$TMPD/allowlist-old" "$ROOT/infra/host-watchdog/host-watchdog.allowlist"; then
  ssh_run "$SUDO sh -c 'umask 022; cat > /etc/ioainet/host-watchdog.allowlist; chmod 644 /etc/ioainet/host-watchdog.allowlist; chown root:root /etc/ioainet/host-watchdog.allowlist'" < "$ROOT/infra/host-watchdog/host-watchdog.allowlist"
  ALLOW_CHANGED=1
  echo "allowlist host-watchdog обновлён (добавлен egress-proxy); бэкап в $BK"
else
  echo "allowlist host-watchdog уже актуален"
fi

echo "[4/9] Создание внутренней сети $CTL_NET (internal, только mcp-proxy + egress-proxy)"
if ssh_run "$SUDO docker network inspect '$CTL_NET' >/dev/null 2>&1"; then
  intl="$(ssh_run "$SUDO docker network inspect -f '{{.Internal}}' '$CTL_NET'")"
  [ "$intl" = "true" ] || { echo "FAIL: сеть $CTL_NET уже есть, но не internal" >&2; exit 1; }
  sub="$(ssh_run "$SUDO docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}}{{end}}' '$CTL_NET'")"
  [ "$sub" = "172.22.0.0/24" ] || { echo "FAIL: сеть $CTL_NET уже есть, subnet=$sub (нужен 172.22.0.0/24)" >&2; exit 1; }
  others="$(ssh_run "$SUDO docker network inspect -f '{{range $k,$v := .Containers}}{{println $k}}{{end}}' '$CTL_NET'")"
  echo "сеть уже есть; контейнеры: ${others:-нет}"
  echo "$others" | grep -vE '^(|mcp-proxy|egress-proxy|egress-dns)$' | grep -q . && { echo "FAIL: в сети $CTL_NET посторонние контейнеры" >&2; exit 1; }
else
  ssh_run "$SUDO docker network create --driver bridge --internal --subnet 172.22.0.0/24 --gateway 172.22.0.1 --label ioainet.stack=mcp-proxy --label ioainet.role=mcp-egress-ctl '$CTL_NET' >/dev/null"
  NET_CREATED=1
  echo "сеть $CTL_NET создана (internal)"
fi

echo "[5/9] Portainer PUT стека $STACK_NAME: mcp-proxy в ctl-сети + egress-proxy"
ROLLBACK_ARMED=1
api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/new-payload.json"
case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT stack: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
echo "PUT stack HTTP $API_CODE"
wait_healthy egress-proxy 90
wait_healthy egress-dns 90
wait_healthy mcp-proxy 90
wait_healthy mcp-gateway 60 || true
for i in $(seq 1 30); do
  if ssh_run "$SUDO docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' mcp-proxy 2>/dev/null | grep -q '^HTTPS_PROXY=http://egress-proxy:3128$'"; then break; fi
  sleep 2
  [ "$i" = "30" ] && { echo "FAIL: у mcp-proxy нет HTTPS_PROXY" >&2; exit 1; }
done

echo "[6/9] Сети и прямой egress mcp-proxy"
nets="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' mcp-proxy" | sort | tr '\n' ',')"
echo "mcp-proxy networks: $nets"
echo "$nets" | grep -q 'ioainet_mcp_egress_net' && { echo "FAIL: mcp-proxy всё ещё в egress-сети" >&2; exit 1; }
echo "$nets" | grep -q 'ioainet_mcp_egress_ctl_net' || { echo "FAIL: mcp-proxy нет в ctl-сети" >&2; exit 1; }
enets="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' egress-proxy" | sort | tr '\n' ',')"
echo "egress-proxy networks: $enets"
echo "$enets" | grep -q 'ioainet_mcp_egress_net' || { echo "FAIL: egress-proxy нет в egress-сети" >&2; exit 1; }
echo "$enets" | grep -q 'ioainet_mcp_egress_ctl_net' || { echo "FAIL: egress-proxy нет в ctl-сети" >&2; exit 1; }
denets="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' egress-dns" | sort | tr '\n' ',')"
echo "egress-dns networks: $denets"
echo "$denets" | grep -q 'ioainet_mcp_egress_net' || { echo "FAIL: egress-dns нет в egress-сети" >&2; exit 1; }
echo "$denets" | grep -q 'ioainet_mcp_egress_ctl_net' || { echo "FAIL: egress-dns нет в ctl-сети" >&2; exit 1; }
dns_hc="$(ssh_run "$SUDO docker inspect -f '{{json .HostConfig.Dns}}' mcp-proxy")"
echo "mcp-proxy HostConfig.Dns: $dns_hc"
[ "$dns_hc" = '["172.22.0.10"]' ] || { echo "FAIL: у mcp-proxy не задан dns 172.22.0.10" >&2; exit 1; }
dns_res="$(ssh_run "$SUDO docker exec -i mcp-proxy node" 2>&1 <<'JS'
require('node:dns').lookup('mcp.context7.com',(e,a)=>console.log(e?('ERR '+e.code):('OK '+a)))
JS
)"
echo "DNS mcp.context7.com из mcp-proxy: $dns_res"
case "$dns_res" in OK*) ;; *) echo "FAIL: внешний DNS из mcp-proxy не работает" >&2; exit 1;; esac
direct="$(ssh_run "$SUDO docker exec -i mcp-proxy env HTTPS_PROXY= HTTP_PROXY= NO_PROXY= NODE_USE_ENV_PROXY=0 node" 2>&1 <<'JS'
fetch('https://mcp.context7.com/mcp',{signal:AbortSignal.timeout(8000)}).then(r=>{console.log('REACHED '+r.status);process.exit(9)}).catch(e=>{console.log('BLOCKED '+((e.cause&&e.cause.code)||e.code||e.name));process.exit(0)})
JS
)"
echo "прямой fetch из mcp-proxy: $direct"
case "$direct" in BLOCKED*) ;; *) echo "FAIL: прямой egress не заблокирован ($direct)" >&2; exit 1;; esac

echo "[7/9] CONNECT allow/deny через egress-proxy (из mcp-proxy)"
proxy_test="$(ssh_run "$SUDO docker exec -i mcp-proxy node" <<'JS'
const http = require('node:http')
function conn(target) {
  return new Promise((res) => {
    const req = http.request({ host: 'egress-proxy', port: 3128, method: 'CONNECT', path: target })
    req.on('connect', (r, s) => { s.destroy(); res(r.statusCode) })
    req.on('response', (r) => { r.resume(); res(r.statusCode) })
    req.on('error', (e) => res('ERR ' + e.code))
    req.end()
  })
}
;(async () => {
  const r = {}
  for (const t of ['mcp.context7.com:443', 'mcp.360.yandex.net:443', 'example.com:443', 'mcp.context7.com:80', '1.1.1.1:443', '127.0.0.1:443', '[::1]:443', 'localhost:443']) {
    r[t] = await conn(t)
  }
  r['plain-http'] = await new Promise((res) => {
    const s = require('node:net').connect({ host: 'egress-proxy', port: 3128 }, () => {
      s.write('GET http://mcp.context7.com/ HTTP/1.1\r\nHost: mcp.context7.com\r\nConnection: close\r\n\r\n')
    })
    let buf = ''
    const t = setTimeout(() => { s.destroy(); res('TIMEOUT') }, 5000)
    s.on('data', (d) => { buf += d })
    s.on('end', () => { clearTimeout(t); const m = buf.match(/^HTTP\/1\.1 (\d+)/); res(m ? Number(m[1]) : buf.slice(0, 40)) })
    s.on('error', (e) => { clearTimeout(t); res('ERR ' + e.code) })
  })
  console.log(JSON.stringify(r))
})()
JS
)"
echo "CONNECT-проверки: $proxy_test"
EXPECT_JSON="$proxy_test" node -e '
const r = JSON.parse(process.env.EXPECT_JSON);
const want = { "mcp.context7.com:443": 200, "mcp.360.yandex.net:443": 200, "example.com:443": 403, "mcp.context7.com:80": 403, "1.1.1.1:443": 403, "127.0.0.1:443": 403, "[::1]:443": 403, "localhost:443": 403, "plain-http": 403 };
let bad = 0;
for (const k of Object.keys(want)) { if (r[k] !== want[k]) { console.log("FAIL " + k + ": " + JSON.stringify(r[k]) + " (ожидали " + want[k] + ")"); bad = 1; } }
process.exit(bad);
' || { echo "FAIL: CONNECT allow/deny" >&2; exit 1; }

echo "[8/9] Все MCP-серверы/инструменты через 1MCP (DSH-токен)"
bash "$ROOT/scripts/ioainet-egress-allowlist-test.sh"

echo "[9/9] Логи egress-proxy (allow/deny) и итог"
ssh_run "$SUDO docker logs --tail 25 egress-proxy" | tail -12
ssh_run "$SUDO docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' mcp-proxy" | grep -E '^(NODE_USE_ENV_PROXY|HTTPS_PROXY|HTTP_PROXY|NO_PROXY)=' || true
ROLLBACK_ARMED=0
journal "egress-allowlist applied: mcp-proxy no direct egress (ctl net only + egress-proxy allowlist mcp.context7.com/mcp.360.yandex.net:443); 8 MCP servers OK; backup=$BK"
echo "ГОТОВО: mcp-proxy egress только через egress-proxy (allowlist доменов); бэкап $BK"
