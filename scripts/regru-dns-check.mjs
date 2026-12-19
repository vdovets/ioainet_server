#!/usr/bin/env node
// Проверка DNS ioainet.io (без ИИ, без зависимостей).
// Использование: node scripts/regru-dns-check.mjs [--json]
// Проверяет: A новых сервисных имён → 212.108.82.12, root/www → 31.31.197.48,
// MX reg.ru, SPF, наличие DMARC, отсутствие A у billed-ping.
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
  'ioainet.io': OLD_IP,
  'www.ioainet.io': OLD_IP,
};
const optionalA = ['counter.ioainet.io', 'desktop.ioainet.io', 'vpn.ioainet.io'];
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
  const ok = got.includes(want);
  rows.push({ host, kind: 'A', ok, got, want, optional: false });
}
for (const host of optionalA) {
  const got = await resolveA(host);
  rows.push({ host, kind: 'A (резерв)', ok: true, got, want: NEW_IP, optional: true, note: 'резерв; пусто — нормально до решения' });
}
const mx = await resolveMx('ioainet.io');
const mxOk = ['mx1.hosting.reg.ru', 'mx2.hosting.reg.ru'].every((h) => mx.some((m) => m.exchange === h));
rows.push({ host: 'ioainet.io', kind: 'MX', ok: mxOk, got: mx.map((m) => `${m.exchange}:${m.priority}`), want: 'mx1:10, mx2:20' });

const spf = (await resolveTxt('ioainet.io')).some((t) => t.startsWith('v=spf1') && t.includes('_spf.hosting.reg.ru'));
rows.push({ host: 'ioainet.io', kind: 'SPF', ok: spf, got: await resolveTxt('ioainet.io'), want: 'v=spf1 ... include:_spf.hosting.reg.ru ~all' });
const dmarc = await resolveTxt('_dmarc.ioainet.io');
rows.push({ host: '_dmarc.ioainet.io', kind: 'DMARC', ok: dmarc.some((t) => t.startsWith('v=DMARC1')), got: dmarc, want: 'v=DMARC1; p=none; rua=mailto:info@ioainet.io; fo=1' });
const billing = await resolveA('billing-ping.ioainet.io');
rows.push({ host: 'billing-ping.ioainet.io', kind: 'A (шум)', ok: billing.length === 0, got: billing, want: 'удалить (не должно быть)' });

const failed = rows.filter((r) => !r.ok && !r.optional);
if (json) {
  console.log(JSON.stringify({ checkedAt: new Date().toISOString(), failed: failed.length, rows }, null, 2));
} else {
  for (const r of rows) {
    const mark = r.ok ? 'OK ' : (r.optional ? '—  ' : 'FAIL');
    console.log(`${mark} ${r.kind.padEnd(9)} ${r.host.padEnd(24)} got=${JSON.stringify(r.got)} want=${r.want}`);
  }
  console.log(`\nПроверено: ${rows.length}; ошибок: ${failed.length}; опциональных резервов: ${optionalA.length}`);
}
process.exitCode = failed.length ? 1 : 0;
