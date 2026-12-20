// 4.5: минимальный HTTP CONNECT egress-прокси с allowlist доменов для 1MCP (mcp-proxy).
// Зачем: mcp-proxy убран из egress-сети (нет прямого интернета); наружу ходит только через этот прокси
// по точному allowlist имён (--allow), порт 443, с проверкой резолва (запрет RFC1918/loopback/link-local/ULA).
// Запуск: node /app/egress-proxy.mjs --port 3128 --allow mcp.360.yandex.net,mcp.context7.com [--max-conn 64]
// Только CONNECT (TLS-туннель); plain HTTP proxy-запросы → 403. Логи: дата, цель, решение (без секретов/заголовков).
import http from 'node:http'
import net from 'node:net'
import dns from 'node:dns/promises'

const args = process.argv.slice(2)
function arg(name, def) {
  const i = args.indexOf('--' + name)
  return i >= 0 && args[i + 1] !== undefined ? args[i + 1] : def
}
const HOST = arg('host', '0.0.0.0')
const PORT = Number(arg('port', '3128'))
const ALLOW = new Set(
  arg('allow', '')
    .split(',')
    .map((s) => s.trim().toLowerCase().replace(/\.$/, ''))
    .filter(Boolean)
)
const MAX_CONN = Number(arg('max-conn', '64'))
const DIAL_TIMEOUT_MS = Number(arg('dial-timeout-ms', '10000'))

if (ALLOW.size === 0) {
  console.error('egress-proxy: --allow пуст, запуск запрещён')
  process.exit(1)
}

function log(...a) {
  console.log(new Date().toISOString(), 'egress-proxy:', ...a)
}

function isForbiddenIp(ip) {
  if (net.isIP(ip) === 4) {
    const p = ip.split('.').map(Number)
    if (p[0] === 10 || p[0] === 127 || p[0] === 0) return true
    if (p[0] === 172 && p[1] >= 16 && p[1] <= 31) return true
    if (p[0] === 192 && p[1] === 168) return true
    if (p[0] === 169 && p[1] === 254) return true
    if (p[0] === 100 && p[1] >= 64 && p[1] <= 127) return true // CGNAT
    if (p[0] === 198 && (p[1] === 18 || p[1] === 19)) return true
    if (p[0] >= 224) return true // multicast/reserved/broadcast
    return false
  }
  if (net.isIP(ip) === 6) {
    const l = ip.toLowerCase()
    if (l === '::1' || l === '::') return true
    if (l.startsWith('fc') || l.startsWith('fd')) return true // ULA
    if (l.startsWith('fe8') || l.startsWith('fe9') || l.startsWith('fea') || l.startsWith('feb')) return true // link-local
    if (l.startsWith('ff')) return true // multicast
    if (l.startsWith('::ffff:')) return isForbiddenIp(l.slice(7))
    return false
  }
  return true
}

function deny(socket, code, reason, target) {
  log('deny', target, reason)
  try {
    socket.end(`HTTP/1.1 ${code} ${reason}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`)
  } catch {}
  try {
    socket.destroy()
  } catch {}
}

let active = 0

const server = http.createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    res.writeHead(200, { 'content-type': 'text/plain' })
    res.end('ok\n')
    return
  }
  log('deny', 'plain-http', req.method, String(req.url || '').slice(0, 80))
  res.writeHead(403, { 'content-type': 'text/plain' })
  res.end('forbidden: CONNECT only\n')
})

function tryConnect(ip, port) {
  return new Promise((resolve, reject) => {
    const s = net.connect({ host: ip, port })
    const t = setTimeout(() => {
      s.destroy()
      reject(new Error('dial timeout'))
    }, DIAL_TIMEOUT_MS)
    s.once('connect', () => {
      clearTimeout(t)
      s.removeAllListeners('error')
      resolve(s)
    })
    s.once('error', (e) => {
      clearTimeout(t)
      reject(e)
    })
  })
}

server.on('connect', (req, clientSocket, head) => {
  const raw = String(req.url || '')
  const target = raw.slice(0, 120)

  // Только host:port, без IPv6-литералов/странных форм
  if (raw.startsWith('[') || raw.includes('@') || raw.includes('/') || raw.includes(' ') || raw.includes('\t')) {
    return deny(clientSocket, 403, 'Forbidden', target)
  }
  const m = raw.match(/^([^:]+):(\d+)$/)
  if (!m) return deny(clientSocket, 400, 'Bad Request', target)
  const host = m[1].toLowerCase().replace(/\.$/, '')
  const port = Number(m[2])
  if (net.isIP(host)) return deny(clientSocket, 403, 'Forbidden', target)
  if (!ALLOW.has(host)) return deny(clientSocket, 403, 'Forbidden', target)
  if (port !== 443) return deny(clientSocket, 403, 'Forbidden', target)
  if (active >= MAX_CONN) return deny(clientSocket, 503, 'Service Unavailable', target)

  active++
  let released = false
  const release = () => {
    if (!released) {
      released = true
      active--
    }
  }
  clientSocket.once('close', release)

  ;(async () => {
    let addrs
    try {
      addrs = await dns.lookup(host, { all: true, verbatim: true })
    } catch (e) {
      log('dns-fail', host, e.code || e.message)
      return deny(clientSocket, 502, 'Bad Gateway', target)
    }
    const pub = addrs.filter((a) => !isForbiddenIp(a.address))
    if (pub.length === 0) {
      return deny(clientSocket, 403, 'Forbidden', target + ' resolved-to-forbidden-ip')
    }
    let upstream = null
    let lastErr = ''
    for (const a of pub) {
      try {
        upstream = await tryConnect(a.address, port)
        break
      } catch (e) {
        lastErr = e.code || e.message
      }
    }
    if (!upstream) {
      log('dial-fail', host, lastErr)
      return deny(clientSocket, 502, 'Bad Gateway', target)
    }

    upstream.setKeepAlive(true, 30000)
    clientSocket.setKeepAlive(true, 30000)
    log('allow', host + ':' + port, 'ip=' + upstream.remoteAddress, 'active=' + active)
    clientSocket.write('HTTP/1.1 200 Connection Established\r\n\r\n')
    if (head && head.length) upstream.write(head)
    upstream.pipe(clientSocket)
    clientSocket.pipe(upstream)

    const closeBoth = () => {
      try {
        upstream.destroy()
      } catch {}
      try {
        clientSocket.destroy()
      } catch {}
    }
    upstream.on('error', (e) => {
      log('upstream-error', host, e.code || e.message)
      closeBoth()
    })
    clientSocket.on('error', (e) => {
      log('client-error', host, e.code || e.message)
      closeBoth()
    })
  })()
})

server.on('error', (e) => {
  console.error('egress-proxy: server error:', e.message)
  process.exit(1)
})

server.listen(PORT, HOST, () => {
  log('listening', HOST + ':' + PORT, 'allow=' + [...ALLOW].join(','), 'max-conn=' + MAX_CONN)
})
