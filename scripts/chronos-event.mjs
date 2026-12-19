#!/usr/bin/env node
// Chronos MVP-1: append-only журнал событий (JSONL), sanitize, идемпотентность.
// Без ИИ и зависимостей. Файл по умолчанию: /srv/ioainet/volume/chronos/events.jsonl
// Пример:
//   node scripts/chronos-event.mjs --calendar server --source server --title "backup: OK" \
//     --summary "restic: OK" --tags backup,restic --severity info --status done --key backup-20261219
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const args = {};
for (let i = 2; i < process.argv.length; i++) {
  const a = process.argv[i];
  if (a.startsWith('--')) {
    const k = a.slice(2);
    const v = process.argv[i + 1] && !process.argv[i + 1].startsWith('--') ? process.argv[++i] : 'true';
    args[k] = v;
  }
}
const file = args.file || process.env.CHRONOS_FILE || '/srv/ioainet/volume/chronos/events.jsonl';
const calendars = new Set(['dsh', 'vscode', 'server']);
const sources = new Set(['dsh', 'vscode', 'server', 'manual']);
const severities = new Set(['info', 'warn', 'error']);
const statuses = new Set(['open', 'done', 'failed']);
const calendar = args.calendar;
const source = args.source || 'manual';
const title = String(args.title || '').trim();
const summary = String(args.summary || '').trim();
if (!calendars.has(calendar)) { console.error('--calendar: dsh | vscode | server'); process.exit(2); }
if (!sources.has(source)) { console.error('--source: dsh | vscode | server | manual'); process.exit(2); }
if (!title) { console.error('--title обязателен'); process.exit(2); }
if (title.length > 200) { console.error('title > 200'); process.exit(2); }
if (summary.length > 500) { console.error('summary > 500'); process.exit(2); }
const severity = args.severity || 'info';
const status = args.status || 'done';
if (!severities.has(severity)) { console.error('--severity: info | warn | error'); process.exit(2); }
if (!statuses.has(status)) { console.error('--status: open | done | failed'); process.exit(2); }

function sanitize(s) {
  return String(s)
    .replace(/-----BEGIN [A-Z ]+PRIVATE KEY-----[\s\S]*?-----END [A-Z ]+PRIVATE KEY-----/g, '[redacted-key]')
    .replace(/\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b/g, '[redacted-jwt]')
    .replace(/(token|password|passwd|secret|api[_-]?key|authorization)\s*[:=]\s*\S+/gi, '$1=[redacted]')
    .replace(/\b(?:\d{1,3}\.){3}\d{1,3}\b/g, '[ip]')
    .replace(/\b(?:ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})\b/g, '[redacted-token]')
    .trim();
}

const now = new Date();
const id = `chr-${now.toISOString().slice(0, 10).replaceAll('-', '')}-${now.toISOString().slice(11, 19).replaceAll(':', '')}-${crypto.randomBytes(4).toString('hex')}`;
const key = args.key ? sanitize(args.key) : id;
const event = {
  id,
  time: now.toISOString(),
  source,
  calendar,
  title: sanitize(title),
  summary: sanitize(summary),
  link: args.link ? sanitize(args.link) : '',
  tags: String(args.tags || '').split(',').map((t) => sanitize(t)).filter(Boolean).slice(0, 12),
  severity,
  status,
  actor: sanitize(args.actor || source),
  idempotency_key: key,
};

const dir = path.dirname(file);
fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
if (fs.existsSync(file)) {
  const existing = fs.readFileSync(file, 'utf8').split('\n').filter(Boolean);
  for (const line of existing) {
    try { if (JSON.parse(line).idempotency_key === key) { console.log(`duplicate: ${key}`); process.exit(0); } } catch { /* ignore damaged line */ }
  }
}
fs.appendFileSync(file, JSON.stringify(event) + '\n', { encoding: 'utf8', mode: 0o600 });
console.log(JSON.stringify({ id, calendar, title: event.title, file }));
