# Реестр долгов ioainet (единый список; обновлено 21.12.2026 ~01:15 MSK)

Источники: `docs/ioainet-plan-tree.md` §9–13, `docs/sessions/2026-12-2*.md` (45, 46, 47, 48), `docs/ioainet-hostkey-smtp-ticket.md`, `docs/yandex-360-apps-map.md`, `docs/ioainet-telemost-bot-scenarios.md`, `docs/ioainet-monitoring.md`. Секреты — только в `secrets/` и файле владельца; значения не печатать/не коммитить.

## A. Ждём владельца / решения

- [~] **Hostkey SMTP-порты.** Ответ Hostkey получен 21.12: нужны A-запись + PTR + ответ с причиной/доменом. A `mail.stratum.is → 212.108.82.12` добавлена (проверено DNS). Осталось: в панели Hostkey в поле «Записи PTR DNS, по одной на строку» вписать `mail.stratum.is` (одна строка; не `stratum.is`/`ioainet.io`) и «Обновить PTR»; затем отправить готовый ответ (`docs/ioainet-hostkey-smtp-ticket.md`, `Hostkey_SMTP_тикет.txt`). После — проверить порты 465/587, тест Kuma, AUTH с ioainet_smtp. Риск: при жалобе на спам — блокировка без возврата. Альтернатива: T3-релей/внешний SMTP.
- [x] **GitHub social preview** — сделан владельцем (вариант Б), проверено: `og:image` репозитория совпадает с `assets/stratum/branding/github-social-preview-1280x640.png` (sha256 709ebc59b2cc…, 1280×640).
- [ ] **GitHub PAT.** Токен `ioainet_io_GitHub_PAT` из `OneDrive\Desktop\ioainet_io\ioainet_io.txt` проверен — 401 (`Bad credentials`, отозван 20.12). Для API-автоматизации нужен новый fine-grained PAT (Administration RW, Contents RW, Metadata R, Actions/Issues/PR по желанию) → положить в `C:\Users\vdove\ioainet\github_token.txt` (агент заберёт в секреты). Recovery-коды (`github-recovery-codes.txt`) — не PAT, только обход 2FA. Вопрос «почему не приходит письмо при входе по ключу» — уточнить сервис: у GitHub код входа идёт на primary/verified email (Settings → Emails, проверить спам); Hostkey шлёт уведомления на `security@ioainet.io` (MX ioainet.io принимает адрес — RCPT 250 Accepted). 
- [ ] **restic: OAuth-приложение «backups»** — нужен OAuth-поток владельца для получения токена с refresh (сейчас бэкапы на MCP-токене, проверяется перед каждым запуском).
- [ ] **Яндекс Диск: перенос restic-репозитория ioainet** — решение владельца (рабочий репо в `ioainet-backups/restic`; `stratum-restic/ioainet_io` пуст).
- [~] **Боты Телемоста/Telegram** — владелец: всё предложенное делаем, но в конец очереди. Бот `ioainet_io_bot` создан; ждут: relay/webhook `hooks.ioainet.io` (T3), DSH API/HITL-кнопки, алерты, второй бот на алерты (по необходимости); Telegram `@ioainet_tg_bot` — позже.

## B. Открытые технические долги

### 1MCP / MCP / HITL / egress
- [ ] **Плановая ротация 1MCP 21.12 04:10 MSK** — проверить: `/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, 9 серверов+hitl, egress/hitl; при необходимости тестовый rotate.
- [ ] **1MCP backends:** Playwright/Serena (не подключены); Yandex 360 подключён (disk/calendar/mail/telemost/admin + hitl).
- [ ] **HITL:** отдельный approver без sudo/агентских прав; WORM-аудит (tamper-evident); requester-id (сейчас via-1MCP); минимальные сервисные OAuth-токены; pinning схем upstream; лимит pending-заявок; red-team prompt-injection; multi-step = заявка на шаг.
- [ ] **Egress:** DOCKER-USER/INPUT backstop для egress-proxy (только 443), egress-dns (DNS), relay (только 172.21.0.1:8410); IPv6/rebinding-тесты; healthcheck прокси по разрешённому CONNECT.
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
