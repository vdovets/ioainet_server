#!/usr/bin/env bash
# 4.5: HITL для изменяющих MCP-инструментов (второе мнение Perplexity: docs/sessions/2026-12-20-second-opinion-hitl.md).
# Что делает: preflight → бэкап (stack, mcp.json, allowlist, /opt/stacks/mcp-proxy) → установка hitl-gate.mjs, policy,
# host CLI ioainet-hitl.py, каталогов hitl/{queue,decisions,results,audit}, нового mcp.json (disabledTools мутирующих
# инструментов + сервер hitl) → Portainer PUT стека mcp-proxy (+сервис hitl-gate) → restart mcp-proxy (hot-reload off) →
# проверки (мутирующие не видны/заблокированы, hitl-инструменты видны, hitl-gate healthy, сети) → e2e-тест →
# при ошибке откат (старый stack/mcp.json/allowlist, удалить контейнер/файлы, restart mcp-proxy).
# Запуск: bash scripts/ioainet-hitl-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}; STACK_NAME=${STACK_NAME:-mcp-proxy}
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/45-hitl-$TS"
HITL_DIR="/opt/stacks/mcp-proxy/hitl"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 45-hitl: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; HOST_FILES=0; CONFIG_CHANGED=0; ALLOW_CHANGED=0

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
  echo "ОШИБКА — откат HITL..." >&2
  if [ -f "$TMPD/old-payload.json" ] && [ -n "$STACK_ID" ]; then
    api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/old-payload.json"
    echo "откат PUT stack: HTTP ${API_CODE:-нет}" >&2
  fi
  ssh_run "$SUDO docker rm -f hitl-gate >/dev/null 2>&1" || true
  if [ "$CONFIG_CHANGED" = "1" ] && [ -f "$TMPD/mcp-old.json" ]; then
    ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/mcp-proxy/config/mcp.json; chown 1000:1000 /opt/stacks/mcp-proxy/config/mcp.json; chmod 600 /opt/stacks/mcp-proxy/config/mcp.json'" < "$TMPD/mcp-old.json" || true
  fi
  if [ "$ALLOW_CHANGED" = "1" ] && [ -f "$TMPD/allowlist-old" ]; then
    ssh_run "$SUDO sh -c 'cat > /etc/ioainet/host-watchdog.allowlist'" < "$TMPD/allowlist-old" || true
  fi
  ssh_run "$SUDO docker restart mcp-proxy >/dev/null 2>&1" || true
  if [ "$HOST_FILES" = "1" ]; then
    ssh_run "$SUDO rm -f /usr/local/sbin/ioainet-hitl.py $HITL_DIR/hitl-gate.mjs $HITL_DIR/policy.json" >/dev/null 2>&1 || true
  fi
  wait_healthy mcp-proxy 90 || true
  journal "rollback: stack_restored=1 mcp_json_restored=1"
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

echo "[1/9] Preflight"
for f in "$ROOT/infra/mcp-proxy/hitl-policy.json" "$ROOT/infra/mcp-proxy/hitl-gate.mjs" "$ROOT/infra/mcp-proxy/mcp.json" "$ROOT/infra/mcp-proxy/docker-compose.yml" "$ROOT/scripts/ioainet-hitl.py"; do
  [[ -s "$f" ]] || { echo "нет файла $f" >&2; exit 1; }
done
grep -q '^hitl-gate$' "$ROOT/infra/host-watchdog/host-watchdog.allowlist" || { echo "FAIL: allowlist без hitl-gate" >&2; exit 1; }
node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "$ROOT/infra/mcp-proxy/hitl-policy.json"
node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "$ROOT/infra/mcp-proxy/mcp.json"
for c in mcp-proxy mcp-gateway egress-proxy egress-dns dsh; do [ "$(health_of "$c")" = "healthy" ] || { echo "FAIL: $c не healthy" >&2; exit 1; }; done
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-45hitl.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.argv[1]);if(!x)process.exit(1);process.stdout.write(String(x.Id))})' "$STACK_NAME")"
echo "endpoint=$EP_ID stack=$STACK_NAME id=$STACK_ID"

echo "[2/9] Бэкап stack/mcp.json/allowlist → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/old.yml"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/env.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/old.yml" "$TMPD/env.json" "$TMPD/old-payload.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$ROOT/infra/mcp-proxy/docker-compose.yml" "$TMPD/env.json" "$TMPD/new-payload.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/mcp-proxy-stack-before.yml\"'" < "$TMPD/old.yml"
ssh_run "$SUDO sh -c 'cat /opt/stacks/mcp-proxy/config/mcp.json'" > "$TMPD/mcp-old.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/config-mcp-before.json\"'" < "$TMPD/mcp-old.json"
ssh_run "$SUDO sh -c 'cat /etc/ioainet/host-watchdog.allowlist 2>/dev/null'" > "$TMPD/allowlist-old" || true
ssh_run "$SUDO tar -C /opt/stacks -czf '$BK/mcp-proxy-data.tar.gz' mcp-proxy"
echo "Бэкап готов: $BK"

echo "[3/9] Установка HITL-файлов, каталогов, CLI и нового mcp.json"
ssh_run "$SUDO install -d -m 755 '$HITL_DIR'"
ssh_run "$SUDO install -d -m 750 -o 1000 -g 1000 '$HITL_DIR/queue' '$HITL_DIR/results' '$HITL_DIR/audit'"
ssh_run "$SUDO install -d -m 755 -o root -g root '$HITL_DIR/decisions'"
ssh_run "$SUDO sh -c 'chown -R 1000:1000 \"$HITL_DIR/queue\" \"$HITL_DIR/results\" \"$HITL_DIR/audit\"; chmod 750 \"$HITL_DIR/queue\" \"$HITL_DIR/results\" \"$HITL_DIR/audit\"'"
ssh_run "$SUDO sh -c 'umask 022; cat > $HITL_DIR/policy.json; chmod 644 $HITL_DIR/policy.json; chown root:root $HITL_DIR/policy.json'" < "$ROOT/infra/mcp-proxy/hitl-policy.json"
ssh_run "$SUDO sh -c 'umask 022; cat > $HITL_DIR/hitl-gate.mjs; chmod 644 $HITL_DIR/hitl-gate.mjs; chown root:root $HITL_DIR/hitl-gate.mjs'" < "$ROOT/infra/mcp-proxy/hitl-gate.mjs"
ssh_run "$SUDO sh -c 'umask 077; cat > /usr/local/sbin/ioainet-hitl.py; chmod 700 /usr/local/sbin/ioainet-hitl.py; chown root:root /usr/local/sbin/ioainet-hitl.py'" < "$ROOT/scripts/ioainet-hitl.py"
HOST_FILES=1
ssh_run "$SUDO docker run --rm -v '$HITL_DIR/hitl-gate.mjs':/app/hitl-gate.mjs:ro --entrypoint node ioainet/mcp-proxy:0.41.0 --check /app/hitl-gate.mjs"
ssh_run "$SUDO python3 -m py_compile /usr/local/sbin/ioainet-hitl.py"
ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/mcp-proxy/config/mcp.json; chown 1000:1000 /opt/stacks/mcp-proxy/config/mcp.json; chmod 600 /opt/stacks/mcp-proxy/config/mcp.json'" < "$ROOT/infra/mcp-proxy/mcp.json"
CONFIG_CHANGED=1
if ! cmp -s "$TMPD/allowlist-old" "$ROOT/infra/host-watchdog/host-watchdog.allowlist"; then
  ssh_run "$SUDO sh -c 'umask 022; cat > /etc/ioainet/host-watchdog.allowlist; chmod 644 /etc/ioainet/host-watchdog.allowlist; chown root:root /etc/ioainet/host-watchdog.allowlist'" < "$ROOT/infra/host-watchdog/host-watchdog.allowlist"
  ALLOW_CHANGED=1
fi

echo "[4/9] Portainer PUT стека $STACK_NAME (+hitl-gate) и restart mcp-proxy (перечитать mcp.json)"
ROLLBACK_ARMED=1
api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/new-payload.json"
case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT stack: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
echo "PUT stack HTTP $API_CODE"
wait_healthy hitl-gate 90
ssh_run "$SUDO docker restart mcp-proxy >/dev/null"
wait_healthy mcp-proxy 90
wait_healthy mcp-gateway 60 || true
ssh_run "$SUDO docker logs --tail 15 hitl-gate" || true
ssh_run "$SUDO docker logs --tail 40 mcp-proxy 2>&1 | grep -iE 'hitl|error|fail|warn' | tail -15" || true

echo "[5/9] Проверка: hitl-gate сети/health, мутирующие скрыты+заблокированы, hitl-инструменты видны"
hnets="$(ssh_run "$SUDO docker inspect -f '{{range \$k,\$v := .NetworkSettings.Networks}}{{println \$k}}{{end}}' hitl-gate" | sort | tr '\n' ',')"
echo "hitl-gate networks: $hnets"
echo "$hnets" | grep -q 'ioainet_mcp_egress_net' && { echo "FAIL: hitl-gate в egress-сети" >&2; exit 1; }
echo "$hnets" | grep -q 'ioainet_mcp_egress_ctl_net' || { echo "FAIL: hitl-gate нет в ctl-сети" >&2; exit 1; }
ssh_run "$SUDO docker exec -i dsh node" <<'JS'
const base='http://mcp-gateway:3050/mcp';
const H={'content-type':'application/json','accept':'application/json, text/event-stream','authorization':'Bearer '+process.env.MCP_PROXY_TOKEN};
let sid=null;
async function post(body){ const h={...H}; if(sid) h['mcp-session-id']=sid; const r=await fetch(base,{method:'POST',headers:h,body:JSON.stringify(body)}); sid=r.headers.get('mcp-session-id')||sid; const t=await r.text(); const m=t.match(/data: (.*)/); return m?JSON.parse(m[1]):JSON.parse(t); }
(async()=>{
  await post({jsonrpc:'2.0',id:1,method:'initialize',params:{protocolVersion:'2025-06-18',capabilities:{},clientInfo:{name:'hitl-verify',version:'1'}}});
  await fetch(base,{method:'POST',headers:{...H,'mcp-session-id':sid},body:JSON.stringify({jsonrpc:'2.0',method:'notifications/initialized'})});
  const ll=await post({jsonrpc:'2.0',id:2,method:'tools/call',params:{name:'tool_list',arguments:{limit:300}}});
  const tools=JSON.parse(ll.result.content[0].text).tools;
  const names=new Set(tools.map(t=>t.server+':'+t.name));
  const forbidden=['yandex_mail:mail.create_draft','yandex_calendar:calendar.create_event','yandex_disk:disk.delete_item','yandex_telemost:telemost.create_meeting','yandex_admin:admin.delete_group'];
  let fail=0;
  for(const f of forbidden){ if(names.has(f)){ console.log('FAIL mutating tool visible: '+f); fail=1; } }
  for(const h of ['hitl:hitl_request','hitl:hitl_status','hitl:hitl_cancel','hitl:hitl_list']){ if(!names.has(h)){ console.log('FAIL hitl tool missing: '+h); fail=1; } }
  const by={}; for(const t of tools){ by[t.server]=(by[t.server]||0)+1; }
  console.log('tool_list servers: '+JSON.stringify(by));
  const inv=await post({jsonrpc:'2.0',id:3,method:'tools/call',params:{name:'tool_invoke',arguments:{server:'yandex_calendar',toolName:'calendar.create_event',args:{}}}});
  const txt=(inv.result&&inv.result.content&&inv.result.content[0]&&inv.result.content[0].text)||'';
  if(!/disabled|not_found|not found|Tool not found/i.test(txt)){ console.log('FAIL direct mutating invoke not blocked: '+txt.slice(0,200)); fail=1; } else console.log('OK direct mutating invoke blocked: '+txt.replace(/\s+/g,' ').slice(0,120));
  process.exit(fail);
})().catch(e=>{console.log('FAIL '+e.message);process.exit(1)});
JS

echo "[6/9] e2e-тест HITL (заявка/отказ/одобрение/подмена/повтор/аудит)"
bash "$ROOT/scripts/ioainet-hitl-test.sh"

echo "[7/9] Права и журнал"
ssh_run "$SUDO stat -c '%a %U:%G %n' /usr/local/sbin/ioainet-hitl.py '$HITL_DIR' '$HITL_DIR/decisions' '$HITL_DIR/queue'"
ssh_run "$SUDO /usr/local/sbin/ioainet-hitl.py list" | head -5
ssh_run "$SUDO journalctl -u ioainet-host-watchdog.service -n 3 --no-pager" | tail -3 || true

echo "[8/9] Итог"
ROLLBACK_ARMED=0
journal "HITL installed: mutating Yandex tools disabled in 1MCP; hitl-gate (request/status/cancel/list; approval via root CLI ioainet-hitl.py); e2e passed; backup=$BK"
echo "ГОТОВО: HITL-шлюз и CLI установлены; одобрение человеком: sudo /usr/local/sbin/ioainet-hitl.py list|approve|deny; бэкап $BK"
echo "[9/9] Готово."
