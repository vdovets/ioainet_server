#!/usr/bin/env node
// Генератор docs/architecture.svg — блок-схема контура offlinenet.io (снимок 19.12.2026).
// Запуск: node scripts/render-architecture.mjs [out.svg]
import { writeFileSync } from 'node:fs';

const out = process.argv[2] || new URL('../docs/architecture.svg', import.meta.url).pathname;
const W = 1920, H = 1500;
const C = {
  ink: '#1f2937', muted: '#475569', line: '#94a3b8', soft: '#f8fafc',
  ext: '#eef2f7', edge: '#fdf1e0', proxy: '#eaf3ea', inner: '#f1ecf7',
  host: '#f7f5ef', backup: '#fdeeea', ctrl: '#e9f1fb', data: '#eef7f6',
  white: '#ffffff', accent: '#0f766e', warn: '#b45309',
};
const parts = [];
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

const svgOpen = () => {
  parts.push(`<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" font-family="'DejaVu Sans',Arial,sans-serif">
<defs>
  <marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#475569"/></marker>
</defs>
<rect x="0" y="0" width="${W}" height="${H}" fill="#f7f6f2"/>
<text x="40" y="38" font-size="22" font-weight="bold" fill="${C.ink}">offlinenet.io — карта инфраструктуры (снимок 19.12.2026)</text>
<text x="40" y="59" font-size="12" fill="${C.muted}">Хост stratum · Ubuntu 26.04.1 · 6 vCPU / 12 GB / 151 GB · IP 82.23.177.216 · 43 контейнера / 23 compose-группы · источник: живой сервер + vdovets/Stratum</text>`);
};

function rect(x, y, w, h, { fill = C.white, stroke = C.line, rx = 8, sw = 1.2, dash = '' } = {}) {
  parts.push(`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${rx}" fill="${fill}" stroke="${stroke}" stroke-width="${sw}"${dash ? ` stroke-dasharray="${dash}"` : ''}/>`);
}
function text(x, y, lines, { size = 10.5, weight = 'normal', fill = C.ink, anchor = 'start', mono = false } = {}) {
  const ls = Array.isArray(lines) ? lines : [lines];
  ls.forEach((s, i) => {
    parts.push(`<text x="${x}" y="${y + i * (size + 3)}" font-size="${size}" font-weight="${weight}" fill="${fill}" text-anchor="${anchor}"${mono ? ' font-family="\'DejaVu Sans Mono\',Consolas,monospace"' : ''}>${esc(s)}</text>`);
  });
}
function band(x, y, w, h, title) {
  rect(x, y, w, h, { fill: 'none', stroke: '#cbd5e1', rx: 12, sw: 1.2, dash: '6 5' });
  text(x + 12, y + 18, title, { size: 11, weight: 'bold', fill: C.muted });
}
function box(x, y, w, h, title, lines, { fill = C.white, stroke = C.line, titleFill = C.ink, size = 9.5 } = {}) {
  rect(x, y, w, h, { fill, stroke });
  text(x + 9, y + 16, title, { size: 11.5, weight: 'bold', fill: titleFill });
  if (lines && lines.length) text(x + 9, y + 30, lines, { size });
}
function edge(points, label, { labelX, labelY, dash = '', color = '#475569' } = {}) {
  const d = points.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p[0]} ${p[1]}`).join(' ');
  parts.push(`<path d="${d}" fill="none" stroke="${color}" stroke-width="1.6"${dash ? ` stroke-dasharray="${dash}"` : ''} marker-end="url(#arrow)"/>`);
  if (label) {
    const lx = labelX ?? (points[0][0] + points[points.length - 1][0]) / 2;
    const ly = labelY ?? (points[0][1] + points[points.length - 1][1]) / 2 - 5;
    parts.push(`<text x="${lx}" y="${ly}" font-size="10" fill="${color}" text-anchor="middle" style="paint-order:stroke;stroke:#f7f6f2;stroke-width:4px">${esc(label)}</text>`);
  }
}

svgOpen();

// ── Внешний мир ──────────────────────────────────────────────────────────────
band(40, 72, 580, 178, 'ВНЕШНИЙ МИР');
box(55, 96, 250, 52, 'Браузер владельца', ['agents / core / status / logs / btc'], { fill: C.ext });
box(320, 96, 285, 52, 'Telegram', ['чаты и темы = сессии DSH', 'бот @stratumagent_bot'], { fill: C.ext });
box(55, 156, 250, 52, 'Внешние отправители', ['hooks (HMAC) · MCP (токен)', 'API · формы · TradingView'], { fill: C.ext });
box(320, 156, 285, 52, 'DNS: reg.ru + icedns', ['*.offlinenet.io → 82.23.177.216', 'MX/SPF/DKIM/DMARC — reg.ru'], { fill: C.ext });
box(55, 216, 550, 30, 'Браузеры посетителей журнала / публичных страниц (counter)', [], { fill: C.ext, size: 9 });

// ── Вход ─────────────────────────────────────────────────────────────────────
band(640, 72, 580, 178, 'ВХОД / EDGE');
box(655, 96, 550, 62, 'NPM — nginx-proxy-manager:2.17.1 (контейнер infra)', [
  '80/443 · TLS Let\u2019s Encrypt · HSTS · block-exploits · WebSocket · ACL Stratum_admin (Basic)',
  'core→portal:80 · agents→dsh:3080 · status→kuma:3001 · logs→dozzle:8080 · searxng→search:8080',
  'btc→btc-dashboard:8099 · plane→plane-proxy:80 · mcp→stratum-mcp · hooks→ingress:8099',
], { fill: C.edge });
box(655, 170, 260, 58, 'SSH :2222', ['пользователь agent, только ключ', 'PermitRootLogin prohibit-password', 'UFW: 2222/80/443'], { fill: C.edge, size: 9 });
box(935, 170, 270, 58, 'x-ui :8443 (REALITY)', ['резервный VPN, панель 127.0.0.1:2053', 'Docker-publish обходит ufw — помнить'], { fill: C.edge, size: 9 });

// ── Управление и контроль ────────────────────────────────────────────────────
band(1240, 72, 640, 178, 'УПРАВЛЕНИЕ И КОНТРОЛЬ');
box(1255, 96, 300, 56, 'GitHub: vdovets/Stratum', ['infra/ · scripts/ · docs/ · PR/CI', 'релизы: тег <проект>-v<версия>'], { fill: C.ctrl });
box(1575, 96, 290, 56, 'Portainer CE :9443 (контейнер)', ['API-токен /run/secrets/portainer-token', 'live compose: /data/compose/<id>/…'], { fill: C.ctrl });
box(1255, 162, 610, 42, 'Публичные маршруты Portainer (infra.) и code-server (code.) выключены 18.12 — доступ через SSH-туннель/VPN', [], { fill: C.ctrl, size: 9.5 });
box(1255, 214, 610, 30, 'NPM-панель: nginx.offlinenet.io (логин + 2FA) · Kuma: status.offlinenet.io · Beszel: beszel.offlinenet.io', [], { fill: C.ctrl, size: 9 });

// ── Хост и Docker ────────────────────────────────────────────────────────────
rect(40, 270, 1190, 975, { fill: C.host, stroke: '#94a3b8', rx: 14, sw: 1.6 });
text(55, 290, 'ХОСТ stratum · Ubuntu 26.04.1 LTS · 6 vCPU / 12 GB / 151 GB · Docker 29 · live-restore · default-address-pools 172.20.0.0/16 (size 24)', { size: 11.5, weight: 'bold' });
text(55, 306, 'UFW active (2222/80/443; 172.20.0.1:8099/8410/8411/11434 из 172.20.0.0/16) · fail2ban · auditd (6 правил) · unattended-upgrades · swap 2×4G · BBR / swappiness 10', { size: 9.5, fill: C.muted });

// proxy_net
rect(55, 318, 1160, 470, { fill: C.proxy, stroke: '#86a789', rx: 10, sw: 1.3 });
text(68, 336, 'proxy_net — 172.20.0.0/24 (Docker external) · имя контейнера = DNS-имя · все публичные сервисы', { size: 11, weight: 'bold', fill: '#22543d' });
const SX = (c) => 70 + c * 228, SY = (r) => 346 + r * 84, SW = 214, SH = 68;
const S = (c, r, title, lines, opt = {}) => box(SX(c), SY(r), SW, SH, title, lines, opt);

S(0, 0, 'dsh — DSH web', ['stratum/dsh:0.2.2-rc.5-pwm3', 'agents.offlinenet.io :3080', '/workspace + /root/.dsh + /run/secrets:ro']);
S(1, 0, 'tgbridge — Telegram-мост', ['stratum/dsh:…pwm · тонкий клиент', 'HTTP /api + WS /api/remote.mux', ':8098 /health /tags /inventory']);
S(2, 0, 'tgbridge-test', ['stratum/dsh:…pwm', 'полигон второго бота', 'в публичный статус не входит']);
S(3, 0, 'portal — nginx:1.27', ['core.offlinenet.io (ACL)', '69 страниц + live JSON', 'статика из /opt/stacks/portal/html']);
S(4, 0, 'kuma — uptime-kuma:2.5.12', ['status.offlinenet.io', 'мониторы + push бэкапов', 'алерты → Telegram']);

S(0, 1, 'dozzle v8.14.12', ['logs.offlinenet.io (ACL)', 'логи контейнеров', 'docker.sock:ro']);
S(1, 1, 'beszel 0.21.2 + agent', ['beszel.offlinenet.io', 'агент: host-сеть + docker.sock', 'CPU/RAM/диск/сеть']);
S(2, 1, 'search — searxng (digest)', ['searxng.offlinenet.io (ACL)', 'метапоиск, JSON API', 'том search_cache']);
S(3, 1, 'search-mcp node:22', ['MCP-поиск + история', ':8080/mcp', 'app: infra/search-mcp']);
S(4, 1, 'stratum-mcp node:24', ['MCP-мост к данным проекта', 'mcp.offlinenet.io / api.stratum.is', 'токены: secrets/tokens.json']);

S(0, 2, 'stt — whisper small', ['openai-whisper-asr (digest)', 'голос → текст, :9000/asr', 'кеш /opt/stacks/stt/cache']);
S(1, 2, 'ingress node:22', ['hooks.offlinenet.io/v1/events', 'HMAC по сырому телу, X-Source,', 'Idempotency-Key, 256КБ, карантин']);
S(2, 2, 'plane-hook node:22', ['события Plane → агент', 'сеть plane_default + proxy_net', 'секреты plane-hook/secrets']);
S(3, 2, 'counter python:3.13-slim', ['counter.offlinenet.io (публичный)', 'GeoIP + salt', 'счётчик посещений журнала']);
S(4, 2, 'btc-dashboard :8099', ['stratum/btc-dashboard:0.2.1', 'btc.offlinenet.io (ACL)', 'читает btc_btc_internal']);

S(0, 3, 'code — code-server 4.146', ['code.offlinenet.io ВЫКЛ (18.12)', 'доступ через туннель', '/opt/stacks/code/{projects,data}']);
S(1, 3, 'school nginx:1.27', ['ai-school.offlinenet.io (ACL)', 'статический сайт', '/opt/stacks/school']);
S(2, 3, 'spiral-site nginx:1.27', ['spiral.stratum.is', 'витрина Spiral Stratum', '/opt/stacks/spiral-site']);
S(3, 3, 'stub nginx:1.27', ['stratum.is + www', 'stratumuniverse.com / stratumworld.com', 'one./ai.stratum.is — заглушки']);
S(4, 3, 'ollama (ollama:latest)', ['172.20.0.1:11434 — не интернет', 'локальная LLM', 'том ollama_ollama-models']);

S(0, 4, 'autoheal 1.2.0', ['рестарт unhealthy-контейнеров', 'метка autoheal=true', 'docker.sock']);
S(1, 4, 'dsh-laptop-proxy (node:22)', ['172.20.0.1:8410/8411', 'мост к ноутбуку', 'SOCKS/XRDP-туннели']);
S(2, 4, 'memory-index (stratum/dsh)', ['ночной индекс памяти', 'тот же /workspace', 'по таймеру']);
S(3, 4, 'spiral-gateway (stratum/dsh)', ['шлюз Spiral → Plane', 'config.json + plane.env']);
box(SX(4), SY(4), SW, SH, 'NPM/Portainer — вне сетки', ['npm: jc21/nginx-proxy-manager:2.17.1', 'portainer: portainer-ce:2.45.5', 'оба в proxy_net'], { fill: C.white, size: 8.8 });

// Внутренние сети хоста
rect(55, 800, 580, 290, { fill: C.inner, stroke: '#9b87b8', rx: 10 });
text(68, 820, 'plane_default — Plane CE (13 контейнеров, тома plane_*)', { size: 11, weight: 'bold', fill: '#4c1d95' });
box(70, 832, 270, 55, 'plane-proxy-1 :80', ['вход plane.offlinenet.io', 'также в proxy_net'], { fill: C.white, size: 9.3 });
box(350, 832, 270, 55, 'plane-web / admin / space / live', ['frontend: stable'], { fill: C.white, size: 9.3 });
box(70, 895, 270, 55, 'plane-api / worker / beat / migrator', ['makeplane/plane-backend:stable'], { fill: C.white, size: 9.3 });
box(350, 895, 270, 55, 'plane-plane-db (postgres:15.7)', ['+ redis (valkey 7.2) + mq (rabbitmq 3.13)'], { fill: C.white, size: 9.3 });
box(70, 958, 550, 55, 'plane-plane-minio-1 (pgsty/silo)', ['объекты: plane_uploads, анонимный том; логи plane_logs_*; proxy_config/data'], { fill: C.white, size: 9.3 });
box(70, 1021, 550, 55, 'plane-hook (отдельный compose)', ['события Plane; сеть plane_default + proxy_net; секреты plane-hook/secrets'], { fill: C.white, size: 9.3 });

rect(650, 800, 250, 290, { fill: C.inner, stroke: '#9b87b8', rx: 10 });
text(663, 820, 'btc_btc_internal', { size: 11, weight: 'bold', fill: '#4c1d95' });
box(665, 832, 220, 55, 'btc-db', ['timescale/timescaledb:2.31.2-pg17', '/opt/stacks/btc/pgdata'], { fill: C.white, size: 9.3 });
box(665, 895, 220, 55, 'btc-collector', ['stratum/btc-collector:0.1.2', 'дамп 03:10 в btc/backup'], { fill: C.white, size: 9.3 });
box(665, 958, 220, 118, 'БД наружу не смотрит', ['btc-dashboard и btc-collector', 'дополнительно в proxy_net', 'секрет db_password — файлом', 'TimescaleDB, healthcheck'], { fill: C.white, size: 9.3 });

rect(915, 800, 225, 155, { fill: C.inner, stroke: '#9b87b8', rx: 10 });
text(928, 820, 'x-ui_xui_net', { size: 11, weight: 'bold', fill: '#4c1d95' });
box(930, 832, 195, 55, 'x-ui (ghcr.io/mhsanaei/3x-ui)', ['v3.12.0 · :8443 REALITY', 'панель 127.0.0.1:2053'], { fill: C.white, size: 9 });
box(930, 895, 195, 48, 'резервный VPN', ['данные: /opt/stacks/x-ui/db'], { fill: C.white, size: 9 });

rect(915, 965, 225, 125, { fill: C.proxy, stroke: '#86a789', rx: 10 });
text(928, 985, 'ollama_default', { size: 11, weight: 'bold', fill: '#22543d' });
box(930, 997, 195, 80, 'ollama', ['ollama:latest', 'порт 172.20.0.1:11434', 'том ollama_ollama-models', 'не публикуется в интернет'], { fill: C.white, size: 9 });

// Правая колонка: бэкапы, наблюдение, данные, портал
rect(1240, 270, 640, 225, { fill: C.backup, stroke: '#d6a99b', rx: 10 });
text(1254, 292, 'БЭКАПЫ И ВОССТАНОВЛЕНИЕ (хост, systemd)', { size: 11.5, weight: 'bold', fill: '#7c2d12' });
text(1254, 310, [
  'stratum-backup.timer 03:30 → restic /opt/backups/restic (7д / 4нед / 6мес)',
  'stratum-offsite.py → Яндекс Диск: части 250МБ + манифест/sha256, 7 комплектов',
  'backup-freshness (ежечасно, порог 36ч) + backup-drift 05:22 → push в Kuma',
  'plane-db-dump 03:00 · plane-minio-mirror 03:05 · btc-db-dump 03:10',
  'restore-drill 15-е 04:30: файлы + sha256 + PRAGMA integrity + Plane/BTC + MinIO',
  'исключено: stt/cache, stt/data, geoip*.csv (~850МБ), *.log',
  'секрет: /root/.restic-pass (600) + менеджер паролей; офсайт — Яндекс Диск',
], { size: 9.6 });

rect(1240, 505, 640, 225, { fill: C.data, stroke: '#8bb8b1', rx: 10 });
text(1254, 527, 'НАБЛЮДЕНИЕ И ОБСЛУЖИВАНИЕ', { size: 11.5, weight: 'bold', fill: '#134e4a' });
text(1254, 545, [
  'stratum_dispatcher_collect.py (таймер 60с) → /var/lib/stratum/dispatcher/*.json',
  'копии → portal/html/{admin,dispatcher}/status.json → /admin.html, /dispatcher.html',
  'Kuma: сервисы + push бэкапов + срок сертификатов −21д → алерты Telegram',
  'Beszel (host, docker.sock) · Dozzle (docker.sock:ro) · портал live-страницы',
  'trivy-scan вс 05:00 · host-patches 1-е вс 04:30 · audit.timer / auditd / access-audit',
  '52 systemd-таймера · unattended-upgrades · fail2ban · ufw · SSH только ключ',
  'диспетчер: PSI / RAM+swap / контейнеры / алерты; правила ufw — только рекомендации',
], { size: 9.6 });

rect(1240, 740, 640, 225, { fill: C.soft, stroke: '#b6c2cf', rx: 10 });
text(1254, 762, 'ДАННЫЕ, СЕКРЕТЫ, ДОСТУП', { size: 11.5, weight: 'bold', fill: C.ink });
text(1254, 780, [
  '/srv/stratum/volume → /workspace (репо Stratum, inbox, симлинки ключей)',
  '/opt/stacks/<стек>/… — конфиги и данные; /opt/stacks/dsh/{home,secrets}',
  'секреты — файлы 600 + Portainer Env; в git не попадают; check-secrets перед PR',
  'ключи: SSH stratum/agent, GitHub deploy; 2FA: NPM, reg.ru, Hostkey',
  'Portainer API-токен в /run/secrets; NPM API — через контейнер npm',
  'кастомные образы stratum/* собираются локально (Dockerfile в репо)',
], { size: 9.6 });

rect(1240, 975, 640, 270, { fill: C.ctrl, stroke: '#9db8d6', rx: 10 });
text(1254, 997, 'ПОРТАЛ core.offlinenet.io — 69 страниц (docs/portal/registry.json)', { size: 11.5, weight: 'bold', fill: '#1e3a8a' });
text(1254, 1015, [
  'NPM: core.offlinenet.io → portal:80, ACL Stratum_admin (Basic)',
  'Инфраструктура: /admin /dispatcher /resources /monitoring /backup /dns /mail /recovery /engine',
  'Контроль: /rules /scripts /inventory /inventory-engine /control /plugins /security /sessions',
  '  /releases /code-review /registry /recon /incidents /backlog /commands /github /coordination',
  'DSH/бот: /dsh /agent /mcp /tools /perplexity /second-opinion /memory /models /catalog',
  'Сборка: docs/portal/build.py + registry.json → /opt/stacks/portal/html',
  'Прокси в tgbridge:8098: /tags/export, /inventory/state|run|schedule, /scripts/state|toggle',
  'HTML с no-store; JS только на живых страницах (tags/admin/dispatcher)',
], { size: 9.6 });

// ── Связи ────────────────────────────────────────────────────────────────────
edge([[305, 122], [655, 122]], 'HTTPS (браузер → NPM)', { labelX: 480, labelY: 112 });
edge([[305, 182], [655, 150]], 'HTTPS: hooks / MCP / API', { labelX: 480, labelY: 174 });
edge([[605, 182], [655, 138]], '', { dash: '4 4' });
text(620, 148, 'DNS A', { size: 9, fill: C.muted, anchor: 'middle' });
edge([[605, 231], [655, 155]], '', {});
text(640, 250, 'HTTPS', { size: 9, fill: C.muted, anchor: 'middle' });
// Telegram → tgbridge
edge([[462, 148], [462, 262], [410, 262], [410, 346]], 'Telegram Bot API (исходящий)', { labelX: 545, labelY: 258 });
// tgbridge → dsh
edge([[300, 380], [286, 380]], '', {});
text(293, 370, 'HTTP/WS', { size: 8.5, anchor: 'middle' });
// NPM → proxy_net (fan-out)
edge([[900, 158], [900, 318]], 'HTTPS → upstream по имени сервиса:порт в proxy_net', { labelX: 900, labelY: 264 });
// search-mcp → searxng
edge([[752, 463], [742, 463]], '', {});
text(744, 455, 'JSON', { size: 8.5, anchor: 'middle' });
// proxy_net → plane_default
edge([[640, 788], [640, 800]], '', {});
// proxy_net → btc_btc_internal
edge([[860, 788], [790, 800]], '', {});
// GitHub → Portainer
edge([[1555, 124], [1575, 124]], 'PR/скрипты', { labelX: 1565, labelY: 114 });
// GitHub → host (IaC)
edge([[1410, 152], [1410, 270]], 'IaC: infra/, scripts/', { labelX: 1410, labelY: 258 });
// Portainer → host
edge([[1720, 152], [1720, 270]], 'API-токен → docker.sock (стеки)', { labelX: 1720, labelY: 258 });

// ── Нижняя полоса: текстовые связи ──────────────────────────────────────────
rect(40, 1260, 1840, 210, { fill: C.white, stroke: '#cbd5e1', rx: 10 });
text(55, 1282, 'СВЯЗИ (кратко)', { size: 11.5, weight: 'bold' });
text(55, 1300, [
  '1. DNS *.offlinenet.io A 82.23.177.216 → NPM :443 (TLS/ACL) → proxy_net: core→portal:80 · agents→dsh:3080 · status→kuma:3001 · logs→dozzle:8080 · searxng→search:8080 · btc→btc-dashboard:8099',
  '   · plane→plane-proxy:80 · mcp→stratum-mcp:8090 · hooks→ingress:8099 · ai-school→school:80 · counter→counter:8080 · nginx→npm:81 (панель).',
  '2. Браузер владельца → agents.offlinenet.io → dsh:3080 (токен). Telegram → tgbridge → HTTP /api + WS /api/remote.mux → dsh. Голос: tgbridge → stt:9000/asr.',
  '3. Агент → search-mcp:8080/mcp → searxng:8080 (JSON). Внешние события: hooks → ingress:8099 (HMAC, X-Source, Idempotency-Key, 256КБ, rate limit) → inbox/events → карточка в Telegram;',
  '   ход агента — только по человеку или белому списку пассивных типов. MCP наружу: mcp.offlinenet.io / api.stratum.is → stratum-mcp:8090 (токены).',
  '4. Plane: plane.offlinenet.io → plane-proxy:80 → plane_default (web/admin/space/live → api/worker/beat/migrator → pg/redis/mq/minio); plane-hook связывает Plane с агентом.',
  '5. BTC: btc-dashboard → btc_btc_internal (btc-db TimescaleDB + btc-collector). БД наружу не смотрит. 6. Хост: systemd-таймеры → restic → Яндекс Диск; Kuma push/алерты;',
  '   dispatcher collector → JSON портала; Portainer API + live compose; GitHub PR/CI → скрипты. 7. Периметр: снаружи NPM 80/443, SSH 2222 (ключ), x-ui 8443; 2053/3389 — loopback;',
  '   11434/8099/8410/8411 — 172.20.0.1 (docker). Docker-publish обходит ufw — учитывать при переносе.',
], { size: 10.2, fill: C.ink });

parts.push('</svg>');
writeFileSync(out, parts.join('\n'), 'utf8');
console.log('written', out, parts.length, 'elements');
