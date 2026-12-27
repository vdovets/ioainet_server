#!/usr/bin/env node
// Сборка портала core.ioainet.io из реестра и исходников.
// Механики как на core.offlinenet.io: единый реестр, меню-дерево, page-hash,
// версии/коммит/хеш, /versions.html, теги portal-v*, без ручных правок HTML.
// Запуск: node scripts/ioainet-portal-build.mjs [--write-claims]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import {
  escapeHtml, pageHash, pageHash as _ph, PAGE_HASH_TOKEN, extractPageMeta,
} from './portal-lib.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REG_FILE = path.join(ROOT, 'docs', 'portal', 'registry.json');
const VERSION_FILE = path.join(ROOT, 'docs', 'portal', 'VERSION');
const CLAIMS_FILE = path.join(ROOT, 'docs', 'portal', 'claims.json');
const OUT = process.env.PORTAL_OUT || path.join(ROOT, 'infra', 'portal', 'html');
const WRITE_CLAIMS = process.argv.includes('--write-claims');
const GITHUB_BASE = 'https://github.com/vdovets/ioainet_server/blob/main/';
const PUBLISH_CRM = process.argv.includes('--publish-crm') || process.env.PUBLISH_CRM === '1';
const CRM_REPO = process.env.CRM_REPO || path.join(ROOT, 'ioainet_io_crm');
const CRM_GITHUB_BASE = 'https://github.com/vdovets/ioainet_io_crm/blob/main/';
const CRM_PORTAL_DIR = path.join(CRM_REPO, 'portal');
const CRM_SNAPSHOT = path.join(CRM_PORTAL_DIR, 'crm');

function fail(msg) { console.error('portal-build: ' + msg); process.exit(1); }
const posix = path.posix;

function readFile(p) { return fs.readFileSync(p, 'utf8'); }

function gitCommit() {
  if (process.env.PORTAL_COMMIT) return process.env.PORTAL_COMMIT.trim();
  try {
    return execFileSync('git', ['-c', 'safe.directory=*', '-C', ROOT, 'rev-parse', '--short', 'HEAD'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim() || '—';
  } catch { return '—'; }
}

const VERSION = readFile(VERSION_FILE).trim();
if (!/^\d+\.\d+\.\d+$/.test(VERSION)) fail(`VERSION не похож на x.y.z: ${VERSION}`);
const COMMIT = gitCommit();
const BUILT_AT = new Intl.DateTimeFormat('sv-SE', {
  timeZone: 'Europe/Moscow', year: 'numeric', month: '2-digit', day: '2-digit',
  hour: '2-digit', minute: '2-digit', hour12: false,
}).format(new Date()).replace(',', '') + ' MSK';

function loadRegistry() {
  let reg;
  try { reg = JSON.parse(readFile(REG_FILE)); } catch (e) { fail('registry.json: ' + e.message); }
  if (!Array.isArray(reg.groups) || !Array.isArray(reg.pages)) fail('registry.json: нет groups/pages');
  if (reg.groups.length > (reg.roots_budget || 7)) fail('registry.json: групп больше бюджета');
  if (new Set(reg.groups).size !== reg.groups.length) fail('registry.json: повтор группы');
  const slugs = new Set();
  for (const p of reg.pages) {
    for (const k of ['slug', 'title', 'group', 'source', 'checked', 'order']) {
      if (p[k] === undefined || p[k] === '') fail(`registry: у строки нет ${k}: ${JSON.stringify(p)}`);
    }
    if (!reg.groups.includes(p.group)) fail(`registry: группа "${p.group}" не объявлена`);
    if (!/^[a-z0-9][a-z0-9._\/-]*\.html$/.test(p.slug) || p.slug.includes('..')) fail(`registry: плохой slug ${p.slug}`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(p.checked)) fail(`registry: checked не дата: ${p.slug}`);
    if (typeof p.order !== 'number') fail(`registry: order не число: ${p.slug}`);
    if (slugs.has(p.slug)) fail(`registry: дубль slug ${p.slug}`);
    slugs.add(p.slug);
    if (p.source !== '@sitemap' && p.source !== '@external') {
      const src = path.join(ROOT, p.source);
      if (!fs.existsSync(src)) fail(`registry: источник не найден ${p.source} (${p.slug})`);
    }
  }
  return reg;
}

const REG = loadRegistry();
const PAGES = REG.pages.slice().sort((a, b) => REG.groups.indexOf(a.group) - REG.groups.indexOf(b.group) || a.order - b.order);
const PAGE_BY_SOURCE = new Map();
for (const p of PAGES) {
  if (p.source !== '@sitemap' && p.source !== '@external') PAGE_BY_SOURCE.set(posix.normalize(p.source), p);
  if (p.source === '@external' && p.slug.startsWith('crm/')) {
    PAGE_BY_SOURCE.set('docs/crm/' + posix.basename(p.slug).replace(/\.html$/, '.md'), p);
  }
}

function relPrefix(slug) {
  const dir = posix.dirname(slug);
  if (dir === '.') return '';
  return '../'.repeat(dir.split('/').length);
}
function relHref(fromSlug, toSlug) {
  return posix.relative(posix.dirname(fromSlug), toSlug) || posix.basename(toSlug);
}

function makeHrefResolver(sourceRel, slug, githubBase = GITHUB_BASE) {
  return (raw) => {
    if (/^(https?:|mailto:|#)/.test(raw)) return raw;
    if (raw.startsWith('diagrams/')) return raw; // схемы лежат рядом со страницей crm/
    const hashIdx = raw.indexOf('#');
    const base = hashIdx >= 0 ? raw.slice(0, hashIdx) : raw;
    const hash = hashIdx >= 0 ? raw.slice(hashIdx) : '';
    if (base.endsWith('.md')) {
      const resolved = posix.normalize(posix.join(posix.dirname(sourceRel), base));
      const target = PAGE_BY_SOURCE.get(resolved);
      if (target) return relHref(slug, target.slug) + hash;
      return githubBase + resolved + hash;
    }
    if (base.endsWith('.html') || base.endsWith('.svg') || base.endsWith('.css') || base.endsWith('.png')) {
      if (base.startsWith('diagrams/')) return base + hash;
      return posix.normalize(posix.join(posix.dirname(slug), base)) + hash;
    }
    return raw;
  };
}

// ---------- markdown ----------
function renderInline(text, href) {
  const codes = [];
  let s = String(text).replace(/`([^`]+)`/g, (_, c) => {
    codes.push(`<code>${escapeHtml(c)}</code>`);
    return `\u0000${codes.length - 1}\u0000`;
  });
  s = escapeHtml(s);
  s = s.replace(/!\[([^\]]*)\]\(([^)\s]+)\)/g, (_, alt, url) =>
    `<img src="${escapeHtml(href(url))}" alt="${escapeHtml(alt)}">`);
  s = s.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, label, url) =>
    `<a href="${escapeHtml(href(url))}">${label}</a>`);
  s = s.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
  s = s.replace(/\u0000(\d+)\u0000/g, (_, n) => codes[Number(n)]);
  return s;
}

function splitRow(line) {
  let t = line.trim();
  if (t.startsWith('|')) t = t.slice(1);
  if (t.endsWith('|')) t = t.slice(0, -1);
  return t.split('|').map((c) => c.trim());
}
const isTableSep = (line) => /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$/.test(line);
const isSpecial = (line) => /^(#{1,6})\s+/.test(line) || /^```/.test(line) || /^>\s?/.test(line) ||
  /^---+$/.test(line.trim()) || /^\s*([-*]|\d+\.)\s+/.test(line) || /^!\[[^\]]*\]\([^)]+\)\s*$/.test(line.trim());

function renderMarkdown(md, { sourceRel, slug, githubBase }) {
  const href = makeHrefResolver(sourceRel, slug, githubBase);
  const lines = String(md).replace(/\r\n/g, '\n').split('\n');
  let i = 0;
  while (i < lines.length && lines[i].trim() === '') i++;
  if (i < lines.length && /^#\s+/.test(lines[i])) lines.splice(i, 1); // h1 дублирует заголовок страницы
  const out = [];
  while (i < lines.length) {
    const line = lines[i];
    if (line.trim() === '') { i++; continue; }
    if (/^```/.test(line)) {
      i++;
      const buf = [];
      while (i < lines.length && !/^```/.test(lines[i])) { buf.push(lines[i]); i++; }
      if (i < lines.length) i++;
      out.push(`<pre><code>${escapeHtml(buf.join('\n'))}</code></pre>`);
      continue;
    }
    const hm = line.match(/^(#{1,6})\s+(.*)$/);
    if (hm) {
      const level = hm[1].length;
      out.push(`<h${level}>${renderInline(hm[2], href)}</h${level}>`);
      i++; continue;
    }
    if (/^---+$/.test(line.trim())) { out.push('<hr>'); i++; continue; }
    if (/^!\[([^\]]*)\]\(([^)\s]+)\)\s*$/.test(line.trim())) {
      const m = line.trim().match(/^!\[([^\]]*)\]\(([^)\s]+)\)\s*$/);
      out.push(`<figure class="figure"><img src="${escapeHtml(href(m[2]))}" alt="${escapeHtml(m[1])}"><figcaption>${escapeHtml(m[1])}</figcaption></figure>`);
      i++; continue;
    }
    if (/^>\s?/.test(line)) {
      const buf = [];
      while (i < lines.length && /^>\s?/.test(lines[i])) { buf.push(lines[i].replace(/^>\s?/, '')); i++; }
      out.push(`<blockquote><p>${renderInline(buf.join(' '), href)}</p></blockquote>`);
      continue;
    }
    if (line.includes('|') && i + 1 < lines.length && isTableSep(lines[i + 1])) {
      const head = splitRow(line);
      i += 2;
      const rows = [];
      while (i < lines.length && lines[i].trim() !== '' && lines[i].includes('|')) { rows.push(splitRow(lines[i])); i++; }
      let t = '<div class="table-wrap"><table><thead><tr>' +
        head.map((h) => `<th scope="col">${renderInline(h, href)}</th>`).join('') + '</tr></thead><tbody>';
      for (const r of rows) {
        t += '<tr>' + head.map((_, k) => `<td>${renderInline(r[k] || '', href)}</td>`).join('') + '</tr>';
      }
      t += '</tbody></table></div>';
      out.push(t); continue;
    }
    if (/^\s*([-*]|\d+\.)\s+/.test(line)) {
      const items = [];
      while (i < lines.length) {
        const l = lines[i];
        if (l.trim() === '') break;
        const m = l.match(/^(\s*)([-*]|\d+\.)\s+(.*)$/);
        if (m) {
          items.push({ indent: m[1].length, ordered: /\d/.test(m[2]), parts: [m[3]] });
          i++; continue;
        }
        if (items.length && /^\s+\S/.test(l)) { items[items.length - 1].parts.push(l.trim()); i++; continue; }
        break;
      }
      let idx = 0;
      const build = (indent) => {
        const tag = items[idx].ordered ? 'ol' : 'ul';
        let html = `<${tag}>`;
        while (idx < items.length && items[idx].indent === indent) {
          const it = items[idx]; idx++;
          let inner = renderInline(it.parts.join(' '), href);
          if (idx < items.length && items[idx].indent > indent) inner += build(items[idx].indent);
          html += `<li>${inner}</li>`;
        }
        return html + `</${tag}>`;
      };
      let html = '';
      while (idx < items.length) html += build(items[idx].indent);
      out.push(html); continue;
    }
    const buf = [];
    while (i < lines.length && lines[i].trim() !== '' && !(buf.length && isSpecial(lines[i]))) {
      buf.push(lines[i].trim()); i++;
    }
    out.push(`<p>${renderInline(buf.join(' '), href)}</p>`);
  }
  return out.join('\n');
}

// ---------- shell and menus ----------
function buildLeftNav(activeSlug, prefix) {
  const parts = ['<aside class="sidenav"><div class="navtitle">навигатор</div>'];
  for (const group of REG.groups) {
    const groupPages = PAGES.filter((p) => p.group === group);
    if (!groupPages.length) continue;
    parts.push(`<details open><summary>${escapeHtml(group)}</summary><ul>`);
    let openFolder = null;
    for (const p of groupPages) {
      const folder = p.folder || '';
      if (folder !== openFolder) {
        if (openFolder) parts.push('</ul></details></li>');
        if (folder) parts.push(`<li><details open><summary>${escapeHtml(folder)}</summary><ul>`);
        openFolder = folder || null;
      }
      const active = p.slug === activeSlug;
      parts.push(`<li${active ? ' class="active"' : ''}><a href="${escapeHtml(prefix + p.slug)}"${active ? ' aria-current="page"' : ''}>${escapeHtml(p.title)}</a></li>`);
    }
    if (openFolder) parts.push('</ul></details></li>');
    parts.push('</ul></details>');
  }
  parts.push('</aside>');
  return parts.join('');
}

function buildSectionNav(activeSlug) {
  const crmPages = PAGES.filter((p) => p.group === 'CRM');
  if (!crmPages.length) return '';
  const tabs = [];
  for (const p of crmPages) {
    const tab = p.tab || 'Раздел';
    let t = tabs.find((x) => x.name === tab);
    if (!t) { t = { name: tab, pages: [] }; tabs.push(t); }
    t.pages.push(p);
  }
  const parts = ['<aside class="section-nav" aria-label="Вкладки раздела CRM"><div class="navtitle">CRM · вкладки</div>'];
  for (const t of tabs) {
    parts.push(`<div class="tab"><div class="tab-title">${escapeHtml(t.name)}</div><ul>`);
    for (const p of t.pages) {
      const active = p.slug === activeSlug;
      parts.push(`<li${active ? ' class="active"' : ''}><a href="${escapeHtml(relHref(activeSlug, p.slug))}"${active ? ' aria-current="page"' : ''}>${escapeHtml(p.title)}</a></li>`);
    }
    parts.push('</ul></div>');
  }
  parts.push('</aside>');
  return parts.join('');
}

function shell(page, body, meta = {}) {
  const prefix = relPrefix(page.slug);
  const title = escapeHtml(page.title);
  const hasRight = page.group === 'CRM';
  const ver = meta.version || VERSION;
  const com = meta.commit || COMMIT;
  const builtAt = meta.builtAt || BUILT_AT;
  const sub = page.slug === 'index.html'
    ? 'внутренняя панель · доступ по списку'
    : [page.title, page.group, page.folder, page.tab && page.tab !== page.folder ? page.tab : '', `проверено ${page.checked}`]
      .filter(Boolean).map(escapeHtml).join(' · ');
  return `<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title} — ioainet core</title>
<link rel="stylesheet" href="${prefix}style.css">
<meta name="build-version" content="${ver}">
<meta name="build-commit" content="${escapeHtml(com)}">
<meta name="page-hash" content="${PAGE_HASH_TOKEN}">
</head>
<body${hasRight ? ' class="with-right"' : ''}>
<div class="wrap">
<div class="shell">
${buildLeftNav(page.slug, prefix)}
<main>
<header><h1><a href="${prefix}index.html">ioainet</a></h1><div class="sub">${sub}</div></header>
<article>
${body}
</article>
<footer>внутренний портал ioainet · доступ по списку · <a href="${prefix}index.html">пульт</a> · <a href="${prefix}sitemap.html">карта</a> · v${ver} · <code>${escapeHtml(com)}</code> · хеш <span id="page-hash">${PAGE_HASH_TOKEN}</span> · собрано ${builtAt} · <a href="${prefix}versions.html">версии</a></footer>
</main>
${hasRight ? buildSectionNav(page.slug) : ''}
</div>
</div>
</body>
</html>
`;
}

function finalize(text, meta) {
  const digest = pageHash(text, meta || { version: VERSION, commit: COMMIT });
  return { html: text.split(PAGE_HASH_TOKEN).join(digest), hash: digest };
}

// ---------- build ----------
function buildSitemapBody() {
  const rows = REG.groups.map((group) => {
    const pages = PAGES.filter((p) => p.group === group);
    if (!pages.length) return '';
    return pages.map((p, idx) => { const src = p.source === '@external' ? 'ioainet_io_crm (снимок)' : p.source; return `<tr>${idx === 0 ? `<td rowspan="${pages.length}"><strong>${escapeHtml(group)}</strong></td>` : ''}` +
      `<td>${escapeHtml(p.folder || '')}</td><td><a href="${escapeHtml(p.slug)}">${escapeHtml(p.title)}</a></td>` +
      `<td><code>${escapeHtml(src)}</code></td><td>${escapeHtml(p.checked)}</td></tr>`; }).join('');
  }).join('');
  return `<p>Карта строится из <code>docs/portal/registry.json</code> — тот же список, что и меню. Страниц: <strong>${PAGES.length}</strong>.</p>` +
    `<div class="table-wrap"><table><thead><tr><th scope="col">Группа</th><th scope="col">Папка / вкладка</th><th scope="col">Страница</th><th scope="col">Источник</th><th scope="col">Проверено</th></tr></thead><tbody>${rows}</tbody></table></div>`;
}

function buildVersionsBody(hashes, externalMeta = {}) {
  const rows = PAGES.map((p) => {
    const m = externalMeta[p.slug];
    const ver = 'v' + (m ? m.version : VERSION);
    const commit = m ? m.commit : COMMIT;
    const src = p.source === '@external' ? 'ioainet_io_crm (снимок)' : p.source;
    return `<tr><td><a href="${escapeHtml(p.slug)}">${escapeHtml(p.title)}</a></td>` +
      `<td>${escapeHtml(ver)}</td><td><code>${escapeHtml(commit)}</code></td>` +
      `<td><code>${hashes[p.slug] || '—'}</code></td><td><code>${escapeHtml(src)}</code></td></tr>`;
  }).join('');
  return `<p>Страницы портала core.ioainet.io: версия · коммит · page-hash (sha256, 8 hex) · источник. ` +
    `Хеш не зависит от версии, коммита и времени сборки; страницы собираются из реестра ` +
    `<code>docs/portal/registry.json</code>. Страниц: <strong>${PAGES.length}</strong>.</p>` +
    `<div class="table-wrap"><table><thead><tr><th scope="col">Страница</th><th scope="col">Версия</th><th scope="col">Коммит</th><th scope="col">Хеш</th><th scope="col">Источник</th></tr></thead><tbody>${rows}</tbody></table></div>` +
    `<p>Версия портала: <strong>v${VERSION}</strong> · коммит <code>${escapeHtml(COMMIT)}</code> · собрано ${BUILT_AT}. ` +
    `Тег версии: <code>portal-v${VERSION}</code>. <a href="sitemap.html">Карта портала</a>.</p>`;
}

function main() {
  // Снимок CRM живёт в CRM-репозитории (portal/crm); в серверном OUT/crm — только копия для выкладки.
  const REPO_HTML = path.join(ROOT, 'infra', 'portal', 'html');
  const external = PAGES.filter((p) => p.source === '@external');
  const hasExternalCrm = external.some((p) => p.slug.startsWith('crm/'));
  if (hasExternalCrm && !fs.existsSync(CRM_REPO)) fail(`не найден CRM-репозиторий: ${CRM_REPO} (нужен соседний ioainet_io_crm)`);
  fs.mkdirSync(OUT, { recursive: true });
  if (fs.existsSync(OUT)) {
    for (const name of fs.readdirSync(OUT)) {
      const full = path.join(OUT, name);
      if (fs.statSync(full).isFile() && /\.(html|svg)$/.test(name)) fs.rmSync(full);
    }
  }
  const outCrm = path.join(OUT, 'crm');
  if (PUBLISH_CRM) {
    if (!fs.existsSync(path.join(CRM_REPO, 'docs', 'crm'))) fail(`нет docs/crm в ${CRM_REPO}`);
    fs.rmSync(CRM_SNAPSHOT, { recursive: true, force: true });
    fs.mkdirSync(CRM_SNAPSHOT, { recursive: true });
    const crmDiag = path.join(CRM_REPO, 'docs', 'crm', 'diagrams');
    if (!fs.existsSync(crmDiag)) fail(`CRM-схемы не найдены: ${crmDiag}`);
    fs.cpSync(crmDiag, path.join(CRM_SNAPSHOT, 'diagrams'), { recursive: true });
    fs.copyFileSync(path.join(ROOT, 'docs', 'portal', 'style.css'), path.join(CRM_PORTAL_DIR, 'style.css'));
  } else if (hasExternalCrm) {
    if (!fs.existsSync(CRM_SNAPSHOT)) fail(`CRM-снимок не найден в CRM-репозитории: ${CRM_SNAPSHOT}`);
    fs.rmSync(outCrm, { recursive: true, force: true });
    fs.cpSync(CRM_SNAPSHOT, outCrm, { recursive: true });
  }
  fs.copyFileSync(path.join(ROOT, 'docs', 'portal', 'style.css'), path.join(OUT, 'style.css'));
  if (PUBLISH_CRM) {
    const crmDiag = path.join(CRM_REPO, 'docs', 'crm', 'diagrams');
    if (!fs.existsSync(crmDiag)) fail(`CRM-схемы не найдены: ${crmDiag}`);
    fs.mkdirSync(path.join(OUT, 'crm', 'diagrams'), { recursive: true });
    fs.cpSync(crmDiag, path.join(OUT, 'crm', 'diagrams'), { recursive: true });
  }

  const hashes = {};
  const crmVerFile = path.join(CRM_REPO, 'docs', 'crm', 'VERSION');
  const crmVer = fs.existsSync(crmVerFile) ? readFile(crmVerFile).trim() : '1.0.1';
  let crmCom = '—';
  let crmBuiltAt = BUILT_AT;
  if (PUBLISH_CRM) {
    try {
      crmCom = execFileSync('git', ['-c', 'safe.directory=*', '-C', CRM_REPO, 'log', '-1', '--format=%h', '--', 'docs'],
        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim() || '—';
      const ct = Number(execFileSync('git', ['-c', 'safe.directory=*', '-C', CRM_REPO, 'log', '-1', '--format=%ct', '--', 'docs'],
        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim());
      if (Number.isFinite(ct) && ct > 0) {
        crmBuiltAt = new Intl.DateTimeFormat('sv-SE', {
          timeZone: 'Europe/Moscow', year: 'numeric', month: '2-digit', day: '2-digit',
          hour: '2-digit', minute: '2-digit', hour12: false,
        }).format(new Date(ct * 1000)).replace(',', '') + ' MSK';
      }
    } catch { crmCom = '—'; }
  }
  const externalMeta = {};
  for (const p of PAGES) {
    if (p.source === '@external') {
      if (PUBLISH_CRM && p.slug.startsWith('crm/')) {
        const mdName = posix.basename(p.slug).replace(/\.html$/, '.md');
        const srcPath = path.join(CRM_REPO, 'docs', 'crm', mdName);
        if (!fs.existsSync(srcPath)) fail(`CRM-источник не найден: ${srcPath}`);
        const raw = readFile(srcPath);
        const crmBody = renderMarkdown(raw, {
          sourceRel: `docs/crm/${mdName}`, slug: p.slug, githubBase: CRM_GITHUB_BASE,
        });
        const meta = { version: crmVer, commit: crmCom, builtAt: crmBuiltAt };
        const html = shell(p, crmBody, meta);
        const { html: finalHtml, hash } = finalize(html, meta);
        const dest = path.join(CRM_SNAPSHOT, p.slug.slice('crm/'.length));
        fs.mkdirSync(path.dirname(dest), { recursive: true });
        fs.writeFileSync(dest, finalHtml);
        hashes[p.slug] = hash;
        externalMeta[p.slug] = extractPageMeta(finalHtml);
        continue;
      }
      const dest = path.join(OUT, p.slug);
      if (!fs.existsSync(dest)) fail(`внешняя страница отсутствует в снимке: ${p.slug} (${path.relative(ROOT, dest)})`);
      const meta = extractPageMeta(readFile(dest));
      if (!meta.hash || !/^[0-9a-f]{8}$/.test(meta.hash)) fail(`внешняя страница без page-hash: ${p.slug}`);
      hashes[p.slug] = meta.hash;
      externalMeta[p.slug] = meta;
      continue;
    }
    let body;
    if (p.source === '@sitemap') {
      body = buildSitemapBody();
    } else {
      const src = path.join(ROOT, p.source);
      const raw = readFile(src);
      body = p.source.endsWith('.md') ? renderMarkdown(raw, { sourceRel: p.source, slug: p.slug }) : raw;
    }
    const html = shell(p, body);
    const { html: finalHtml, hash } = finalize(html);
    const dest = path.join(OUT, p.slug);
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.writeFileSync(dest, finalHtml);
    hashes[p.slug] = hash;
  }

  if (PUBLISH_CRM && hasExternalCrm) {
    fs.rmSync(outCrm, { recursive: true, force: true });
    fs.cpSync(CRM_SNAPSHOT, outCrm, { recursive: true });
  }

  // /versions.html — служебный индекс (в реестр не входит, ссылка из подвала)
  const vpage = { slug: 'versions.html', title: 'Версии и хеши', checked: '2026-12-27' };
  // используем нейтральный shell без правого меню и без ссылки на саму себя
  const vhtml = (() => {
    const body = buildVersionsBody(hashes, externalMeta);
    const prefix = '';
    const sub = `служебная страница · проверено ${vpage.checked}`;
    const t = `<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Версии и хеши — ioainet core</title>
<link rel="stylesheet" href="style.css">
<meta name="build-version" content="${VERSION}">
<meta name="build-commit" content="${escapeHtml(COMMIT)}">
<meta name="page-hash" content="${PAGE_HASH_TOKEN}">
</head>
<body>
<div class="wrap">
<div class="shell">
${buildLeftNav('versions.html', prefix)}
<main>
<header><h1><a href="index.html">ioainet</a></h1><div class="sub">${escapeHtml(sub)}</div></header>
<article>
${body}
</article>
<footer>внутренний портал ioainet · <a href="index.html">пульт</a> · <a href="sitemap.html">карта</a> · v${VERSION} · <code>${escapeHtml(COMMIT)}</code> · хеш <span id="page-hash">${PAGE_HASH_TOKEN}</span> · собрано ${BUILT_AT}</footer>
</main>
</div>
</div>
</body>
</html>
`;
    return finalize(t).html;
  })();
  fs.writeFileSync(path.join(OUT, 'versions.html'), vhtml);

  if (WRITE_CLAIMS) {
    const claims = {
      note: 'Снимок версии, коммита и page-hash страниц портала core.ioainet.io. Обновляется: node scripts/ioainet-portal-build.mjs --write-claims',
      version: VERSION,
      commit: COMMIT,
      pages: hashes,
    };
    fs.writeFileSync(CLAIMS_FILE, JSON.stringify(claims, null, 2) + '\n');
    console.log('claims.json: записан');
  }

  console.log(`portal-build: OK, ${PAGES.length} страниц + versions.html, v${VERSION}, коммит ${COMMIT}, ${BUILT_AT}`);
}

main();
