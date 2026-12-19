#!/usr/bin/env node
// Генератор docs/architecture-ioainet.svg — целевая схема ioainet (решения 19.12.2026, обновлено).
// Запуск: node scripts/render-ioainet-architecture.mjs [out.svg]
import { writeFileSync } from 'node:fs';

const out = process.argv[2] || new URL('../docs/architecture-ioainet.svg', import.meta.url).pathname;
const W = 1900, H = 1500;
const C = {
  ink: '#1f2937', muted: '#475569', line: '#94a3b8', soft: '#f8fafc',
  ext: '#eef2f7', edge: '#fdf1e0', proxy: '#eaf3ea', host: '#f7f5ef',
  backup: '#fdeeea', ctrl: '#e9f1fb', data: '#eef7f6', warn: '#fff4f4',
  white: '#ffffff', warnLine: '#d6a3a3',
};
const parts = [];
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function rect(x, y, w, h, { fill = C.white, stroke = C.line, rx = 8, sw = 1.2, dash = '' } = {}) {
  parts.push(`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${rx}" fill="${fill}" stroke="${stroke}" stroke-width="${sw}"${dash ? ` stroke-dasharray="${dash}"` : ''}/>`);
}
function text(x, y, lines, { size = 9.6, weight = 'normal', fill = C.ink, anchor = 'start' } = {}) {
  const ls = Array.isArray(lines) ? lines : [lines];
  ls.forEach((s, i) => {
    parts.push(`<text x="${x}" y="${y + i * (size + 3.4)}" font-size="${size}" font-weight="${weight}" fill="${fill}" text-anchor="${anchor}">${esc(s)}</text>`);
  });
}
function band(x, y, w, h, title) {
  rect(x, y, w, h, { fill: 'none', stroke: '#cbd5e1', rx: 12, sw: 1.2, dash: '6 5' });
  text(x + 12, y + 18, title, { size: 11, weight: 'bold', fill: C.muted });
}
function box(x, y, w, h, title, lines, { fill = C.white, stroke = C.line, size = 9.0 } = {}) {
  rect(x, y, w, h, { fill, stroke });
  text(x + 9, y + 16, title, { size: 11, weight: 'bold' });
  if (lines && lines.length) text(x + 9, y + 31, lines, { size });
}
function edge(points, label, { labelX, labelY, dash = '' } = {}) {
  const d = points.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p[0]} ${p[1]}`).join(' ');
  parts.push(`<path d="${d}" fill="none" stroke="#475569" stroke-width="1.6"${dash ? ` stroke-dasharray="${dash}"` : ''} marker-end="url(#arrow)"/>`);
  if (label) parts.push(`<text x="${labelX ?? (points[0][0] + points[points.length - 1][0]) / 2}" y="${labelY ?? (points[0][1] + points[points.length - 1][1]) / 2 - 5}" font-size="10" fill="#475569" text-anchor="middle" style="paint-order:stroke;stroke:#f7f6f2;stroke-width:4px">${esc(label)}</text>`);
}

parts.push(`<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" font-family="'DejaVu Sans',Arial,sans-serif">
<defs>
  <marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#475569"/></marker>
</defs>
<rect x="0" y="0" width="${W}" height="${H}" fill="#f7f6f2"/>
<text x="40" y="38" font-size="22" font-weight="bold" fill="${C.ink}">ioainet — целевая карта инфраструктуры (решения 19.12.2026, обновлено)</text>
<text x="40" y="59" font-size="12" fill="${C.muted}">212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe · ioainet.io · vdovets/ioainet_server · без Plane и BTC · Яндекс 360 MCP · тоннель как offlinenet · портал-первым (Portainer)</text>`);

// ── Внешний мир ─────────────────────────────────────────────────────────────
band(40, 72, 580, 190, 'ВНЕШНИЙ МИР');
box(55, 96, 250, 50, 'Владелец (ноутбук/телефон)', ['тоннель как offlinenet; SSH пока публично', 'ключ — файл (на др. машине — свой ключ)'], { fill: C.ext, size: 8.6 });
box(320, 96, 285, 50, 'Telegram: @ioainet_tg_bot', ['новый бот; tgbridge — позже (не на старте)'], { fill: C.ext, size: 8.8 });
box(55, 156, 250, 50, 'Посетители', ['school.ioainet.io · spiral.* (домен уточнить)', 'ioainet.tech пока не нужен'], { fill: C.ext, size: 8.6 });
box(320, 156, 285, 50, 'Яндекс 360 (SaaS)', ['Календарь, Почта, Диск, Телемост, Админ', 'полная аналогия с offlinenet'], { fill: C.ext, size: 8.6 });
box(55, 216, 250, 38, 'GitHub: vdovets/ioainet_server', ['репо, PR/CI, релизы; ключ будет дан'], { fill: C.ext, size: 8.4 });
box(320, 216, 285, 38, 'DNS reg.ru', ['зоны ioainet.*; сайты на хостинге reg.ru'], { fill: C.ext, size: 8.4 });

// ── Периметр ────────────────────────────────────────────────────────────────
band(640, 72, 590, 190, 'ПЕРИМЕТР: ПУБЛИЧНО ТОЛЬКО ЯВНО ПУБЛИЧНОЕ');
box(655, 96, 560, 64, 'ТОННЕЛЬ — SSH-reverse «как offlinenet» (bridge.bat + автозагрузка)', [
  'вся админ-плоскость: core, agents, status, logs, nginx admin, Portainer; без x-ui и порта 8443',
  'bridge.bat «комбайн»: -All/-Sensor/-Tunnel/-Status/-InstallTask/-Stop/-RemoveTask; задача Планировщика',
], { fill: C.edge, size: 8.7 });
box(655, 172, 270, 80, 'NPM :80/:443 (публично)', [
  'публично: school.ioainet.io, spiral.* (если решим);',
  'админ-хосты — Access List «Tunnel only»;',
  'всё остальное — 404/закрыто; TLS LE;',
  'админка NPM :81 — только 127.0.0.1/тоннель;',
  'сайты ioainet.* — на хостинге reg.ru',
], { fill: C.edge, size: 8.5 });
box(940, 172, 275, 80, 'SSH 22/2222 (пока публично)', [
  'только ключ, без пароля; fail2ban;',
  'порт/пользователь/ключ — уточнить позже;',
  'закроем позже: IP-allowlist/WireGuard/тоннель;',
  'проверять sshd -T, а не только sshd_config',
], { fill: C.edge, size: 8.5 });

// ── Внешние сервисы (исходящие) ─────────────────────────────────────────────
band(1250, 72, 620, 190, 'ИСХОДЯЩИЕ: ВНЕШНИЕ СЕРВИСЫ');
text(1264, 108, [
  'Telegram API → @ioainet_tg_bot (tgbridge позже, алерты/отчёты)',
  'Яндекс 360 MCP/API → Календарь, Почта, Диск, Телемост, Админ',
  'Яндекс Диск → своя папка ioainet-backups (свой пароль restic)',
  'SMTP @stratum.is → ioainet_alert@stratum.is (свои папки)',
  'GitHub → vdovets/ioainet_server; Let\u2019s Encrypt',
  'Реестры образов, apt, Trivy DB; API моделей (свои ключи)',
], { size: 9.3 });

// ── Хост ────────────────────────────────────────────────────────────────────
rect(40, 275, 1190, 1015, { fill: C.host, stroke: '#94a3b8', rx: 14, sw: 1.6 });
text(55, 296, 'ХОСТ ioainet · 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe · Ubuntu LTS · Docker (live-restore) · 172.21.0.0/16 (proxy_net 172.21.0.0/24)', { size: 11.5, weight: 'bold' });
text(55, 312, 'Снаружи: 80/443 (NPM) + 2222 (SSH, пока публично, только ключ) + порты тоннеля; Docker-publish на 0.0.0.0 ЗАПРЕЩЁН; ufw + security group + DOCKER-USER', { size: 9.1, fill: C.muted });

// proxy_net
rect(55, 322, 1160, 495, { fill: C.proxy, stroke: '#86a789', rx: 10, sw: 1.3 });
text(68, 341, 'proxy_net — 172.21.0.0/24 (Docker external) · сервисы не публикуют порты на хост · админ-доступ только через тоннель (SSH пока публично)', { size: 10.8, weight: 'bold', fill: '#22543d' });
const GX = (c) => 70 + c * 285, GY = (r) => 350 + r * 96, GW = 268, GH = 82;
const G = (c, r, title, lines) => box(GX(c), GY(r), GW, GH, title, lines, { size: 8.4 });

G(0, 0, 'portainer (первый стек)', ['portainer-ce:2.45.5 · 127.0.0.1:9443/тоннель', 'live compose, API-токен; наружу нет', 'с него начинаем вести портал']);
G(1, 0, 'infra: npm (NPM)', ['jc21/nginx-proxy-manager:2.17.1', ':80/:443, TLS LE, ACL Tunnel only', 'публично: school.ioainet.io, spiral.*', 'админка 81 — 127.0.0.1/тоннель']);
G(2, 0, 'portal (nginx:1.27)', ['core.ioainet.io — только тоннель', 'портал/журнал проекта (портал-первым)', 'только админ-серверные страницы', 'страница на каждый стек']);
G(3, 0, 'tunnel: SSH-reverse bridge', ['bridge.bat + автозагрузка (Планировщик)', '8410/8411 на 172.21.0.1; SOCKS 1080', 'RDP 13389; ufw — только 172.21/16', 'замена x-ui (8443 не открываем)']);

G(0, 1, 'dsh — официальный «из коробки»', ['без stratum/dsh; новый профиль', 'agents.ioainet.io → :3080 (тоннель)', 'workspace: /srv/ioainet/volume', 'projects/ · memory/ · .skills/']);
G(1, 1, 'yandex-mcp — замена Plane', ['MCP-шлюз: mcp_servers/tools/call', '→ Я360: Calendar/Mail/Disk/Telemost/Admin', 'OAuth-токены в secrets; своей БД нет', 'оптимизированные правила (offlinenet)']);
G(2, 1, 'code — code-server:4.146.0', ['VS Code в браузере, только тоннель', 'общий workspace с dsh', 'по задумке: Kilo Code/Continue', 'порт внутрь; наружу нет']);
G(3, 1, 'monitor: kuma (+dozzle)', ['kuma 2.5.12: мониторы + push', 'status./logs. — только тоннель', 'dozzle — через socket-proxy', 'алерты @ioainet_tg_bot + почта']);

G(0, 2, 'school nginx:1.27', ['school.ioainet.io — аналог ai-school', 'та же задумка и функционал', 'доступ как в offlinenet (ACL/решение)']);
G(1, 2, 'spiral-site nginx:1.27', ['ведём с нового сервера', 'домен уточнить (spiral.ioainet.io?)', 'доступ как решим']);
G(2, 2, 'ollama (ollama:latest)', ['свои локальные модели', 'памяти 32 ГБ хватает', 'порт только внутренний; не интернет', 'том моделей вне restic; диск 240 ГБ']);
G(3, 2, 'socket-proxy (docker.sock)', ['сырой docker.sock не монтируется', 'ограниченный API-прокси или без него', 'autoheal/dozzle/beszel — через proxy', 'portainer — через тоннель']);

G(0, 3, 'secrets (файлы 600)', ['/opt/stacks/*/secrets → /run/secrets:ro', 'свои ключи AI/SSH/Telegram/OAuth', 'в git и в чат не попадают', 'check-secrets перед PR']);
G(1, 3, 'backup (хост, systemd)', ['restic 03:30 → /opt/backups/restic', 'офсайт → Яндекс Диск ioainet-backups', 'freshness + restore-drill', 'свой пароль; не stratum-backups']);
G(2, 3, 'dispatcher collector (хост)', ['60 с → /var/lib/ioainet/... JSON', '→ portal /admin.html, /dispatcher.html', 'ufw/fail2ban/trivy/таймеры', 'docker-метрики — через socket-proxy']);
G(3, 3, 'tgbridge — ПОЗЖЕ', ['@ioainet_tg_bot (новый бот)', 'на старте не ставим; :8098 не публично', 'код — из offlinenet, переработка', 'HTTP /api + WS /api/remote.mux']);

box(70, 742, 1125, 62, 'НЕ ПЕРЕНОСИМ и КАНДИДАТЫ ПОЗЖЕ', [
  'НЕ ПЕРЕНОСИМ: plane (13) + plane-hook + plane_default · btc (3) + btc_btc_internal · x-ui + x-ui_xui_net (тоннель) · counter (журнал offlinenet) · stratum/dsh · stratum/btc-* · ioainet.tech (пока)',
  'КАНДИДАТЫ (из задумки, позже/по решению): serena · context7 · playwright · docker/portainer MCP · sequential-thinking · yandex-wiki · new-api · forgejo/gitea · SOPS+age · Memory Bank (memory/)',
], { fill: C.warn, stroke: C.warnLine, size: 8.7 });

// Политики хоста
box(55, 830, 1150, 62, 'Порты, периметр, docker.sock, лимиты', [
  'Снаружи: 80/443 NPM + 2222 SSH (пока публично, только ключ) + порты тоннеля (если появятся). Остальное — 127.0.0.1/внутри proxy_net; Docker-publish на 0.0.0.0 запрещён (обходит ufw).',
  'docker.sock НЕ монтируется в прикладные контейнеры — только ограниченный socket-proxy (или без него). Лимиты mem/cpu/pids, healthcheck, no-new-privileges, cap_drop; логи 10m×3; live-restore; fail2ban/auditd.',
], { fill: C.white, size: 8.8 });

box(55, 902, 1150, 84, 'ПОРТАЛ-ПЕРВЫМ: core.ioainet.io (только админ-серверная часть)', [
  'Старт: Portainer → portal + NPM (core.ioainet.io, ACL Tunnel only) → каждый стек = страница стека на портале (что, вход/выход, секреты-имена, проверка, откат, история).',
  'Один реестр страниц (registry.json) = меню + карта + проверки; страницы собираются из источников, не правятся руками; JS только на живых (admin/dispatcher); HTML no-store.',
  '«Продукт меняется — страница меняется» (portal-sync в PR); версия + тег portal-v…; деплой скриптом с бэкапом/откатом; свежесть страниц — светофор; секретов в HTML нет.',
  'Берём только страницы про администрирование сервера (не 69): панель, ресурсы, стек(и), входы/выходы, админ, диспетчер, бэкапы, DNS, почта, восстановление, движок, безопасность, правила, скрипты, инвентарь, релизы, инциденты...',
], { fill: C.white, size: 8.5 });

box(55, 992, 1150, 80, 'GitHub, CI, релизы (с учётом опыта)', [
  'Репо vdovets/ioainet_server, main защищён; PR + проверки (check-secrets, links, compose-drift, тесты, portal-sync); тег релиза <проект>-v<версия>; ключ записи — будет дан.',
  'Секреты — только файлы 600/Portainer Env; в git — имена переменных. Никаких старых ключей/сессий/данных offlinenet; свой deploy key, свой CI, свои правила.',
  'Портал/доки: изменения = PR + страница портала (или обход с причиной); история — docs/history; решения — ADR; инциденты/долги — страницы. Пуш ждёт ключ.',
], { fill: C.white, size: 8.6 });

// Правая колонка
rect(1250, 280, 620, 175, { fill: C.backup, stroke: '#d6a99b', rx: 10 });
text(1264, 302, 'БЭКАПЫ (решения владельца)', { size: 11.5, weight: 'bold', fill: '#7c2d12' });
text(1264, 320, [
  'restic 03:30 → /opt/backups/restic (7д/4нед/6мес — пересчитать под 240 ГБ)',
  'офсайт → Яндекс Диск, СВОЯ папка ioainet-backups, свой токен/пароль restic',
  'все пароли независимые; stratum-backups не используем',
  'freshness ежечасно + restore-drill ежемесячно; восстановление до открытия порта',
  'бэкап: /opt/stacks, /srv/ioainet/volume, юниты; Plane/BTC данных нет',
  'Ollama-модели/тяжёлое — вне restic (отдельный том / вне основного диска)',
], { size: 9.0 });

rect(1250, 470, 620, 170, { fill: C.ctrl, stroke: '#9db8d6', rx: 10 });
text(1264, 492, 'ПОЧТА И АЛЕРТЫ', { size: 11.5, weight: 'bold', fill: '#1e3a8a' });
text(1264, 510, [
  'Telegram: @ioainet_tg_bot (новый; свой токен; tgbridge — позже)',
  'Почта домена @ioainet.io — на хостинге reg.ru; основа проекта — @stratum.is',
  'своя система адресов: ioainet_alert@stratum.is и др.; свои папки/правила',
  'сборщик писем из ящиков @ioainet.io — свой процесс/стек со своими учётками',
  'Kuma/скрипты шлют в TG + ioainet_alert@stratum.is; код бота — из offlinenet',
], { size: 9.0 });

rect(1250, 655, 620, 200, { fill: C.data, stroke: '#8bb8b1', rx: 10 });
text(1264, 677, 'ЯНДЕКС 360 MCP — замена Plane (полная аналогия)', { size: 11.5, weight: 'bold', fill: '#134e4a' });
text(1264, 695, [
  'Календарь, Почта, Диск, Телемост, Админ — как в offlinenet (проверено у нас)',
  'yandex-mcp — локальный шлюз в proxy_net: dsh/скрипты → шлюз → Яндекс 360',
  'Streamable HTTP, Authorization: OAuth <токен>; токен на сервис в secrets (600)',
  'мета-инструменты mcp_servers/mcp_tools/mcp_call — как spiral-gateway',
  'оптимизированные правила/протоколы из offlinenet — чтобы не жечь токены',
  'своей БД нет; порт наружу не публикуется; данные — в Яндексе',
  'Plane, plane-hook, plane_default, задачи/дампы Plane — отсутствуют',
], { size: 9.0 });

rect(1250, 870, 620, 200, { fill: C.soft, stroke: '#b6c2cf', rx: 10 });
text(1264, 892, 'ОТКРЫТЫЕ ВОПРОСЫ (уточнить)', { size: 11.5, weight: 'bold' });
text(1264, 910, [
  '1. DSH «из коробки»: способ (пакет/образ), tgbridge — когда и на каком образе',
  '2. Домен spiral-site и доступ school.ioainet.io (ACL как в offlinenet?)',
  '3. Тоннель: SSH-reverse как сейчас; вход с др. машин — ключ на устройство',
  '4. SSH пока публично (ключ); когда закрываем (IP/WireGuard/тоннель)',
  '5. MVP + новые стеки из задумки (serena, context7, playwright, docker MCP и др.)',
  '6. MCP помимо Яндекс 360 — что берём и когда',
  '7. Сроки сайта ioainet.tech и юр. страницы (пока не нужен)',
  '8. Ключ записи в GitHub (deploy key write / token Contents:write)',
], { size: 8.8 });

rect(1250, 1085, 620, 170, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(1264, 1107, 'ОБРАЗЫ, СБОРКА, СЕКРЕТЫ, ЗАМЕНА x-ui', { size: 11.5, weight: 'bold' });
text(1264, 1125, [
  'stratum/dsh не используем: DSH — официальный «из коробки» на старте',
  'stratum/btc-* не будет; свои теги (ioainet/*) или официальные образы',
  'registry (GHCR) — по решению; в compose — точный тег/digest',
  'tgbridge: код из offlinenet (projects/tgbridge) — свой деплой, позже',
  'все пароли/ключи/токены — свои: SSH, restic, ACL, Portainer, Telegram, OAuth, AI',
  'x-ui заменяем тоннелем: нет публичного 8443 и панели 3x-ui — безопаснее',
], { size: 9.0 });

// ── Связи ───────────────────────────────────────────────────────────────────
edge([[305, 121], [655, 121]], 'тоннель / SSH-ключ (пока публично)', { labelX: 480, labelY: 111 });
edge([[305, 181], [655, 190]], 'HTTPS: school, spiral', { labelX: 480, labelY: 174 });
edge([[930, 160], [800, 172]], 'Tunnel only', { labelX: 870, labelY: 176 });
edge([[790, 252], [790, 322]], 'HTTPS → upstream', { labelX: 885, labelY: 270 });
edge([[1250, 700], [1190, 700]], '', {});

// ── Нижняя полоса ────────────────────────────────────────────────────────────
rect(40, 1305, 1830, 160, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(55, 1327, 'ВХОДЫ И ВЫХОДЫ (кратко)', { size: 11.5, weight: 'bold' });
text(55, 1345, [
  '1. ПУБЛИЧНО: 80/443 → NPM → school.ioainet.io (аналог ai-school; доступ как в offlinenet) и spiral.* (витрина с нового сервера; домен уточнить). ioainet.tech пока не нужен; сайты зон ioainet.* — на хостинге reg.ru (DNS reg.ru).',
  '2. ТОННЕЛЬ: устройство → SSH 2222 (пока публично, только ключ) → SSH-reverse (bridge.bat: -All/-Sensor/-Tunnel/-Status/-InstallTask; автозагрузка) → обратные форварды 8410/8411 на 172.21.0.1;',
  '   админ-хосты (core, agents, status, logs, nginx admin) — NPM Access List «Tunnel only»; Portainer 9443 и NPM 81 — только 127.0.0.1/тоннель; из интернета админки недоступны.',
  '3. ДАННЫЕ: хост-таймеры → restic /opt/backups/restic → Яндекс Диск (своя папка ioainet-backups, свой пароль); Kuma/скрипты → @ioainet_tg_bot + ioainet_alert@stratum.is; внешний dead-man — отложен (2-я машина).',
  '4. АГЕНТ/СЕРВИСЫ: dsh → yandex-mcp → Яндекс 360 MCP (Calendar/Mail/Disk/Telemost/Admin, OAuth); dsh/code/others → общий /srv/ioainet/volume (projects/memory/.skills); dsh → ollama:11434 (внутри);',
  '   tgbridge (позже) ↔ Telegram; portal → tgbridge:8098 (если нужны /tags,/inventory,/scripts); school/spiral-site — статика; Plane/BTC/x-ui/counter/stratum-dsh отсутствуют.',
  '5. ИСХОДЯЩИЕ: Telegram API, Яндекс 360/Диск, GitHub, Let\u2019s Encrypt, SMTP @stratum.is, реестры/apt/Trivy, API моделей (свои ключи). 6. ВНУТРИ: docker.sock — только через socket-proxy; секреты :ro; лимиты/healthcheck.',
  '7. git: PR + проверки + страница портала в том же PR; тег релиза; push ждёт ключ записи в vdovets/ioainet_server.',
], { size: 9.5, fill: C.ink });

parts.push('</svg>');
writeFileSync(out, parts.join('\n'), 'utf8');
console.log('written', out, parts.length, 'elements');
