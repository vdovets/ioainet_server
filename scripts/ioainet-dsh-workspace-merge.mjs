#!/usr/bin/env node
// Объединяет два workspace ioinet_io в один канонический /workspace/ioainet_io.
// Запускать при ОСТАНОВЛЕННОМ DSH. После образа с симлинком
// /root/ioainet_io -> /workspace/ioainet_io оба cwd canonicalize одинаково.
// Использование: node scripts/ioainet-dsh-workspace-merge.mjs <workspace.json> <sessionsRoot>
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const [file, sessionsRoot] = process.argv.slice(2)
if (!file || !sessionsRoot) {
  console.error('использование: node ioainet-dsh-workspace-merge.mjs <workspace.json> <sessionsRoot>')
  process.exit(2)
}
const state = JSON.parse(fs.readFileSync(file, 'utf8'))
if (!state?.global || !state?.tables?.workspaces) throw new Error('неожиданная структура workspace.json')
if (state.global.pendingMutation) throw new Error('в workspace.json есть pendingMutation — вмешательство запрещено')

const workspaces = state.tables.workspaces
const TARGET = '/workspace/ioainet_io'
const SOURCE = '/root/ioainet_io'
const findId = p => Object.keys(workspaces).find(k => workspaces[k].path === p)
let targetId = findId(TARGET)
const sourceId = findId(SOURCE)
const now = new Date().toISOString()
if (targetId === undefined) {
  targetId = crypto.randomUUID()
  workspaces[targetId] = { path: TARGET, title: 'ioainet_io', sessionIds: [], createdAt: now, updatedAt: now }
  state.global.workspaceIds = [targetId, ...state.global.workspaceIds]
}
const target = workspaces[targetId]
const source = sourceId === undefined ? undefined : workspaces[sourceId]
const ids = [...new Set([...(target.sessionIds ?? []), ...(source?.sessionIds ?? [])])]
if (ids.length < 15) throw new Error(`в workspace ${TARGET} и ${SOURCE} только ${ids.length} сессий, ожидалось не меньше 15`)

// Каждая сессия должна существовать в одном из двух каталогов проекта.
const sessionDirs = [
  path.join(sessionsRoot, '--root-ioainet_io--'),
  path.join(sessionsRoot, '--workspace-ioainet_io--'),
]
for (const id of ids) {
  if (!sessionDirs.some(dir => fs.existsSync(path.join(dir, id, 'session.v4.jsonl.zstd')))) {
    throw new Error(`сессия ${id} не найдена в каталогах проекта`)
  }
}
target.sessionIds = ids
target.updatedAt = now
if (!target.title) target.title = 'ioainet_io'
if (sourceId !== undefined) {
  delete workspaces[sourceId]
  state.global.workspaceIds = state.global.workspaceIds.filter(id => id !== sourceId)
  // на случай, если id сессии встречался в другом workspace — убираем дубль
  for (const [key, rec] of Object.entries(workspaces)) {
    if (key !== targetId) rec.sessionIds = (rec.sessionIds ?? []).filter(s => !ids.includes(s))
  }
}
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
console.log(JSON.stringify({ merged: true, targetId, targetPath: TARGET, sessions: ids.length, removedSource: sourceId !== undefined }))
