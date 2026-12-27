#!/usr/bin/env node
// Проверяет через HTTP RPC DSH, что сессии видны: логинится по launch-ссылке
// из var/dsh-login-url.txt и вызывает session/list. Токен не печатается.
// Использование: node scripts/ioainet-dsh-verify-sessions.cjs <rootDir> [expectRoot] [expectWorkspace]
const fs = require('node:fs')
const http = require('node:http')
const crypto = require('node:crypto')
const path = require('node:path')

const root = process.argv[2] || '/srv/ioainet/volume/ioainet_io'
const expectRoot = Number(process.argv[3] || 14)
const expectWorkspace = Number(process.argv[4] || 1)
const urlFile = path.join(root, 'var/dsh-login-url.txt')
const host = '172.19.0.50'
const port = 3080
const origin = 'https://dsh.ioainet.io'
function request(method, p, { cookie, body } = {}) {
  return new Promise((resolve, reject) => {
    const data = body === undefined ? undefined : JSON.stringify(body)
    const headers = { Host: 'dsh.ioainet.io', Origin: origin, Referer: `${origin}/` }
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
  const byCwd = {}
  for (const item of items) byCwd[item.cwd || '(none)'] = (byCwd[item.cwd || '(none)'] || 0) + 1
  const rootCount = byCwd['/root/ioainet_io'] || 0
  const workspaceCount = byCwd['/workspace/ioainet_io'] || 0
  console.log(JSON.stringify({ total: items.length, byCwd, rootCount, workspaceCount }))
  if (items.length < expectRoot + expectWorkspace || rootCount < expectRoot || workspaceCount < expectWorkspace) {
    throw new Error(`не все сессии видны: total=${items.length}, root=${rootCount}, workspace=${workspaceCount}`)
  }
})().catch((error) => {
  console.error(error instanceof Error ? error.message : String(error))
  process.exit(1)
})
