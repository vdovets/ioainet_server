#!/usr/bin/env node
// Проверяет через HTTP RPC DSH, что у всех сессий проекта есть название
// (проекция title). Аргументы: <urlFile> [host] [port] [origin].
const fs = require('node:fs')
const http = require('node:http')
const crypto = require('node:crypto')

const [urlFile, hostArg, portArg, originArg] = process.argv.slice(2)
if (!urlFile) { console.error('использование: node ioainet-dsh-verify-titles.cjs <urlFile> [host] [port] [origin]'); process.exit(2) }
const host = hostArg || '172.19.0.50'
const port = Number(portArg || 3080)
const origin = originArg || 'https://dsh.ioainet.io'
function request(method, p, { cookie, body } = {}) {
  return new Promise((resolve, reject) => {
    const data = body === undefined ? undefined : JSON.stringify(body)
    const headers = { Host: new URL(origin).host, Origin: origin, Referer: `${origin}/` }
    if (cookie) headers.Cookie = cookie
    if (data !== undefined) {
      headers['Content-Type'] = 'application/json'
      headers['Content-Length'] = Buffer.byteLength(data)
    }
    const r = http.request({ hostname: host, port, path: p, method, headers }, (res) => {
      const chunks = []
      res.on('data', d => chunks.push(d))
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks).toString('utf8') }))
    })
    r.on('error', reject)
    if (data !== undefined) r.write(data)
    r.end()
  })
}
(async () => {
  const raw = fs.readFileSync(urlFile, 'utf8').trim()
  const token = new URL(raw).searchParams.get('token')
  if (!token) throw new Error('в launch-ссылке нет token')
  const login = await request('GET', `/?token=${encodeURIComponent(token)}`)
  const cookies = (login.headers['set-cookie'] || []).map(c => c.split(';')[0])
  if (!cookies.length) throw new Error(`login HTTP ${login.status}, cookie не выдан`)
  const body = { type: 'client-request', rpcId: crypto.randomUUID(), method: 'session/list', payload: { args: { _request: {} } } }
  const res = await request('POST', '/api/session/list', { cookie: cookies.join('; '), body })
  if (res.status !== 200) throw new Error(`session/list HTTP ${res.status}`)
  const json = JSON.parse(res.body)
  if (!json.result || json.result.ok !== true) throw new Error(`session/list rpc: ${JSON.stringify(json.result?.error || json).slice(0, 200)}`)
  const items = json.result.value.items || []
  const projectItems = items.filter(x => x.cwd === '/root/ioainet_io' || x.cwd === '/workspace/ioainet_io')
  const untitled = projectItems.filter(x => {
    const title = x.projections?.values?.title
    return !(typeof title === 'string' && title.trim())
  })
  console.log(JSON.stringify({
    projectSessions: projectItems.length,
    titled: projectItems.length - untitled.length,
    untitled: untitled.map(x => x.sessionId),
    titles: Object.fromEntries(projectItems.map(x => [x.sessionId, x.projections?.values?.title ?? null])),
  }))
  if (untitled.length > 0) throw new Error(`без названия: ${untitled.length}`)
})().catch((error) => {
  console.error(error instanceof Error ? error.message : String(error))
  process.exit(1)
})
