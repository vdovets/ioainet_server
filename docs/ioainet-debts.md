# Реестр долгов ioainet (единый список; обновлено 21.12.2026 ~02:05 MSK)

Источники: `docs/ioainet-plan-tree.md` §9–13, `docs/sessions/2026-12-2*.md` (45, 46, 47, 48), `docs/ioainet-hostkey-smtp-ticket.md`, `docs/yandex-360-apps-map.md`, `docs/ioainet-telemost-bot-scenarios.md`, `docs/ioainet-monitoring.md`. Секреты — только в `secrets/` и файле владельца; значения не печатать/не коммитить.

## A. Ждём владельца / решения

- [~] **Hostkey SMTP-порты.** A `mail.stratum.is → 212.108.82.12` и **PTR `212.108.82.12 → mail.stratum.is`** — проверено 21.12 01:27 MSK (`dns.reverse`). Владелец: PTR выставлен, ответ Hostkey отправлен, ящик уведомлений изменён на `info@ioainet.io`. Порты с нового VPS на 01:28 и 01:44–01:50 MSK ещё закрыты: 25/465/587/2525 — timeout; ждём ответа/обработки Hostkey. После открытия — проверить порты, Kuma email-тест, SMTP AUTH `ioainet_smtp`. Риск: при жалобе на спам — блокировка без возврата. Альтернатива: T3-релей/внешний SMTP.
- [x] **GitHub social preview** — сделан владельцем (вариант Б), проверено: `og:image` репозитория совпадает с `assets/stratum/branding/github-social-preview-1280x640.png` (sha256 709ebc59b2cc…, 1280×640).
- [x] **GitHub PAT** — новый PAT забран с ноутбука (`OneDrive\Desktop\github_token.txt.txt`), сохранён `secrets/github_pat` (600); проверено: `GET /user` 200 (`vdovets`, email `github@stratum.is`), `GET /repos/vdovets/ioainet_server` 200 (permissions admin/push/maintain), `GET /user/emails` 403 и `GET /actions/permissions` 403 (нет email/Actions-прав у токена — норма для fine-grained). Push и так через deploy key. Recovery-коды — не PAT (только 2FA).
- [ ] **restic: OAuth-приложение «backups»** — нужен OAuth-поток владельца для получения токена с refresh (сейчас бэкапы на MCP-токене, проверяется перед каждым запуском).
- [~] **Hostkey API-ключ и email-уведомления о входе.** Зачем API-ключ: авторизация в Invapi (API-запросы: статус/снапшоты/питание) и запуск панели управления конкретного сервера без входа в основной ЛК; ключ показывается один раз, в Invapi хранится хэш (потерян — только заново); IP ACL ограничивает IP; метод уведомления о входе: Нет/Email/Webhook; «История использования» показывает все логины по ключу (email, IP, успешность, дата/время). Ключ `ioainet_io_agent`, IP ACL `82.23.177.216/32` (старый хост), уведомления Email; 21.12 владелец сменил email на `info@ioainet.io` и отправил письмо Hostkey. Проверено 21.12 ~01:44–02:00 MSK: `scripts/ioainet-hostkey-api.sh status` → OK (login дважды, сервер `rent`, не заблокирован); IMAP `info@ioainet.io` (`mail.hosting.reg.ru:993`) — логин OK, **все папки (INBOX/Junk/Sent/Drafts/Trash) 0 писем** — уведомление о входе от Hostkey не пришло. Раньше: MX ioainet.io = reg.ru, catch-all (RCPT 250 на несуществующий адрес не доказывает ящик), `security@ioainet.io` login failed (псевдоним, не ящик). Нужно владельцу: в Hostkey проверить «История использования» ключа (логины ~01:44–01:51 MSK, IP 82.23.177.216), что «Метод уведомления о входе» = Email и адрес именно `info@ioainet.io`; если письма нет — тикет в поддержку Hostkey (уведомления не приходят) или выяснить, при каких действиях шлётся письмо.
- [ ] **Яндекс Диск: перенос restic-репозитория ioainet** — решение владельца (рабочий репо в `ioainet-backups/restic`; `stratum-restic/ioainet_io` пуст).
- [~] **Боты Телемоста/Telegram** — владелец: всё предложенное делаем, но в конец очереди. Бот `ioainet_io_bot` создан; ждут: relay/webhook `hooks.ioainet.io` (T3), DSH API/HITL-кнопки, алерты, второй бот на алерты (по необходимости); Telegram `@ioainet_tg_bot` — позже.

## B. Открытые технические долги

### 1MCP / MCP / HITL / egress
- [ ] **Плановая ротация 1MCP 21.12 04:10 MSK** — проверить: `/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, 9 серверов+hitl, egress/hitl; при необходимости тестовый rotate.
- [ ] **1MCP backends:** Playwright/Serena (не подключены); Yandex 360 подключён (disk/calendar/mail/telemost/admin + hitl).
- [ ] **Perplexity MCP (через ноутбук):** 21.12 ~01:50 `sensor_usage` через relay → upstream «Gateway transport failure» / «ноутбук не ответил вовремя»; reverse-туннель `pplx-bridge` переподключился 01:48, слушатель `172.21.0.1:8410` есть, relay→8410 проходит (backstop ok); проверить на ноутбуке задачу/локальный pplx-сервис и сеть.
- [ ] **HITL:** отдельный approver без sudo/агентских прав; WORM-аудит (tamper-evident); requester-id (сейчас via-1MCP); минимальные сервисные OAuth-токены; pinning схем upstream; лимит pending-заявок; red-team prompt-injection; multi-step = заявка на шаг.
- [x] **Egress backstop (21.12 ~02:00 MSK):** `scripts/ioainet-egress-firewall-setup.sh` + `infra/firewall/ioainet-docker-user.sh` — цепочки `IOAINET-EGRESS` (DOCKER-USER jump №1 для `172.21.0.0/16`: private/reserved DROP; egress-dns `172.21.0.10` только 53 udp/tcp; egress-proxy `172.21.0.11` только tcp/443; relay `172.21.0.12` DROP наружу) и `IOAINET-EGRESS-IN` (INPUT jump №1: только relay `.12` → `172.21.0.1:8410`, остальное DROP). Стек mcp-proxy: статические IP `.10/.11/.12` в egress-сети, egress-proxy DNS через `172.22.0.10`, healthcheck — разрешённый CONNECT `mcp.context7.com:443`. Проверено: из proxy — host:2222/80/8410/private/53 blocked, public:443 ok, CONNECT 200/403; из dns — только 53, host и 443 blocked; из relay — host:8410 ok, host:2222/80/public blocked; 8 MCP-серверов через DSH-токен OK; `ufw reload` и повторный запуск guard правила сохраняют; IPv6 у egress-сети выключен; rebinding/private IP отклоняются прокси (403). Бэкап `/opt/backups/egress-fw-20261220T224654Z`. Perplexity `sensor_usage` при проверке — WARN «Gateway transport failure» (см. отдельный долг).
- [ ] **Yandex 360:** лимит OAuth-приложений (18) — если понадобится новое приложение, освободить (удалить старое) или добавлять права в существующее; НЕ добавлены как не относящиеся к 360: zen/market/merchants/maps/cloud:auth/yastore/cid/vendors/dikidi/b2btech; bot avatar не загружен; внешние чаты off.

### Мониторинг / хост
- [ ] **host-watchdog:** Kuma heartbeat/алерт при cap/сбое таймера; soak DRY_RUN 24ч.
- [x] **Kuma-монитор `code.ioainet.io`** — добавлен 21.12 (id 9 `code (NPM)`, https://code.ioainet.io, accepted 200-399+403, heartbeat UP 200; бэкап `/opt/backups/46-kuma-code-20261220T221136Z`; скрипт `scripts/ioainet-kuma-code-monitor-setup.sh`).
- [ ] **Kuma email-доставка** — заблокирована SMTP-портами Hostkey (ждать открытия) / альтернатива relay.
- [ ] **SSH-логин-уведомления** (через бота/Telegram — позже).
- [ ] **agents-diet/links-check периодически** — не настроено расписание.

### VS Code (staged)
- [ ] **VS Code staged:** короткоживущий токен 1MCP + аудит gateway; Tier R (Kilo Code/Continue — один, после аудита из `docs/registries/vscode-plugins.md`, pin, auto-update off); Perplexity с лимитами для узкого токена; Tier W → HITL-очередь; DSH-очередь + карантинная память; red-team prompt-injection; auth внутри code-server; all-scope/all-tools не давать.

### Глобальный план
- [ ] **План 1.3.x / 5.x / 6.x / 7.x / 8.x:** XRDP/Guacamole, school, spiral, counter, journal, ioainet.tech, VPN (имена/порты — в долг, не `vpn`).
- [ ] **Yandex 360 (прочее):** bot relay/сценарии; Telegram-бот; бот-алерты; мониторы/алерты через бота.
- [ ] **Почта/домены:** DMARC rua/наблюдение (владелец добавил rua); старые заглушки не переносить; `stratum.is` сайт на старом хосте до переключения; `spiral.stratum.is` отдельно.
- [ ] **Hostkey API key** `ioainet_io_agent`: IP ACL `82.23.177.216/32` (старый хост) — если понадобится API с нового VPS/ноутбука, добавить IP в панели (сейчас работает через egress старого хоста).

## C. Закрыто недавно (для истории)
- NPM DB cleanup (6 soft-deleted строк + `.conf.err`, бэкап `/opt/backups/npm-db-cleanup-20261220T212718Z`) — 21.12.
- ssh.socket drop-in quote fix (`ListenStream=2222`, бэкап `/opt/backups/ssh-socket-fix-20261220T212736Z`) — 21.12.
- ioainet_smtp создан; бот ioainet_io_bot создан; Yandex 360 +6 прав, токены всех 11 ioainet_io_*; доступы offlinenet собраны; файл владельца обновлён — 20–21.12.
- Yandex Трекер — не нужен (решение владельца 21.12).
- autoheal→host-watchdog, 1MCP egress-allowlist (+DNS), HITL gate/CLI, VS Code шаг 1, NPM Advanced проверка/дубли-защита — 20.12 (см. `docs/sessions/2026-12-20-ioainet-45.md`).
- NPM Advanced дубли-защита, host-watchdog, egress, HITL — 20.12.

## D. Как вести
- При закрытии долга — отметить `[x]` здесь, в `docs/ioainet-plan-tree.md` §9 и в отчёте сессии; при появлении нового — добавить сюда и в план.
- В конце сессии — сверить этот список, вывести кратко в ответе и обновить `docs/sessions/*` и промт.
