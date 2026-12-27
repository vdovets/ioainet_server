#!/usr/bin/env node
// Проверки портала core.ioainet.io (как test_portal.py на core.offlinenet.io):
// реестр = меню = карта, page-hash, версии, ссылки, правое меню CRM, секреты.
// Запуск: node scripts/ioainet-portal-test.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { extractPageMeta, pageHash } from './portal-lib.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REG_FILE = path.join(ROOT, 'docs', 'portal', 'registry.json');
const VERSION_FILE = path.join(ROOT, 'docs', 'portal', 'VERSION');
const CLAIMS_FILE = path.join(ROOT, 'docs', 'portal', 'claims.json');
const OUT = process.env.PORTAL_OUT || path.join(ROOT, 'infra', 'portal', 'html');
const posix = path.posix;
const errors = [];
const checks = [];
const ok = (name) => checks.push(name);
const bad = (name, detail) => errors.push(`${name}: ${detail}`);

function readJson(p) { return JSON.parse(fs.readFileSync(p, 'utf8')); }
function walk(dir, base = dir, out = []) {
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name);
    const st = fs.statSync(full);
    if (st.isDirectory()) walk(full, base, out);
    else out.push(path.relative(base, full).split(path.sep).join('/'));
  }
  return out;
}
function expectedCommit() {
  if (process.env.PORTAL_COMMIT) return process.env.PORTAL_COMMIT.trim();
  try {
    return execFileSync('git', ['-c', 'safe.directory=*', '-C', ROOT, 'rev-parse', '--short', 'HEAD'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim() || '—';
  } catch { return '—'; }
}
function relHref(fromSlug, toSlug) {
  return posix.relative(posix.dirname(fromSlug), toSlug) || posix.basename(toSlug);
}

// 1. Реестр и VERSION
const reg = readJson(REG_FILE);
const VERSION = fs.readFileSync(VERSION_FILE, 'utf8').trim();
const COMMIT = expectedCommit();
if (!Array.isArray(reg.groups) || !Array.isArray(reg.pages)) bad('registry', 'нет groups/pages');
else {
  if (reg.groups.length > (reg.roots_budget || 7)) bad('registry', `групп ${reg.groups.length} > бюджета`);
  if (new Set(reg.groups).size !== reg.groups.length) bad('registry', 'повтор группы');
  const slugs = new Set();
  for (const p of reg.pages) {
    for (const k of ['slug', 'title', 'group', 'source', 'checked', 'order']) {
      if (p[k] === undefined || p[k] === '') bad('registry', `у ${p.slug || '?'} нет ${k}`);
    }
    if (!reg.groups.includes(p.group)) bad('registry', `группа ${p.group} не объявлена`);
    if (!/^[a-z0-9][a-z0-9._\/-]*\.html$/.test(p.slug) || p.slug.includes('..')) bad('registry', `плохой slug ${p.slug}`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(p.checked)) bad('registry', `checked не дата: ${p.slug}`);
    if (typeof p.order !== 'number') bad('registry', `order не число: ${p.slug}`);
    if (slugs.has(p.slug)) bad('registry', `дубль slug ${p.slug}`);
    slugs.add(p.slug);
    if (p.source !== '@sitemap' && p.source !== '@external' && !fs.existsSync(path.join(ROOT, p.source))) bad('registry', `нет источника ${p.source} (${p.slug})`);
  }
  ok('registry');
}
const PAGES = reg.pages.slice().sort((a, b) => reg.groups.indexOf(a.group) - reg.groups.indexOf(b.group) || a.order - b.order);
const crmPages = PAGES.filter((p) => p.group === 'CRM');
const externalSlugs = new Set(reg.pages.filter((p) => p.source === '@external').map((p) => p.slug));
const versions = PAGES.filter((p) => p.slug === 'sitemap.html');
if (!versions.length) bad('registry', 'нет страницы sitemap.html');
const tabs = [...new Set(crmPages.map((p) => p.tab || 'Раздел'))];

// 2. Файлы вывода = реестр + versions.html
const outFiles = fs.existsSync(OUT) ? walk(OUT) : [];
const htmlFiles = outFiles.filter((f) => f.endsWith('.html')).sort();
const expectedHtml = [...PAGES.map((p) => p.slug), 'versions.html'].sort();
if (JSON.stringify(htmlFiles) !== JSON.stringify(expectedHtml)) {
  const extra = htmlFiles.filter((f) => !expectedHtml.includes(f));
  const missing = expectedHtml.filter((f) => !htmlFiles.includes(f));
  bad('output', `лишние: [${extra.join(', ')}], нет: [${missing.join(', ')}]`);
} else ok('output: pages = registry + versions.html');

// 3. Каждая страница: page-hash, версия, коммит, footer
const htmlBySlug = new Map();
const hashes = {};
for (const slug of htmlFiles) {
  const text = fs.readFileSync(path.join(OUT, slug), 'utf8');
  htmlBySlug.set(slug, text);
  const meta = extractPageMeta(text);
  if (!meta.hash || !/^[0-9a-f]{8}$/.test(meta.hash)) { bad('page-hash', `${slug}: нет meta page-hash 8 hex`); continue; }
  if (meta.footHash !== meta.hash) bad('page-hash', `${slug}: footer ${meta.footHash} != meta ${meta.hash}`);
  if (!externalSlugs.has(slug) && meta.version !== VERSION) bad('version', `${slug}: версия ${meta.version} != ${VERSION}`);
  if (!/^[0-9a-f]{7,40}$/.test(meta.commit || '') && meta.commit !== '—') bad('commit', `${slug}: странный коммит ${meta.commit}`);
  const re = pageHash(text, { version: meta.version, commit: meta.commit });
  if (re !== meta.hash) bad('page-hash', `${slug}: пересчёт ${re} != ${meta.hash}`);
  if (!/собрано \d{4}-\d{2}-\d{2} \d{2}:\d{2} MSK/.test(text)) bad('footer', `${slug}: нет времени сборки`);
  if (!text.includes('href="' + (slug.includes('/') ? '../' : '') + 'versions.html"') && slug !== 'versions.html') {
    if (!text.includes('versions.html')) bad('footer', `${slug}: нет ссылки на версии`);
  }
  if (/<script\b/i.test(text)) bad('static', `${slug}: найден JS`);
  if (/on(?:click|load|error|change)\s*=/i.test(text)) bad('static', `${slug}: inline-обработчик`);
  hashes[slug] = meta.hash;
}
if (!errors.some((e) => e.startsWith('page-hash') || e.startsWith('version') || e.startsWith('commit'))) ok('page-hash/версия/формат коммита/footer всех страниц');

// 3.1. Хеш не зависит от версии/коммита/времени, но меняется от текста
{
  const slug = 'crm/index.html';
  const sample = htmlBySlug.get(slug) || '';
  const m = extractPageMeta(sample);
  if (sample && m.hash) {
    const base = pageHash(sample, { version: m.version, commit: m.commit });
    const v2 = '9.9.9'; const c2 = 'abcdef1'; const t2 = '2030-01-01 00:00 MSK';
    const altered = sample
      .split('v' + m.version).join('v' + v2)
      .replace('<meta name="build-version" content="' + m.version + '">', '<meta name="build-version" content="' + v2 + '">')
      .split(m.commit).join(c2)
      .split(m.at).join(t2);
    const h2 = pageHash(altered, { version: v2, commit: c2 });
    if (h2 !== base) bad('hash-stability', 'смена версии/коммита/времени изменила хеш');
    const changed = sample.replace('</article>', '<p>изменение текста</p></article>');
    if (changed !== sample && pageHash(changed, { version: m.version, commit: m.commit }) === base) {
      bad('hash-stability', 'изменение текста не изменило хеш');
    }
    if (!errors.some((e) => e.startsWith('hash-stability'))) ok('page-hash независим от версии/коммита/времени и зависит от текста');
  }
}

// 4. Внутренние ссылки и ресурсы
for (const [slug, text] of htmlBySlug) {
  const attrs = [...text.matchAll(/(?:href|src)="([^"]+)"/g)].map((m) => m[1]);
  for (const raw of attrs) {
    if (/^(https?:|mailto:|#|data:|javascript:)/.test(raw)) continue;
    const base = raw.split('#')[0].split('?')[0];
    if (!base) continue;
    if (base.startsWith('/')) { bad('links', `${slug}: абсолютная ссылка ${raw}`); continue; }
    const resolved = posix.normalize(posix.join(posix.dirname(slug), base));
    if (resolved.startsWith('..') || !fs.existsSync(path.join(OUT, resolved))) bad('links', `${slug}: ${raw} -> ${resolved} не найден`);
  }
}
if (!errors.some((e) => e.startsWith('links'))) ok('внутренние ссылки и ресурсы');

// 5. Левое меню = реестр (на каждой странице есть ссылки на все страницы в sidenav)
for (const [slug, text] of htmlBySlug) {
  const m = text.match(/<aside class="sidenav">([\s\S]*?)<\/aside>/);
  if (!m) { bad('nav', `${slug}: нет sidenav`); continue; }
  const nav = m[1];
  for (const p of PAGES) {
    const depth = posix.dirname(slug) === '.' ? 0 : posix.dirname(slug).split('/').length;
    const href = '../'.repeat(depth) + p.slug;
    if (!nav.includes(`href="${href}"`)) bad('nav', `${slug}: в меню нет ${p.slug} (${href})`);
  }
}
if (!errors.some((e) => e.startsWith('nav'))) ok('левое меню = реестр на всех страницах');

// 6. Правое меню CRM
for (const p of crmPages) {
  const text = htmlBySlug.get(p.slug) || '';
  const m = text.match(/<aside class="section-nav"[^>]*>([\s\S]*?)<\/aside>/);
  if (!m) { bad('crm-nav', `${p.slug}: нет правого меню`); continue; }
  const nav = m[1];
  for (const t of tabs) if (!nav.includes(`>${t}</div>`)) bad('crm-nav', `${p.slug}: нет вкладки "${t}"`);
  for (const q of crmPages) {
    if (!nav.includes(`href="${relHref(p.slug, q.slug)}"`)) bad('crm-nav', `${p.slug}: нет подстраницы ${q.slug}`);
  }
}
for (const p of PAGES.filter((x) => x.group !== 'CRM')) {
  const text = htmlBySlug.get(p.slug) || '';
  if (text.includes('class="section-nav"')) bad('crm-nav', `${p.slug}: правое меню CRM у не-CRM страницы`);
}
if (!errors.some((e) => e.startsWith('crm-nav'))) ok('правое меню CRM: вкладки и подстраницы');

// 7. Карта и версии
const sitemap = htmlBySlug.get('sitemap.html') || '';
for (const p of PAGES) if (!sitemap.includes(`href="${p.slug}"`)) bad('sitemap', `нет ${p.slug}`);
if (sitemap && !errors.some((e) => e.startsWith('sitemap'))) ok('sitemap = реестр');
const vhtml = htmlBySlug.get('versions.html') || '';
for (const p of PAGES) {
  if (!vhtml.includes(`href="${p.slug}"`)) bad('versions', `нет ссылки ${p.slug}`);
  if (!vhtml.includes(`>${hashes[p.slug] || '—'}<`)) bad('versions', `нет хеша ${p.slug}`);
}
if (vhtml && !errors.some((e) => e.startsWith('versions'))) ok('versions.html: все страницы и хеши');

// 8. claims.json
if (fs.existsSync(CLAIMS_FILE)) {
  const claims = readJson(CLAIMS_FILE);
  if (claims.version !== VERSION) bad('claims', `версия ${claims.version} != ${VERSION}`);
  const claimPages = claims.pages || {};
  for (const p of PAGES) {
    if (claimPages[p.slug] !== hashes[p.slug]) bad('claims', `${p.slug}: ${claimPages[p.slug]} != ${hashes[p.slug]}`);
  }
  if (Object.keys(claimPages).length !== PAGES.length) bad('claims', `страниц ${Object.keys(claimPages).length} != ${PAGES.length}`);
  if (!errors.some((e) => e.startsWith('claims'))) ok('claims.json совпадает');
} else {
  bad('claims', 'нет docs/portal/claims.json — запустите build --write-claims');
}

// 10. Секреты
const secretPatterns = [
  ['private key', /-----BEGIN [A-Z ]*PRIVATE KEY-----/],
  ['ghp_', /\bghp_[A-Za-z0-9]{20,}/],
  ['github_pat_', /\bgithub_pat_[A-Za-z0-9_]{20,}/],
  ['sk-', /\bsk-[A-Za-z0-9]{20,}/],
  ['AKIA', /\bAKIA[0-9A-Z]{16}\b/],
  ['AIza', /\bAIza[0-9A-Za-z_-]{20,}/],
  ['xoxb-', /\bxox[abprs]-[A-Za-z0-9-]{10,}/],
  ['bearer', /Authorization:\s*Bearer\s+[A-Za-z0-9._-]{10,}/i],
  ['assignment', /(?:password|passwd|secret|token)\s*[:=]\s*["'][^"']{6,}["']/i],
];
for (const [slug, text] of htmlBySlug) {
  for (const [name, re] of secretPatterns) if (re.test(text)) bad('secrets', `${slug}: похоже на секрет (${name})`);
}
if (!errors.some((e) => e.startsWith('secrets'))) ok('секреты не найдены');

// Итог
if (errors.length) {
  console.error(`portal-test: ПРОВАЛ (${errors.length})`);
  for (const e of errors) console.error(' - ' + e);
  process.exit(1);
}
console.log(`portal-test: OK (${checks.length} проверок, ${PAGES.length} страниц, v${VERSION}, коммит ${COMMIT})`);
for (const c of checks) console.log('  ✓ ' + c);
