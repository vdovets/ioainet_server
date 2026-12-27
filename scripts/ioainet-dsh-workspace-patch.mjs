#!/usr/bin/env node
// Связывает перенесённые сессии ioinet с рабочим пространством /root/ioainet_io
// в хранилище DSH (workspace.json). Запускать только при остановленном DSH.
// Использование: node scripts/ioainet-dsh-workspace-patch.mjs <workspace.json> <sessions/--root-ioainet_io-->
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const [file, sessionRoot] = process.argv.slice(2)
if (!file || !sessionRoot) {
  console.error('использование: node ioainet-dsh-workspace-patch.mjs <workspace.json> <sessions/--root-ioainet_io-->')
  process.exit(2)
}
const state = JSON.parse(fs.readFileSync(file, 'utf8'))
if (!state?.global || !state?.tables?.workspaces) throw new Error('неожиданная структура workspace.json')
if (state.global.pendingMutation) throw new Error('в workspace.json есть pendingMutation — ручное вмешательство запрещено')

const entries = fs.readdirSync(sessionRoot, { withFileTypes: true })
  .filter(e => e.isDirectory() && e.name.startsWith('session-'))
  .map(e => ({
    id: e.name,
    mtime: fs.statSync(path.join(sessionRoot, e.name, 'session.v4.jsonl.zstd')).mtimeMs,
  }))
  .sort((a, b) => b.mtime - a.mtime)
const ids = entries.map(e => e.id)
if (ids.length < 14) throw new Error(`в ${sessionRoot} найдено только ${ids.length} сессий, ожидалось 14`)
for (const id of ids) {
  if (!fs.statSync(path.join(sessionRoot, id, 'session.v4.jsonl.zstd')).isFile()) throw new Error(`нет session.v4.jsonl.zstd у ${id}`)
}

const workspaces = state.tables.workspaces
const TARGET_PATH = '/root/ioainet_io'
let id = Object.keys(workspaces).find(k => workspaces[k].path === TARGET_PATH)
const created = id === undefined
const now = new Date().toISOString()
if (id === undefined) {
  id = crypto.randomUUID()
  workspaces[id] = {
    path: TARGET_PATH,
    title: 'ioainet_io',
    sessionIds: [],
    createdAt: now,
    updatedAt: now,
  }
  state.global.workspaceIds = [id, ...state.global.workspaceIds]
}
const target = workspaces[id]
for (const [key, rec] of Object.entries(workspaces)) {
  if (key === id) continue
  const before = rec.sessionIds?.length ?? 0
  rec.sessionIds = (rec.sessionIds ?? []).filter(s => !ids.includes(s))
  if ((rec.sessionIds?.length ?? 0) !== before) rec.updatedAt = now
}
const existing = target.sessionIds ?? []
target.sessionIds = [...existing.filter(s => !ids.includes(s)), ...ids.filter(s => !existing.includes(s))]
target.updatedAt = now
if (!state.global.workspaceIds.includes(id)) state.global.workspaceIds.push(id)

// Финальная проверка: каждая сессия не более чем в одном workspace, порядок согласован.
const seen = new Set()
for (const rec of Object.values(workspaces)) {
  for (const s of rec.sessionIds ?? []) {
    if (seen.has(s)) throw new Error(`дубликат сессии в workspace: ${s}`)
    seen.add(s)
  }
}
const order = state.global.workspaceIds
if (order.length !== Object.keys(workspaces).length || order.some(k => !workspaces[k])) {
  throw new Error('порядок workspaceIds не согласован с таблицей workspaces')
}
const tmp = `${file}.tmp-${process.pid}`
fs.writeFileSync(tmp, `${JSON.stringify(state, null, 2)}\n`, { mode: 0o600 })
fs.renameSync(tmp, file)
console.log(JSON.stringify({ workspaceId: id, created, sessions: ids.length, path: TARGET_PATH }))
