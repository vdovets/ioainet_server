# Промт новой сессии ioainet (21.12.2026 ~02:10 MSK, состояние 5.0)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-50.md`
- `docs/sessions/2026-12-21-ioainet-49.md`, `-48.md`, `-47.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–15, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.0 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222`; ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized); OCR — `node /workspace/scripts/image-info.mjs --ocr <файл>`.

Сделано 21.12 01:40–02:10 (не переделывать):
- Hostkey: владелец сменил email уведомлений на `info@ioainet.io`, письмо Hostkey отправлено. Агент повторил тест login 01:44–01:51 MSK (`scripts/ioainet-hostkey-api.sh status` → OK/rent); IMAP `info@ioainet.io` — все папки (INBOX/Junk/Sent/Drafts/Trash) 0 писем, уведомление о входе не пришло. Порты с VPS 25/465/587/2525 на 01:44–01:50 всё ещё FAIL. Владельцу: проверить в Hostkey «История использования» ключа (логины 01:44–01:51, IP 82.23.177.216), метод уведомления Email и адрес `info@ioainet.io`; если письма нет — тикет в поддержку Hostkey.
- Egress backstop закрыт (долг §B): `scripts/ioainet-egress-firewall-setup.sh`, `infra/firewall/ioainet-docker-user.sh`; стек mcp-proxy — статические IP egress-сети (dns `.10`, proxy `.11`, relay `.12`), DNS proxy через egress-dns, healthcheck — разрешённый CONNECT `mcp.context7.com:443`; цепочки `IOAINET-EGRESS`/`IOAINET-EGRESS-IN` (DOCKER-USER/INPUT): proxy 443, dns 53, relay только `172.21.0.1:8410`, private/reserved DROP. Проверено: proxy/dns/relay тесты, CONNECT 200/403, 8 MCP-серверов OK, `ufw reload`/повторный guard OK, verify-core/dsh OK; бэкап `/opt/backups/egress-fw-20261220T224654Z`. `ioainet-hardening.sh` берёт guard из `infra/firewall/`.
- Замечание: Perplexity через ноутбук сейчас не отвечает (`sensor_usage` → «Gateway transport failure»/«ноутбук не ответил вовремя»); туннель `pplx-bridge` переподключился 01:48, слушатель 8410 есть, relay→8410 проходит — проверить задачу/локальный pplx-сервис на ноутбуке.
- 1MCP-ротация не наступила: следующая Mon 04:10 MSK, статус `20261220T160623Z` ok.
- Документы: debts, plan-tree (§9, 4.10, §15), отчёт 50, промт, chronos, портал (`core.html`/`plan.html`).

Следующие шаги (по порядку):
1. Спросить владельца: пришло ли письмо Hostkey на info@ / видна ли сессия login в «Истории использования»; пришёл ли ответ Hostkey по портам (проверить 465/587 с VPS). Если порты открыты — тест Kuma email и SMTP AUTH `ioainet_smtp`, закрыть долг. Если нет — T3-альтернатива (релей/внешний SMTP), план Б.
2. 21.12 04:10 MSK — проверить плановую ротацию 1MCP (`/var/lib/ioainet/mcp-token-status.json`, сессии, vscode-ro токен, 9 серверов+hitl, egress/hitl); при необходимости тестовый rotate.
3. Закрывать техдолги `docs/ioainet-debts.md` §B по приоритету: HITL (отдельный approver без sudo/агентских прав; WORM-аудит/hash-chain; pinning схем upstream; лимит pending; requester-id; red-team; multi-step); host-watchdog Kuma heartbeat/soak; Perplexity-туннель ноутбука; egress healthcheck при шуме; VS Code staged; Playwright/Serena; agents-diet/links-check периодически; план 1.3.x/5.x/6.x/7.x/8.x; SSH-уведомления. T3 — второе мнение Perplexity.
4. Боты (Телемост relay `hooks.ioainet.io` T3, DSH API/HITL-кнопки, алерты, Telegram `@ioainet_tg_bot`) — в конце очереди.
5. В конце: отчёт `docs/sessions/2026-12-21-ioainet-51.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–15, chronos, prompt; коммит+push; «Простыми словами» и «Без ИИ».
