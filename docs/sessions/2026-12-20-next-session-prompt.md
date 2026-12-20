# Промт новой сессии ioainet (20.12.2026 ~22:40 MSK)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-plan-tree.md` (§9–10)
- `docs/sessions/2026-12-20-second-opinion-vscode-all-tools.md`
- `docs/ioainet-monitoring.md`, `docs/ioainet-mcp.md` §10, `docs/github-ioainet.md`
- `docs/ioainet-telemost-bot-plan.md`, `docs/yandex-360-apps-map.md`, `docs/ioainet-hostkey-smtp-ticket.md`

Состояние: репо `/root/ioainet_io`, main (последний коммит см. `git log`; до этого `d532c57`), VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key `/root/ioainet_deploy_key`. Секреты не печатать/не коммитить; админ-операции — скриптами с бэкапом/проверкой/откатом. T3/R-28: перед изменениями — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, аргумент `query`; sanitized, без секретов/внутренних адресов), ответ сохранить в `docs/sessions`.

Сделано 20.12 22:30–22:35 MSK (не переделывать):
- Kuma push-монитор «mcp-gateway (push)» id=8 (interval 60s, default email id=1); host script `/usr/local/sbin/ioainet-mcp-gateway-push.sh` + timer `ioainet-mcp-gateway-push.timer` (30s), heartbeat UP; backup `/opt/backups/44-kuma-push-20261220T193145Z`; repo scripts `ioainet-44-kuma-push-setup.sh`, `ioainet-44-mcp-gateway-push-host.sh`; push URL 600 `/etc/ioainet/kuma-mcp-gateway-push-url`.
- Универсальный NPM Advanced: `scripts/ioainet-npm-advanced-apply.sh` (`DSH_DOMAIN=... ADV_FILE=... [VERIFY_CMD=...]`) — временная роль admin, бэкап БД, откат advanced_config, возврат roles=[]; нужна активная сессия агента NPM (`scripts/ioainet-npm-agent-login.sh`); пока не запускался.
- GitHub PAT: владелец подтвердил, что не отзывал; проверено 401, файл `/root/.config/ioainet/github_pat` удалён; push через deploy key работает. Social preview НЕ загружен: GitHub API не поддерживает; в Chrome нет доступной сессии (куки v20 ABE). Нужно войти в GitHub в окне Chrome (профиль `chrome-core`, открыт) и загрузить через CDP или вручную `assets/stratum/branding/github-social-preview-1280x640.png`.

Решения владельца 20.12 22:30 (не переспрашивать):
- SMTP Hostkey: владелец сам напишет письмо; спросить/проверить позже, сейчас не отправлять; долг остаётся (API/MCP не решают; риск 1 жалобы на спам → блок; не полагаться на почту Hostkey).
- Токены Yandex: 5 старых MCP-токенов ок, один сервис на 2 проекта; новые не нужны; txt-обмен не требуется. Яндекс 360 (Трекер, `ioainet_smtp`, OAuth-токены, бот Телемоста, Playwright/Serena) — в конец очереди.
- Telegram `@ioainet_tg_bot`, SSH-уведомления, Kuma-монитор `code.ioainet.io` — в конец (пока не плодить).
- Perplexity зависит от ноутбука навсегда (частный IP; массовые IP блокируются) — оба проекта через ноутбук.
- NPM-сессия агента истекает `2026-12-20T23:06Z` (21.12 02:06 MSK): для NPM-изменений сказать владельцу открыть `scripts/ioainet-npm-agent-login.sh`.

Одобрено владельцем 20.12 22:30 (делать 100%, по порядку):
1. Проверить состояние: `git status/log`, `verify-core/infra/dsh`, контейнеры, Kuma (8 мониторов), timer push, плановую ротацию токенов 1MCP после 21.12 04:10 MSK.
2. NPM Advanced: проверить/использовать универсальный скрипт на новом/тестовом хосте при активной сессии; бэкап/откат/roles=[]; без явной нужды прод не менять.
3. Autoheal: заменить широкий allowlist на узкий host-watchdog (скрипт+systemd timer, явный список/метка autoheal=true, отвязать autoheal от socket-proxy-clients, бэкап/откат, тест unhealthy-контейнера); сначала второе мнение Perplexity.
4. 1MCP egress-allowlist по доменам (egress-прокси/DOCKER-USER/файрвол; оставить Yandex/context7; проверить 6 серверов/tools; откат); сначала второе мнение.
5. HITL для изменяющих MCP-инструментов (очередь подтверждений/обёртка: read-only без подтверждения, mutating — approval с точными аргументами, аудит; DSH + VS Code Tier W/X; prompt-injection тест); сначала второе мнение.
6. VS Code staged-контур (по второму мнению): отрезать Portainer API `:9443` от code-server, отдельный короткоживущий токен 1MCP + аудит, Tier R + Perplexity с лимитами, затем Tier W/HITL/DSH-очередь/карантинная память, red-team; Kilo Code/Continue (один) из реестра после аудита; all-scope/all-tools не давать.
7. Позже: Playwright/Serena, план 1.3.x/5.x/6.x/7.x/8.x, Yandex 360, bot/Telegram, SMTP после письма, social preview после входа в GitHub.
8. В конце: отчёт, обнови docs/portal/chronos/journal, коммит+push; «Простыми словами» и «Без ИИ».
