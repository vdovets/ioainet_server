#!/usr/bin/env node
// Проверка относительных Markdown-ссылок и картинок (без ИИ и зависимостей).
// Использование: node scripts/links-check.mjs
import fs from 'node:fs';
import path from 'node:path';

const root = process.cwd();
const files = [];
function walk(dir) {
  for (const name of fs.readdirSync(dir)) {
    if (name === '.git' || name === 'node_modules' || name === 'inbox' || name === 'tmp' || name === 'var') continue;
    const p = path.join(dir, name);
    const st = fs.statSync(p);
    if (st.isDirectory()) walk(p);
    else if (p.endsWith('.md')) files.push(p);
  }
}
walk(root);
let missing = 0;
for (const file of files) {
  const text = fs.readFileSync(file, 'utf8');
  for (const m of text.matchAll(/\]\(([^)\s]+)\)/g)) {
    let target = m[1];
    if (/^(https?:|mailto:|#)/.test(target)) continue;
    target = target.split('#')[0];
    if (!target) continue;
    const dest = path.resolve(path.dirname(file), decodeURIComponent(target));
    const portalRoot = path.join(root, 'infra', 'portal', 'html');
    const portalSource = file.startsWith(path.join(root, 'docs', 'portal', 'pages') + path.sep);
    const portalDest = path.resolve(portalRoot, decodeURIComponent(target));
    if (!fs.existsSync(dest) && !(portalSource && fs.existsSync(portalDest))) {
      console.error(`MISSING ${path.relative(root, file)} -> ${target}`);
      missing++;
    }
  }
}
console.log(`Markdown-файлов: ${files.length}; битых ссылок: ${missing}`);
process.exitCode = missing ? 1 : 0;
