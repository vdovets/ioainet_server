#!/usr/bin/env node
// Восстанавливает кэш проекций заголовков DSH (session_projcache) для старых
// сессий, у которых нет кэша: заголовок берётся из последнего события
// session/title в журнале сессии. По умолчанию dry-run; запись — с --apply.
// Требует Node 24+: журналы session.v4.jsonl.zstd — multi-frame zstd, а Node 22
// декодирует только первый кадр (получится ложное «нет title»).
// Использование: node scripts/ioainet-dsh-titles-cache-rebuild.mjs <sessionsRoot> <projcacheRoot> [--apply]
import fs from 'node:fs'
import path from 'node:path'
import zlib from 'node:zlib'

const argv = process.argv.slice(2)
if (Number(process.versions.node.split('.')[0]) < 24) {
  console.error(`нужен Node 24+ (сейчас ${process.versions.node}); запускайте через образ DSH`)
  process.exit(2)
}
const apply = argv.includes('--apply')
const positional = argv.filter(a => a !== '--apply')
const [sessionsRoot, cacheRoot] = positional
if (!sessionsRoot || !cacheRoot) {
  console.error('использование: node ioainet-dsh-titles-cache-rebuild.mjs <sessionsRoot> <projcacheRoot> [--apply]')
  process.exit(2)
}
const cacheSessionsDir = path.join(cacheRoot, 'sessions')
if (!fs.existsSync(cacheSessionsDir)) {
  if (!apply) {
    console.error(`нет каталога кэша: ${cacheSessionsDir}`)
    process.exit(1)
  }
  fs.mkdirSync(cacheSessionsDir, { recursive: true, mode: 0o700 })
}

function parseSession(file) {
  const lines = zlib.zstdDecompressSync(fs.readFileSync(file)).toString('utf8').split('\n').filter(Boolean)
  if (lines.length === 0) throw new Error('пустой журнал')
  const header = JSON.parse(lines[0])
  let lastSeq = -1
  let lastTitle = null
  let lastTitleSeq = -1
  let lastUserTime = 0
  let hasUser = false
  for (const line of lines.slice(1)) {
    let ev
    try { ev = JSON.parse(line) } catch { continue }
    if (typeof ev.seq === 'number') lastSeq = ev.seq
    if (ev.type === 'session/title') {
      const title = ev.data?.title
      if (typeof title === 'string' && title.trim()) {
        lastTitle = title
        lastTitleSeq = ev.seq ?? lastTitleSeq
      }
    }
    if (ev.type === 'user/message') {
      const sourceKind = ev.data?.source?.kind
      if (sourceKind === undefined || sourceKind === 'user') {
        hasUser = true
        if (typeof ev.time === 'number') lastUserTime = Math.max(lastUserTime, ev.time)
      }
    }
  }
  return { header, lastSeq, lastTitle, lastTitleSeq, lastUserTime, hasUser }
}

const dirs = fs.readdirSync(sessionsRoot, { withFileTypes: true }).filter(d => d.isDirectory())
const result = { apply, total: 0, written: 0, already: 0, noTitle: 0, seededSkip: 0, sessions: [] }
const now = new Date().toISOString()
for (const proj of dirs) {
  const projectPath = path.join(sessionsRoot, proj.name)
  for (const ent of fs.readdirSync(projectPath, { withFileTypes: true })) {
    if (!ent.isDirectory() || !ent.name.startsWith('session-')) continue
    const file = path.join(projectPath, ent.name, 'session.v4.jsonl.zstd')
    if (!fs.existsSync(file)) continue
    result.total += 1
    let parsed
    try { parsed = parseSession(file) } catch (error) {
      result.sessions.push({ id: ent.name, action: 'error', error: error instanceof Error ? error.message : String(error) })
      continue
    }
    const { header, lastSeq, lastTitle, lastTitleSeq, lastUserTime, hasUser } = parsed
    if (header.isSeeded === true) {
      result.seededSkip += 1
      result.sessions.push({ id: ent.name, action: 'seeded-skip', title: lastTitle })
      continue
    }
    if (!lastTitle || lastSeq < 0) {
      result.noTitle += 1
      result.sessions.push({ id: ent.name, action: 'no-title' })
      continue
    }
    const cachePath = path.join(cacheSessionsDir, `${ent.name}.json`)
    if (fs.existsSync(cachePath)) {
      try {
        const current = JSON.parse(fs.readFileSync(cachePath, 'utf8'))
        const existingTitle = current?.record?.rows?.title
        if (existingTitle && typeof existingTitle.val === 'string' && existingTitle.val.trim()) {
          result.already += 1
          result.sessions.push({ id: ent.name, action: 'already', title: current.record.rows.title.val })
          continue
        }
      } catch (error) {
        result.sessions.push({ id: ent.name, action: 'existing-invalid', error: error instanceof Error ? error.message : String(error) })
        // fall through and replace with a fresh minimal cache
      }
    }
    const identity = {
      formatVersion: header.version ?? 4,
      createdAt: header.createdAt,
      cwd: header.cwd,
      isSeeded: header.isSeeded ?? false,
      inheritedEventCount: 0,
    }
    const record = {
      version: 7,
      record: {
        identity,
        rows: {
          title: { ver: 1, seq: lastSeq, val: lastTitle },
          sessionListMetadata: {
            ver: 1,
            seq: lastSeq,
            val: { blank: !hasUser, lastPromptAt: lastUserTime || header.createdAt },
          },
        },
      },
    }
    const text = `${JSON.stringify(record, null, 2)}\n`
    if (apply) {
      const tmp = `${cachePath}.tmp-${process.pid}`
      fs.writeFileSync(tmp, text, { mode: 0o600 })
      fs.renameSync(tmp, cachePath)
      try { if (process.getuid?.() === 0) fs.chownSync(cachePath, 1000, 1000) } catch {}
    }
    result.written += 1
    result.sessions.push({ id: ent.name, action: apply ? 'written' : 'would-write', title: lastTitle, titleEventSeq: lastTitleSeq, seq: lastSeq })
  }
}
console.log(JSON.stringify(result, null, 2))
