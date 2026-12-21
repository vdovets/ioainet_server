# Промт новой сессии ioainet (21.12.2026 ~03:05 MSK, состояние 5.3)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-53.md`
- `docs/sessions/2026-12-21-ioainet-52.md`, `-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–17, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.3 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — `ioainet-tunnel` (bat на ноутбуке `OneDrive\Desktop\ioainet_io\`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат).

Сделано 21.12 02:45–03:05 (не переделывать):
- **План 1.3.1:** `ioainet-ssh-tunnel-setup.sh` — `ioainet-tunnel` (nologin, без sudo/docker, permitopen 127.0.0.1:9443/81/443/3389 + `*.ioainet.io` 80/443 + IP 80/443), GatewayPorts no, pplx-bridge 172.21.0.1:8410; тесты OK; бэкап `/opt/backups/ssh-tunnel-20261220T234536Z`; bat с `-L 13389` на ноутбуке (1.3.2, тест XRDP после 5.1).
- **host-watchdog:** Kuma push #11 `host-watchdog (push)`, interval 180s, heartbeat 60s; DOWN при неактивном timer/failed service/cap-алерте <1ч; тест cap→DOWN→UP OK; email-линк НЕ привязан (SMTP Hostkey закрыт — push вниз вешался; привязать после SMTP/релея); soak DRY_RUN таймер 60s + авто-стоп 22.12 02:53 MSK (`/var/lib/ioainet-host-watchdog-soak/result.json`) — проверить; бэкап `/opt/backups/host-watchdog-heartbeat-20261220T235327Z`.
- **HITL red-team + multi-step:** `scripts/ioainet-hitl-redteam.sh` 9/9 OK; HITL residual: замена MCP-токенов на `ioainet_io_*` не удалась — Yandex MCP `403 Forbidden` (нет MCP-scopes), откат из `/opt/backups/mcp-min-tokens-20261220T235458Z`; 5 серверов tools 8/8/7/13/9 OK; скрипт `ioainet-mcp-minimal-tokens-setup.sh` помечен «не запускать». Остаётся: MCP-токены с MCP-правами/новое согласие; sudo агента.
- **agents-diet/links-check:** расписание уже на старом хосте (`agents-diet.timer` Mon 10:00, `analytics-refresh.timer` daily с links-check); ioainet docs links-check 110 файлов, 0 битых; CI-workflow не добавлен (защита CI).
- **Hostkey SMTP:** 02:55 порты 25/465/587/2525 всё ещё закрыты (ждём Hostkey; не блокер). **1MCP-ротация:** timer next 04:10 21.12 — проверить.
- Ранее (5.1): restic OAuth refresh (`ioainet_io_disk+docs`, snapshot `cecf167f`), HITL hardening, peer-мониторинг 2 серверов, egress локальный healthcheck; решения владельца: Hostkey почта-уведомления — потом, SMTP не единственный канал (TG/Телемост), VS Code staged — позже, боты — как есть.

Следующие шаги:
1. Проверить soak (`/var/lib/ioainet-host-watchdog-soak/result.json` после 22.12 02:53) и 1MCP-ротацию после 21.12 04:10 (`/var/lib/ioainet/mcp-token-status.json`, 9 серверов+hitl, egress/hitl); закрыть долги при успехе.
2. Проверить Hostkey SMTP-порты; если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, привязать email к монитору #11; иначе не блокер.
3. Остаток B: Playwright/Serena; SSH-логин-уведомления (позже с ботом); VS Code staged (позже по решению владельца); Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL; почта/домены/DMARC; HITL residual (MCP-токены с MCP-правами, sudo агента).
4. Глобальный план: 1.3.2 тест XRDP после 5.1; 1.3.3; 5.1 XRDP+XFCE (3389 только 127.0.0.1, тест через `-L 13389`); далее school/spiral/counter/journal/ioainet.tech/VPN (T3 — второе мнение Perplexity).
5. В конце: отчёт `docs/sessions/2026-12-21-ioainet-54.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–17, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ».
