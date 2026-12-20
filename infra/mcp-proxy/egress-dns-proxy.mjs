// 4.5: минимальный DNS-форвардер для mcp-proxy. mcp-proxy убран из egress-сети (нет прямого
// маршрута в интернет), а Docker embedded DNS на internal-сетях не резолвит внешние имена
// (1MCP сам делает dns.lookup для бэкендов до запроса). Этот контейнер — в ctl-сети (172.22.0.10)
// и egress-сети: принимает DNS-запросы (UDP/53) от mcp-proxy и форвардит их публичным резолверам
// (1.1.1.1/8.8.8.8) через egress-сеть. Имена внутренних сервисов (perplexity-relay, mcp-gateway)
// резолвит обычный Docker DNS (127.0.0.11); сюда попадают только внешние имена.
// Запуск: node /app/egress-dns-proxy.mjs --listen-ip 0.0.0.0 --listen-port 53 --upstreams 1.1.1.1:53,8.8.8.8:53
import dgram from 'node:dgram'
import net from 'node:net'

const args = process.argv.slice(2)
function arg(name, def) {
  const i = args.indexOf('--' + name)
  return i >= 0 && args[i + 1] !== undefined ? args[i + 1] : def
}
const LISTEN_IP = arg('listen-ip', '0.0.0.0')
const LISTEN_PORT = Number(arg('listen-port', '53'))
const UPSTREAMS = arg('upstreams', '1.1.1.1:53,8.8.8.8:53')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean)
  .map((s) => {
    const i = s.lastIndexOf(':')
    return { host: s.slice(0, i), port: Number(s.slice(i + 1)) }
  })
const TIMEOUT_MS = Number(arg('timeout-ms', '2500'))

function log(...a) {
  console.log(new Date().toISOString(), 'egress-dns:', ...a)
}
if (UPSTREAMS.length === 0) {
  console.error('egress-dns: --upstreams пуст')
  process.exit(1)
}

function forward(buf, attempt, cb) {
  if (attempt >= UPSTREAMS.length * 2) return cb(null)
  const up = UPSTREAMS[attempt % UPSTREAMS.length]
  const s = dgram.createSocket('udp4')
  let done = false
  const finish = (msg) => {
    if (done) return
    done = true
    clearTimeout(t)
    try {
      s.close()
    } catch {}
    if (msg) cb(msg)
    else forward(buf, attempt + 1, cb)
  }
  const t = setTimeout(() => finish(null), TIMEOUT_MS)
  s.once('message', (msg) => finish(msg))
  s.once('error', () => finish(null))
  s.send(buf, up.port, up.host, (err) => {
    if (err) finish(null)
  })
}

const server = dgram.createSocket('udp4')
server.on('message', (msg, rinfo) => {
  if (msg.length < 12) return
  if (msg.length > 2048) return
  forward(msg, 0, (resp) => {
    if (resp) {
      try {
        server.send(resp, rinfo.port, rinfo.address)
      } catch {}
    }
  })
})
server.on('error', (e) => {
  console.error('egress-dns: server error:', e.message)
  process.exit(1)
})
server.bind(LISTEN_PORT, LISTEN_IP, () => {
  log('listening', LISTEN_IP + ':' + LISTEN_PORT, 'upstreams=' + UPSTREAMS.map((u) => u.host + ':' + u.port).join(','))
})
