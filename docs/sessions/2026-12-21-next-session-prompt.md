# Промт новой сессии ioainet (21.12.2026 ~09:30 MSK, состояние 5.5)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-55.md`
- `docs/sessions/2026-12-21-ioainet-54.md`, `-53.md`, `-52.md`, `-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–19, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.5 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — `ioainet-tunnel` (bat на ноутбуке). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, argument `query` + `intent`).

Сделано 21.12 09:18–09:30 (не переделывать):
- **Действия владельца внесены в долги A:** `XRDP: действие владельца` — задать пароль `ioainet-desktop` (`sudo passwd ioainet-desktop`), запустить bat и проверить RDP на `127.0.0.1:13389`.
- **План 6.1 school — закрыт** (`scripts/ioainet-school-setup.sh`, бэкап `/opt/backups/school-20261221T062259Z`): T3 Perplexity — go с условиями (скан html чист, read-only/cap_drop, sw.js no-store, Basic auth без pass_auth, 81 loopback, 401 не кэшируется). Стек `school` id=28 (nginx:1.27-alpine digest, read_only, cap_drop ALL + NET_BIND_SERVICE/SETUID/SETGID/CHOWN, tmpfs, без портов, ioainet_net, лимиты 0.25/128M/100); html ai-school с old host (21 файл) → `/opt/stacks/school/html`; nginx security headers, HTML/sw no-store, assets no-cache, manifest `application/manifest+json`; NPM ACL `school` id=3 (Basic auth; креды в `secrets/school_acl.txt` 600), LE cert id=14 (до 21.03.2027), proxy host id=16 (`school.ioainet.io` → http://school:80, SSL forced, HTTP/2, block_exploits); проверено: снаружи HTTPS 401 (TLS валиден), по тоннелю без auth 401 / с auth 200, 10 страниц/ассетов 200, sw.js no-store, manifest type OK, NPM 81 loopback; прогресс — клиентский `assets/progress.js` (localStorage).
- Ранее (5.4): 1MCP-ротация 04:10 проверена (9 серверов OK, следующая 24.12 04:10), XRDP+XFCE на 127.0.0.1:3389 (ioainet-desktop без sudo/docker, пароль залочен — владельцу задать), RDP+XFCE тест OK, туннель 13389→RDP OK, 1.3.2 закрыт; (5.3) host-watchdog heartbeat/алерт + soak; HITL red-team 9/9; agents-diet/links-check уже на старом хосте; (5.2) ioainet-tunnel/sshd Match; (5.1) restic OAuth refresh, HITL hardening, peer-мониторинг, egress healthcheck.

Следующие шаги:
1. Проверить soak 22.12 02:53 (`/var/lib/ioainet-host-watchdog-soak/result.json`); heartbeat #11 UP.
2. Владельцу: пароль `ioainet-desktop` + RDP-тест; school ACL-креды — `secrets/school_acl.txt` (при желании сменить в NPM UI).
3. Hostkey SMTP: проверить порты 25/465/587/2525; если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, привязать email к монитору #11; иначе не блокер.
4. Остаток B: Playwright/Serena; SSH-логин-уведомления (позже с ботом); VS Code staged (позже по решению); Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL; почта/домены/DMARC; HITL residual (MCP-токены с MCP-правами, sudo агента); host-watchdog email-линк; school HSTS/CSP — после наблюдения; старый ai-school.offlinenet.io не трогали.
5. Глобальный план: 6.2 spiral.stratum.is (DNS/TLS/страницы — T3, DNS отдельно с TTL/откатом, старый сайт не ломать; владелец/доступ к reg.ru); 6.3 counter/journal/sites; 7.x VPN (T3, имена без vpn, отдельный порт, WireGuard/Xray, stop/go); 8.x финальный аудит; 5.2 Guacamole — позже/по потребности; 1.3.3 — по потребности.
6. В конце: отчёт `docs/sessions/2026-12-21-ioainet-56.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–19, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ».
