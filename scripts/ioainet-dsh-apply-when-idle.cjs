#!/usr/bin/env node
// Ждёт, пока текущая сессия DSH перестанет выполняться (running=false), и применяет
// постоянную часть переезда: scripts/ioainet-dsh-sessions-mount-apply.sh.
// Запускается на хосте через systemd-run (root), чтобы не порвать активный ход DSH.
// Использование: node scripts/ioainet-dsh-apply-when-idle.cjs <sessionId> [rootDir] [maxWaitSec] [applyScriptRel] [statusFileRel]
const fs = require('node:fs')
const http = require('node:http')
const crypto = require('node:crypto')
const { spawnSync } = require('node:child_process')
const path = require('node:path')

const sessionId = process.argv[2]
const root = process.argv[3] || '/srv/ioainet/volume/ioainet_io'
const maxWaitSec = Number(process.argv[4] || 7200)
const applyScriptRel = process.argv[5] || 'scripts/ioainet-dsh-sessions-mount-apply.sh'
const statusFileRel = process.argv[6] || 'var/dsh-mount-apply.status'
if (!sessionId) { console.error('укажите sessionId'); process.exit(2) }
const urlFile = path.join(root, 'var/dsh-login-url.txt')
const applyScript = path.join(root, applyScriptRel)
const statusFile = path.join(root, statusFileRel)
const host = '172.19.0.50'
const port = 3080
const origin = 'https://dsh.ioainet.io'
const started = Date.now()
const stamp = () => new Date().toISOString()
function note(msg) { console.log(`${stamp()} ${msg}`) }
function status(msg) { try { fs.writeFileSync(statusFile, `${stamp()} ${msg}\n`, { mode: 0o600 }) } catch {} }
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
async function login() {
  const raw = fs.readFileSync(urlFile, 'utf8').trim()
  const token = new URL(raw).searchParams.get('token')
  if (!token) throw new Error('в launch-ссылке нет token')
  const res = await request('GET', `/?token=${encodeURIComponent(token)}`)
  const cookies = (res.headers['set-cookie'] || []).map(c => c.split(';')[0])
  if (!cookies.length) throw new Error(`login HTTP ${res.status}, cookie не выдан`)
  return cookies.join('; ')
}
async function isRunning(cookie) {
  const body = { type: 'client-request', rpcId: crypto.randomUUID(), method: 'session/state', payload: { args: { request: { sessionId } } } }
  const res = await request('POST', '/api/session/state', { cookie, body })
  if (res.status !== 200) throw new Error(`state HTTP ${res.status}`)
  const j = JSON.parse(res.body)
  if (!j.result || j.result.ok !== true) throw new Error(`state rpc: ${JSON.stringify(j.result?.error || j).slice(0, 200)}`)
  return j.result.value.running === true
}
(async () => {
  note(`ожидание простоя сессии ${sessionId} (running=false 20с подряд, максимум ${maxWaitSec}с)`)
  let cookie = null
  let idlePolls = 0
  let lastErr = ''
  while ((Date.now() - started) / 1000 < maxWaitSec) {
    try {
      if (!cookie) cookie = await login()
      const running = await isRunning(cookie)
      if (running) {
        idlePolls = 0
      } else {
        idlePolls += 1
        if (idlePolls >= 4) {
          note('сессия простаивает — применяю постоянную конфигурацию DSH')
          const r = spawnSync('bash', [applyScript], { stdio: 'inherit', env: { ...process.env, DSH_SESSION_ID: sessionId } })
          note(`apply завершён с кодом ${r.status === null ? 'null' : r.status}`)
          process.exit(r.status === 0 ? 0 : 1)
        }
      }
    } catch (error) {
      const msg = error instanceof Error ? error.message : String(error)
      if (msg !== lastErr) { note(`ожидание: ${msg}`); lastErr = msg }
      cookie = null
      idlePolls = 0
    }
    await new Promise(r => setTimeout(r, 5000))
  }
  note('таймаут ожидания простоя — apply не запускался')
  status('TIMEOUT: сессия не простаивала, mount-apply не запускался')
  process.exit(1)
})().catch((error) => {
  console.error(error)
  status(`FAIL: ${error instanceof Error ? error.message : String(error)}`)
  process.exit(1)
})
