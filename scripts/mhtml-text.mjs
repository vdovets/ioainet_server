#!/usr/bin/env node
// Извлекает читаемый текст из text/html частей .mhtml (0 AI, без зависимостей).
// Запуск: node scripts/mhtml-text.mjs <file.mhtml> [--part N] [--html]
import fs from 'node:fs';

const file = process.argv[2];
const partArg = process.argv.indexOf('--part');
const wantPart = partArg > 0 ? Number(process.argv[partArg + 1]) : null;
const wantHtml = process.argv.includes('--html');
if (!file) { console.error('usage: node scripts/mhtml-text.mjs <file.mhtml> [--part N] [--html]'); process.exit(1); }

const raw = fs.readFileSync(file, 'latin1');
const m = raw.match(/boundary="?([^";\r\n]+)"?/i);
if (!m) { console.error('boundary not found'); process.exit(1); }
const boundary = '--' + m[1];
const segments = raw.split(boundary).slice(1);
const enc = new TextDecoder('utf-8');

function decodeQP(buf) {
  return buf
    .replace(/=\r?\n/g, '')
    .replace(/=([0-9A-Fa-f]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16)));
}
function stripHtml(html) {
  let s = html;
  s = s.replace(/<script[\s\S]*?<\/script>/gi, ' ');
  s = s.replace(/<style[\s\S]*?<\/style>/gi, ' ');
  s = s.replace(/<svg[\s\S]*?<\/svg>/gi, ' ');
  s = s.replace(/<!--[\s\S]*?-->/g, ' ');
  s = s.replace(/<(?:br|\/p|\/div|\/li|\/h[1-6]|\/tr|\/table|\/section|\/article)\b[^>]*>/gi, '\n');
  s = s.replace(/<[^>]+>/g, ' ');
  const named = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', laquo: '«', raquo: '»', mdash: '—', ndash: '–', hellip: '…', rsquo: '’', lsquo: '‘', rdquo: '”', ldquo: '“' };
  s = s.replace(/&([a-zA-Z]+);/g, (x, n) => (n in named ? named[n] : x));
  s = s.replace(/&#x([0-9a-fA-F]+);/g, (_, h) => String.fromCodePoint(parseInt(h, 16)));
  s = s.replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d)));
  s = s.replace(/[ \t\f\v]+/g, ' ').replace(/\n\s*\n+/g, '\n\n').trim();
  return s;
}

let partNo = 0;
for (const seg of segments) {
  if (seg.startsWith('--')) break;
  const idx = seg.indexOf('\r\n\r\n') >= 0 ? seg.indexOf('\r\n\r\n') : seg.indexOf('\n\n');
  if (idx < 0) continue;
  const head = seg.slice(0, idx);
  if (!/Content-Type:\s*text\/html/i.test(head)) continue;
  partNo += 1;
  let body = seg.slice(idx).replace(/^\r?\n\r?\n/, '');
  // убрать завершающий перевод строки перед следующим boundary
  body = body.replace(/\r?\n$/, '');
  if (/Content-Transfer-Encoding:\s*quoted-printable/i.test(head)) body = decodeQP(body);
  else if (/Content-Transfer-Encoding:\s*base64/i.test(head)) body = Buffer.from(body.replace(/\s+/g, ''), 'base64').toString('latin1');
  const html = enc.decode(Buffer.from(body, 'latin1'));
  if (wantPart !== null && wantPart !== partNo) continue;
  const title = (html.match(/<title[^>]*>([\s\S]*?)<\/title>/i) || [])[1] || '';
  console.log(`\n===== HTML part ${partNo} (${html.length} chars) title: ${title.replace(/\s+/g, ' ').trim()} =====`);
  console.log(wantHtml ? html : stripHtml(html));
}
if (partNo === 0) console.error('no text/html parts');
