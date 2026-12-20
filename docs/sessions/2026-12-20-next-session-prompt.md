# Промт новой сессии ioainet (20.12.2026 ~22:15 MSK)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-plan-tree.md` (§9 «Долги» и §10 «Решения 20.12 22:00»)
- `docs/sessions/2026-12-20-second-opinion-vscode-all-tools.md`
- `docs/ioainet-mcp.md` §10
- `docs/ioainet-monitoring.md`, `docs/github-ioainet.md`
- `docs/sessions/2026-12-20-ioainet-chrome-yandex-map.md`, `docs/yandex-360-apps-map.md`
- `docs/ioainet-telemost-bot-plan.md`, `docs/ioainet-hostkey-smtp-ticket.md`

Состояние: репо `/root/ioainet_io`, main (последний коммит см. `git log`; предыдущий `25a5cc3`), VPS `212.108.82.12:2222` (user `ioainet`, ключ `/root/ioainet_server_key`), push — deploy key `/root/ioainet_deploy_key`; секреты не печатать и не коммитить; админ-операции — скриптами с бэкапом/проверкой/откатом; T3/R-28 — через второе мнение Perplexity (`mcp__gateway__mcp_call` server `laptop`, tool `sensor_ask`, аргумент `query`).

Решения владельца 20.12 22:00 (не переспрашивать):
- SMTP Hostkey снова в долгах: API/MCP не решают; риск «1 жалоба на спам → блок без обсуждения»; не полагаться на почту Hostkey; тикет готов `docs/ioainet-hostkey-smtp-ticket.md`; альтернатива — T3-релей/внешний провайдер по решению.
- Telegram `@ioainet_tg_bot`, SSH-логин-уведомления, Kuma-мониторы code/mcp-gateway — отложены в конец (мониторы не плодить).
- Hostkey 2FA — штатная от сервиса стоит (долг снят); NPM Access List для `core.ioainet.io` — не делать (сайт за тоннелем).
- Perplexity зависит от ноутбука навсегда (нужен частный IP; массовые IP блокируются) — оба проекта только через ноутбук.
- NPM-сессия агента истекает `2026-12-20T23:06Z` (21.12 02:06 MSK): когда понадобится NPM, сказать владельцу открыть `scripts/ioainet-npm-agent-login.sh`.
- Yandex 360 (Трекер, `ioainet_smtp`, OAuth-токены, бот Телемоста, Playwright/Serena) — в конец очереди; токены владелец передаёт txt-файлом.
- GitHub: PAT отозван 20.12 (`/credentials/revoke` 202 → `/user` 401, файл удалён); social preview остаётся: API не поддерживает; владельцу войти в GitHub в Chrome (агент загрузит через CDP) или загрузить вручную `assets/stratum/branding/github-social-preview-1280x640.png`.

Сделай по шагам:
1. Проверь `git status/log`, состояние контейнеров/`verify-core/infra/dsh`, Kuma/Beszel, плановую ротацию токенов 1MCP после 21.12 04:10 MSK.
2. VS Code — единый контур (T3): строго по второму мнению (Tier R VS Code + Perplexity с лимитами; Tier W предложения/HITL; Tier X только DSH; отдельный токен/аудит; отрезать Portainer API `:9443`; egress allowlist; auth code-server/сайдкар; память append-only с provenance; Kilo Code/Continue — один, из реестра после аудита). Сначала шаги 1–2 минимального rollout + red-team (poisoned file/page), потом расширять. Не давать all-scope/all-tools без override/T3.
3. Токены Yandex: если владелец положит `C:\Users\vdove\OneDrive\Desktop\yandex_tokens.txt` (или `yandex360_tokens.txt`), скопировать через laptop-туннель, разобрать по подписям, сохранить в secrets/ (600) / Portainer env с бэкапом и проверкой; Desktop-копию удалить; не печатать.
4. NPM Advanced для новых хостов / Access List не делать; при изменении NPM — только после логина владельца.
5. В конце: отчёт, обнови docs/portal/chronos/journal, коммит+push; в ответе «Простыми словами» и «Без ИИ».
