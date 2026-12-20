#!/usr/bin/env bash
# 4.3+: ротация токенов 1MCP на VPS (запускается systemd-таймером на сервере, root).
#   - DSH: all-scope токен (все теги из mcp.json) → Portainer stack env MCP_PROXY_TOKEN стека dsh;
#   - VS Code: узкий токен (теги preset vscode-ro: docs+thinking) → /opt/stacks/mcp-proxy/secrets/vscode-ro-token (600).
# Особенность 1MCP 0.41.0: file-хранилище сессий имеет epoch; внешний процесс OAuthStorageService
# меняет epoch, поэтому mcp-proxy на время выдачи токенов останавливается (окно ~10-30с, 04:10 MSK).
# Защита: flock, бэкап сессий и stack env, проверка обоих токенов, авто-откат (env + сессии + рестарт).
# Секреты не печатаются и не попадают в логи/статус; значения только в файлах 600 и Portainer env.
set -euo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

PT_TOKEN_FILE=${PT_TOKEN_FILE:-/root/.ioainet-portainer-token}
EP_NAME=${EP_NAME:-local}
DSH_STACK_NAME=${DSH_STACK_NAME:-dsh}
DSH_CONTAINER=${DSH_CONTAINER:-dsh}
MCP_CONTAINER=${MCP_CONTAINER:-mcp-proxy}
GATEWAY_CONTAINER=${GATEWAY_CONTAINER:-mcp-gateway}
CONFIG_DIR=${CONFIG_DIR:-/opt/stacks/mcp-proxy/config}
MCP_IMAGE=${MCP_IMAGE:-ioainet/mcp-proxy:0.41.0}
SECRETS_DIR=${SECRETS_DIR:-/opt/stacks/mcp-proxy/secrets}
VSCODE_TOKEN_FILE=${VSCODE_TOKEN_FILE:-$SECRETS_DIR/vscode-ro-token}
LOCK_FILE=${LOCK_FILE:-/var/lock/ioainet-mcp-token-rotate.lock}
LOG_FILE=${LOG_FILE:-/var/log/ioainet-mcp-token-rotate.log}
STATUS_FILE=${STATUS_FILE:-/var/lib/ioainet/mcp-token-status.json}
BACKUP_ROOT=${BACKUP_ROOT:-/opt/backups}
TOKEN_TTL_MS=${TOKEN_TTL_MS:-604800000} # 7 суток (sessionTtl=10080 мин в config.toml)
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="$BACKUP_ROOT/mcp-token-$TS"
TMP="$(mktemp -d)"
OLD_PAYLOAD="$TMP/old-payload.json"
NEW_PAYLOAD="$TMP/new-payload.json"
PROXY_STOPPED=0
UPDATED=0
SUCCESS=0
STEP="init"
EP_ID=""
STACK_ID=""
OLD_STARTED=""

mkdir -p "$(dirname "$LOG_FILE")" "$(dirname "$STATUS_FILE")"
chmod 700 "$(dirname "$LOG_FILE")" 2>/dev/null || true
log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG_FILE"; logger -t ioainet-mcp-token -- "$*" 2>/dev/null || true; printf '%s\n' "$*"; }
write_status() { # write_status <ok|fail> <rc>
  printf '{"time":"%s","status":"%s","rc":%s,"step":"%s","dsh_ttl_days":7,"vscode_scopes":"tag:docs,tag:thinking","backup":"%s"}\n' "$TS" "$1" "$2" "$STEP" "$BK" > "$STATUS_FILE.tmp" 2>/dev/null || true
  mv "$STATUS_FILE.tmp" "$STATUS_FILE" 2>/dev/null || true
  chmod 644 "$STATUS_FILE" 2>/dev/null || true
}
wait_healthy() { # wait_healthy <container> <seconds>
  local c="$1" max="${2:-120}" i st="none"
  for i in $(seq 1 "$max"); do
    st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$c" 2>/dev/null || echo none)"
    [ "$st" = "healthy" ] && return 0
    sleep 1
  done
  log "WARN: $c не healthy (статус: $st)"
  return 1
}
api() { # api <method> <path> [payload-file] ; sets API_CODE, API_BODY
  local m="$1" p="$2" pf="${3:-}" out=""
  if [ -n "$pf" ]; then
    out="$(curl -sk -m 120 -X "$m" -H @"$TMP/api.hdr" -H 'Content-Type: application/json' --data-binary @"$pf" -w '\n%{http_code}' "https://127.0.0.1:9443/api$p")" || true
  else
    out="$(curl -sk -m 60 -X "$m" -H @"$TMP/api.hdr" -w '\n%{http_code}' "https://127.0.0.1:9443/api$p")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
restore_sessions() {
  local tarfile="$BK/sessions.tgz"
  [ -f "$tarfile" ] || { log "WARN: нет бэкапа сессий $tarfile"; return 0; }
  docker stop -t 15 "$MCP_CONTAINER" >/dev/null 2>&1 || true
  rm -rf "$CONFIG_DIR/sessions"
  tar -C "$CONFIG_DIR" -xzf "$tarfile"
  docker start "$MCP_CONTAINER" >/dev/null 2>&1 || true
  wait_healthy "$MCP_CONTAINER" 120 || log "WARN: $MCP_CONTAINER после восстановления сессий не healthy"
}
on_exit() {
  local rc=$?
  set +e
  if [ "$SUCCESS" != "1" ]; then
    log "ОШИБКА на шаге $STEP (rc=$rc) — откат"
    if [ "$UPDATED" = "1" ] && [ -s "$OLD_PAYLOAD" ]; then
      api PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$OLD_PAYLOAD"
      log "откат DSH stack env: HTTP ${API_CODE:-нет}"
    fi
    if [ "$PROXY_STOPPED" = "1" ] || [ -f "$BK/sessions.tgz" ]; then
      # восстановить сессии (и перезапустить mcp-proxy) только если мы их трогали
      if [ "${SESSIONS_TOUCHED:-0}" = "1" ]; then restore_sessions; fi
    fi
    if [ "$PROXY_STOPPED" = "1" ] && [ "$(docker inspect -f '{{.State.Running}}' "$MCP_CONTAINER" 2>/dev/null || echo false)" != "true" ]; then
      docker start "$MCP_CONTAINER" >/dev/null 2>&1 || true
      wait_healthy "$MCP_CONTAINER" 120 || true
    fi
    if [ "$UPDATED" = "1" ]; then
      local i
      for i in $(seq 1 60); do
        [ "$(docker inspect -f '{{.State.Health.Status}}' "$DSH_CONTAINER" 2>/dev/null || echo none)" = "healthy" ] && break
        sleep 1
      done
    fi
    rm -f "$CONFIG_DIR/.ioainet-token-rotate.json" 2>/dev/null || true
    write_status fail "$rc"
    log "rotate FAIL: step=$STEP rc=$rc backup=$BK"
  else
    rm -f "$CONFIG_DIR/.ioainet-token-rotate.json" 2>/dev/null || true
    write_status ok 0
    log "rotate OK: DSH+VS Code токены обновлены; окно mcp-proxy остановлен; backup=$BK"
  fi
  rm -rf "$TMP" 2>/dev/null || true
  set -e
}
trap on_exit EXIT

if ! exec 9>"$LOCK_FILE"; then log "не удалось открыть lock $LOCK_FILE"; exit 1; fi
if ! flock -n 9; then log "уже выполняется другой запуск — выходим"; exit 0; fi

STEP="preflight"
[ "$(id -u)" = "0" ] || { log "нужен root"; exit 1; }
for c in curl docker tar python3 flock; do command -v "$c" >/dev/null || { log "нет команды $c"; exit 1; }; done
[ -s "$PT_TOKEN_FILE" ] || { log "нет токена Portainer $PT_TOKEN_FILE"; exit 1; }
printf 'X-API-Key: %s\n' "$(tr -d '\r\n' < "$PT_TOKEN_FILE")" > "$TMP/api.hdr"; chmod 600 "$TMP/api.hdr"
[ "$(docker inspect -f '{{.State.Health.Status}}' portainer 2>/dev/null || echo none)" = "healthy" ] || { log "portainer не healthy"; exit 1; }
for c in "$MCP_CONTAINER" "$GATEWAY_CONTAINER" "$DSH_CONTAINER"; do
  [ "$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$c" 2>/dev/null || echo none)" = "healthy" ] || { log "$c не healthy"; exit 1; }
done
api GET /endpoints; [ "$API_CODE" = "200" ] || { log "GET /endpoints HTTP ${API_CODE:-нет}"; exit 1; }
EP_ID="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); e=[x for x in d if x.get("Name")==sys.argv[2]]; print(e[0]["Id"] if e else "")' "$API_BODY" "$EP_NAME")"
[ -n "$EP_ID" ] || { log "endpoint $EP_NAME не найден"; exit 1; }
api GET /stacks; [ "$API_CODE" = "200" ] || { log "GET /stacks HTTP ${API_CODE:-нет}"; exit 1; }
STACK_ID="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); e=[x for x in d if x.get("Name")==sys.argv[2]]; print(e[0]["Id"] if e else "")' "$API_BODY" "$DSH_STACK_NAME")"
[ -n "$STACK_ID" ] || { log "стек $DSH_STACK_NAME не найден"; exit 1; }
api GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { log "GET stack file HTTP ${API_CODE:-нет}"; exit 1; }
printf '%s' "$API_BODY" | python3 -c 'import json,sys; j=json.loads(sys.stdin.read()); open(sys.argv[1],"w").write(j.get("StackFileContent",""))' "$TMP/stack.yml"
grep -q 'MCP_PROXY_TOKEN' "$TMP/stack.yml" || { log "в stack-файле dsh нет MCP_PROXY_TOKEN"; exit 1; }
api GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { log "GET stack HTTP ${API_CODE:-нет}"; exit 1; }
printf '%s' "$API_BODY" | python3 -c 'import json,sys; j=json.loads(sys.stdin.read()); env=[{"name":e.get("name"),"value":e.get("value")} for e in (j.get("Env") or [])]; open(sys.argv[1],"w").write(json.dumps(env))' "$TMP/old-env.json"
OLD_STARTED="$(docker inspect -f '{{.State.StartedAt}}' "$DSH_CONTAINER" 2>/dev/null || true)"
# старый payload (stack файл + старый env) для отката
python3 - "$TMP/stack.yml" "$TMP/old-env.json" "$OLD_PAYLOAD" <<'PY'
import json, sys
stack=open(sys.argv[1]).read(); env=json.load(open(sys.argv[2])); json.dump({"stackFileContent":stack,"env":env,"prune":False}, open(sys.argv[3],"w"))
PY

STEP="backup"
mkdir -p "$BK" "$SECRETS_DIR"; chmod 700 "$BK" "$SECRETS_DIR"
tar -C "$CONFIG_DIR" -czf "$BK/sessions.tgz" sessions
cp "$TMP/stack.yml" "$BK/stack-before.yml"
python3 - "$TMP/old-env.json" "$BK/env-before.masked.json" <<'PY'
import json, sys
env=json.load(open(sys.argv[1]))
for e in env:
    if e.get("name")=="MCP_PROXY_TOKEN": e["value"]="***"
json.dump(env, open(sys.argv[2],"w"))
PY
chmod 600 "$BK"/*

STEP="mint"
log "останов mcp-proxy для выдачи scoped-сессий 1MCP (окно обслуживания)"
docker stop -t 15 "$MCP_CONTAINER" >/dev/null
PROXY_STOPPED=1
SESSIONS_TOUCHED=1
docker run --rm -i --user 1000:1000 -v "$CONFIG_DIR:/config" --entrypoint node "$MCP_IMAGE" --input-type=module - > "$TMP/mint.out" 2>&1 <<'JS'
import fs from 'node:fs';
import { OAuthStorageService } from '/usr/src/app/auth/storage/oauthStorageService.js';
import { RuntimeIdentityService } from '/usr/src/app/core/runtime/runtimeIdentityService.js';
import { AUTH_CONFIG } from '/usr/src/app/constants/auth.js';
import { randomUUID } from 'node:crypto';
const cfg = JSON.parse(fs.readFileSync('/config/mcp.json','utf8'));
const presets = JSON.parse(fs.readFileSync('/config/presets.json','utf8'));
const allTags = new Set();
for (const s of Object.values(cfg.mcpServers || {})) for (const t of (s.tags || [])) allTags.add(t);
function collect(q, out) {
  if (!q || typeof q !== 'object') return;
  if (typeof q.tag === 'string') out.add(q.tag);
  for (const k of ['$or','$and','$in']) if (Array.isArray(q[k])) for (const x of q[k]) { if (typeof x === 'string') out.add(x); else collect(x, out); }
  if (q.$not) collect(q.$not, out);
}
const narrowTags = new Set();
collect(presets.presets?.['vscode-ro']?.tagQuery, narrowTags);
if (!narrowTags.size) { narrowTags.add('docs'); narrowTags.add('thinking'); }
const allScopes = [...allTags].map(t => 'tag:' + t);
const narrowScopes = [...narrowTags].map(t => 'tag:' + t);
const scopeId = new RuntimeIdentityService({ storageDir: '/config' }).getRuntimeScopeId();
const svc = new OAuthStorageService('/config/sessions', scopeId, { credentialStore: 'file', runtimeScope: '/config' });
const dshId = randomUUID(), vscId = randomUUID();
svc.sessionRepository.createWithId(dshId, 'cli', 'http://localhost:3050/', allScopes, 604800000);
svc.sessionRepository.createWithId(vscId, 'cli', 'http://localhost:3050/', narrowScopes, 604800000);
const out = { dsh: AUTH_CONFIG.SERVER.TOKEN.ID_PREFIX + dshId, vscode: AUTH_CONFIG.SERVER.TOKEN.ID_PREFIX + vscId, dshId, vscodeId: vscId, scopes: { dsh: allScopes, vscode: narrowScopes } };
fs.writeFileSync('/config/.ioainet-token-rotate.json', JSON.stringify(out), { mode: 0o600 });
console.log('minted dsh_scopes=' + allScopes.length + ' vscode_scopes=' + narrowScopes.join(','));
JS
cat "$TMP/mint.out" >> "$LOG_FILE" 2>/dev/null || true
grep -q '^minted ' "$TMP/mint.out" || { log "mint не удался: $(tail -3 "$TMP/mint.out" | tr '\n' ' ')"; exit 1; }
[ -s "$CONFIG_DIR/.ioainet-token-rotate.json" ] || { log "нет файла токенов после mint"; exit 1; }
chmod 600 "$CONFIG_DIR/.ioainet-token-rotate.json"

STEP="start-proxy"
log "запуск mcp-proxy после выдачи токенов"
docker start "$MCP_CONTAINER" >/dev/null
PROXY_STOPPED=0
wait_healthy "$MCP_CONTAINER" 120 || { log "mcp-proxy не поднялся после выдачи токенов"; exit 1; }
wait_healthy "$GATEWAY_CONTAINER" 60 || { log "mcp-gateway не healthy"; exit 1; }

STEP="update-dsh"
# новый payload: тот же stack-файл + env с новым DSH-токеном
python3 - "$TMP/stack.yml" "$TMP/old-env.json" "$CONFIG_DIR/.ioainet-token-rotate.json" "$NEW_PAYLOAD" <<'PY'
import json, sys
stack=open(sys.argv[1]).read(); env=json.load(open(sys.argv[2])); tok=json.load(open(sys.argv[3]))["dsh"]
env=[e for e in env if e.get("name")!="MCP_PROXY_TOKEN"] + [{"name":"MCP_PROXY_TOKEN","value":tok}]
json.dump({"stackFileContent":stack,"env":env,"prune":False}, open(sys.argv[4],"w"))
PY
api PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$NEW_PAYLOAD"
case "$API_CODE" in 200|201) ;; *) log "PUT dsh stack HTTP ${API_CODE:-нет}"; exit 1;; esac
UPDATED=1
NEW_STARTED="$OLD_STARTED"
for i in $(seq 1 60); do
  NEW_STARTED="$(docker inspect -f '{{.State.StartedAt}}' "$DSH_CONTAINER" 2>/dev/null || true)"
  [ -n "$NEW_STARTED" ] && [ "$NEW_STARTED" != "$OLD_STARTED" ] && break
  sleep 1
done
[ "$NEW_STARTED" != "$OLD_STARTED" ] || { log "DSH не пересоздан после PUT"; exit 1; }
wait_healthy "$DSH_CONTAINER" 90 || { log "DSH не healthy после ротации"; exit 1; }

STEP="verify"
# 1) новый DSH-токен реально работает через mcp-gateway
docker exec -i "$DSH_CONTAINER" node - > "$TMP/verify-dsh.out" 2>&1 <<'JS'
const token=process.env.MCP_PROXY_TOKEN;
(async()=>{
  const r=await fetch("http://mcp-gateway:3050/mcp",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json","Accept":"application/json, text/event-stream"},body:JSON.stringify({jsonrpc:"2.0",id:1,method:"initialize",params:{protocolVersion:"2025-06-18",capabilities:{},clientInfo:{name:"rotate-verify",version:"1"}}})});
  const t=await r.text();
  if(r.status!==200||!t.includes('"result"')){console.error("dsh mcp init status="+r.status);process.exit(1)}
  console.log("dsh_mcp_initialize=ok status="+r.status);
})().catch(e=>{console.error("fetch error:",e.message);process.exit(1)});
JS
cat "$TMP/verify-dsh.out" >> "$LOG_FILE"; grep -q 'dsh_mcp_initialize=ok' "$TMP/verify-dsh.out" || { log "проверка нового DSH-токена не прошла"; exit 1; }

# 2) узкий VS Code-токен: preset vscode-ro разрешён, preset dsh — 403 insufficient_scope
docker exec -i "$MCP_CONTAINER" node --input-type=module - > "$TMP/verify-vsc.out" 2>&1 <<'JS'
import fs from 'node:fs';
const tok=JSON.parse(fs.readFileSync('/config/.ioainet-token-rotate.json','utf8')).vscode;
const h={Authorization:'Bearer '+tok,'Content-Type':'application/json','Accept':'application/json, text/event-stream'};
async function init(q){
  const r=await fetch('http://127.0.0.1:3050/mcp'+q,{method:'POST',headers:h,body:JSON.stringify({jsonrpc:'2.0',id:1,method:'initialize',params:{protocolVersion:'2025-06-18',capabilities:{},clientInfo:{name:'rotate-verify-vsc',version:'1'}}})});
  const sid=r.headers.get('mcp-session-id'); const t=await r.text();
  return {status:r.status,sid,body:t};
}
const a=await init('?preset=vscode-ro');
console.log('vscode_preset_status='+a.status);
if(a.status!==200||!a.sid){ console.error('preset vscode-ro failed body='+a.body.slice(0,160).replace(/\s+/g,' ')); process.exit(1); }
const hh={...h,'mcp-session-id':a.sid};
const tl=await fetch('http://127.0.0.1:3050/mcp?preset=vscode-ro',{method:'POST',headers:hh,body:JSON.stringify({jsonrpc:'2.0',id:2,method:'tools/call',params:{name:'tool_list',arguments:{}}})});
const tlt=await tl.text();
console.log('vscode_tool_list_status='+tl.status+' context7='+tlt.includes('context7')+' sequential='+tlt.includes('sequential-thinking'));
const b=await init('?preset=dsh');
console.log('dsh_preset_with_narrow_token_status='+b.status);
if(b.status!==403){ console.error('preset dsh should be 403 insufficient_scope, got '+b.status); process.exit(1); }
JS
cat "$TMP/verify-vsc.out" >> "$LOG_FILE"; grep -q 'vscode_preset_status=200' "$TMP/verify-vsc.out" && grep -q 'dsh_preset_with_narrow_token_status=403' "$TMP/verify-vsc.out" || { log "проверка узкого токена не прошла"; exit 1; }

# 3) сохранить узкий токен в 600-файл (не печатать)
python3 - "$CONFIG_DIR/.ioainet-token-rotate.json" "$VSCODE_TOKEN_FILE" <<'PY'
import json, os, sys
tok=json.load(open(sys.argv[1]))["vscode"]
fd=os.open(sys.argv[2], os.O_WRONLY|os.O_CREAT|os.O_TRUNC, 0o600)
with os.fdopen(fd,"w") as f: f.write(tok+"\n")
os.chmod(sys.argv[2], 0o600)
PY
chown 1000:1000 "$VSCODE_TOKEN_FILE" 2>/dev/null || true

STEP="cleanup-old-sessions"
# 4) отозвать старые cli-сессии (кроме двух новых) — best-effort, не ломает успех
docker exec -i "$MCP_CONTAINER" node --input-type=module - > "$TMP/cleanup.out" 2>&1 <<'JS' || true
import fs from 'node:fs';
const tok=JSON.parse(fs.readFileSync('/config/.ioainet-token-rotate.json','utf8'));
const keep=new Set(['session_sess-'+tok.dshId+'.json','session_sess-'+tok.vscodeId+'.json']);
let removed=0;
for (const dir of ['/config/sessions/sessions/server','/config/sessions/server']) {
  let files=[]; try { files=fs.readdirSync(dir); } catch { continue; }
  for (const f of files) {
    if (!f.startsWith('session_sess-')||!f.endsWith('.json')||keep.has(f)) continue;
    try { const j=JSON.parse(fs.readFileSync(dir+'/'+f,'utf8')); if (j.clientId==='cli') { fs.unlinkSync(dir+'/'+f); removed++; } } catch {}
  }
}
console.log('old_cli_sessions_removed='+removed);
JS
cat "$TMP/cleanup.out" >> "$LOG_FILE" 2>/dev/null || true

STEP="done"
SUCCESS=1
echo "rotate OK: DSH+VS Code tokens rotated; vscode token file $VSCODE_TOKEN_FILE; backup $BK"
