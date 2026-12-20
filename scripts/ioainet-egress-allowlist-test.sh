#!/usr/bin/env bash
# 4.5: проверка 1MCP через DSH-токен после egress-allowlist: все серверы/инструменты видны,
# read-only вызовы проходят через egress-proxy (context7/yandex), внутренние relay-вызовы работают.
# Запуск: bash scripts/ioainet-egress-allowlist-test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
rc=0
ssh_run "$SUDO docker exec -i dsh node" <<'JS' || rc=$?
const base = 'http://mcp-gateway:3050/mcp'
const H = { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: 'Bearer ' + process.env.MCP_PROXY_TOKEN }
let sid = null
async function post(body) {
  const h = { ...H }
  if (sid) h['mcp-session-id'] = sid
  const r = await fetch(base, { method: 'POST', headers: h, body: JSON.stringify(body) })
  sid = r.headers.get('mcp-session-id') || sid
  const t = await r.text()
  const m = t.match(/data: (.*)/)
  if (!m) return { _http: r.status, _raw: t.slice(0, 500) }
  return JSON.parse(m[1])
}
function textOf(res) {
  if (!res || !res.result) return { text: JSON.stringify(res).slice(0, 300), isError: true }
  const c = (res.result.content || [])[0]
  return { text: c ? String(c.text || '') : JSON.stringify(res.result).slice(0, 300), isError: res.result.isError === true }
}
const EXPECTED = ['context7', 'sequential-thinking', 'perplexity', 'yandex_admin', 'yandex_calendar', 'yandex_disk', 'yandex_mail', 'yandex_telemost']
let fail = 0
;(async () => {
  const init = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'egress-test', version: '1' } } })
  if (!init.result) { console.log('FAIL init:', JSON.stringify(init).slice(0, 300)); process.exit(1) }
  await fetch(base, { method: 'POST', headers: { ...H, 'mcp-session-id': sid }, body: JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) })
  const tl = await post({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'tool_list', arguments: { limit: 200 } } })
  const tlText = textOf(tl)
  let list = []
  try { list = JSON.parse(tlText.text).tools || [] } catch { console.log('FAIL tool_list parse:', tlText.text.slice(0, 300)); process.exit(1) }
  const by = {}
  for (const t of list) (by[t.server] = by[t.server] || []).push(t.name)
  for (const s of EXPECTED) {
    if (!by[s] || by[s].length === 0) { console.log('FAIL server ' + s + ': нет инструментов в tool_list'); fail = 1 }
  }
  for (const s of Object.keys(by)) console.log('server ' + s + ': ' + by[s].length + ' tools')
  const probes = [
    ['context7', 'resolve-library-id', { query: 'express', libraryName: 'express' }, 'strict'],
    ['sequential-thinking', 'sequentialthinking', { thought: 'ping', nextThoughtNeeded: false, thoughtNumber: 1, totalThoughts: 1 }, 'strict'],
    ['perplexity', 'sensor_usage', {}, 'warn'],
    ['yandex_calendar', 'calendar.list_calendars', {}, 'strict'],
    ['yandex_disk', 'disk.search_items', { query: 'a', limit: 1 }, 'warn'],
    ['yandex_mail', 'mail.list_labels', {}, 'strict'],
    ['yandex_admin', 'admin.list_organizations', { limit: 1 }, 'warn'],
    ['yandex_telemost', 'telemost.get_current_user', {}, 'strict'],
  ]
  for (const [server, toolName, args, mode] of probes) {
    const res = await post({ jsonrpc: '2.0', id: 10, method: 'tools/call', params: { name: 'tool_invoke', arguments: { server, toolName, args } } })
    const { text, isError } = textOf(res)
    const netLike = /ENOTFOUND|ECONNREFUSED|ECONNRESET|ETIMEDOUT|EHOSTUNREACH|ENETUNREACH|EAI_AGAIN|proxy|CONNECT|502|Bad Gateway|socket hang up/i.test(text)
    const status = isError ? (mode === 'warn' && !netLike ? 'WARN(tool-error)' : 'FAIL') : 'OK'
    console.log(status + ' ' + server + '/' + toolName + ': ' + text.replace(/\s+/g, ' ').slice(0, 140))
    if (status === 'FAIL') fail = 1
  }
  process.exit(fail)
})().catch((e) => { console.log('FAIL transport:', e.code || e.message); process.exit(1) })
JS
if [ "$rc" != "0" ]; then echo "FAIL: проверка 1MCP через egress-allowlist (rc=$rc)" >&2; exit 1; fi
echo "OK: все 8 MCP-серверов видны, read-only вызовы прошли через egress-allowlist"
journal() { mkdir -p "$ROOT/var"; printf '%s 45-egress-allowlist-test: ok (8 servers via 1MCP; read-only invokes through egress-proxy; relay internal)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/var/ops-journal.log" || true; }
journal
