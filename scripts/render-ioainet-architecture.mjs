#!/usr/bin/env node
// Генератор docs/architecture-ioainet.svg — целевая схема ioainet (решения 19.12.2026, раунд 3).
// Запуск: node scripts/render-ioainet-architecture.mjs [out.svg]
import { writeFileSync } from 'node:fs';

const out = process.argv[2] || new URL('../docs/architecture-ioainet.svg', import.meta.url).pathname;
const W = 1900, H = 1630;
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
  ls.forEach((s, i) => parts.push(`<text x="${x}" y="${y + i * (size + 3.4)}" font-size="${size}" font-weight="${weight}" fill="${fill}" text-anchor="${anchor}">${esc(s)}</text>`));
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
<text x="40" y="38" font-size="22" font-weight="bold" fill="${C.ink}">ioainet — целевая карта инфраструктуры (19.12.2026, раунд 3)</text>
<text x="40" y="59" font-size="12" fill="${C.muted}">212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe · ioainet.io · vdovets/ioainet_server · без Plane и BTC · всё сразу · MCP-прокси 1MCP с точки 0 · максимально закрыто + 2FA · портал-первым</text>`);

// ── Внешний мир ─────────────────────────────────────────────────────────────
band(40, 72, 580, 190, 'ВНЕШНИЙ МИР');
box(55, 96, 250, 50, 'Владелец (ноутбук/телефон)', [
  'тоннель как offlinenet; SSH ioainet:2222 ключ (пока публично)',
  'новое устройство — файл-комбайн из почты (одноразовый)',
], { fill: C.ext, size: 8.3 });
box(320, 96, 285, 50, 'Telegram: @ioainet_tg_bot', ['новый бот; tgbridge — этап 2–3 (после скелета)'], { fill: C.ext, size: 8.8 });
box(55, 156, 250, 50, 'Посетители', [
  'school.ioainet.io — за NPM Access List (как сейчас)',
  'spiral.stratum.is — открыт; ioainet.tech — финал (после бота)',
], { fill: C.ext, size: 8.2 });
box(320, 156, 285, 50, 'Яндекс 360 (SaaS)', ['5 MCP: Календарь, Почта, Диск, Телемост, Админ', 'OAuth по сервисам; в 1MCP как upstream'], { fill: C.ext, size: 8.5 });
box(55, 216, 250, 38, 'GitHub: vdovets/ioainet_server', ['PR/CI, релизы; ключ будет дан; страница в PR'], { fill: C.ext, size: 8.3 });
box(320, 216, 285, 38, 'DNS reg.ru', ['зоны ioainet.*; spiral.stratum.is A → 212.108.82.12'], { fill: C.ext, size: 8.3 });

// ── Периметр ────────────────────────────────────────────────────────────────
band(640, 72, 590, 190, 'ПЕРИМЕТР: ПУБЛИЧНО ТОЛЬКО ЯВНО ПУБЛИЧНОЕ');
box(655, 96, 560, 64, 'ТОННЕЛЬ — SSH-reverse «как offlinenet» + файл-комбайн нового устройства', [
  'вся админ-плоскость: core, agents, status, logs, nginx, auth, code, Portainer; без x-ui/8443',
  'bridge.bat/.sh + автозагрузка; файл-комбайн: одноразовый SSH-ключ (forced command) → свой ключ → ssh config',
], { fill: C.edge, size: 8.6 });
box(655, 172, 270, 80, 'NPM :80/:443 (публично)', [
  'публично: spiral.stratum.is; school.ioainet.io —',
  'Access List NPM (как сейчас); админ-хосты —',
  'Tunnel only + SSO 2FA (Authelia); TLS LE;',
  'NPM :81 — 127.0.0.1/тоннель; сайты ioainet.* —',
  'на хостинге reg.ru',
], { fill: C.edge, size: 8.3 });
box(940, 172, 275, 80, 'SSH ioainet:2222 (пока публично)', [
  'только ключ, без пароля; ключ на устройство;',
  'файл-комбайн; fail2ban; TZ Europe/Moscow;',
  'закроем позже: IP-allowlist/WireGuard/тоннель;',
  'проверять sshd -T, а не только sshd_config',
], { fill: C.edge, size: 8.4 });

// ── Внешние сервисы (исходящие) ─────────────────────────────────────────────
band(1250, 72, 620, 190, 'ИСХОДЯЩИЕ: ВНЕШНИЕ СЕРВИСЫ');
text(1264, 108, [
  'Telegram API → @ioainet_tg_bot (tgbridge — этап 2–3; алерты/отчёты)',
  'Яндекс 360 MCP/API → 5 сервисов (OAuth) — через 1MCP',
  'Яндекс Вики MCP, Context7 MCP; Perplexity — через ноутбук',
  'Яндекс Диск → своя папка ioainet-backups (свой пароль restic)',
  'SMTP @stratum.is → ioainet_alert@stratum.is (свои папки)',
  'GitHub → vdovets/ioainet_server; Let\u2019s Encrypt; реестры/apt/Trivy; API моделей (свои ключи)',
], { size: 9.2 });

// ── Хост ────────────────────────────────────────────────────────────────────
rect(40, 275, 1190, 1150, { fill: C.host, stroke: '#94a3b8', rx: 14, sw: 1.6 });
text(55, 296, 'ХОСТ ioainet · 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe · Ubuntu LTS · Docker (live-restore) · 172.21.0.0/16 (proxy_net 172.21.0.0/24)', { size: 11.5, weight: 'bold' });
text(55, 312, 'Снаружи: 80/443 (NPM) + 2222 (SSH, пока публично, только ключ); Docker-publish на 0.0.0.0 ЗАПРЕЩЁН; ufw + security group + DOCKER-USER; TZ Europe/Moscow', { size: 9.0, fill: C.muted });

rect(55, 322, 1160, 590, { fill: C.proxy, stroke: '#86a789', rx: 10, sw: 1.3 });
text(68, 341, 'proxy_net — 172.21.0.0/24 · сервисы не публикуют порты на хост · админ-доступ только через тоннель + SSO 2FA · MCP — только из proxy_net', { size: 10.6, weight: 'bold', fill: '#22543d' });
const GX = (c) => 70 + c * 285, GY = (r) => 350 + r * 96, GW = 268, GH = 82;
const G = (c, r, title, lines) => box(GX(c), GY(r), GW, GH, title, lines, { size: 8.2 });

G(0, 0, 'portainer (первый стек)', ['portainer-ce:2.45.5 · 127.0.0.1:9443/тоннель', 'live compose, API-токен; наружу нет', 'с него начинаем вести портал']);
G(1, 0, 'infra: npm (NPM)', ['jc21/nginx-proxy-manager:2.17.1', ':80/:443, TLS LE', 'публично: spiral.stratum.is; school — ACL', 'админка 81 — 127.0.0.1/тоннель']);
G(2, 0, 'portal (nginx:1.27)', ['core.ioainet.io — тоннель + SSO 2FA', 'портал-первым; меню-дерево (проводник)', 'версии/хеши, /versions.html, антидубли', 'только админ-серверные страницы']);
G(3, 0, 'tunnel + файл-комбайн', ['bridge.bat/.sh + автозагрузка; 8410/8411 на 172.21.0.1', 'SOCKS 1080, RDP 13389; ufw — 172.21.0.0/16', 'новое устройство: одноразовый SSH-ключ → bridge', 'замена x-ui (8443 не открываем)']);

G(0, 1, 'sso — Authelia 4.39.28 (2FA)', ['TOTP/WebAuthn; forward-auth для веба', 'SQLite auth_data; конфиг ro из git', 'core, agents, status, logs, nginx, code,', 'portainer, dozzle, beszel, forgejo, new-api']);
G(1, 1, 'mcp-proxy — 1MCP Agent (с точки 0)', ['ghcr.io/1mcp-app/agent:<пин>; :3050/mcp внутрь', 'tool_list / tool_schema / tool_invoke', 'теги, пресеты, disabledTools; telemetry off', 'свой шлюз не пишем (см. ioainet-mcp.md)']);
G(2, 1, 'dsh — официальный 0.3.0-rc.4', ['без stratum/dsh; официальный npm-пакет', 'Node 24.22.3+; тонкий контейнер', 'agents.ioainet.io → :3080 (тоннель+2FA)', 'workspace: /srv/ioainet/volume; MCP → 1MCP']);
G(3, 1, 'code — code-server:4.146.0', ['VS Code в браузере, только тоннель', 'общий workspace с dsh', 'по задумке: Kilo Code/Continue', 'порт внутрь; наружу нет']);

G(0, 2, 'monitor: kuma + dozzle + beszel', ['kuma 2.5.12: мониторы + push; dozzle: логи', 'beszel: ресурсы хоста; всё только тоннель', 'docker-доступ — через socket-proxy', 'алерты @ioainet_tg_bot + почта (позже)']);
G(1, 2, 'socket-proxy (docker.sock)', ['сырой docker.sock не монтируется', 'ограниченный API-прокси (по минимуму)', 'dozzle/autoheal/beszel/docker-mcp — через него', 'portainer — через тоннель/127.0.0.1']);
G(2, 2, 'backup (хост, systemd)', ['restic 03:30 → /opt/backups/restic', 'офсайт → Яндекс Диск ioainet-backups', 'freshness + restore-drill', 'свой пароль; модели/GeoIP/браузеры — вне']);
G(3, 2, 'dispatcher + ingress', ['dispatcher: 60 с → JSON портала', '→ /admin.html, /dispatcher.html', 'ingress: HMAC, ключ источника, идемпотентность,', 'лимиты, карантин inbox/events/']);

G(0, 3, 'school nginx:1.27', ['school.ioainet.io — аналог ai-school', 'та же задумка и функционал', 'за NPM Access List (как сейчас); +2FA — да']);
G(1, 3, 'spiral-site nginx:1.27', ['ведём с нового сервера', 'домен остаётся spiral.stratum.is', 'DNS A → 212.108.82.12']);
G(2, 3, 'ollama', ['свои локальные модели; 32 ГБ хватает', 'порт только внутренний :11434', 'том моделей вне restic; диск 240 ГБ']);
G(3, 3, 'stt · searxng · counter', ['stt: whisper-asr :9000 внутрь', 'searxng: метапоиск (JSON) внутрь', 'counter: счётчик+GeoIP — под stratum.today']);

box(70, 734, 1125, 66, 'MCP-СЛОЙ (всё через 1MCP, с точки 0)', [
  '5×Яндекс 360 (Календарь/Почта/Диск/Телемост/Админ) · yandex-wiki · context7 · serena · playwright · sequential-thinking · docker-mcp · search-mcp(+searxng) · ioainet-mcp · perplexity (ноутбук)',
  'своё отбрасываем: spiral-gateway, yandex-mcp, сенсор-обёртка; оставляем доменные ioainet-mcp и search-mcp; новые MCP — запись в mcp.json + env + рестарт',
], { fill: C.data, stroke: '#8bb8b1', size: 8.3 });

box(70, 810, 1125, 66, 'ОСТАЛЬНОЕ (всё сразу) и ЧЕГО НЕТ', [
  'ЕСТЬ: searxng · ingress · beszel · stt · new-api · forgejo/gitea · SOPS+age · counter · tgbridge-test · tgbridge (этап 2–3) · Memory Bank (memory/) · второе мнение (Perplexity)',
  'НЕ БЕРЁМ: Plane (13) + plane-hook + plane_default · BTC (3) + btc_btc_internal · x-ui + x-ui_xui_net (тоннель) · stub · stratum/dsh · stratum/btc-* · Cursor IDE · DesktopCommanderMCP · Infisical · Obsidian · SQLite-сервер',
], { fill: C.warn, stroke: C.warnLine, size: 8.2 });

box(55, 930, 1150, 62, 'Порты, периметр, docker.sock, лимиты', [
  'Снаружи: 80/443 NPM + 2222 SSH (пока публично, только ключ). Остальное — 127.0.0.1/внутри proxy_net; Docker-publish на 0.0.0.0 запрещён (обходит ufw).',
  'docker.sock НЕ монтируется в прикладные контейнеры — только ограниченный socket-proxy. Лимиты mem/cpu/pids, healthcheck, no-new-privileges, cap_drop; логи 10m×3; live-restore; fail2ban/auditd.',
], { fill: C.white, size: 8.7 });

box(55, 1004, 1150, 96, 'ПОРТАЛ-ПЕРВЫМ: core.ioainet.io (только тоннель + 2FA)', [
  'Старт: Portainer → portal + NPM (core.ioainet.io, Tunnel only) → каждый стек = страница стека (что, вход/выход, секреты-имена, проверка, откат, история).',
  'Реестр (registry.json) = меню-дерево (папки, как проводник) + карта + проверки; страницы из источников; JS только на живых (admin/dispatcher); HTML no-store.',
  '«Продукт меняется — страница меняется» (portal-sync в PR); page-hash + версия + коммит; /versions.html (страница·версия·коммит·хеш); тег portal-v…; 3 бэкапа html; снимок claims.',
  'Антидубли/антираздувание: один факт — каноническая страница; portal-dedup (повторы блоков/строк/таблиц); portal-meaning (Ollama: ложится/GAP/дубль); бюджеты; карты access/security/devices.',
], { fill: C.white, size: 8.4 });

box(55, 1112, 1150, 80, 'GitHub, CI, релизы, секреты, финал', [
  'Репо vdovets/ioainet_server, main защищён; PR + проверки (check-secrets, links, compose-drift, тесты, portal-sync, portal-dedup); тег релиза <проект>-v<версия>; ключ записи — будет дан.',
  'Секреты — только файлы 600/Portainer Env/1MCP ${VAR}; в git — имена переменных; SOPS+age; свои ключи/сессии/данные, ничего из offlinenet; свой deploy key/CI.',
  'ФИНАЛ (после бота, последний шаг): сайт ioainet.tech + юр. страница; затем ТЗ владельца на второе мнение (Perplexity, sanitized, один узкий вопрос). ПОСЛЕ ВСЕГО: журнал stratum.today + counter + Яндекс Метрика.',
], { fill: C.white, size: 8.5 });

// Правая колонка
rect(1250, 280, 620, 165, { fill: C.backup, stroke: '#d6a99b', rx: 10 });
text(1264, 302, 'БЭКАПЫ (решения владельца)', { size: 11.5, weight: 'bold', fill: '#7c2d12' });
text(1264, 320, [
  'restic 03:30 → /opt/backups/restic (7д/4нед/6мес — пересчитать под 240 ГБ)',
  'офсайт → Яндекс Диск, СВОЯ папка ioainet-backups, свой токен/пароль restic',
  'все пароли независимые; stratum-backups не используем',
  'freshness ежечасно + restore-drill ежемесячно; восстановление до открытия порта',
  'бэкап: /opt/stacks, /srv/ioainet/volume, юниты; Plane/BTC данных нет',
  'Ollama-модели / GeoIP / Playwright-браузеры / STT — вне restic',
], { size: 9.0 });

rect(1250, 460, 620, 150, { fill: C.ctrl, stroke: '#9db8d6', rx: 10 });
text(1264, 482, 'ПОЧТА И АЛЕРТЫ', { size: 11.5, weight: 'bold', fill: '#1e3a8a' });
text(1264, 500, [
  'Telegram: @ioainet_tg_bot (новый; свой токен; tgbridge — этап 2–3)',
  'Почта домена @ioainet.io — на хостинге reg.ru; основа проекта — @stratum.is',
  'своя система адресов: ioainet_alert@stratum.is и др.; свои папки/правила',
  'сборщик писем из ящиков @ioainet.io — свой процесс/стек со своими учётками',
  'Kuma/скрипты → TG + ioainet_alert@stratum.is; код бота — из offlinenet',
], { size: 9.0 });

rect(1250, 625, 620, 150, { fill: C.data, stroke: '#8bb8b1', rx: 10 });
text(1264, 647, 'ЯНДЕКС 360 MCP — замена Plane (в 1MCP, не контейнер)', { size: 11.5, weight: 'bold', fill: '#134e4a' });
text(1264, 665, [
  'Календарь, Почта, Диск, Телемост, Админ — как в offlinenet (проверено у нас)',
  'Streamable HTTP, Authorization: OAuth <токен>; токен на сервис в secrets (600)',
  'регистрируются в 1MCP как upstream-записи с headers; своей БД нет',
  'оптимизированные правила/протоколы из offlinenet — чтобы не жечь токены',
  'yandex-wiki, context7 — тоже upstream; Perplexity — с ноутбука через тоннель',
  'Plane, plane-hook, plane_default, задачи/дампы Plane — отсутствуют',
], { size: 9.0 });

rect(1250, 790, 620, 175, { fill: '#eaf3ea', stroke: '#86a789', rx: 10 });
text(1264, 812, 'MCP-ПРОКСИ: 1MCP Agent (выбор по анализу)', { size: 11.5, weight: 'bold', fill: '#22543d' });
text(1264, 830, [
  'Apache-2.0, TypeScript, активный; образ ghcr.io/1mcp-app/agent:<пин>; один контейнер',
  'агрегирует stdio/HTTP/SSE/Streamable HTTP; mcp.json + config.toml; теги/фильтры/пресеты',
  'ленивая загрузка: tool_list → tool_schema → tool_invoke (экономия токенов без своего кода)',
  'disabledTools; OAuth 2.1 для клиентов (при необходимости); телеметрия off (DO_NOT_TRACK=1)',
  'запись в proxy_net, http://mcp-proxy:3050/mcp; наружу не публикуется; доступ только изнутри',
  'отбрасываем: spiral-gateway, yandex-mcp, сенсор-обёртку; оставляем: ioainet-mcp, search-mcp',
  'запас: TBXark/mcp-proxy или mcp-hub; MetaMCP/Docker MCP Gateway — не основной (тяжелее)',
], { size: 8.5 });

rect(1250, 980, 620, 160, { fill: C.soft, stroke: '#b6c2cf', rx: 10 });
text(1264, 1002, 'ДОСТУП И 2FA (максимально закрыто)', { size: 11.5, weight: 'bold' });
text(1264, 1020, [
  'A. Публично: spiral.stratum.is; сайты зон ioainet.* (reg.ru); stratum.today — позже',
  'B. NPM Access List: school.ioainet.io (как сейчас)',
  'C. Только тоннель + SSO 2FA (Authelia 4.39.28, SQLite): core, agents, status, logs, nginx, auth, code, portainer, dozzle, beszel, forgejo, new-api',
  'D. Только proxy_net: 1MCP, search-mcp, ioainet-mcp, searxng, stt, ollama, socket-proxy',
  'E. API по ключу/HMAC: ingress; F. SSH 2222 (пока) + тоннель',
  'карты: access.html, security.html, devices.html; NPM-админка 2FA; внешние аккаунты 2FA',
], { size: 8.7 });

rect(1250, 1155, 620, 155, { fill: C.soft, stroke: '#b6c2cf', rx: 10 });
text(1264, 1177, 'ОТКРЫТЫЕ ВОПРОСЫ (уточнить при реализации)', { size: 11.5, weight: 'bold' });
text(1264, 1195, [
  '1. DSH: официальный 0.3.0-rc.4 (Node 24.22.3+) решено; tgbridge — этап 2–3, образ/упаковка при адаптации',
  '2. Точные URL/авторизация Яндекс 360 MCP, Context7, yandex-wiki — взять из профилей offlinenet',
  '3. SSO 2FA: Authelia 4.39.28, SQLite auth_data, forward-auth NPM — решено',
  '4. MCP-упаковка: Serena HTTP-контейнер; Playwright официальный образ HTTP/SSE; Sequential stdio в 1MCP — решено',
  '5. Файл-комбайн: одноразовый SSH-ключ + forced command; Windows .bat, macOS .command+launchd, Linux .sh+systemd — решено',
  '6. GitHub: deploy key (write) + fine-grained PAT (90 дней) — решено; ключ/токен даёт владелец',
  '7. Второе мнение: карта docs/second-opinion, 9 запросов с разными интервалами (sanitized, verified:false)'
], { size: 8.5 });

rect(1250, 1325, 620, 100, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(1264, 1347, 'ОБРАЗЫ, СОБЫТИЯ, ЖУРНАЛ', { size: 11.5, weight: 'bold' });
text(1264, 1365, [
  'stratum/dsh не используем: DSH — официальный; свои теги ioainet/* или официальные',
  'tgbridge: код из offlinenet (projects/tgbridge) — свой деплой, этап 2–3',
  'x-ui заменён тоннелем: нет публичного 8443 и панели 3x-ui — безопаснее',
  'журнал: old offlinenet.tech идёт; после всего — stratum.today + counter + Метрика',
], { size: 8.8 });

// ── Связи ───────────────────────────────────────────────────────────────────
edge([[305, 121], [655, 121]], 'тоннель / SSH-ключ (пока публично)', { labelX: 480, labelY: 111 });
edge([[305, 181], [655, 190]], 'HTTPS: spiral, school (ACL)', { labelX: 480, labelY: 174 });
edge([[930, 160], [800, 172]], 'Tunnel only', { labelX: 870, labelY: 176 });
edge([[790, 252], [790, 322]], 'HTTPS → upstream', { labelX: 885, labelY: 270 });
edge([[1250, 700], [1240, 700]], '', {});

// ── Нижняя полоса ────────────────────────────────────────────────────────────
rect(40, 1440, 1830, 170, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(55, 1462, 'ВХОДЫ И ВЫХОДЫ (кратко)', { size: 11.5, weight: 'bold' });
text(55, 1480, [
  '1. ПУБЛИЧНО: 80/443 → NPM → spiral.stratum.is (открыт; DNS A → 212.108.82.12) и school.ioainet.io (аналог ai-school; Access List NPM, как сейчас). ioainet.tech — финальный шаг после бота; сайты зон ioainet.* — на хостинге reg.ru.',
  '2. ТОННЕЛЬ/ДОСТУП: устройство → SSH ioainet:2222 (пока публично, ключ) → SSH-reverse (bridge.bat + автозагрузка; 8410/8411 на 172.21.0.1) + файл-комбайн нового устройства;',
  '   админ-хосты (core, agents, status, logs, nginx, auth, code, portainer) — NPM «Tunnel only» + SSO 2FA; порты админок — 127.0.0.1/внутри; из интернета админки недоступны.',
  '3. MCP: DSH → 1MCP (mcp-proxy:3050/mcp, только proxy_net) → 5×Яндекс 360 (OAuth), yandex-wiki, context7, serena, playwright, sequential-thinking, docker-mcp, search-mcp, ioainet-mcp, perplexity (ноутбук).',
  '4. ДАННЫЕ: хост-таймеры → restic /opt/backups/restic → Яндекс Диск (своя папка ioainet-backups, свой пароль); Kuma/скрипты → @ioainet_tg_bot + ioainet_alert@stratum.is; dead-man отложен.',
  '5. АГЕНТ/СЕРВИСЫ: dsh → 1MCP; dsh/code → /srv/ioainet/volume (projects/memory/.skills); dsh → ollama:11434; tgbridge (этап 2–3) ↔ Telegram; portal → tgbridge:8098 (если нужно);',
  '6. ИСХОДЯЩИЕ: Telegram API, Яндекс 360/Вики/Диск, Context7, Perplexity (ноутбук), GitHub, LE, SMTP @stratum.is, реестры/apt/Trivy, API моделей. ВНУТРИ: docker.sock — только socket-proxy; секреты :ro.',
  '7. ПОРТАЛ: core.ioainet.io — меню-дерево (проводник), page-hash/коммит/версия, /versions.html, теги, антидубли; страница стека в том же PR; git push ждёт ключ записи в vdovets/ioainet_server.',
], { size: 9.2, fill: C.ink });

parts.push('</svg>');
writeFileSync(out, parts.join('\n'), 'utf8');
console.log('written', out, parts.length, 'elements');
