#!/usr/bin/env bash
# 4.5+ / долг §B: egress firewall backstop (DOCKER-USER + INPUT) для ioainet_mcp_egress_net.
# Основание: второе мнение Perplexity docs/sessions/2026-12-20-second-opinion-egress-allowlist.md
# (proxy только 443, dns только 53, relay только host-gateway:8410; INPUT отдельно, т.к. трафик к своему IP
# идёт через INPUT, а не FORWARD).
# Что делает: preflight → бэкап (iptables/ip6tables/ufw/guard/unit/stack) → Portainer PUT стека mcp-proxy
# (статические IP в egress-сети: dns .10, proxy .11, relay .12; egress-proxy DNS через egress-dns;
# healthcheck egress-proxy по разрешённому CONNECT) → установка host guard /usr/local/sbin/ioainet-docker-user.sh
# (цепочки IOAINET-EGRESS/IOAINET-EGRESS-IN) → проверки правил/трафика/8 MCP-серверов → при ошибке откат.
# Запуск: bash scripts/ioainet-egress-firewall-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}; STACK_NAME=${STACK_NAME:-mcp-proxy}
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/egress-fw-$TS"
SUBNET="172.21.0.0/16"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s egress-fw: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -n "$SUDO" ]] || { echo "FAIL: нет sudo -n на VPS" >&2; exit 1; }
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; STACK_CHANGED=0; FW_CHANGED=0; UNIT_CHANGED=0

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
put_stack_retry() {
  local path="$1" file="$2" tries="${3:-60}" i
  for i in $(seq 1 "$tries"); do
    api_put_file "$path" "$file"
    case "$API_CODE" in 200|201) return 0;; 409) sleep 3;; *) return 1;; esac
  done
  return 1
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
wait_healthy() { local c="$1" tries="${2:-90}" st="none" i; for i in $(seq 1 "$tries"); do st="$(health_of "$c")"; [ "$st" = "healthy" ] && { echo "$c: healthy"; return 0; }; sleep 2; done; echo "FAIL: $c не healthy ($st)" >&2; return 1; }
ip_in_net() { ssh_run "$SUDO docker inspect -f '{{(index .NetworkSettings.Networks \"ioainet_mcp_egress_net\").IPAddress}}' '$1' 2>/dev/null" || true; }
wait_ip() { local c="$1" want="$2" tries="${3:-90}" i ip=""; for i in $(seq 1 "$tries"); do ip="$(ip_in_net "$c")"; [ "$ip" = "$want" ] && { echo "$c: IP $ip"; return 0; }; sleep 2; done; echo "FAIL: $c IP $ip (ожидали $want)" >&2; return 1; }
wait_healthcheck_local() { local i hc=""; for i in $(seq 1 90); do hc="$(ssh_run "$SUDO docker inspect -f '{{json .Config.Healthcheck.Test}}' egress-proxy 2>/dev/null" || true)"; case "$hc" in *'/health'*) echo "egress-proxy: healthcheck local"; return 0;; esac; sleep 2; done; echo "FAIL: egress-proxy healthcheck не обновился: $hc" >&2; return 1; }

remove_our_rules() {
  ssh_run "$SUDO sh -c '
    iptables -w -D INPUT -s 172.21.0.0/16 -j IOAINET-EGRESS-IN 2>/dev/null || true
    iptables -w -D DOCKER-USER -s 172.21.0.0/16 -j IOAINET-EGRESS 2>/dev/null || true
    iptables -w -F IOAINET-EGRESS 2>/dev/null || true
    iptables -w -X IOAINET-EGRESS 2>/dev/null || true
    iptables -w -F IOAINET-EGRESS-IN 2>/dev/null || true
    iptables -w -X IOAINET-EGRESS-IN 2>/dev/null || true
  '" || true
}

rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат egress-fw..." >&2
  if [ "$FW_CHANGED" = "1" ]; then
    remove_our_rules
    if ssh_run "$SUDO test -s '$BK/ioainet-docker-user.sh.before'" </dev/null; then
      ssh_run "$SUDO cat '$BK/ioainet-docker-user.sh.before'" > "$TMPD/old-guard.sh" 2>/dev/null || true
      if [ -s "$TMPD/old-guard.sh" ]; then
        ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-docker-user.sh; chmod 755 /usr/local/sbin/ioainet-docker-user.sh; chown root:root /usr/local/sbin/ioainet-docker-user.sh'" < "$TMPD/old-guard.sh" || true
        ssh_run "$SUDO /usr/local/sbin/ioainet-docker-user.sh" </dev/null || true
      fi
    fi
    if [ "$UNIT_CHANGED" = "1" ] && ssh_run "$SUDO test -s '$BK/ioainet-docker-user.service.before'" </dev/null; then
      ssh_run "$SUDO cat '$BK/ioainet-docker-user.service.before'" > "$TMPD/old-unit.service" 2>/dev/null || true
      if [ -s "$TMPD/old-unit.service" ]; then
        ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-docker-user.service'" < "$TMPD/old-unit.service" || true
        ssh_run "$SUDO systemctl daemon-reload" </dev/null || true
      fi
    fi
    echo "firewall откатан (старые DOCKER-USER/INPUT, guard script восстановлен)" >&2
  fi
  if [ "$STACK_CHANGED" = "1" ] && [ -s "$TMPD/old-payload.json" ]; then
    put_stack_retry "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/old-payload.json" 60 || true
    echo "откат PUT stack: HTTP ${API_CODE:-нет}" >&2
    wait_healthy egress-proxy 120 || true
    wait_healthy egress-dns 90 || true
    wait_healthy perplexity-relay 90 || true
    wait_healthy mcp-proxy 60 || true
  fi
  journal "rollback: fw_restored=$FW_CHANGED stack_restored=$STACK_CHANGED backup=$BK"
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
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight"
for f in "$ROOT/infra/firewall/ioainet-docker-user.sh" "$ROOT/infra/mcp-proxy/docker-compose.yml"; do
  [[ -s "$f" ]] || die "нет файла $f"
done
bash -n "$ROOT/infra/firewall/ioainet-docker-user.sh" || die "синтаксис guard script"
for c in mcp-proxy egress-proxy egress-dns perplexity-relay mcp-gateway; do
  [ "$(health_of "$c")" = "healthy" ] || die "$c не healthy"
done
sub="$(ssh_run "$SUDO docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}}{{end}}' ioainet_mcp_egress_net")"
[ "$sub" = "$SUBNET" ] || die "subnet egress-сети $sub (ожидали $SUBNET)"
[ "$(ssh_run "$SUDO docker network inspect -f '{{.EnableIPv6}}' ioainet_mcp_egress_net")" = "false" ] || die "egress-сеть с IPv6 — backstop IPv4 недостаточен"
for pair in 172.21.0.10:egress-dns 172.21.0.11:egress-proxy 172.21.0.12:perplexity-relay; do
  ip="${pair%%:*}"; name="${pair#*:}"
  who="$(ssh_run "$SUDO docker network inspect ioainet_mcp_egress_net --format '{{range .Containers}}{{.Name}}={{.IPv4Address}} {{end}}'" | tr ' ' '\n' | grep -F "${ip}/" | head -1 || true)"
  case "$who" in ""|"$name="*) ;; *) die "IP $ip уже занят: $who";; esac
done
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-egfw.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || die "GET /endpoints HTTP $API_CODE"
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || die "GET /stacks HTTP $API_CODE"
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.argv[1]);if(!x)process.exit(1);process.stdout.write(String(x.Id))})' "$STACK_NAME")"
echo "endpoint=$EP_ID stack=$STACK_NAME id=$STACK_ID"

echo "[2/8] Бэкап: $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO sh -c 'iptables-save > \"$BK/iptables-v4.rules\"; ip6tables-save > \"$BK/ip6tables-v6.rules\"; cp /etc/ufw/user.rules \"$BK/ufw-user.rules\"; cp /etc/ufw/user6.rules \"$BK/ufw-user6.rules\" 2>/dev/null || true; cp /usr/local/sbin/ioainet-docker-user.sh \"$BK/ioainet-docker-user.sh.before\"; cp /etc/systemd/system/ioainet-docker-user.service \"$BK/ioainet-docker-user.service.before\"; chmod 600 \"$BK\"/*'"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || die "GET stack file HTTP $API_CODE"
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/old.yml"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || die "GET stack HTTP $API_CODE"
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/env.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/old.yml" "$TMPD/env.json" "$TMPD/old-payload.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$ROOT/infra/mcp-proxy/docker-compose.yml" "$TMPD/env.json" "$TMPD/new-payload.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/mcp-proxy-stack-before.yml\"'" < "$TMPD/old.yml"
node -e 'const fs=require("fs");const e=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).map(x=>({name:x.name,value:/TOKEN|SECRET|KEY|PASSWORD/i.test(x.name)?"***":x.value}));fs.writeFileSync(process.argv[2],JSON.stringify(e))' "$TMPD/env.json" "$TMPD/env-masked.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/mcp-proxy-env-before.masked.json\"'" < "$TMPD/env-masked.json"
echo "бэкап готов"

echo "[3/8] Portainer PUT стека $STACK_NAME: статические IP egress-сети + DNS прокси + CONNECT-healthcheck"
ROLLBACK_ARMED=1
put_stack_retry "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/new-payload.json" || die "PUT stack HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)"
STACK_CHANGED=1
echo "PUT stack HTTP $API_CODE"
# Portainer для standalone-стека обновляет контейнеры асинхронно: ждём новые IP/ID, потом health.
wait_ip egress-dns 172.21.0.10
wait_ip egress-proxy 172.21.0.11
wait_healthcheck_local
wait_ip perplexity-relay 172.21.0.12
wait_healthy egress-dns 120
wait_healthy egress-proxy 120
wait_healthy perplexity-relay 120
wait_healthy mcp-proxy 90
wait_healthy mcp-gateway 60
dns_check="$(ssh_run "$SUDO docker exec -i egress-proxy node" <<'JS'
require('node:dns').lookup('mcp.context7.com',(e,a)=>{console.log(e?'ERR '+e.code:'OK '+a);process.exit(e?1:0)})
JS
)" || die "DNS из egress-proxy через egress-dns не работает: $dns_check"
echo "IP-dns=$dns_check"

echo "[4/8] Установка host guard (DOCKER-USER + INPUT backstop)"
ssh_run "$SUDO sh -c 'umask 022; cat > /usr/local/sbin/ioainet-docker-user.sh; chmod 755 /usr/local/sbin/ioainet-docker-user.sh; chown root:root /usr/local/sbin/ioainet-docker-user.sh'" < "$ROOT/infra/firewall/ioainet-docker-user.sh"
FW_CHANGED=1
ssh_run "$SUDO /usr/local/sbin/ioainet-docker-user.sh"
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-docker-user.service'" <<'EOS'
[Unit]
Description=ioainet DOCKER-USER guard (80/443 + egress backstop DOCKER-USER/INPUT)
After=docker.service ufw.service
Wants=docker.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ioainet-docker-user.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOS
UNIT_CHANGED=1
ssh_run "$SUDO systemctl daemon-reload"
ssh_run "$SUDO iptables -C DOCKER-USER -s $SUBNET -j IOAINET-EGRESS"
ssh_run "$SUDO iptables -C INPUT -s $SUBNET -j IOAINET-EGRESS-IN"
first_fwd="$(ssh_run "$SUDO iptables -S DOCKER-USER" | grep '^-A ' | head -1 || true)"
first_in="$(ssh_run "$SUDO iptables -S INPUT" | grep '^-A ' | head -1 || true)"
case "$first_fwd" in *"-s $SUBNET -j IOAINET-EGRESS"*) ;; *) die "jump не первый в DOCKER-USER: $first_fwd";; esac
case "$first_in" in *"-s $SUBNET -j IOAINET-EGRESS-IN"*) ;; *) die "jump не первый в INPUT: $first_in";; esac
ssh_run "$SUDO iptables -C IOAINET-EGRESS -s 172.21.0.11/32 -p tcp --dport 443 -j ACCEPT"
ssh_run "$SUDO iptables -C IOAINET-EGRESS -s 172.21.0.10/32 -p udp --dport 53 -j ACCEPT"
ssh_run "$SUDO iptables -C IOAINET-EGRESS-IN -s 172.21.0.12/32 -d 172.21.0.1/32 -p tcp --dport 8410 -j ACCEPT"
echo "правила установлены"

echo "[5/8] Тесты из egress-proxy (ожидаем: public:443 ok, DNS ok, CONNECT 200; остальное blocked)"
proxy_test="$(ssh_run "$SUDO docker exec -i egress-proxy node" <<'JS'
const net=require('node:net'),dns=require('node:dns'),http=require('node:http')
function conn(host,port,ms=3000){return new Promise(res=>{const s=net.connect({host,port});let done=false;const f=v=>{if(done)return;done=true;s.destroy();res(v)};s.setTimeout(ms,()=>f('blocked'));s.on('connect',()=>f('ok'));s.on('error',e=>f(e.code==='ECONNREFUSED'?'refused':'blocked'));})}
function connectProxy(path){return new Promise(res=>{const r=http.request({host:'127.0.0.1',port:3128,method:'CONNECT',path});r.on('connect',(resp,s)=>{s.destroy();res(resp.statusCode)});r.on('response',resp=>{resp.resume();res(resp.statusCode)});r.on('error',e=>res('ERR '+(e.code||e.message)));r.setTimeout(8000,()=>{r.destroy();res('TIMEOUT')});r.end()})}
;(async()=>{const r={};
  for(const [k,h,p] of [['host:2222','172.21.0.1',2222],['host:80','172.21.0.1',80],['host:8410','172.21.0.1',8410],['private:172.20.0.5:3050','172.20.0.5',3050],['public:1.1.1.1:443','1.1.1.1',443],['public:1.1.1.1:53','1.1.1.1',53]]) r[k]=await conn(h,p);
  r.dns=await new Promise(res=>dns.lookup('mcp.context7.com',(e,a)=>res(e?'ERR '+e.code:'OK '+a)));
  r.connect_ok=await connectProxy('mcp.context7.com:443');
  r.connect_deny=await connectProxy('example.com:443');
  console.log(JSON.stringify(r));})()
JS
)"
echo "$proxy_test"
PROXY_JSON="$proxy_test" node -e '
const r=JSON.parse(process.env.PROXY_JSON);
const want={"host:2222":"blocked","host:80":"blocked","host:8410":"blocked","private:172.20.0.5:3050":"blocked","public:1.1.1.1:443":"ok","public:1.1.1.1:53":"blocked"};
let bad=0; for(const k of Object.keys(want)) if(r[k]!==want[k]){console.log("FAIL "+k+": "+JSON.stringify(r[k])+" (ожидали "+want[k]+")");bad=1}
if(!/^OK /.test(r.dns||"")){console.log("FAIL dns: "+r.dns);bad=1}
if(r.connect_ok!==200){console.log("FAIL connect_ok: "+r.connect_ok);bad=1}
if(r.connect_deny!==403){console.log("FAIL connect_deny: "+r.connect_deny);bad=1}
process.exit(bad);' || die "тесты egress-proxy"

echo "[6/8] Тесты из egress-dns и perplexity-relay"
dns_test="$(ssh_run "$SUDO docker exec -i egress-dns node" <<'JS'
const net=require('node:net'),dgram=require('node:dgram')
function conn(host,port,ms=3000){return new Promise(res=>{const s=net.connect({host,port});let done=false;const f=v=>{if(done)return;done=true;s.destroy();res(v)};s.setTimeout(ms,()=>f('blocked'));s.on('connect',()=>f('ok'));s.on('error',e=>f(e.code==='ECONNREFUSED'?'refused':'blocked'));})}
;(async()=>{const r={};
  r['tcp:1.1.1.1:443']=await conn('1.1.1.1',443);
  r['tcp:1.1.1.1:53']=await conn('1.1.1.1',53);
  r['host:2222']=await conn('172.21.0.1',2222);
  r['host:8410']=await conn('172.21.0.1',8410);
  r['udp53']=await new Promise(res=>{const s=dgram.createSocket('udp4');const q=Buffer.from('123401000001000000000000036d637008636f6e746578743703636f6d0000010001','hex');const t=setTimeout(()=>{try{s.close()}catch{};res('timeout')},4000);s.on('message',()=>{clearTimeout(t);s.close();res('ok')});s.on('error',e=>{clearTimeout(t);res('ERR '+(e.code||e.message))});s.send(q,53,'1.1.1.1')});
  console.log(JSON.stringify(r));})()
JS
)"
echo "$dns_test"
DNS_JSON="$dns_test" node -e '
const r=JSON.parse(process.env.DNS_JSON);
const want={"tcp:1.1.1.1:443":"blocked","tcp:1.1.1.1:53":"ok","host:2222":"blocked","host:8410":"blocked","udp53":"ok"};
let bad=0; for(const k of Object.keys(want)) if(r[k]!==want[k]){console.log("FAIL "+k+": "+JSON.stringify(r[k])+" (ожидали "+want[k]+")");bad=1}
process.exit(bad);' || die "тесты egress-dns"

relay_test="$(ssh_run "$SUDO docker exec -i perplexity-relay node" <<'JS'
const net=require('node:net')
function conn(host,port,ms=3000){return new Promise(res=>{const s=net.connect({host,port});let done=false;const f=v=>{if(done)return;done=true;s.destroy();res(v)};s.setTimeout(ms,()=>f('blocked'));s.on('connect',()=>f('ok'));s.on('error',e=>f(e.code==='ECONNREFUSED'?'refused':'blocked'));})}
;(async()=>{const r={};
  r['host:8410']=await conn('172.21.0.1',8410);
  r['host:2222']=await conn('172.21.0.1',2222);
  r['host:80']=await conn('172.21.0.1',80);
  r['public:1.1.1.1:443']=await conn('1.1.1.1',443);
  r['public:1.1.1.1:53']=await conn('1.1.1.1',53);
  console.log(JSON.stringify(r));})()
JS
)"
echo "$relay_test"
RELAY_JSON="$relay_test" node -e '
const r=JSON.parse(process.env.RELAY_JSON);
if(!["ok","refused"].includes(r["host:8410"])){console.log("FAIL host:8410: "+r["host:8410"]);process.exit(1)}
for(const k of ["host:2222","host:80","public:1.1.1.1:443","public:1.1.1.1:53"]) if(r[k]!=="blocked"){console.log("FAIL "+k+": "+r[k]);process.exit(1)}
process.exit(0);' || die "тесты relay"

echo "[7/8] Все 8 MCP-серверов через 1MCP (DSH-токен)"
bash "$ROOT/scripts/ioainet-egress-allowlist-test.sh"

echo "[8/8] Контейнеры healthy + внешние порты"
for c in mcp-proxy egress-proxy egress-dns perplexity-relay hitl-gate mcp-gateway dsh code npm; do [ "$(health_of "$c")" = "healthy" ] || die "$c не healthy после изменений"; done
for p in 2222 80 443; do timeout 3 bash -c "</dev/tcp/212.108.82.12/$p" >/dev/null 2>&1 && echo "port $p OK" || die "порт $p закрыт"; done
code_http="$(curl -s -m 10 -o /dev/null -w '%{http_code}' https://core.ioainet.io || true)"
echo "core снаружи: HTTP $code_http"
case "$code_http" in 403|401) ;; *) die "core снаружи HTTP $code_http (ожидали 403/401)";; esac
ROLLBACK_ARMED=0
journal "egress-fw applied: DOCKER-USER/INPUT backstop for 172.21.0.0/16 (dns=.10:53, proxy=.11:443, relay=.12->host:8410 only); static IPs + CONNECT healthcheck; tests OK; backup=$BK"
echo "ГОТОВО: egress firewall backstop установлен; бэкап $BK"
