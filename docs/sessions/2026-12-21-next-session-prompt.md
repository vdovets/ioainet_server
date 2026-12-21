# Промт новой сессии ioainet (21.12.2026 ~09:35 MSK, состояние 5.6)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное; A + A2 вопросы без ответа), `docs/sessions/2026-12-21-ioainet-56.md`
- `docs/sessions/2026-12-21-ioainet-55.md`, `-54.md`, `-53.md`, `-52.md`, `-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–20, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.6 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — `ioainet-tunnel` (bat на ноутбуке). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, arguments `{"query": "...", "intent": "quick"}`).

Сделано 21.12 09:28–09:35 (не переделывать):
- **План 6.2 этап 1 (без DNS) — spiral-site:** `scripts/ioainet-spiral-setup.sh`, бэкап `/opt/backups/spiral-site-20261221T062839Z`: статика spiral с old host (8 файлов, 92K) → `/opt/stacks/spiral-site/html`; стек `spiral-site` id=29 (nginx digest, read_only, cap_drop ALL + NET_BIND_SERVICE/SETUID/SETGID/CHOWN, tmpfs, без портов, ioainet_net, лимиты); NPM host id=17 `spiral.stratum.is` → `http://spiral-site:80` (HTTP, без SSL); проверено по Host-заголовку: `/` 200, `/en/` 200, `/history.html` 200, security headers. DNS пока старый `82.23.177.216`, старый сайт не тронут.
- **Этап 2 готов:** `scripts/ioainet-spiral-tls-setup.sh` — проверяет DNS, выпускает LE, включает ssl_forced+HTTP/2, проверяет HTTPS 200/редирект/headers; при старом DNS выходит без изменений (проверено).
- **Долги/вопросы:** A — XRDP владельцу (пароль `ioainet-desktop` + RDP-тест), spiral DNS (сменить A на `212.108.82.12`, TTL 300, старый `82.23.177.216` для отката); A2 — restic app «backups», HITL sudo + MCP-токены (OAuth с MCP-правами), school старый `ai-school.offlinenet.io`/HSTS/CSP, VS Code staged когда, Hostkey API IP ACL, school ACL (`secrets/school_acl.txt`).
- Ранее: school.ioainet.io (5.5) — стек 28, ACL 3, LE 14, host 16, снаружи 401/тоннель 200; 1MCP-ротация (5.4) проверена; XRDP+XFCE (5.4) на 127.0.0.1:3389 (пароль залочен); host-watchdog soak до 22.12 02:53; restic OAuth refresh; HITL hardening/red-team; ioainet-tunnel.

Следующие шаги:
1. Проверить soak 22.12 02:53 (`/var/lib/ioainet-host-watchdog-soak/result.json`); heartbeat #11 UP.
2. Если владелец сменил DNS `spiral.stratum.is` → `212.108.82.12`: `bash scripts/ioainet-spiral-tls-setup.sh` (LE, SSL, проверки HTTPS/HTTP→HTTPS); закрыть 6.2.1/6.2.2; старый сайт не удалять до проверки.
3. Владельцу: пароль `ioainet-desktop` + RDP-тест; school ACL-креды — `secrets/school_acl.txt`; ответы на A2 (restic app, HITL sudo/MCP-токены, school старый сайт/HSTS/CSP, VS Code staged, Hostkey IP ACL).
4. Hostkey SMTP: проверить порты 25/465/587/2525; если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, привязать email к монитору #11; иначе не блокер.
5. Остаток B: Playwright/Serena; SSH-логин-уведомления (позже с ботом); VS Code staged; Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL; почта/домены/DMARC; HITL residual; host-watchdog email-линк; school HSTS/CSP.
6. Глобальный план: 6.3 counter/journal/sites (counter — деплой только после решения владельца; DNS-резерв `counter` без маршрута; сайты портала по portal-rules; `ioainet.tech` — в самом конце); 7.x VPN (T3, имена без `vpn`, WireGuard/AmneziaWG/Xray, stop/go); 8.x финальный аудит; 5.2 Guacamole — позже/по потребности; 1.3.3 — по потребности.
7. В конце: отчёт `docs/sessions/2026-12-21-ioainet-57.md`, обновить `docs/ioainet-debts.md` (A/A2/B), plan-tree §9–20, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ»; вывести все долги и вопросы без ответа.
