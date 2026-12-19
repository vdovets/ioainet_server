#!/usr/bin/env node
// Проверка DNS ioainet.io (без ИИ, без зависимостей).
// Использование: node scripts/regru-dns-check.mjs [--json]
// Проверяет: A сервисов → 212.108.82.12, root/www → 31.31.197.48, MX reg.ru,
// SPF, DMARC (fail, пока не добавлен), DKIM (совет: селектор из панели reg.ru),
// billing-ping (оставить по решению владельца; не ошибка), резервы counter/desktop; VPN-имена — в долг.
import dns from 'node:dns/promises';

const NEW_IP = '212.108.82.12';
const OLD_IP = '31.31.197.48';
const expectedA = {
  'agents.ioainet.io': NEW_IP,
  'auth.ioainet.io': NEW_IP,
  'beszel.ioainet.io': NEW_IP,
  'code.ioainet.io': NEW_IP,
  'core.ioainet.io': NEW_IP,
  'git.ioainet.io': NEW_IP,
  'hooks.ioainet.io': NEW_IP,
  'infra.ioainet.io': NEW_IP,
  'logs.ioainet.io': NEW_IP,
  'new-api.ioainet.io': NEW_IP,
  'nginx.ioainet.io': NEW_IP,
  'status.ioainet.io': NEW_IP,
  'school.ioainet.io': NEW_IP,
  'dsh.ioainet.io': NEW_IP,
  'ioainet.io': OLD_IP,
  'www.ioainet.io': OLD_IP,
};
// Резерв: пусто — нормально; если A есть, он должен вести на новый IP.
const optionalA = ['counter.ioainet.io', 'desktop.ioainet.io'];
const dkimSelector = process.env.DKIM_SELECTOR || '';
const json = process.argv.includes('--json');
const rows = [];

async function resolveA(host) {
  try { return await dns.resolve4(host); } catch (e) { return []; }
}
async function resolveTxt(host) {
  try { return (await dns.resolveTxt(host)).map((parts) => parts.join('')); } catch (e) { return []; }
}
async function resolveMx(host) {
  try { return await dns.resolveMx(host); } catch (e) { return []; }
}

for (const [host, want] of Object.entries(expectedA)) {
  const got = await resolveA(host);
  rows.push({ host, kind: 'A', ok: got.includes(want), got, want, optional: false });
}
for (const host of optionalA) {
  const got = await resolveA(host);
  rows.push({ host, kind: 'A (резерв)', ok: true, got, want: NEW_IP, optional: true, note: 'резерв; пусто — нормально до решения/деплоя' });
}
const mx = await resolveMx('ioainet.io');
const mxOk = ['mx1.hosting.reg.ru', 'mx2.hosting.reg.ru'].every((h) => mx.some((m) => m.exchange === h));
rows.push({ host: 'ioainet.io', kind: 'MX', ok: mxOk, got: mx.map((m) => `${m.exchange}:${m.priority}`), want: 'mx1:10, mx2:20' });

const spf = (await resolveTxt('ioainet.io')).some((t) => t.startsWith('v=spf1') && t.includes('_spf.hosting.reg.ru'));
rows.push({ host: 'ioainet.io', kind: 'SPF', ok: spf, got: await resolveTxt('ioainet.io'), want: 'v=spf1 ... include:_spf.hosting.reg.ru ~all' });
async function resolveTxtDoh(host) {
  try {
    const r = await fetch(`https://dns.google/resolve?name=${encodeURIComponent(host)}&type=TXT`);
    const j = await r.json();
    const ans = (j.Answer || []).filter((a) => a.type === 16).map((a) => String(a.data).replace(/^"|"$/g, '').replace(/\\"/g, '"'));
    if (ans.length) return ans;
  } catch (e) { /* fallback below */ }
  return resolveTxt(host);
}
const dmarc = await resolveTxtDoh('_dmarc.ioainet.io');
rows.push({ host: '_dmarc.ioainet.io', kind: 'DMARC', ok: dmarc.some((t) => t.startsWith('v=DMARC1')), got: dmarc, want: 'v=DMARC1; p=none; aspf=r; sp=none; rua=mailto:info@ioainet.io', note: dmarc.some((t) => t.includes('rua=')) ? 'rua есть' : 'rua пока нет (владелец добавляет)' });

// DKIM: имя/селектор выдаёт панель reg.ru; не выдумываем. Проверяем явный селектор или частые варианты.
const candidates = dkimSelector ? [dkimSelector] : ['_domainkey', 'mail', 'default', 'dkim'];
let dkimFound = null;
for (const sel of candidates) {
  const name = sel === '_domainkey' ? `_domainkey.ioainet.io` : `${sel}._domainkey.ioainet.io`;
  const txt = await resolveTxt(name);
  if (txt.some((t) => t.includes('v=DKIM1') || t.includes('k=') || t.includes('p='))) { dkimFound = { name, txt }; break; }
}
rows.push({
  host: 'DKIM',
  kind: `TXT ${dkimFound ? dkimFound.name : candidates.map((c) => c === '_domainkey' ? '_domainkey' : `${c}._domainkey`).join(' | ')}`,
  ok: true,
  got: dkimFound ? dkimFound.txt : [],
  want: 'TXT/CNAME из панели reg.ru (селектор/значение — точные из панели)',
  optional: true,
  note: dkimFound ? 'найдено; проверь соответствие панели' : 'не найдено или неизвестен селектор — задай DKIM_SELECTOR=... или пришли имя из панели',
});

// billing-ping — оставить по решению владельца; это не ошибка и на почту не влияет.
const billing = await resolveA('billing-ping.ioainet.io');
rows.push({ host: 'billing-ping.ioainet.io', kind: 'A (оставить)', ok: true, got: billing, want: '127.0.0.1 (по решению владельца; не ошибка)', optional: true });

const failed = rows.filter((r) => !r.ok && !r.optional);
if (json) {
  console.log(JSON.stringify({ checkedAt: new Date().toISOString(), failed: failed.length, rows }, null, 2));
} else {
  for (const r of rows) {
    const mark = r.ok ? (r.optional ? '—  ' : 'OK ') : 'FAIL';
    console.log(`${mark} ${r.kind.padEnd(10)} ${r.host.padEnd(24)} got=${JSON.stringify(r.got)} want=${r.want}${r.note ? ` | ${r.note}` : ''}`);
  }
  console.log(`\nПроверено: ${rows.length}; ошибок: ${failed.length}; резерв/DKIM/billing — не ошибки.`);
}
process.exitCode = failed.length ? 1 : 0;
