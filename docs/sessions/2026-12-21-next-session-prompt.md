# Промт новой сессии ioainet (21.12.2026 ~00:55 MSK)

Продолжи ioainet. Сначала прочитай:
- `docs/sessions/2026-12-21-ioainet-47.md` (итог: Hostkey, ioainet_smtp, бот Телемоста, NPM cleanup, ssh.socket, GitHub-инструкция)
- `docs/sessions/2026-12-21-ioainet-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–12, `docs/yandex-360-apps-map.md`, `docs/ioainet-telemost-bot-scenarios.md`
- `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-mcp.md` §11, `docs/ioainet-monitoring.md` §4.5

Состояние: репо `/root/ioainet_io`, main (посл. коммит 4.7 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key `/root/ioainet_deploy_key`; старый хост offlinenet — `agent@172.20.0.1:2222` через `/run/secrets/ssh/id_ed25519_stratum`; ноутбук владельца — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized), ответ в `docs/sessions`.

Сделано 21.12 00:20–00:55 (не переделывать):
- Hostkey ответ разобран: нужны A-запись (вариант `mail.stratum.is`→212.108.82.12 в icedns, или `mailer.ioainet.io`→212.108.82.12 в reg.ru), PTR в панели Hostkey и ответ с причиной/доменом. Шаги и текст — `docs/ioainet-hostkey-smtp-ticket.md`, `Hostkey_SMTP_тикет.txt` на рабочем столе; A/PTR — блокер доступа (у агента нет icedns/reg.ru/Hostkey-панели).
- ioainet_smtp создан (Почта•IMAP/POP3/SMTP): `secrets/yandex_ioainet_smtp.env`, метаданные `secrets/yandex_app_passwords.json`, файл владельца; AUTH проверить после открытия портов.
- Бот `ioainet_io_bot` создан: bot_id `7640ce06-82fd-98d7-4a79-0ed98745f7a6`, login `yndx-mssngr-EZNdN4luDU-bot`, org 8682704; токен `secrets/telemost_bot.json`; `self/get` 200, webhook нет, внешние чаты off. Сценарии и «один/два бота» — `docs/ioainet-telemost-bot-scenarios.md` (рекомендация: один бот + allowlist в relay; второй — по необходимости).
- Трекер — не нужен (решение владельца).
- NPM DB cleanup выполнен: удалены 6 soft-deleted строк (id 2,6,7,8,9,10) + `.conf.err`; бэкап `/opt/backups/npm-db-cleanup-20261220T212718Z`; 8 активных хостов, nginx -t ok, снаружи 403; скрипт `scripts/ioainet-npm-db-cleanup-setup.sh`.
- ssh.socket drop-in fix: `ListenStream=2222`, бэкап `/opt/backups/ssh-socket-fix-20261220T212736Z`, verify чисто; скрипт `scripts/ioainet-ssh-socket-fix-setup.sh`.
- GitHub-инструкция владельцу (social preview через вход в Chrome `chrome-core`/вручную; fine-grained PAT в `C:\Users\vdove\ioainet\github_token.txt`) — в `docs/sessions/2026-12-21-ioainet-47.md`.

Следующие шаги (по порядку):
1. Узнать у владельца: добавлены ли A+PTR и отправлен ли ответ Hostkey (или выдать доступ к icedns/reg.ru и панели Hostkey). После — проверить порты 465/587 с нового VPS, AUTH с `ioainet_smtp`, тест Kuma; при отказе — T3-релей/внешний SMTP.
2. Проверить плановую ротацию 1MCP после 21.12 04:10 MSK (`/var/lib/ioainet/mcp-token-status.json`, сессии, vscode-ro, 9 серверов+hitl, egress/hitl).
3. Бот: T3-второе мнение; `telemost-bot-relay` (read_only, cap_drop, секрет вебхука/подпись, allowlist, rate-limit) + NPM-хост `hooks.ioainet.io` + push-монитор Kuma; webhook `self/update`; тест sendText владельцу; затем DSH API/HITL-кнопки и часть алертов Kuma.
4. GitHub: если владелец зашёл в GitHub в Chrome — загрузить `assets/stratum/branding/github-social-preview-1280x640.png`; если дан PAT — забрать из `C:\Users\vdove\ioainet\github_token.txt` в секреты и применить.
5. Закрывать остальные долги §9: VS Code staged (токен/аудит/Tier R/Tier W+HITL/red-team), HITL approver без sudo/WORM/pinning/лимит pending, egress DOCKER-USER для egress-proxy/egress-dns/relay, host-watchdog Kuma heartbeat/soak, restic OAuth «backups»/перенос на Диск, Playwright/Serena, план 1.3.x/5.x/6.x/7.x/8.x, Telegram, SSH-уведомления, Kuma-монитор code.ioainet.io, бот-алерты, agents-diet/links-check.
6. В конце: отчёт, обновить `docs/ioainet-plan-tree.md` §9–12 и docs/sessions, коммит+push; «Простыми словами» и «Без ИИ».
