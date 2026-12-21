#!/usr/bin/env bash
# HITL residual: минимальные сервисные OAuth-токены upstream 1MCP.
# Меняет 5 env-переменных стека mcp-proxy (YANDEX_*_TOKEN) на токены приложений ioainet_io_*:
#   disk -> ioainet_io_disk+docs, calendar -> ioainet_io_calendar, mail -> ioainet_io_mail,
# ВНИМАНИЕ (21.12 02:56): попытка замены не удалась — Yandex MCP вернул 403 Forbidden для токенов ioainet_io_* (у приложений нет MCP-scopes).
# MCP восстановлен из бэкапа /opt/backups/mcp-min-tokens-20261220T235458Z. НЕ запускать без новых токенов с MCP-правами!
# Бэкап stack/env (600) → PUT Portainer → ожидание пересоздания контейнера/новых хэшей env → smoke MCP → откат при ошибке.
# Секреты не печатаются (только имена переменных и sha256-хэши).
# Запуск: bash scripts/ioainet-mcp-minimal-tokens-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true" </dev/null >/dev/null 2>&1 && SUDO="sudo -n" || true
[ -n "$SUDO" ] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
PT_TOKEN_FILE="$ROOT/secrets/portainer_api_token"; APP_TOKENS="$ROOT/secrets/yandex_ioainet_app_tokens.json"
[ -s "$PT_TOKEN_FILE" ] || { echo "FAIL: нет $PT_TOKEN_FILE" >&2; exit 1; }
[ -s "$APP_TOKENS" ] || { echo "FAIL: нет $APP_TOKENS" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/mcp-min-tokens-$TS"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s mcp-min-tokens: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; ARMED=0; DONE=0
api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > /tmp/ioainet-min-payload.json"
    out="$(printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @/tmp/ioainet-min-payload.json -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f /tmp/ioainet-min-payload.json" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
rollback() {
  local rc=$?; set +e
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат mcp-min-tokens (rc=$rc)" >&2
  if [ -s "$TMPD/old-payload.json" ]; then
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$(cat "$TMPD/old-payload.json")"
    echo "rollback PUT stack: HTTP ${API_CODE:-нет}" >&2
    for i in $(seq 1 60); do [ "$(health_of mcp-proxy)" = healthy ] && break; sleep 2; done
  fi
  journal "rollback (backup=$BK)"
  unset PT_TOKEN; rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight: Portainer / стек mcp-proxy"
api_raw GET /endpoints; [ "$API_CODE" = 200 ] || die "GET /endpoints HTTP $API_CODE"
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name==="local");if(!e)process.exit(1);process.stdout.write(String(e.Id))})')"
api_raw GET /stacks; [ "$API_CODE" = 200 ] || die "GET /stacks HTTP $API_CODE"
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name==="mcp-proxy");if(!e)process.exit(1);process.stdout.write(String(e.Id))})')"
for c in mcp-proxy mcp-gateway dsh; do [ "$(health_of "$c")" = healthy ] || die "$c не healthy"; done
echo "endpoint=$EP_ID stack=$STACK_ID"

echo "[2/8] Бэкап текущего stack/env → $BK (600, без печати секретов)"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = 200 ] || die "GET stack file HTTP $API_CODE"
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{process.stdout.write(JSON.parse(s).StackFileContent||"")})' > "$TMPD/stack.yml.before"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = 200 ] || die "GET stack HTTP $API_CODE"
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{process.stdout.write(JSON.stringify(JSON.parse(s).Env||[]))})' > "$TMPD/env.before.json"
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);console.log("env names:", (j.Env||[]).map(e=>e.name).filter(n=>/^YANDEX_.*_TOKEN$/.test(n)).join(", "))})'
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'" 
ssh_run "$SUDO tee '$BK/stack.yml.before' >/dev/null" < "$TMPD/stack.yml.before"
ssh_run "$SUDO tee '$BK/env.before.json' >/dev/null" < "$TMPD/env.before.json"
node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false}))' "$TMPD/stack.yml.before" "$TMPD/env.before.json" > "$TMPD/old-payload.json"
ARMED=1

echo "[3/8] Сборка нового env: 5 токенов ioainet_io_* (значения не выводятся)"
APP_TOKENS="$APP_TOKENS" ENV_FILE="$TMPD/env.before.json" OUT_FILE="$TMPD/new-env.json" HASH_FILE="$TMPD/expected-hashes" node -e '
const fs=require("fs"), crypto=require("crypto");
const apps=JSON.parse(fs.readFileSync(process.env.APP_TOKENS,"utf8"));
const map={YANDEX_DISK_TOKEN:"ioainet_io_disk+docs",YANDEX_CALENDAR_TOKEN:"ioainet_io_calendar",YANDEX_MAIL_TOKEN:"ioainet_io_mail",YANDEX_TELEMOST_TOKEN:"ioainet_io_telemost",YANDEX_ADMIN_TOKEN:"ioainet_io_admin"};
const old=JSON.parse(fs.readFileSync(process.env.ENV_FILE,"utf8"));
const keep=old.filter(e=>!(e.name in map));
const add=[];
let hashes=[];
for(const [envName,app] of Object.entries(map)){
  const t=apps[app]&&apps[app].token;
  if(!t||t.length<20) throw new Error("нет токена для "+app);
  keep.push({name:envName,value:t});
  add.push(app);
  hashes.push(envName+"="+crypto.createHash("sha256").update(t).digest("hex"));
}
if(add.length!==5) throw new Error("ожидалось 5 токенов");
fs.writeFileSync(process.env.OUT_FILE, JSON.stringify(keep));
fs.writeFileSync(process.env.HASH_FILE, hashes.join("\n")+"\n");
console.log("new tokens: "+add.join(", "));
'
STACK_FILE="$(cat "$TMPD/stack.yml.before")" ENV_FILE="$TMPD/new-env.json" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(fs.readFileSync(process.env.ENV_FILE,"utf8")),prune:false}))' > "$TMPD/new-payload.json"

echo "[4/8] PUT стека mcp-proxy"
api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$(cat "$TMPD/new-payload.json")"
case "$API_CODE" in 200|201) ;; *) die "PUT stack HTTP $API_CODE $(printf '%s' "$API_BODY" | head -c 200)";; esac

echo "[5/8] Ожидание пересоздания/новых токенов в mcp-proxy"
ok=0
for i in $(seq 1 90); do
  h="$(health_of mcp-proxy)"
  if [ "$h" = healthy ]; then
    allh=1
    while IFS='=' read -r name want; do
      [ -n "$name" ] || continue
      got="$(ssh_run "$SUDO docker exec mcp-proxy sh -c 'printf %s \"\$$name\"; printf \"\\n\"' 2>/dev/null" 2>/dev/null | sha256sum | awk '{print $1}' || true)"
      # значение может содержать перевод строки — сравниваем без него через node в контейнере
      got="$(ssh_run "$SUDO docker exec mcp-proxy node -e 'process.stdout.write(require(\"crypto\").createHash(\"sha256\").update(process.env[process.argv[1]]||\"\").digest(\"hex\"))' '$name' 2>/dev/null" || true)"
      [ "$got" = "$want" ] || { allh=0; break; }
    done < "$TMPD/expected-hashes"
    if [ "$allh" = 1 ]; then ok=1; break; fi
  fi
  sleep 2
done
[ "$ok" = 1 ] || die "mcp-proxy не получил новые 5 токенов за 180с (health=$h)"
echo "mcp-proxy healthy, 5/5 env-хэшей совпали"
ssh_run "$SUDO docker exec mcp-proxy node -e \"fetch('http://127.0.0.1:3050/health/ready').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\"" >/dev/null 2>&1 || die "1MCP health/ready не OK"

echo "[6/8] Smoke: 5 Yandex MCP через gateway (tool_list + чтение)"
ssh_run "$SUDO docker exec -i dsh node -" <<'JS' | tee "$TMPD/smoke.out"
const base='http://mcp-gateway:3050/mcp';
const H={Authorization:'Bearer '+process.env.MCP_PROXY_TOKEN,'Content-Type':'application/json',Accept:'application/json, text/event-stream'};
async function post(body,sid){const hh={...H};if(sid)hh['mcp-session-id']=sid;const r=await fetch(base,{method:'POST',headers:hh,body:JSON.stringify(body)});const t=await r.text();return {sid:r.headers.get('mcp-session-id'),t};}
function outText(t){let last=null;for(const m of t.matchAll(/data: (.*)/g)){try{last=JSON.parse(m[1]);}catch{}}if(!last){try{last=JSON.parse(t);}catch{}}if(!last)return '';const c=last.result&&last.result.content;return c?c.map(x=>x.text||'').join('\n'):t;}
(async()=>{
 const init=await post({jsonrpc:'2.0',id:1,method:'initialize',params:{protocolVersion:'2025-06-18',capabilities:{},clientInfo:{name:'min-tokens-smoke',version:'1'}}});
 const sid=init.sid||''; await post({jsonrpc:'2.0',method:'notifications/initialized'},sid);
 let failed=0;
 const checks=[['yandex_disk','disk.list_recent_items',{}],['yandex_calendar','calendar.list_calendars',{}],['yandex_mail','mail.list_folders',{}],['yandex_telemost','telemost.get_current_user',{}],['yandex_admin','admin.list_organizations',{}]];
 for(const [srv,tool,args] of checks){
   const r=await post({jsonrpc:'2.0',id:2,method:'tools/call',params:{name:'tool_invoke',arguments:{server:srv,toolName:tool,args}}},sid);
   const txt=outText(r.t);
   let bad=/unauthorized|forbidden|invalid[_ ]token|token.*(expired|invalid)|401|403/i.test(txt);
   if(bad)failed++;
   console.log(srv+' '+tool+' => '+(bad?'AUTH_FAIL':'OK')+' '+(txt.replace(/\s+/g,' ').slice(0,140)));
   if(bad)console.log('RAW:', txt.slice(0,400));
 }
 if(failed)process.exit(1);
})();
JS
grep -q 'AUTH_FAIL\|401\|unauthorized' "$TMPD/smoke.out" && die "smoke: ошибка авторизации (см. вывод)"
ssh_run "$SUDO docker exec mcp-proxy node -e \"fetch('http://127.0.0.1:3050/health/ready').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\"" >/dev/null 2>&1 || die "1MCP health/ready не OK после smoke"
for c in mcp-proxy mcp-gateway dsh; do [ "$(health_of "$c")" = healthy ] || die "$c не healthy после smoke"; done

echo "[7/8] Итог"
DONE=1
journal "5 Yandex MCP upstream tokens switched to ioainet_io_* apps (disk+docs/calendar/mail/telemost/admin); env hashes OK, smoke OK; backup=$BK"
echo "ГОТОВО: 5 Yandex MCP токенов заменены на ioainet_io_*; smoke OK; бэкап $BK"
