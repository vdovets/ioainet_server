# Промт новой сессии ioainet (20.12.2026 ~23:40 MSK)

Продолжи ioainet. Сначала прочитай:
- `docs/sessions/2026-12-20-ioainet-45.md` (итог и все долги)
- `docs/ioainet-plan-tree.md` §9–10
- `docs/ioainet-mcp.md` §11, `docs/ioainet-monitoring.md` §4.5, `docs/sessions/2026-12-20-second-opinion-*.md`
- `docs/github-ioainet.md`, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/yandex-360-apps-map.md`, `docs/ioainet-telemost-bot-plan.md`

Состояние: репо `/root/ioainet_io`, main; VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key `/root/ioainet_deploy_key`. Секреты не печатать/не коммитить; админ-операции — скриптами с бэкапом/проверкой/откатом. T3/R-28: перед изменениями — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized без секретов/внутренних адресов), ответ в `docs/sessions`.

Сделано 20.12 22:45–23:40 MSK (не переделывать):
- autoheal → host-watchdog: root timer 30с, `/usr/local/sbin/ioainet-host-watchdog.sh`, `/etc/ioainet/host-watchdog.allowlist` (метка autoheal=true + имя + unhealthy; cooldown 120с, cap 3/1800с); autoheal удалён, POST restart в socket-proxy-clients → 403; e2e пройден; бэкап `/opt/backups/45-host-watchdog-20261220T195424Z`; скрипты `scripts/ioainet-host-watchdog-*.sh`, `infra/host-watchdog/`.
- 1MCP egress-allowlist: mcp-proxy без прямого интернета (`ioainet_proxy_net` + internal `ioainet_mcp_egress_ctl_net` 172.22.0.0/24); egress-proxy (CONNECT allowlist `mcp.360.yandex.net`,`mcp.context7.com`:443, IP-guards, cap 64, 172.22.0.11) + egress-dns (172.22.0.10 — Docker DNS на internal не резолвит внешние имена); env NODE_USE_ENV_PROXY/HTTPS_PROXY/HTTP_PROXY/NO_PROXY; 8 серверов/87 инструментов, read-only OK; скрипты `scripts/ioainet-egress-allowlist-*.sh`; бэкап `/opt/backups/45-egress-20261220T201325Z`.
- HITL: 35 mutating Yandex-инструментов в `disabledTools` (`mcp.json`); `hitl-gate` (hitl_request/status/cancel/list; queue/decisions ro/results/audit; sha256 args+policyHash; TTL 900с; одноразово; worker; egress через egress-proxy; dns 172.22.0.10; токены Yandex из env стека); CLI `/usr/local/sbin/ioainet-hitl.py` (root list/show/approve/deny); e2e пройден; скрипты `scripts/ioainet-hitl-setup.sh`, `-test.sh`, `ioainet-hitl.py`; бэкап `/opt/backups/45-hitl-20261220T202412Z`.
- VS Code шаг 1: code выведен из `portainer_default` в `ioainet_code_net` (только NPM+code; egress сохранён); NPM добавлен; code→portainer:9443 недоступен, npm→code 200, снаружи 403, тоннель 302→auth; verify OK; скрипт `scripts/ioainet-vscode-isolate-setup.sh`; бэкап `/opt/backups/45-vscode-isolate-20261220T202713Z`.
- NPM Advanced скрипт прогнан идемпотентно на dsh (тот же конфиг); исправлена дубли-защита (`NPM_HOST_ID`); verify OK; бэкап `/opt/backups/npm-tempadmin-20261220T194824Z`. В БД NPM мусорные строки id 2 и 6–10 (`.err`) — чистить с бэкапом.

Следующие шаги (по порядку):
1. Проверить плановую ротацию токенов 1MCP (после 21.12 04:10 MSK): `/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, что 1MCP (9 серверов+hitl), egress и hitl работают; при необходимости — тестовый rotate.
2. VS Code staged (второе мнение vscode-all-tools): короткоживущий токен 1MCP + аудит в gateway; Tier R (Kilo Code/Continue — один, после аудита из `docs/registries/vscode-plugins.md`, pin, auto-update off); Perplexity с лимитами для узкого токена/пресета; затем Tier W предложения → HITL-очередь (hitl_request), DSH-очередь + карантинная память, red-team prompt-injection; auth внутри code-server; не давать all-scope/all-tools.
3. Закрыть долги 4.5: NPM мусорные строки (бэкап БД), HITL approver-разделение (сейчас агент имеет sudo), WORM-аудит, requester-id, pinning схем upstream, лимит pending, egress DOCKER-USER для egress-proxy/egress-dns/relay (443/DNS; relay→172.21.0.1:8410), host-watchdog Kuma heartbeat/soak, ssh.socket warning.
4. Дождаться владельца: SMTP Hostkey (тикет напишет сам; при ответе — проверить порты и тест Kuma; альтернатива T3-релей/внешний провайдер); GitHub social preview (вход в GitHub в Chrome chrome-core или вручную); restic своё OAuth-приложение «backups» и решение по переносу репо на Диск.
5. Позже (конец очереди): Playwright/Serena, Kilo Code/Continue, план 1.3.x/5.x/6.x/7.x/8.x (XRDP/Guacamole/school/spiral/counter/journal/ioainet.tech/VPN), Yandex 360 (Трекер, ioainet_smtp, OAuth-токены новых приложений, бот Телемоста), Telegram @ioainet_tg_bot, SSH-уведомления, Kuma-монитор code.ioainet.io, агент-алерты через бота.
6. В конце: отчёт, обновить docs/ioainet-plan-tree.md §9/10 и docs/sessions, коммит+push; «Простыми словами» и «Без ИИ».
