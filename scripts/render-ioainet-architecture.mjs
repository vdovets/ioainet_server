#!/usr/bin/env node
// Генератор docs/architecture-ioainet.svg — целевая схема контура ioainet (решения 19.12.2026).
// Запуск: node scripts/render-ioainet-architecture.mjs [out.svg]
import { writeFileSync } from 'node:fs';

const out = process.argv[2] || new URL('../docs/architecture-ioainet.svg', import.meta.url).pathname;
const W = 1900, H = 1460;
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
function box(x, y, w, h, title, lines, { fill = C.white, stroke = C.line, size = 9.3 } = {}) {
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
<text x="40" y="38" font-size="22" font-weight="bold" fill="${C.ink}">ioainet — целевая карта инфраструктуры (решения владельца 19.12.2026)</text>
<text x="40" y="59" font-size="12" fill="${C.muted}">Сервер 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe · ioainet.io · vdovets/ioainet_server · без Plane и BTC · вместо Plane — Яндекс Календарь 360 + MCP</text>`);

// ── Внешний мир ─────────────────────────────────────────────────────────────
band(40, 72, 580, 184, 'ВНЕШНИЙ МИР');
box(55, 96, 250, 46, 'Владелец (ноутбук/телефон)', ['через тоннель — вся админ-плоскость'], { fill: C.ext });
box(320, 96, 285, 46, 'Telegram: @ioainet_tg_bot', ['новый бот; чаты, темы, алерты, отчёты'], { fill: C.ext });
box(55, 152, 250, 46, 'Посетители', ['ioainet.tech / www — портал проекта'], { fill: C.ext });
box(320, 152, 285, 46, 'Яндекс 360 (SaaS)', ['Календарь 360 (+Почта/Диск — по решению)'], { fill: C.ext });
box(55, 208, 250, 42, 'GitHub: vdovets/ioainet_server', ['репо, PR/CI, релизные теги'], { fill: C.ext });
box(320, 208, 285, 42, 'DNS reg.ru', ['зоны ioainet.*; сайты на хостинге reg.ru'], { fill: C.ext });

// ── Периметр ────────────────────────────────────────────────────────────────
band(640, 72, 590, 184, 'ПЕРИМЕТР: ПУБЛИЧНО ТОЛЬКО ЯВНО ПУБЛИЧНОЕ');
box(655, 96, 560, 62, 'ТОННЕЛЬ — WireGuard / Tailscale / SSH (тип уточнить)', [
  'вся админ-плоскость: core, agents, status, logs, nginx admin, Portainer, SSH, MCP',
  'снаружи портов админки нет; NPM Access List «Tunnel only»; ключи только у владельца/агента',
], { fill: C.edge });
box(655, 170, 270, 78, 'NPM :80/:443 (публично)', [
  'публично: ioainet.tech (+www) — портал проекта;',
  'сайты ioainet.* — на хостинге reg.ru (не наш сервер);',
  'всё остальное NPM -> 404/закрыто; TLS Let\u2019s Encrypt;',
  'порт 81 (админка NPM) — только 127.0.0.1/тоннель',
], { fill: C.edge, size: 8.8 });
box(940, 170, 275, 78, 'SSH 22/2222 (решение: тоннель/IP)', [
  'только ключ, без пароля; user/port — позже;',
  'стремимся: SSH только из тоннеля или IP-allowlist;',
  'пароль/root-пароль запрещены; fail2ban;',
  'проверять sshd -T, а не только sshd_config',
], { fill: C.edge, size: 8.8 });

// ── Внешние сервисы/данные ──────────────────────────────────────────────────
band(1250, 72, 620, 184, 'ВНЕШНИЕ СЕРВИСЫ, КУДА ХОДИМ ИЗ СЕРВЕРА (ИСХОДЯЩИЕ)');
text(1264, 110, [
  'Telegram API → бот @ioainet_tg_bot (tgbridge, алерты, отчёты)',
  'Яндекс 360 MCP/API → Календарь 360 (OAuth, HTTPS)',
  'Яндекс Диск → своя папка ioainet-backups (свой пароль restic)',
  'SMTP @stratum.is → ioainet_alert@stratum.is (свои папки/правила)',
  'GitHub → репо vdovets/ioainet_server; Let\u2019s Encrypt; реестры/apt/Trivy',
  'API моделей (DeepSeek и др.) — свои ключи (dsh)',
], { size: 9.4 });

// ── Хост ────────────────────────────────────────────────────────────────────
rect(40, 270, 1190, 1005, { fill: C.host, stroke: '#94a3b8', rx: 14, sw: 1.6 });
text(55, 291, 'ХОСТ ioainet · 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe · Ubuntu LTS · Docker (live-restore) · 172.21.0.0/16 (proxy_net 172.21.0.0/24)', { size: 11.5, weight: 'bold' });
text(55, 307, 'Снаружи: 80/443 (NPM) + тоннель; 22/2222 — только тоннель/IP-allowlist; Docker-publish на 0.0.0.0 запрещён; ufw + security group провайдера + DOCKER-USER', { size: 9.3, fill: C.muted });

// proxy_net
rect(55, 318, 1160, 500, { fill: C.proxy, stroke: '#86a789', rx: 10, sw: 1.3 });
text(68, 337, 'proxy_net — 172.21.0.0/24 (Docker external) · сервисы не публикуют порты на хост · админ-доступ только через тоннель', { size: 11, weight: 'bold', fill: '#22543d' });
const GX = (c) => 70 + c * 285, GY = (r) => 350 + r * 97, GW = 268, GH = 82;
const G = (c, r, title, lines) => box(GX(c), GY(r), GW, GH, title, lines, { size: 8.8 });

G(0, 0, 'infra: npm (NPM)', ['jc21/nginx-proxy-manager:2.17.1', ':80/:443, TLS LE, ACL Tunnel only', 'единственный публичный HTTP(S)-вход', 'авто-обновление сертификатов']);
G(1, 0, 'portal (nginx:1.27)', ['core.ioainet.io — только тоннель', 'внутренний портал владельца', '69 страниц offlinenet → свой набор', 'сборка из docs/portal-подобной']);
G(2, 0, 'monitor: kuma (+dozzle опц.)', ['kuma 2.5.12: мониторы + push', 'status./logs. — только тоннель', 'алерты → @ioainet_tg_bot + почта', 'dozzle — через socket-proxy']);
G(3, 0, 'tunnel (хост или контейнер)', ['WireGuard / Tailscale / SSH (уточнить)', 'весь админ-доступ только оттуда', 'замена x-ui (3x-ui не переносим)', 'ключи только у владельца/агента']);

G(0, 1, 'dsh — официальный «из коробки»', ['без кастомного stratum/dsh', 'agents.ioainet.io → :3080 (тоннель)', 'workspace: /srv/ioainet/volume', 'свои ключи AI; профиль новый']);
G(1, 1, 'tgbridge — новый бот', ['@ioainet_tg_bot (новый токен)', 'HTTP /api + WS /api/remote.mux → dsh', ':8098 /health /notify /inventory', 'наружу порт не публикуется']);
G(2, 1, 'yandex-mcp — замена Plane (новый)', ['MCP-шлюз: mcp_servers/tools/call', '→ Яндекс Календарь 360 (OAuth HTTPS)', 'Calendar; Mail/Disk — по решению', 'только proxy_net; локальной БД нет']);
G(3, 1, 'mcp/поиск/речь — опционально', ['search-mcp → searxng (позже)', 'stratum-mcp-аналог (позже)', 'stt whisper :9000 (позже)', 'ingress HMAC (позже)']);

G(0, 2, 'сайт ioainet.tech (портал проекта)', ['публичный портал + юр. страница', 'хостинг reg.ru ИЛИ наш NPM (уточнить)', 'свой TLS; www + редиректы', 'редиректы зон ioainet.* — reg.ru']);
G(1, 2, 'socket-proxy (docker.sock)', ['сырой docker.sock не монтируется', 'только ограниченный socket-proxy', 'или без него: autoheal/dozzle/beszel', 'portainer — опционально, через тоннель']);
G(2, 2, 'backup (хост, systemd)', ['restic 03:30 → /opt/backups/restic', 'офсайт → Яндекс Диск ioainet-backups', 'freshness + restore-drill', 'свой пароль restic; не stratum-backups']);
G(3, 2, 'dispatcher collector (хост)', ['каждые 60 с → /var/lib/ioainet/...', 'JSON → portal /admin.html, /dispatcher.html', 'ufw/fail2ban/trivy/timers — обзор', 'docker-метрики — через socket-proxy']);

G(0, 3, 'secrets (файлы 600)', ['/opt/stacks/*/secrets → /run/secrets:ro', 'свои ключи AI/SSH/Telegram/OAuth', 'в git и в чат не попадают', 'check-secrets перед PR']);
G(1, 3, 'алерты', ['Kuma/скрипты → @ioainet_tg_bot', 'ioainet_alert@stratum.is', 'свои папки и правила сортировки', 'порог: диск 70/80/90%, бэкап, серт.']);
G(2, 3, 'почта (не контейнер)', ['@ioainet.io — хостинг reg.ru', 'основная почта проекта — @stratum.is', 'сборщик ящиков @ioainet.io (свой)', 'своя система адресов и фильтров']);
G(3, 3, 'внешний dead-man — ОТЛОЖЕНО', ['когда будет 2-я независимая машина', 'внешняя проверка доступности', 'алерт в TG + почту', 'до этого — только внутренние пороги']);

box(70, 742, 1125, 60, 'Сети и сервисы, которых в ioainet НЕТ', [
  'plane (13 контейнеров) + plane-hook + plane_default · btc (3) + btc_btc_internal · x-ui + x-ui_xui_net · ollama + ollama_default (не в MVP)',
  'counter (журнал offlinenet.tech) · school · spiral-site · stub · кастомные образы stratum/dsh и stratum/btc-* — не переносим',
], { fill: C.warn, stroke: C.warnLine, size: 9.3 });

// Политики хоста
box(55, 832, 1150, 64, 'Исключено (решение владельца)', [
  'Plane и всё связанное (plane, plane-hook, plane_default, таймеры plane-*, дампы Plane) · BTC-проект и всё связанное (btc, btc_btc_internal, btc-db-dump)',
  'stratum/dsh (кастомный образ) · stratum/btc-* · x-ui (заменён тоннелем) · ollama (не в MVP) · journal/counter/school/spiral-site/stub (offlinenet-специфика)',
], { fill: C.white, size: 9.2 });

box(55, 910, 1150, 88, 'Порты и периметр (как должно быть)', [
  'Снаружи: 80/tcp и 443/tcp (NPM) + порт тоннеля (UDP 51820 или выбранный). SSH 22/2222 — решение: только тоннель или IP-allowlist; пароль/root-пароль запрещены.',
  'NPM admin 81, Portainer 9443 (если будет), Dozzle 8080, JSON-статусы портала — только 127.0.0.1 / через тоннель; сервисы в proxy_net на хост не публикуются.',
  'Docker-publish на 0.0.0.0 ЗАПРЕЩЁН (обходит ufw). Проверка: ss -ltn показывает только 80/443 + тоннель (+ SSH по решению).',
  'Дополнительно: security group провайдера, цепочка DOCKER-USER, ufw default deny incoming, fail2ban, auditd, unattended-upgrades.',
], { fill: C.white, size: 9.0 });

box(55, 1012, 1150, 88, 'docker.sock и контейнеры (как должно быть)', [
  'Сырой /var/run/docker.sock НЕ монтируется в прикладные контейнеры (portainer, dozzle, autoheal, beszel-agent — только через ограниченный docker-socket-proxy или без него).',
  'Лимиты и гигиена: mem_limit/cpus/pids_limit, healthcheck, restart: unless-stopped, security_opt: no-new-privileges, cap_drop, где возможно — read-only rootfs.',
  'Логи: json-file max-size 10m, max-file 3; live-restore: true; default-address-pools 172.21.0.0/16 size 24 (не пересекать с туннелями/старыми 172.20.*).',
  'docker-метрики для диспетчера/портала — через socket-proxy (ограниченный набор API), не через сырой сокет.',
], { fill: C.white, size: 9.0 });

box(55, 1114, 1150, 74, 'GitHub, CI и релизы (с учётом опыта)', [
  'Репо vdovets/ioainet_server, main защищён; изменения через PR; проверки: check-secrets, links, compose-drift, тесты; тег релиза <проект>-v<версия>.',
  'Секреты — только в файлах 600/Portainer Env; в git — только имена переменных; ключи записи в GitHub будут выданы отдельно (deploy key write / token Contents:write).',
  'Никаких старых ключей/секретов/сессий offlinenet; свой deploy key, свой CI, свой стек правил. Закоммичено локально; push ждёт ключ.',
], { fill: C.white, size: 9.0 });

// Правая колонка: карточки
rect(1250, 280, 620, 185, { fill: C.backup, stroke: '#d6a99b', rx: 10 });
text(1264, 302, 'БЭКАПЫ (решения владельца)', { size: 11.5, weight: 'bold', fill: '#7c2d12' });
text(1264, 320, [
  'restic 03:30 (таймер) → /opt/backups/restic (7д / 4нед / 6мес — пересчитать под 240 ГБ)',
  'офсайт → Яндекс Диск, СВОЯ папка ioainet-backups, свой токен и свой пароль restic',
  'все пароли независимые; старые stratum-backups и пароли не используются',
  'freshness (ежечасно) + restore-drill (ежемесячно); восстановление проверить ДО открытия порта',
  'бэкапят: /opt/stacks, /srv/ioainet/volume, юниты, /usr/local/bin; Plane/BTC данных нет',
  'Ollama-модели и тяжёлое — вне основного диска (Яндекс Диск/отдельный том)',
], { size: 9.2 });

rect(1250, 480, 620, 175, { fill: C.ctrl, stroke: '#9db8d6', rx: 10 });
text(1264, 502, 'ПОЧТА И АЛЕРТЫ', { size: 11.5, weight: 'bold', fill: '#1e3a8a' });
text(1264, 520, [
  'Telegram: новый бот @ioainet_tg_bot (свой токен @BotFather) — алерты, отчёты, чат',
  'Почта домена @ioainet.io — на хостинге reg.ru; основа проекта — @stratum.is',
  'своя система адресов: ioainet_alert@stratum.is и др. (свои папки/правила сортировки)',
  'сборщик писем из ящиков зоны @ioainet.io — свой процесс/стек с своими учётками',
  'Kuma/скрипты шлют в TG + на ioainet_alert@stratum.is; код бота — из offlinenet как основа',
], { size: 9.2 });

rect(1250, 670, 620, 190, { fill: C.data, stroke: '#8bb8b1', rx: 10 });
text(1264, 692, 'ЯНДЕКС КАЛЕНДАРЬ 360 + MCP — замена Plane', { size: 11.5, weight: 'bold', fill: '#134e4a' });
text(1264, 710, [
  'Календарь 360 — внешний сервис (SaaS): события, встречи, напоминания, участники',
  'yandex-mcp — локальный MCP-шлюз в proxy_net (без публикации порта): dsh/скрипты → шлюз → Яндекс',
  'официальные эндпоинты Яндекс 360 MCP (Streamable HTTP, Authorization: OAuth <токен>)',
  'в первую очередь Календарь (/v1/calendar/mcp): календари, события, участники',
  'Почта/Диск/Телемост/Админ — только если решим; токен на сервис, всё в secrets (600)',
  'своей БД нет; события/напоминания читают агент и таймеры; алерты — TG + почта',
  'Plane, plane-hook, plane_default, задачи/дампы Plane — отсутствуют',
], { size: 9.2 });

rect(1250, 875, 620, 205, { fill: C.soft, stroke: '#b6c2cf', rx: 10 });
text(1264, 897, 'ОТКРЫТЫЕ ВОПРОСЫ (уточнить до старта)', { size: 11.5, weight: 'bold' });
text(1264, 915, [
  '1. «DSH из коробки»: подтвердить — без кастомного stratum/dsh; способ запуска DSH и tgbridge',
  '2. ioainet.tech — хостинг reg.ru или наш сервер (NPM)?',
  '3. Тоннель: WireGuard / Tailscale / SSH; кто пользователи (владелец, агент, телефон)',
  '4. SSH: остаётся ли публичный 22/2222 или только тоннель/IP-allowlist',
  '5. MVP-набор сервисов — после проработки проекта и второго мнения Perplexity',
  '6. MCP Яндекс 360: только Календарь или ещё Почта/Диск/Телемост/Админ',
  '7. Юр. страница: что писать (ПДн, cookies, оферта, реквизиты, контакты)',
  '8. Ключ записи в GitHub (deploy key write / token Contents:write) — для push',
], { size: 9.0 });

rect(1250, 1095, 620, 165, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(1264, 1117, 'ОБРАЗЫ, СБОРКА, СЕКРЕТЫ', { size: 11.5, weight: 'bold' });
text(1264, 1135, [
  'stratum/dsh не используем: DSH — официальный, «из коробки» на старте',
  'stratum/btc-* не будет; свои теги (напр. ioainet/*) или официальные образы',
  'registry (GHCR) — по решению; в compose — точный тег/digest, не latest',
  'tgbridge: код бота из offlinenet (projects/tgbridge) — свой деплой/том',
  'все пароли/ключи/токены — свои: SSH, restic, ACL, Portainer, Telegram, OAuth, AI',
  'проекты offlinenet и ioainet полностью разведены; данные не смешиваются',
], { size: 9.2 });

// ── Связи ───────────────────────────────────────────────────────────────────
edge([[305, 119], [655, 119]], 'тоннель: WireGuard/SSH', { labelX: 480, labelY: 109 });
edge([[305, 175], [655, 185]], 'HTTPS: ioainet.tech', { labelX: 480, labelY: 170 });
edge([[930, 158], [800, 170]], 'Tunnel only', { labelX: 870, labelY: 168 });
edge([[790, 248], [790, 318]], 'HTTPS → upstream', { labelX: 885, labelY: 264 });
edge([[1250, 700], [1190, 700]], '', {});
edge([[1190, 700], [930, 650]], '', {});

// ── Нижняя полоса ────────────────────────────────────────────────────────────
rect(40, 1290, 1830, 150, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(55, 1312, 'ВХОДЫ И ВЫХОДЫ (кратко)', { size: 11.5, weight: 'bold' });
text(55, 1330, [
  '1. ПУБЛИЧНО: 80/443 → NPM → только ioainet.tech/www (портал проекта + юр. страница) — если хостинг наш; сайты зон ioainet.* — на хостинге reg.ru (DNS reg.ru).',
  '2. ТОННЕЛЬ: владелец/агент → WireGuard (порт тоннеля) → NPM/127.0.0.1 → core.ioainet.io (portal:80), agents.ioainet.io (dsh:3080), status (kuma:3001), logs (dozzle:8080),',
  '   nginx.ioainet.io (npm:81), Portainer 9443 — только из тоннеля; NPM Access List «Tunnel only» на админ-хостах; из интернета — 404/закрыто (даже форма логина).',
  '3. TELEGRAM: @ioainet_tg_bot → tgbridge → HTTP /api + WS /api/remote.mux → dsh; tgbridge: :8098 /health /notify /inventory (внутри proxy_net); голос → stt (если включён).',
  '4. ЯНДЕКС 360: yandex-mcp → официальные MCP-эндпоинты Календаря (OAuth, HTTPS) → календари/события/участники; шлюз только в proxy_net; наружу порт не публикуется.',
  '5. БЭКАП/АЛЕРТЫ: хост-таймеры → restic /opt/backups/restic → Яндекс Диск (ioainet-backups, свой пароль); Kuma/скрипты → @ioainet_tg_bot + ioainet_alert@stratum.is;',
  '   внешний dead-man — отложен до 2-й независимой машины. 6. ИСХОДЯЩИЕ: Telegram API, Яндекс 360, Яндекс Диск, GitHub, Let\u2019s Encrypt, SMTP @stratum.is, реестры/apt/Trivy, API моделей.',
  '7. ВНУТРИ: dsh → yandex-mcp; dsh/tgbridge → /run/secrets:ro; portal → tgbridge:8098 (если нужны /tags, /inventory, /scripts); docker.sock — только через socket-proxy; Plane/BTC отсутствуют.',
], { size: 9.8, fill: C.ink });

parts.push('</svg>');
writeFileSync(out, parts.join('\n'), 'utf8');
console.log('written', out, parts.length, 'elements');
