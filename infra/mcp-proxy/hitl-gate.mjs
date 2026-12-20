#!/usr/bin/env node
// 4.5: HITL-шлюз для изменяющих MCP-инструментов (второе мнение Perplexity: docs/sessions/2026-12-20-second-opinion-hitl.md).
// Мутирующие инструменты отключены в 1MCP (disabledTools в mcp.json) — прямой вызов невозможен.
// Агент может только создать заявку: hitl_request {server, tool, args} → pending-запись с точными аргументами,
// каноническим JSON и sha256 (server+tool+args+policyHash). Одобрение/отказ — только человек вне MCP-канала:
// на VPS root-скрипт /usr/local/sbin/ioainet-hitl.py (decisions/ смонтирован в шлюз read-only).
// Воркер исполняет ТОЛЬКО одобренную заявку с совпавшим argsHash и policyHash, одним вызовом upstream
// (OAuth-токены шлюза из env), пишет результат в results/<id>.json и audit/audit.log (JSONL, append).
// Запуск: node hitl-gate.mjs --port 8420 --host 0.0.0.0 --data /data/hitl --policy /data/hitl/policy.json
import http from 'node:http'
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const PROTOCOL = '2025-06-18'
const args = process.argv.slice(2)
function arg(name, def) {
  const i = args.indexOf('--' + name)
  return i >= 0 && args[i + 1] !== undefined ? args[i + 1] : def
}
const PORT = Number(arg('port', '8420'))
const HOST = arg('host', '0.0.0.0')
const DATA = arg('data', '/data/hitl')
const POLICY_FILE = arg('policy', path.join(DATA, 'policy.json'))
const QUEUE = path.join(DATA, 'queue')
const DEC = path.join(DATA, 'decisions')
const RES = path.join(DATA, 'results')
const AUDIT = path.join(DATA, 'audit')

const policyRaw = fs.readFileSync(POLICY_FILE, 'utf8')
const policy = JSON.parse(policyRaw)
for (const d of [QUEUE, RES, AUDIT]) fs.mkdirSync(d, { recursive: true })
const TTL = Number(policy.ttlSeconds || 900)
const MAX_PENDING = Number(policy.maxPending || 20)
const ID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

function canonical(v) {
  if (v === null || typeof v !== 'object') return JSON.stringify(v)
  if (Array.isArray(v)) return '[' + v.map(canonical).join(',') + ']'
  return '{' + Object.keys(v).sort().map((k) => JSON.stringify(k) + ':' + canonical(v[k])).join(',') + '}'
}
function sha256(s) {
  return crypto.createHash('sha256').update(s, 'utf8').digest('hex')
}
const policyHash = sha256(canonical(policy))
const tokens = []
for (const up of Object.values(policy.upstreams || {})) {
  const t = up && up.tokenEnv ? process.env[up.tokenEnv] : ''
  if (t) tokens.push(t)
}
function redact(s) {
  let out = String(s)
  for (const t of tokens) if (t && t.length > 8) out = out.split(t).join('***')
  return out
}
let auditSeq = 0
let auditPrev = 'GENESIS'
try {
  for (const l of fs.readFileSync(path.join(AUDIT, 'audit.log'), 'utf8').split('\n').filter(Boolean)) {
    const r = JSON.parse(l)
    if (r && r.hash) { auditSeq = Number(r.seq || auditSeq + 1); auditPrev = r.hash }
  }
} catch {}
function audit(rec) {
  const body = { seq: auditSeq + 1, ts: new Date().toISOString(), prev: auditPrev, ...rec }
  body.hash = sha256(canonical(body))
  auditSeq = body.seq
  auditPrev = body.hash
  const line = JSON.stringify(body)
  try {
    fs.appendFileSync(path.join(AUDIT, 'audit.log'), line + '\n')
  } catch (e) {
    console.error('audit write failed:', e.message)
  }
  console.log('hitl-gate:', line)
}
function writeJsonAtomic(file, obj) {
  const tmp = file + '.tmp-' + process.pid + '-' + Math.random().toString(36).slice(2)
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2))
  fs.renameSync(tmp, file)
}
function readJson(file) {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'))
  } catch {
    return null
  }
}
function textOut(text, isError = false) {
  return { content: [{ type: 'text', text: String(text) }], ...(isError ? { isError: true } : {}) }
}

const TOOLS = [
  {
    name: 'hitl_request',
    description:
      'Создать заявку на одобрение изменяющего MCP-действия (почта/календарь/диск/телемост/админка). НИЧЕГО не исполняет: сохраняет точные аргументы и возвращает id; человек одобряет/отклоняет вне MCP (CLI на VPS).',
    inputSchema: {
      type: 'object',
      properties: {
        server: { type: 'string', description: 'например yandex_mail, yandex_calendar, yandex_disk, yandex_telemost, yandex_admin' },
        tool: { type: 'string', description: 'точное имя изменяющего инструмента, например mail.create_draft' },
        args: { type: 'object', description: 'точные аргументы вызова', additionalProperties: true },
      },
      required: ['server', 'tool'],
      additionalProperties: false,
    },
  },
  {
    name: 'hitl_status',
    description: 'Статус заявки по id: pending/approved/executing/done/failed/denied/cancelled/expired + результат (если есть).',
    inputSchema: { type: 'object', properties: { id: { type: 'string' } }, required: ['id'], additionalProperties: false },
  },
  {
    name: 'hitl_cancel',
    description: 'Отменить свою pending-заявку (если ещё не одобрена/не исполнена).',
    inputSchema: { type: 'object', properties: { id: { type: 'string' } }, required: ['id'], additionalProperties: false },
  },
  {
    name: 'hitl_list',
    description: 'Список pending-заявок (id, server, tool, argsHash, создана/истекает) — без исполнения.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
]

function handleRequest(a, ctx = {}) {
  const srv = a?.server
  const tool = a?.tool
  if (typeof srv !== 'string' || typeof tool !== 'string') return textOut('ОШИБКА: нужны server и tool (строки)', true)
  const up = policy.upstreams?.[srv]
  const mut = policy.mutating?.[srv]
  if (!up || !Array.isArray(mut) || !mut.includes(tool)) {
    return textOut('ОТКАЗ: инструмент не входит в статический mutating-allowlist (только чтение — через 1MCP; изменяющие — из hitl-policy.json)', true)
  }
  const pins = policy.pinnedSchemas?.[srv]
  if (!pins || typeof pins[tool] !== 'string') {
    return textOut('ОТКАЗ: схема инструмента не закреплена (pinnedSchemas) — обновите hitl-policy.json', true)
  }
  const toolArgs = a?.args === undefined ? {} : a.args
  if (toolArgs === null || typeof toolArgs !== 'object' || Array.isArray(toolArgs)) {
    return textOut('ОШИБКА: args должен быть JSON-объектом', true)
  }
  if (JSON.stringify(toolArgs).length > 100000) return textOut('ОШИБКА: args слишком большие', true)
  let pendingCount = 0
  try {
    for (const f of fs.readdirSync(QUEUE).filter((x) => x.endsWith('.json'))) {
      const r = readJson(path.join(QUEUE, f))
      if (r && r.status === 'pending') pendingCount++
    }
  } catch {}
  if (pendingCount >= MAX_PENDING) return textOut('ОТКАЗ: лимит pending-заявок исчерпан (' + MAX_PENDING + ') — дождитесь решения по старым', true)
  const argsHash = sha256(canonical({ server: srv, tool, args: toolArgs, policyHash }))
  const now = Math.floor(Date.now() / 1000)
  const rec = {
    id: crypto.randomUUID(),
    status: 'pending',
    created: new Date().toISOString(),
    expiresAt: now + TTL,
    server: srv,
    tool,
    args: toolArgs,
    argsHash,
    policyHash,
    requester: 'via-1MCP',
    requesterRemote: String(ctx.remote || ''),
    requesterForwarded: String(ctx.forwarded || ''),
    requesterUa: String(ctx.ua || '').slice(0, 200),
    requesterSession: String(ctx.session || '').slice(0, 120),
  }
  writeJsonAtomic(path.join(QUEUE, rec.id + '.json'), rec)
  audit({ event: 'request', id: rec.id, server: srv, tool, argsHash, policyHash, remote: rec.requesterRemote, forwarded: rec.requesterForwarded, ua: rec.requesterUa })
  return textOut(
    `Заявка создана: id=${rec.id}; status=pending; server=${srv}; tool=${tool}; argsHash=${argsHash}. ` +
      'Действие НЕ выполнено. Одобрение/отказ — только человек: на VPS `sudo /usr/local/sbin/ioainet-hitl.py list` и `approve <id>` / `deny <id>`.'
  )
}

function handleStatus(a) {
  const id = a?.id
  if (typeof id !== 'string' || !ID_RE.test(id)) return textOut('ОШИБКА: некорректный id', true)
  const rec = readJson(path.join(QUEUE, id + '.json'))
  if (!rec) return textOut('ОШИБКА: заявка не найдена', true)
  const dec = readJson(path.join(DEC, id + '.json'))
  const res = readJson(path.join(RES, id + '.json'))
  return textOut(JSON.stringify({ id, status: rec.status, server: rec.server, tool: rec.tool, argsHash: rec.argsHash, created: rec.created, expiresAt: rec.expiresAt, decision: dec ? { decision: dec.decision, approver: dec.approver, decidedAt: dec.decidedAt } : null, result: res ? redact(JSON.stringify(res)).slice(0, 16000) : null }))
}

function handleCancel(a) {
  const id = a?.id
  if (typeof id !== 'string' || !ID_RE.test(id)) return textOut('ОШИБКА: некорректный id', true)
  const p = path.join(QUEUE, id + '.json')
  const rec = readJson(p)
  if (!rec) return textOut('ОШИБКА: заявка не найдена', true)
  if (rec.status !== 'pending') return textOut('ОШИБКА: отменить можно только pending (сейчас ' + rec.status + ')', true)
  rec.status = 'cancelled'
  rec.finished = new Date().toISOString()
  writeJsonAtomic(p, rec)
  audit({ event: 'cancelled', id })
  return textOut('Заявка отменена: ' + id)
}

function handleList() {
  let files = []
  try {
    files = fs.readdirSync(QUEUE).filter((f) => f.endsWith('.json'))
  } catch {}
  const out = []
  for (const f of files) {
    const rec = readJson(path.join(QUEUE, f))
    if (rec && rec.status === 'pending') out.push({ id: rec.id, server: rec.server, tool: rec.tool, argsHash: rec.argsHash, created: rec.created, expiresAt: rec.expiresAt })
  }
  return textOut(JSON.stringify(out))
}

function parsePayload(text) {
  if (!text) return null
  const lines = text.split('\n').filter((l) => l.startsWith('data:'))
  const cands = lines.length ? lines.map((l) => l.replace(/^data:\s*/, '')) : [text]
  let last = null
  for (const c of cands) {
    try {
      const p = JSON.parse(c)
      if (p && (p.result !== undefined || p.error !== undefined)) last = p
      else if (!last) last = p
    } catch {}
  }
  return last
}

async function callUpstream(serverName, toolName, toolArgs) {
  const up = policy.upstreams[serverName]
  const token = process.env[up.tokenEnv]
  if (!token) return { error: 'token env missing: ' + up.tokenEnv }
  const url = up.url
  const H = { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: 'OAuth ' + token }
  let sid = null
  const rpc = async (body, limit = 60000) => {
    const c = new AbortController()
    const t = setTimeout(() => c.abort(), limit)
    try {
      const h = { ...H }
      if (sid) h['mcp-session-id'] = sid
      const r = await fetch(url, { method: 'POST', headers: h, body: JSON.stringify(body), signal: c.signal })
      const s = r.headers.get('mcp-session-id')
      if (s) sid = s
      const text = await r.text()
      if (!r.ok) return { _http: r.status, _raw: text.slice(0, 400) }
      return parsePayload(text)
    } catch (e) {
      return { _error: e.name === 'AbortError' ? 'TIMEOUT' : e.cause?.code || e.code || e.message }
    } finally {
      clearTimeout(t)
    }
  }
  const init = await rpc({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: PROTOCOL, capabilities: {}, clientInfo: { name: 'ioainet-hitl-gate', version: '0.1.0' } } })
  if (!init || !init.result) return { error: 'upstream initialize failed', detail: init }
  await rpc({ jsonrpc: '2.0', method: 'notifications/initialized' })
  const res = await rpc({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: toolName, arguments: toolArgs } })
  if (!res) return { error: 'no upstream response' }
  if (res._error || res._http) return { error: 'upstream request failed', detail: res }
  if (res.error) return { error: String(res.error.message || JSON.stringify(res.error)) }
  const result = res.result || {}
  if (result.isError) {
    const t = (result.content || [])[0]
    return { error: redact(t ? t.text : JSON.stringify(result)).slice(0, 4000), toolError: true }
  }
  return { result }
}

function schemaPinOf(tool) {
  return sha256(canonical({ name: tool.name, description: tool.description || '', inputSchema: tool.inputSchema || {} }))
}
async function verifyUpstreamSchema(serverName, toolName) {
  const expected = policy.pinnedSchemas?.[serverName]?.[toolName]
  if (typeof expected !== 'string') return { ok: false, error: 'schema pin missing' }
  const up = policy.upstreams[serverName]
  const token = process.env[up.tokenEnv]
  if (!token) return { ok: false, error: 'token env missing' }
  const H = { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: 'OAuth ' + token }
  let sid = null
  const rpc = async (body) => {
    const c = new AbortController()
    const t = setTimeout(() => c.abort(), 30000)
    try {
      const h = { ...H }
      if (sid) h['mcp-session-id'] = sid
      const r = await fetch(up.url, { method: 'POST', headers: h, body: JSON.stringify(body), signal: c.signal })
      const s = r.headers.get('mcp-session-id')
      if (s) sid = s
      return parsePayload(await r.text())
    } finally { clearTimeout(t) }
  }
  try {
    await rpc({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: PROTOCOL, capabilities: {}, clientInfo: { name: 'hitl-schema-check', version: '0.1.0' } } })
    await rpc({ jsonrpc: '2.0', method: 'notifications/initialized' })
    const res = await rpc({ jsonrpc: '2.0', id: 2, method: 'tools/list', params: {} })
    const tool = (res?.result?.tools || []).find((t) => t.name === toolName)
    if (!tool) return { ok: false, error: 'tool not found upstream' }
    const actual = schemaPinOf(tool)
    if (actual !== expected) return { ok: false, error: 'upstream schema changed', expected, actual }
    return { ok: true }
  } catch (e) {
    return { ok: false, error: 'schema check failed: ' + (e.message || String(e)) }
  }
}

let busy = false
async function tick() {
  if (busy) return
  busy = true
  try {
    let files = []
    try {
      files = fs.readdirSync(QUEUE).filter((f) => f.endsWith('.json'))
    } catch {}
    for (const f of files) {
      const id = f.slice(0, -5)
      if (!ID_RE.test(id)) continue
      const p = path.join(QUEUE, f)
      const rec = readJson(p)
      if (!rec || rec.status !== 'pending') continue
      const dec = readJson(path.join(DEC, id + '.json'))
      const now = Math.floor(Date.now() / 1000)
      if (!dec) {
        if (now > Number(rec.expiresAt || 0)) {
          rec.status = 'expired'
          rec.finished = new Date().toISOString()
          writeJsonAtomic(p, rec)
          audit({ event: 'expired', id })
        }
        continue
      }
      if (dec.decision !== 'approve') {
        rec.status = 'denied'
        rec.finished = new Date().toISOString()
        rec.decision = { approver: dec.approver || 'unknown', decidedAt: dec.decidedAt || null, reason: dec.reason || '' }
        writeJsonAtomic(p, rec)
        audit({ event: 'denied', id, approver: rec.decision.approver, reason: rec.decision.reason })
        continue
      }
      const recHash = sha256(canonical({ server: rec.server, tool: rec.tool, args: rec.args, policyHash: rec.policyHash }))
      if (dec.argsHash !== rec.argsHash || recHash !== rec.argsHash) {
        rec.status = 'failed'
        rec.finished = new Date().toISOString()
        rec.error = 'approval argsHash mismatch'
        writeJsonAtomic(p, rec)
        audit({ event: 'hash_mismatch', id })
        continue
      }
      if (rec.policyHash !== policyHash) {
        rec.status = 'failed'
        rec.finished = new Date().toISOString()
        rec.error = 'policy changed since request'
        writeJsonAtomic(p, rec)
        audit({ event: 'policy_changed', id })
        continue
      }
      const pinCheck = await verifyUpstreamSchema(rec.server, rec.tool)
      if (!pinCheck.ok) {
        rec.status = 'failed'
        rec.finished = new Date().toISOString()
        rec.error = 'schema pin check: ' + pinCheck.error
        writeJsonAtomic(p, rec)
        audit({ event: 'schema_mismatch', id, server: rec.server, tool: rec.tool, error: pinCheck.error })
        continue
      }
      rec.status = 'executing'
      rec.started = new Date().toISOString()
      writeJsonAtomic(p, rec)
      audit({ event: 'executing', id, server: rec.server, tool: rec.tool, approver: dec.approver || 'unknown' })
      const out = await callUpstream(rec.server, rec.tool, rec.args)
      const done = {
        id,
        finished: new Date().toISOString(),
        server: rec.server,
        tool: rec.tool,
        outcome: out.error ? 'error' : 'ok',
        ...out,
      }
      writeJsonAtomic(path.join(RES, id + '.json'), done)
      rec.status = out.error ? 'failed' : 'done'
      rec.finished = done.finished
      writeJsonAtomic(p, rec)
      audit({ event: 'done', id, server: rec.server, tool: rec.tool, outcome: done.outcome })
    }
  } finally {
    busy = false
  }
}
setInterval(() => {
  tick().catch((e) => console.error('tick error:', e.message))
}, 1500)

const server = http.createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    res.writeHead(200, { 'content-type': 'text/plain' })
    res.end('ok\n')
    return
  }
  if ((req.method === 'GET' || req.method === 'DELETE') && String(req.url || '').startsWith('/mcp')) {
    res.writeHead(405, { 'content-type': 'text/plain', allow: 'POST' })
    res.end('method not allowed\n')
    return
  }
  if (req.method !== 'POST' || !String(req.url || '').startsWith('/mcp')) {
    res.writeHead(404)
    res.end()
    return
  }
  let body = ''
  req.on('data', (c) => {
    body += c
    if (body.length > 262144) req.destroy()
  })
  req.on('end', () => {
    let msg
    try {
      msg = JSON.parse(body)
    } catch {
      res.writeHead(400)
      res.end()
      return
    }
    if (msg.id === undefined) {
      res.writeHead(202, { 'mcp-session-id': 'hitl-gate' })
      res.end()
      return
    }
    let reply
    try {
      if (msg.method === 'initialize') {
        reply = {
          jsonrpc: '2.0',
          id: msg.id,
          result: {
            protocolVersion: msg.params?.protocolVersion || PROTOCOL,
            capabilities: { tools: { listChanged: false } },
            serverInfo: { name: 'ioainet-hitl-gate', version: '0.1.0' },
          },
        }
      } else if (msg.method === 'ping') {
        reply = { jsonrpc: '2.0', id: msg.id, result: {} }
      } else if (msg.method === 'tools/list') {
        reply = { jsonrpc: '2.0', id: msg.id, result: { tools: TOOLS } }
      } else if (msg.method === 'tools/call') {
        const name = msg.params?.name
        const a = msg.params?.arguments || {}
        let result
        if (name === 'hitl_request') result = handleRequest(a, { remote: req.socket?.remoteAddress || '', forwarded: req.headers['x-forwarded-for'] || '', ua: req.headers['user-agent'] || '', session: req.headers['mcp-session-id'] || '' })
        else if (name === 'hitl_status') result = handleStatus(a)
        else if (name === 'hitl_cancel') result = handleCancel(a)
        else if (name === 'hitl_list') result = handleList()
        else result = textOut('ОШИБКА: неизвестный инструмент ' + name, true)
        reply = { jsonrpc: '2.0', id: msg.id, result }
      } else {
        reply = { jsonrpc: '2.0', id: msg.id, error: { code: -32601, message: 'Method not found' } }
      }
    } catch (e) {
      reply = { jsonrpc: '2.0', id: msg.id, error: { code: -32603, message: e.message } }
    }
    res.writeHead(200, { 'content-type': 'application/json', 'mcp-session-id': 'hitl-gate' })
    res.end(JSON.stringify(reply))
  })
})
server.listen(PORT, HOST, () => {
  console.log(`hitl-gate: listening ${HOST}:${PORT}; policyHash=${policyHash}; mutating=${Object.values(policy.mutating).reduce((n, a) => n + a.length, 0)}`)
})
