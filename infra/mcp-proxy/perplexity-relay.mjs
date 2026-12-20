#!/usr/bin/env node
// 4.4: relay для Perplexity MCP (ноутбук владельца → reverse SSH туннель → 1MCP).
// Отдаёт 4 стабильных инструмента (sensor_usage/sensor_ask/sensor_tools/sensor_call)
// вместо 34 схем pwm и локально отвечает на initialize/tools/list даже при выключенном
// ноутбуке; tools/call проксирует с таймаутом и понятной ошибкой.
// Запуск: node perplexity-relay.mjs [--port 8410] [--host 0.0.0.0] [--upstream http://172.21.0.1:8410/mcp]

import http from 'node:http'

const PROTOCOL = '2025-06-18'
const DEFAULTS = {
  port: 8410,
  host: '127.0.0.1',
  upstream: 'http://172.21.0.1:8410/mcp',
  timeout: 5000,
  callTimeout: 180000,
}

export function parseArgs(argv) {
  const out = { ...DEFAULTS }
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i]
    if (a === '--help' || a === '-h') out.help = true
    else if (a.startsWith('--')) {
      const key = a.slice(2)
      const value = argv[i + 1]
      if (value === undefined) throw new Error(`missing value for ${a}`)
      out[key] = ['port', 'timeout', 'callTimeout'].includes(key) ? Number(value) : value
      i += 1
    } else throw new Error(`unexpected argument: ${a}`)
  }
  return out
}

export const TOOLS = [
  {
    name: 'sensor_usage',
    description: 'Остаток квоты Perplexity (Pro-поиски, Deep Research, Labs). Звать первым, прежде чем тратить квоту.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    upstream: 'pplx_usage',
  },
  {
    name: 'sensor_ask',
    description: 'Спросить Perplexity: факт, объяснение, сравнение. mode=quick для простых фактов, mode=standard для разбора.',
    inputSchema: {
      type: 'object',
      properties: {
        query: { type: 'string', description: 'вопрос одной-двумя фразами' },
        mode: { type: 'string', enum: ['quick', 'standard'], description: 'quick — факт, standard — разбор' },
      },
      required: ['query'],
      additionalProperties: false,
    },
    upstream: 'pplx_smart_query',
  },
  {
    name: 'sensor_tools',
    description: 'Каталог остальных инструментов сенсора (модели, треды, исследование, коннекторы) — одной строкой «зачем». Зови, когда sensor_ask не хватает.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    upstream: null,
  },
  {
    name: 'sensor_call',
    description: 'Вызвать любой инструмент сенсора по имени из sensor_tools с его аргументами. Так доступно всё, что не попало в короткую схему.',
    inputSchema: {
      type: 'object',
      properties: {
        tool: { type: 'string', description: 'имя инструмента, например pplx_deep_research' },
        arguments: { type: 'object', description: 'аргументы этого инструмента', additionalProperties: true },
      },
      required: ['tool'],
      additionalProperties: false,
    },
    upstream: null,
  },
]

export function oneLine(description) {
  const text = String(description || '').replace(/\s+/g, ' ').trim()
  if (!text) return 'без описания'
  const cut = text.split(/(?<=[.!?])\s/)[0]
  return cut.length > 140 ? cut.slice(0, 137) + '…' : cut
}

export function catalogue(upstreamTools) {
  return upstreamTools
    .filter((tool) => !['pplx_usage', 'pplx_smart_query'].includes(tool.name))
    .map((tool) => `${tool.name} — ${oneLine(tool.description)}`)
    .join('\n')
}

export function makeUpstream({ url, timeout = DEFAULTS.timeout, callTimeout = DEFAULTS.callTimeout }) {
  let session = null

  async function rpc(body, limit = timeout) {
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), limit)
    try {
      const headers = { 'content-type': 'application/json', accept: 'application/json, text/event-stream' }
      if (session) headers['mcp-session-id'] = session
      const res = await fetch(url, { method: 'POST', signal: controller.signal, headers, body: JSON.stringify(body) })
      const header = res.headers.get('mcp-session-id')
      if (header) session = header
      const text = await res.text()
      if ((res.status === 404 || res.status === 410) && session) {
        session = null
        return { ok: false, status: res.status, payload: null, retry: true }
      }
      return { ok: res.ok, status: res.status, payload: parsePayload(text) }
    } catch (err) {
      const code = err.name === 'AbortError' ? 'TIMEOUT' : err.cause?.code || err.code || 'ERROR'
      return { ok: false, status: 0, payload: null, code }
    } finally {
      clearTimeout(timer)
    }
  }

  return {
    timeout,
    callTimeout,
    async ensureSession() {
      if (session) return { ok: true }
      const init = await rpc({
        jsonrpc: '2.0', id: 1, method: 'initialize',
        params: { protocolVersion: PROTOCOL, capabilities: {}, clientInfo: { name: 'ioainet-perplexity-relay', version: '0.1.0' } },
      })
      if (!init.ok) return init
      await rpc({ jsonrpc: '2.0', method: 'notifications/initialized' })
      return { ok: true }
    },
    rpc,
    reset() {
      session = null
    },
  }
}

export function parsePayload(text) {
  if (!text) return null
  const lines = text.split('\n').filter((l) => l.startsWith('data:'))
  const candidates = lines.length ? lines.map((l) => l.replace(/^data:\s*/, '')) : [text]
  let last = null
  for (const candidate of candidates) {
    try {
      const parsed = JSON.parse(candidate)
      if (parsed && (parsed.result !== undefined || parsed.error !== undefined)) last = parsed
      else if (!last) last = parsed
    } catch {
      // ignore malformed line
    }
  }
  return last
}

export function toolList() {
  return { tools: TOOLS.map(({ name, description, inputSchema }) => ({ name, description, inputSchema })) }
}

const refuse = (id, message, code = -32603) => ({ jsonrpc: '2.0', id, error: { code, message } })

export async function handleToolCall(request, upstream) {
  const name = request.params?.name
  const args = request.params?.arguments ?? {}
  const tool = TOOLS.find((t) => t.name === name)
  if (!tool) return refuse(request.id, `unknown tool: ${name}`, -32601)

  const ready = await upstream.ensureSession()
  if (!ready.ok) {
    upstream.reset()
    return refuse(request.id, explainUpstream(ready), -32000)
  }

  if (name === 'sensor_tools') {
    const listed = await upstream.rpc({ jsonrpc: '2.0', id: 2, method: 'tools/list' })
    if (!listed.ok) return refuse(request.id, explainUpstream(listed), -32000)
    return text(request.id, catalogue(listed.payload?.result?.tools ?? []))
  }

  const target = name === 'sensor_call' ? String(args.tool || '') : tool.upstream
  if (!target) return refuse(request.id, 'sensor_call требует поле tool', -32602)

  const forwarded = name === 'sensor_call'
    ? args.arguments ?? {}
    : name === 'sensor_ask'
      ? { query: args.query, intent: args.mode === 'standard' ? 'standard' : 'quick' }
      : {}

  const call = { jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: target, arguments: forwarded } }
  let answer = await upstream.rpc(call, upstream.callTimeout)
  if (!answer.ok && answer.retry) {
    const again = await upstream.ensureSession()
    if (again.ok) answer = await upstream.rpc(call, upstream.callTimeout)
  }
  if (!answer.ok) return refuse(request.id, explainUpstream(answer), -32000)

  const payload = answer.payload
  if (payload?.error) return refuse(request.id, payload.error.message || 'upstream error', payload.error.code ?? -32603)
  const result = payload?.result ?? { content: [] }
  return { jsonrpc: '2.0', id: request.id, result }
}

export function text(id, value) {
  return { jsonrpc: '2.0', id, result: { content: [{ type: 'text', text: value }] } }
}

export function explainUpstream(answer) {
  if (answer.code === 'ECONNREFUSED') return 'ноутбук на связи, но демон Perplexity не запущен (pwm serve-mcp)'
  if (answer.code === 'TIMEOUT') return 'ноутбук не ответил вовремя — вероятно, туннель снят или ноутбук выключен'
  if (answer.code === 'ENOTFOUND' || answer.code === 'EHOSTUNREACH') return 'туннель к ноутбуку не поднят'
  return `сенсор не ответил (HTTP ${answer.status || '—'})`
}

export function createServer(upstream) {
  return http.createServer(async (req, res) => {
    if (req.method !== 'POST') {
      res.writeHead(405, { 'content-type': 'application/json' })
      res.end(JSON.stringify({ error: 'only POST' }))
      return
    }
    const chunks = []
    for await (const chunk of req) chunks.push(chunk)
    let body
    try {
      body = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')
    } catch {
      res.writeHead(400, { 'content-type': 'application/json' })
      res.end(JSON.stringify({ error: 'bad json' }))
      return
    }

    let reply
    if (body.method === 'initialize') {
      reply = {
        jsonrpc: '2.0', id: body.id,
        result: {
          protocolVersion: PROTOCOL,
          capabilities: { tools: {} },
          serverInfo: { name: 'ioainet-perplexity-relay', version: '0.1.0' },
        },
      }
    } else if (body.method === 'notifications/initialized') {
      res.writeHead(202).end()
      return
    } else if (body.method === 'tools/list') {
      reply = { jsonrpc: '2.0', id: body.id, result: toolList() }
    } else if (body.method === 'tools/call') {
      reply = await handleToolCall(body, upstream)
    } else {
      reply = refuse(body.id, `method not allowed: ${body.method}`, -32601)
    }

    const out = JSON.stringify(reply)
    res.writeHead(200, { 'content-type': 'application/json', 'content-length': Buffer.byteLength(out) })
    res.end(out)
  })
}

const invokedDirectly = import.meta.url === `file://${process.argv[1]}`

if (invokedDirectly) {
  const opts = parseArgs(process.argv.slice(2))
  if (opts.help) {
    console.log('usage: node perplexity-relay.mjs [--port 8410] [--host 0.0.0.0] [--upstream http://172.21.0.1:8410/mcp]')
    process.exit(0)
  }
  const upstream = makeUpstream({ url: opts.upstream, timeout: opts.timeout, callTimeout: opts.callTimeout })
  createServer(upstream).listen(opts.port, opts.host, () => {
    console.log(`perplexity relay: http://${opts.host}:${opts.port}/mcp -> ${opts.upstream} (4 tools)`)
  })
}
