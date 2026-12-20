#!/usr/bin/env bash
# 4.4: Yandex 360 MCP (5 сервисов) + Perplexity relay → 1MCP ioainet.
# R-28 T3: решение после фактов+интернета+второго мнения (Perplexity sensor laptop).
# Защита: бэкап config/data/secrets + stack-файла → PUT стека → проверки → автооткат.
# Секреты (OAuth-токены Яндекса) берутся из secrets/yandex360_tokens.txt (600, gitignored)
# и пишутся в /opt/stacks/mcp-proxy/secrets/mcp.env (600, 1000:1000); в чат не печатаются.
# Запуск: bash scripts/ioainet-44-mcp-migrate.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
TOKENS_FILE="${TOKENS_FILE:-$ROOT/secrets/yandex360_tokens.txt}"
STACK_NAME=${STACK_NAME:-mcp-proxy}
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/44-mcp-$TS"; TMPD="$(mktemp -d)"; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 44-mcp: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
[[ -s "$TOKENS_FILE" ]] || { echo "нет $TOKENS_FILE" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; OLD_PAYLOAD=""
api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > /tmp/ioainet-44-payload.json"
    out="$(printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @/tmp/ioainet-44-payload.json -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f /tmp/ioainet-44-payload.json" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
put_file() { # put_file <local> <remote> <mode> <owner:group>
  local local_f="$1" remote_f="$2" mode="$3" own="$4"
  ssh_run "$SUDO tee '$remote_f' >/dev/null" < "$local_f"
  ssh_run "$SUDO chown '$own' '$remote_f' && $SUDO chmod '$mode' '$remote_f'"
}
rollback() {
  set +e
  echo "ОШИБКА — откат 4.4 (mcp-proxy config + stack)" >&2
  if [ -f "$TMPD/mcp-proxy-data.tar.gz" ]; then
    ssh_run "$SUDO tar -xzf '$BK/mcp-proxy-data.tar.gz' -C /opt/stacks" >/dev/null 2>&1 || true
  fi
  if [ -n "$OLD_PAYLOAD" ]; then
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$OLD_PAYLOAD"
    echo "rollback PUT stack: HTTP ${API_CODE:-нет}" >&2
  fi
  ssh_run "$SUDO systemctl start ioainet-mcp-token-rotate.service" >/dev/null 2>&1 || true
  sleep 8
  journal "rollback 4.4: stack restored, token rotate requested"
  set -e
}
cleanup() {
  local rc=$?
  if [ "$rc" != "0" ] && [ "$ROLLBACK_ARMED" = "1" ] && [ "$ROLLED_BACK" = "0" ]; then ROLLED_BACK=1; rollback; fi
  unset PT_TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
  journal "finish rc=$rc"
}
trap cleanup EXIT

echo "[1/8] Preflight: Portainer, стек $STACK_NAME, контейнеры"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP $API_CODE" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name==="local");if(!e)process.exit(1);process.stdout.write(String(e.Id))})')"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP $API_CODE" >&2; exit 1; }
STACK_ID="$(STACK="$STACK_NAME" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.env.STACK);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' <<<"$API_BODY")"
for c in mcp-proxy mcp-gateway dsh; do [ "$(health_of "$c")" = "healthy" ] || { echo "FAIL: $c не healthy" >&2; exit 1; }; done
echo "endpoint=$EP_ID stack=$STACK_ID ($STACK_NAME)"

echo "[2/8] Бэкап mcp-proxy и текущего stack-файла → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO tar -C /opt/stacks -czf '$BK/mcp-proxy-data.tar.gz' mcp-proxy"
ssh_run "$SUDO cp -a /opt/stacks/mcp-proxy/config/mcp.json '$BK/mcp.json.before'"
ssh_run "$SUDO cp -a /opt/stacks/mcp-proxy/config/presets.json '$BK/presets.json.before'"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{process.stdout.write(JSON.parse(s).StackFileContent||"")})' > "$TMPD/old-stack.yml"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);process.stdout.write(JSON.stringify(j.Env||[]))})' > "$TMPD/env.json"
STACK_FILE="$(cat "$TMPD/old-stack.yml")" ENV_FILE="$TMPD/env.json" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(fs.readFileSync(process.env.ENV_FILE,"utf8")),prune:false}))' > "$TMPD/old-payload.json"
OLD_PAYLOAD="$(cat "$TMPD/old-payload.json")"

echo "[3/8] Секреты Yandex 360 → mcp.env (600, 1000:1000; значения не печатаются)"
: > "$TMPD/mcp.env"; chmod 600 "$TMPD/mcp.env"
while read -r name tok; do
  [ -n "${name:-}" ] || continue
  case "$name" in
    yandex_disk) k=YANDEX_DISK_TOKEN;; yandex_calendar) k=YANDEX_CALENDAR_TOKEN;;
    yandex_mail) k=YANDEX_MAIL_TOKEN;; yandex_telemost) k=YANDEX_TELEMOST_TOKEN;;
    yandex_admin) k=YANDEX_ADMIN_TOKEN;; *) echo "неизвестный сервис: $name" >&2; exit 1;;
  esac
  [ -n "$tok" ] || { echo "пустой токен для $name" >&2; exit 1; }
  printf '%s=%s\n' "$k" "$tok" >> "$TMPD/mcp.env"
done < "$TOKENS_FILE"
[ "$(wc -l < "$TMPD/mcp.env")" -eq 5 ] || { echo "ожидалось 5 токенов Yandex 360" >&2; exit 1; }
TOKENS_FILE="$TOKENS_FILE" ENV_FILE="$TMPD/env.json" OUT_FILE="$TMPD/new-env.json" node -e '
const fs = require("fs");
const old = JSON.parse(fs.readFileSync(process.env.ENV_FILE, "utf8"));
const env = old.filter((e) => !/^YANDEX_(DISK|CALENDAR|MAIL|TELEMOST|ADMIN)_TOKEN$/.test(e.name));
const map = { yandex_disk: "YANDEX_DISK_TOKEN", yandex_calendar: "YANDEX_CALENDAR_TOKEN", yandex_mail: "YANDEX_MAIL_TOKEN", yandex_telemost: "YANDEX_TELEMOST_TOKEN", yandex_admin: "YANDEX_ADMIN_TOKEN" };
const lines = fs.readFileSync(process.env.TOKENS_FILE, "utf8").split(/\r?\n/).filter(Boolean);
for (const line of lines) {
  const parts = line.trim().split(/\s+/);
  const k = parts[0]; const tok = parts.slice(1).join(" ");
  if (!map[k]) throw new Error("unknown yandex service " + k);
  if (!tok) throw new Error("empty token for " + k);
  env.push({ name: map[k], value: tok });
}
if (lines.length !== 5) throw new Error("expected 5 yandex tokens");
fs.writeFileSync(process.env.OUT_FILE, JSON.stringify(env));
'
ssh_run "$SUDO rm -f /opt/stacks/mcp-proxy/secrets/mcp.env" || true

echo "[4/8] Раскладка config (mcp.json/presets.json) и relay-скрипта"
put_file "$ROOT/infra/mcp-proxy/mcp.json" /opt/stacks/mcp-proxy/config/mcp.json 600 1000:1000
put_file "$ROOT/infra/mcp-proxy/presets.json" /opt/stacks/mcp-proxy/config/presets.json 600 1000:1000
ssh_run "$SUDO mkdir -p /opt/stacks/mcp-proxy/relay"
ssh_run "$SUDO chmod 755 /opt/stacks/mcp-proxy/relay"
put_file "$ROOT/infra/mcp-proxy/perplexity-relay.mjs" /opt/stacks/mcp-proxy/relay/perplexity-relay.mjs 644 0:0
echo "[5/8] PUT стека mcp-proxy (env_file + perplexity-relay)"
STACK_FILE="$(cat "$ROOT/infra/mcp-proxy/docker-compose.yml")" ENV_FILE="$TMPD/new-env.json" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:JSON.parse(fs.readFileSync(process.env.ENV_FILE,"utf8")),prune:false}))' > "$TMPD/new-payload.json"
ROLLBACK_ARMED=1
api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$(cat "$TMPD/new-payload.json")"
case "$API_CODE" in 200|201) ;; *) echo "PUT stack HTTP $API_CODE $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
ok=0
for i in $(seq 1 60); do
  a="$(health_of mcp-proxy)"; b="$(health_of perplexity-relay)"; c="$(health_of mcp-gateway)"
  if [ "$a" = healthy ] && [ "$b" = healthy ] && [ "$c" = healthy ]; then ok=1; break; fi
  sleep 2
done
[ "$ok" = 1 ] || { echo "FAIL: не все healthy (mcp-proxy=$a relay=$b gateway=$c)" >&2; ssh_run "$SUDO docker logs --tail 30 mcp-proxy 2>&1" >&2 || true; ssh_run "$SUDO docker logs --tail 20 perplexity-relay 2>&1" >&2 || true; exit 1; }
echo "healthy: mcp-proxy, perplexity-relay, mcp-gateway"
[ "$(ssh_run "$SUDO docker exec mcp-proxy sh -c 'printenv | grep -c \"^YANDEX_.*_TOKEN=\"' 2>/dev/null" || echo 0)" = "5" ] || { echo "FAIL: в mcp-proxy не 5 YANDEX_*_TOKEN" >&2; exit 1; }
[ "$(ssh_run "$SUDO docker exec mcp-proxy node -e \"fetch('http://127.0.0.1:3050/health/ready').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\" >/dev/null 2>&1 && echo 200 || echo ERR")" = "200" ] || { echo "FAIL: 1MCP health/ready" >&2; exit 1; }
echo "YANDEX_* env: 5; 1MCP health/ready: 200"

echo "[6/8] Перевыпуск токенов 1MCP (новые теги: yandex/perplexity)"
ssh_run "$SUDO systemctl start ioainet-mcp-token-rotate.service"
res="$(ssh_run "systemctl show ioainet-mcp-token-rotate.service -p Result --value" || true)"
[ "$res" = "success" ] || { echo "FAIL: rotate Result=$res" >&2; ssh_run "$SUDO tail -30 /var/log/ioainet-mcp-token-rotate.log" >&2 || true; exit 1; }
for i in $(seq 1 30); do [ "$(health_of mcp-proxy)" = healthy ] && [ "$(health_of dsh)" = healthy ] && break; sleep 2; done
journal "rotate после 4.4: Result=success"
sleep 3
echo "--- mcp-proxy logs (yandex/errors) ---"
ssh_run "$SUDO docker logs --tail 120 mcp-proxy 2>&1 | grep -iE 'yandex|error|warn|fail' | tail -25" || true

echo "[7/8] Проверка: DSH-токен видит 5 Yandex + perplexity; узкий vscode-токен — нет"
ssh_run "$SUDO docker exec -i dsh node -" <<'NODE'
const token = process.env.MCP_PROXY_TOKEN;
const h = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream' };
async function post(body, sid) {
  const hh = { ...h }; if (sid) hh['mcp-session-id'] = sid;
  const r = await fetch('http://mcp-gateway:3050/mcp', { method: 'POST', headers: hh, body: JSON.stringify(body) });
  const t = await r.text(); return { status: r.status, sid: r.headers.get('mcp-session-id'), text: t };
}
function parseSse(t) {
  const lines = t.split('\n').filter((l) => l.startsWith('data:'));
  const arr = lines.length ? lines.map((l) => l.replace(/^data:\s*/, '')) : [t];
  let last = null; for (const a of arr) { try { const j = JSON.parse(a); if (j.result !== undefined || j.error !== undefined) last = j; } catch {} }
  return last;
}
const NEED = ['yandex_disk', 'yandex_calendar', 'yandex_mail', 'yandex_telemost', 'yandex_admin', 'perplexity'];
(async () => {
  const init = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'verify-44', version: '1' } } });
  if (init.status !== 200) throw new Error('init status ' + init.status);
  const sid = init.sid || '';
  for (const need of NEED) {
    const r = await post({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'tool_list', arguments: { server: need } } }, sid);
    const m = parseSse(r.text);
    const txt = m && m.result && m.result.content ? m.result.content[0].text : '';
    const ok = r.status === 200 && new RegExp('"server":\\s*"' + need + '"').test(txt);
    console.log('server_check ' + need + ' status=' + r.status + ' ' + (ok ? 'OK' : 'FAIL ' + r.text.replace(/\\s+/g, ' ').slice(0, 260)));
    if (!ok) throw new Error('server check failed: ' + need);
  }
  console.log('dsh_mcp_servers_ok=6');
})().catch((e) => { console.error('VERIFY FAIL:', e.message); process.exit(1); });
NODE
VSC_TOKEN="$(ssh_run "$SUDO cat /opt/stacks/mcp-proxy/secrets/vscode-ro-token")"
ssh_run "$SUDO docker exec -i -e VSC_CODE_TOKEN='$VSC_TOKEN' mcp-proxy node --input-type=module -" <<'NODE'
const tok = process.env.VSC_CODE_TOKEN || '';
if (!tok) throw new Error('VSC_CODE_TOKEN missing');
const h = { Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream' };
async function post(body, sid) {
  const hh = { ...h }; if (sid) hh['mcp-session-id'] = sid;
  const r = await fetch('http://127.0.0.1:3050/mcp?preset=vscode-ro', { method: 'POST', headers: hh, body: JSON.stringify(body) });
  const t = await r.text(); return { status: r.status, sid: r.headers.get('mcp-session-id'), text: t };
}
(async () => {
  const init = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'verify-44-vsc', version: '1' } } });
  if (init.status !== 200 || !init.sid) throw new Error('vscode init ' + init.status);
  const tl = await post({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'tool_list', arguments: {} } }, init.sid);
  if (tl.status !== 200 || !/"server":\s*"context7"/.test(tl.text)) throw new Error('vscode tool_list lacks context7: ' + tl.text.slice(0, 200));
  for (const srv of ['yandex_disk', 'yandex_mail', 'perplexity']) {
    const r = await post({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'tool_list', arguments: { server: srv } } }, init.sid);
    const bad = new RegExp('"server":\\s*"' + srv + '"').test(r.text) || /disk\.search_items|mail\.search_messages|sensor_ask/.test(r.text);
    console.log('vscode_probe ' + srv + ' status=' + r.status + ' hidden=' + (!bad));
    if (bad) throw new Error('narrow token sees ' + srv);
  }
  console.log('vscode_narrow_ok=1 (no yandex/perplexity)');
})().catch((e) => { console.error('VERIFY FAIL:', e.message); process.exit(1); });
NODE

echo "[8/8] Готово: Yandex 360 (5) + Perplexity relay включены; откат: $BK"
ROLLBACK_ARMED=0
journal "4.4 mcp migrate OK: Yandex 360 5 servers (env tokens) + perplexity-relay; config backup=$BK; tokens re-minted; DSH sees all, vscode-ro narrow OK"
echo "ГОТОВО: 1MCP обновлён; бэкап $BK"
