#!/usr/bin/env node
// Настройка репозитория GitHub через API (описание/топики/labels/защита main).
// Токен: GH_TOKEN/GITHUB_TOKEN или ~/.config/ioainet/github_pat (не печатается).
// Использование: node scripts/github-repo-setup.mjs [--dry-run]
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const owner = process.env.GH_OWNER || 'vdovets';
const repo = process.env.GH_REPO || 'ioainet_server';
const dryRun = process.argv.includes('--dry-run');
const tokenFile = process.env.IOAINET_GH_PAT_FILE || path.join(os.homedir(), '.config', 'ioainet', 'github_pat');
const token = (process.env.GH_TOKEN || process.env.GITHUB_TOKEN || (fs.existsSync(tokenFile) ? fs.readFileSync(tokenFile, 'utf8').trim() : '')).trim();
if (!token) {
  console.error(`Нет GitHub-токена: задай GH_TOKEN/GITHUB_TOKEN или положи в ${tokenFile} (600).`);
  process.exit(1);
}
if (/[\r\n]/.test(token)) { console.error('Токен содержит перевод строки — убери.'); process.exit(1); }

const api = `https://api.github.com/repos/${owner}/${repo}`;
async function call(method, url, body) {
  if (dryRun) {
    console.log(`[dry-run] ${method} ${url}`, body ? JSON.stringify(body) : '');
    return { ok: true, status: 200, data: null };
  }
  const res = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'Content-Type': 'application/json',
      'User-Agent': 'ioainet-repo-setup',
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (!res.ok) console.error(`  ! ${method} ${url} -> ${res.status} ${typeof data === 'string' ? data : (data?.message || '')}`);
  return { ok: res.ok, status: res.status, data };
}

const description = 'Новый инфраструктурный сервер проекта Stratum — готовимся к переезду.';
const topics = ['stratum', 'ioainet', 'infrastructure', 'server', 'docker', 'dsh', 'mcp', 'self-hosted', 'migration', 'homelab'];
const labels = [
  ['infra', '1f6feb', 'Инфраструктура/серверы'],
  ['docs', '0075ca', 'Документация и планы'],
  ['security', 'b60205', 'Безопасность/доступы'],
  ['mcp', '6f42c1', 'MCP/агенты'],
  ['portal', '0e8a16', 'Портал и интерфейсы'],
  ['dns', 'fbca04', 'DNS/домены/reg.ru'],
  ['regru', 'f9d0c4', 'Рег.ру/хостинг'],
  ['second-opinion', '5319e7', 'Второе мнение/анализ'],
  ['blocked', 'd93f0b', 'Ждёт решения/ключа'],
  ['ready', '0e8a16', 'Готово к работе'],
];

console.log(`Репозиторий: ${owner}/${repo}${dryRun ? ' (dry-run)' : ''}`);
let failed = 0;

// 1. Настройки репозитория
{
  const r = await call('PATCH', api, {
    description,
    has_issues: true,
    has_projects: false,
    has_wiki: false,
    has_discussions: false,
    allow_squash_merge: true,
    allow_merge_commit: false,
    allow_rebase_merge: true,
    delete_branch_on_merge: true,
  });
  if (!r.ok) failed++;
  else console.log('repo settings: ok');
}
// 2. Топики
{
  const r = await call('PUT', `${api}/topics`, { names: topics });
  if (!r.ok) failed++;
  else console.log('topics: ok');
}
// 3. Labels (создаём; существующие не считаем ошибкой)
for (const [name, color, desc] of labels) {
  const r = await call('POST', `${api}/labels`, { name, color, description: desc });
  if (!r.ok && r.status !== 422) failed++;
}
if (!dryRun) console.log(`labels: обработано ${labels.length}`);
// 4. Защита main: без force-push/удаления, прямые пуши разрешены
{
  const protection = {
    required_status_checks: null,
    enforce_admins: true,
    required_pull_request_reviews: null,
    restrictions: null,
    required_linear_history: false,
    allow_force_pushes: false,
    allow_deletions: false,
    required_conversation_resolution: false,
    lock_branch: false,
    allow_fork_syncing: false,
  };
  const r = await call('PUT', `${api}/branches/main/protection`, protection);
  if (!r.ok) failed++;
  else console.log('main protection: ok');
}

console.log(failed ? `\nГотово с ошибками: ${failed}. Проверь права PAT (Administration/Contents) и что ветка main существует.` : '\nГотово.');
process.exitCode = failed ? 1 : 0;
