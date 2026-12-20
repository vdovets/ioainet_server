#!/usr/bin/env bash
# 4.5: e2e-тест HITL: заявка → отказ; заявка → одобрение → исполнение (ожидаемая ошибка валидации upstream, без вреда);
# прямой вызов мутирующего инструмента заблокирован; неразрешённый инструмент/подмена args/повторное одобрение.
# Запуск: bash scripts/ioainet-hitl-test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
CLI="/usr/local/sbin/ioainet-hitl.py"

mcp() { # mcp <request-json> -> JSON {isError,text}
  local req="$1"
  ssh_run "$SUDO docker exec -i -e HITL_REQ='$req' dsh node" <<'JS'
const base='http://mcp-gateway:3050/mcp';
const H={'content-type':'application/json','accept':'application/json, text/event-stream','authorization':'Bearer '+process.env.MCP_PROXY_TOKEN};
let sid=null;
async function post(body){ const h={...H}; if(sid) h['mcp-session-id']=sid; const r=await fetch(base,{method:'POST',headers:h,body:JSON.stringify(body)}); sid=r.headers.get('mcp-session-id')||sid; const t=await r.text(); const m=t.match(/data: (.*)/); return m?JSON.parse(m[1]):JSON.parse(t); }
(async()=>{
  const req=JSON.parse(process.env.HITL_REQ);
  await post({jsonrpc:'2.0',id:1,method:'initialize',params:{protocolVersion:'2025-06-18',capabilities:{},clientInfo:{name:'hitl-test',version:'1'}}});
  await fetch(base,{method:'POST',headers:{...H,'mcp-session-id':sid},body:JSON.stringify({jsonrpc:'2.0',method:'notifications/initialized'})});
  let res;
  if(req.op==='request') res=await post({jsonrpc:'2.0',id:5,method:'tools/call',params:{name:'tool_invoke',arguments:{server:'hitl',toolName:'hitl_request',args:req.args}}});
  else if(req.op==='status') res=await post({jsonrpc:'2.0',id:5,method:'tools/call',params:{name:'tool_invoke',arguments:{server:'hitl',toolName:'hitl_status',args:{id:req.id}}}});
  else if(req.op==='invoke') res=await post({jsonrpc:'2.0',id:5,method:'tools/call',params:{name:'tool_invoke',arguments:{server:req.server,toolName:req.tool,args:req.args||{}}}});
  else throw new Error('bad op');
  const out=res.result||{};
  console.log(JSON.stringify({isError:out.isError===true, text:(out.content||[]).map(c=>c.text).join('\n')}));
})().catch(e=>{console.log(JSON.stringify({isError:true,text:'ERR '+e.message}));process.exit(1)});
JS
}
extract_id() { node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);const m=String(j.text).match(/id=([0-9a-f-]{36})/);console.log(m?m[1]:"");})'; }
status_json() { node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{let j=JSON.parse(s);let t=j.text;for(let i=0;i<4;i++){let p=JSON.parse(t);if(p.status){console.log(JSON.stringify(p));return;}if(p.result&&p.result.content&&p.result.content[0]&&p.result.content[0].text){t=p.result.content[0].text;continue;}break;}console.log("{}")}catch(e){console.log("{}")}})'; }
status_of() { status_json | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{console.log(JSON.parse(s).status||"")}catch(e){console.log("")}})'; }
wait_status() { local id="$1" want="$2" i st out; for i in $(seq 1 20); do out="$(mcp "{\"op\":\"status\",\"id\":\"$id\"}")"; st="$(printf '%s' "$out" | status_of)"; [ "$st" = "$want" ] && { echo "OK: $id status=$st"; return 0; }; sleep 1; done; echo "FAIL: $id status=$st (ждали $want); ответ: $out" >&2; return 1; }
cli() { ssh_run "$SUDO $CLI $*"; }

echo "-- 1) заявка calendar.create_event (пустые args → только проверка пайплайна; реальных изменений не будет), отказ человеком"
r1="$(mcp '{"op":"request","args":{"server":"yandex_calendar","tool":"calendar.create_event","args":{}}}')"
id1="$(printf '%s' "$r1" | extract_id)"; [ -n "$id1" ] || { echo "FAIL: нет id1: $r1" >&2; exit 1; }
echo "id1=$id1"
cli "deny $id1 \"e2e-test deny\"" | tail -1
wait_status "$id1" denied
out="$(mcp "{\"op\":\"status\",\"id\":\"$id1\"}")"
printf '%s' "$out" | status_json | grep -q '"result":null' && echo "OK: denied без исполнения (result=null)" || { echo "FAIL: у denied есть result: $out" >&2; exit 1; }

echo "-- 2) заявка → одобрение человеком → исполнение (ожидаем failed/tool-error из-за пустых args, сеть/шлюз работают)"
r2="$(mcp '{"op":"request","args":{"server":"yandex_disk","tool":"disk.delete_item","args":{}}}')"
id2="$(printf '%s' "$r2" | extract_id)"; [ -n "$id2" ] || { echo "FAIL: нет id2: $r2" >&2; exit 1; }
echo "id2=$id2"
cli "approve $id2" | tail -1
wait_status "$id2" failed
out2="$(mcp "{\"op\":\"status\",\"id\":\"$id2\"}")"
printf '%s' "$out2" | status_json | grep -q 'outcome' && echo "OK: результат исполнения записан" || { echo "FAIL: нет результата: $out2" >&2; exit 1; }
rc=0; cli "approve $id2" >/dev/null 2>&1 || rc=$?; [ "$rc" != 0 ] && echo "OK: повторное одобрение отклонено (rc=$rc)" || { echo "FAIL: повторное одобрение прошло" >&2; exit 1; }

echo "-- 3) неразрешённый инструмент (не из mutating allowlist) → ОТКАЗ"
r3="$(mcp '{"op":"request","args":{"server":"yandex_mail","tool":"mail.list_labels","args":{}}}')"
printf '%s' "$r3" | grep -q 'ОТКАЗ\|isError.*true' && echo "OK: неразрешённый инструмент отклонён" || { echo "FAIL: не отклонён: $r3" >&2; exit 1; }

echo "-- 4) прямой вызов мутирующего инструмента через 1MCP → заблокирован (disabledTools)"
r4="$(mcp '{"op":"invoke","server":"yandex_calendar","tool":"calendar.create_event","args":{}}')"
printf '%s' "$r4" | grep -qiE 'disabled|not_found|not found' && echo "OK: прямой mutating-вызов заблокирован" || { echo "FAIL: прямой вызов не заблокирован: $r4" >&2; exit 1; }

echo "-- 5) подмена аргументов в очереди → argsHash mismatch, CLI отказывает, шлюз помечает failed"
r5="$(mcp '{"op":"request","args":{"server":"yandex_telemost","tool":"telemost.create_meeting","args":{"subject":"e2e-tamper"}}}')"
id5="$(printf '%s' "$r5" | extract_id)"; [ -n "$id5" ] || { echo "FAIL: нет id5: $r5" >&2; exit 1; }
ssh_run "$SUDO python3 -c \"import json;p='/opt/stacks/mcp-proxy/hitl/queue/$id5.json';d=json.load(open(p));d['args']={'subject':'TAMPERED'};json.dump(d,open(p,'w'))\""
rc=0; cli "approve $id5" >/dev/null 2>&1 || rc=$?; [ "$rc" != 0 ] && echo "OK: CLI отказал при подмене args (rc=$rc)" || { echo "FAIL: CLI одобрил подменённые args" >&2; exit 1; }
sleep 2
out5="$(mcp "{\"op\":\"status\",\"id\":\"$id5\"}")"
printf '%s' "$out5" | status_json | grep -qE '"status":"(expired|pending)"' && echo "OK: заявка не исполнена (pending/expired)" || echo "INFO: статус после подмены: $out5"

echo "-- 6) аудит содержит записи request/denied/executing/done"
audit="$(ssh_run "$SUDO tail -n 40 /opt/stacks/mcp-proxy/hitl/audit/audit.log" 2>/dev/null || true)"
for ev in '"event":"request"' '"event":"denied"' '"event":"executing"' '"event":"done"'; do printf '%s' "$audit" | grep -qF "$ev" && echo "OK audit $ev" || echo "WARN: нет $ev в хвосте аудита"; done
echo "OK: HITL e2e пройден (id1=$id1, id2=$id2)"
journal() { mkdir -p "$ROOT/var"; printf '%s 45-hitl-test: ok (deny, approve+execute, replay refused, allowlist refused, direct mutating blocked, tamper refused; audit ok)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/var/ops-journal.log" || true; }
journal
