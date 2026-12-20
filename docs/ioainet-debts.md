# Реестр долгов ioainet (единый список; обновлено 21.12.2026 ~02:40 MSK)

Источники: `docs/ioainet-plan-tree.md` §9–13, `docs/sessions/2026-12-2*.md` (45, 46, 47, 48), `docs/ioainet-hostkey-smtp-ticket.md`, `docs/yandex-360-apps-map.md`, `docs/ioainet-telemost-bot-scenarios.md`, `docs/ioainet-monitoring.md`. Секреты — только в `secrets/` и файле владельца; значения не печатать/не коммитить.

## A. Ждём владельца / решения

- [~] **Hostkey SMTP-порты.** A `mail.stratum.is → 212.108.82.12` и **PTR `212.108.82.12 → mail.stratum.is`** — проверено 21.12 01:27 MSK (`dns.reverse`). Владелец: PTR выставлен, ответ Hostkey отправлен, ящик уведомлений изменён на `info@ioainet.io`. Порты с нового VPS на 01:28 и 01:44–01:50 MSK ещё закрыты: 25/465/587/2525 — timeout; ждём ответа/обработки Hostkey. После открытия — проверить порты, Kuma email-тест, SMTP AUTH `ioainet_smtp`. **Решение владельца 21.12:** беспокоит риск блокировки при жалобе — SMTP не будет единственным каналом, будут ещё Telegram и Телемост; продолжаем по глобальному плану, не блокер.
- [x] **GitHub social preview** — сделан владельцем (вариант Б), проверено: `og:image` репозитория совпадает с `assets/stratum/branding/github-social-preview-1280x640.png` (sha256 709ebc59b2cc…, 1280×640).
- [x] **GitHub PAT** — новый PAT забран с ноутбука (`OneDrive\Desktop\github_token.txt.txt`), сохранён `secrets/github_pat` (600); проверено: `GET /user` 200 (`vdovets`, email `github@stratum.is`), `GET /repos/vdovets/ioainet_server` 200 (permissions admin/push/maintain), `GET /user/emails` 403 и `GET /actions/permissions` 403 (нет email/Actions-прав у токена — норма для fine-grained). Push и так через deploy key. Recovery-коды — не PAT (только 2FA).
- [x] **restic: своё OAuth-приложение с refresh-токеном (21.12 ~02:07 MSK).** Обещанного приложения «backups» из offlinenet.io в OAuth-консоли/старом проекте не нашлось (в консоли — только 11 `ioainet_io_*`, в старом rclone/конфигах — лишь access_token без client_id/secret). Взято своё приложение `ioainet_io_disk+docs` (client_id/secret уже на VPS: `/root/yandex-client-id`, `/root/yandex-client-secret`, `/etc/ioainet/rclone.conf`). Через OAuth code-flow в Yandex Browser получена пара access+refresh (expiry ~2027-12-20; refresh-грант проверен вручную HTTP 200), токен развёрнут в `/etc/ioainet/rclone.conf` и `/root/yandex-token` (600), бэкап `/opt/backups/restic-oauth-20261220T230721Z`; `rclone lsd/about yd:` OK. Скрипт `ioainet-backup-restic.sh` проверяет `rclone lsd yd:ioainet-backups` (auto-refresh вместо статичного токена); полный бэкап 46с: snapshot `cecf167f`, копия на Диск OK, restic check local+remote OK, retention OK (`/var/lib/ioainet/backup-status.json` = ok). Если нужен именно отдельный app «backups» — владельцу создать/дать его client_id+secret.
- [ ] **Hostkey API-ключ и email-уведомления о входе (низкий приоритет, «потом разберёмся» — владелец 21.12).** Ключ `ioainet_io_agent`, IP ACL `82.23.177.216/32` (старый хост), уведомления Email → владелец сменил на `info@ioainet.io`, письмо Hostkey отправлено. Проверено 21.12 ~01:44–02:00 MSK: `scripts/ioainet-hostkey-api.sh status` → OK (login дважды, сервер `rent`); IMAP `info@ioainet.io` (все папки) 0 писем — уведомление не пришло. **Владелец подтвердил 21.12:** «История использования» ключа есть/пишется ок; с почтой разберёмся позже — в долгах. Раньше: MX ioainet.io = reg.ru, catch-all, `security@ioainet.io` login failed (псевдоним).
- [x] **Яндекс Диск: restic-репозиторий** — решение владельца 21.12: остаётся рабочий репозиторий `ioainet-backups/restic`; `stratum-restic/ioainet_io` не используем.
- [~] **Боты Телемоста/Telegram** — решение владельца 21.12: пока оставляем как есть, идём по глобальному плану; бот `ioainet_io_bot` создан, relay/webhook `hooks.ioainet.io` (T3), DSH API/HITL-кнопки, алерты, Telegram `@ioainet_tg_bot` — позже.

## B. Открытые технические долги

### 1MCP / MCP / HITL / egress
- [ ] **Плановая ротация 1MCP 21.12 04:10 MSK** — проверить: `/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, 9 серверов+hitl, egress/hitl; при необходимости тестовый rotate.
- [ ] **1MCP backends:** Playwright/Serena (не подключены); Yandex 360 подключён (disk/calendar/mail/telemost/admin + hitl).
- [x] **Perplexity MCP через ноутбук** — 21.12 ~02:25 `sensor_usage` снова OK (проверено в `ioainet-egress-allowlist-test.sh`); туннель работает. Остаётся архитектурная зависимость от включённого ноутбука (не отдельный долг, учитывать в алертах).
- [x] **HITL hardening (21.12 ~02:11 MSK, скрипт `ioainet-hitl-hardening-setup.sh`):** отдельный пользователь `hitl-approver` (без sudo/docker, nologin, SSH forced-command wrapper только list/show/approve/deny, ключ владельца `id_ed25519_hostkey_de`); CLI без root (проверка пользователя), decisions `root:hitl-approvers` 775, O_EXCL; hash-chain аудит (`seq/prev/hash` sha256) + `chattr +a` на audit.log; requester-контекст (remote/forwarded/ua/session); `maxPending=20`; `pinnedSchemas` v2 (35 мутирующих инструментов, sha256 схемы проверяется перед исполнением — при изменении upstream исполнение блокируется); e2e `ioainet-hitl-test.sh` пройден; бэкап `/opt/backups/hitl-hardening-20261220T231107Z`.
- [ ] **HITL residual:** минимальные сервисные OAuth-токены для upstream (сейчас токены 360 с широкими правами); формальный red-team prompt-injection прогон; multi-step подтвердить как отдельную заявку на шаг (сейчас каждая hitl_request — отдельная заявка). Замечание: агент всё ещё имеет sudo на VPS — полное разделение требует вывести агента из sudo (процедурно/архитектурно).
- [x] **Egress backstop (21.12, дополнено ~02:35 MSK):** `scripts/ioainet-egress-firewall-setup.sh` + `infra/firewall/ioainet-docker-user.sh` — цепочки `IOAINET-EGRESS` (DOCKER-USER jump №1 для `172.21.0.0/16`: private/reserved DROP; egress-dns `172.21.0.10` только 53 udp/tcp; egress-proxy `172.21.0.11` только tcp/443; relay `172.21.0.12` DROP наружу) и `IOAINET-EGRESS-IN` (INPUT jump №1: только relay `.12` → `172.21.0.1:8410`, остальное DROP). Стек mcp-proxy: статические IP `.10/.11/.12`, DNS egress-proxy через `172.22.0.10`; **healthcheck egress-proxy локальный `/health`** (решение владельца 21.12: без внешней зависимости; серверы мониторят друг друга — см. ниже); скрипт ждёт обновление healthcheck при async-обновлении Portainer. Проверено: proxy — host:2222/80/8410/private/53 blocked, public:443 ok, CONNECT 200/403; dns — только 53; relay — host:8410 ok, host:2222/80/public blocked; 8 MCP-серверов OK; `ufw reload` и повторный guard OK; IPv6 egress выключен; rebinding/private IP → 403; verify-core/dsh OK. Бэкап `/opt/backups/egress-fw-20261220T231526Z`.
- [ ] **Yandex 360:** лимит OAuth-приложений (18) — если понадобится новое приложение, освободить (удалить старое) или добавлять права в существующее; НЕ добавлены как не относящиеся к 360: zen/market/merchants/maps/cloud:auth/yastore/cid/vendors/dikidi/b2btech; bot avatar не загружен; внешние чаты off.

### Мониторинг / хост
- [ ] **host-watchdog:** Kuma heartbeat/алерт при cap/сбое таймера; soak DRY_RUN 24ч.
- [x] **Перекрёстный мониторинг 2 серверов (21.12 ~02:13 MSK, `scripts/ioainet-peer-monitor-setup.sh`):** new VPS Kuma push `old-host (peer)` (id 10) — таймер `ioainet-peer-check.timer` (60с) проверяет old host `82.23.177.216` tcp 443/2222 + `https://offlinenet.io` (2xx-4xx); old host Kuma push `ioainet-vps (peer)` (id 32) — проверяет new VPS `212.108.82.12` tcp 443/2222 + `https://core.ioainet.io` (2xx-4xx); heartbeat UP на обоих; push URL 600; бэкап `/opt/backups/peer-monitor-20261220T231333Z`.
- [x] **Kuma-монитор `code.ioainet.io`** — добавлен 21.12 (id 9 `code (NPM)`, https://code.ioainet.io, accepted 200-399+403, heartbeat UP 200; бэкап `/opt/backups/46-kuma-code-20261220T221136Z`; скрипт `scripts/ioainet-kuma-code-monitor-setup.sh`).
- [ ] **Kuma email-доставка** — заблокирована SMTP-портами Hostkey (ждать открытия) / альтернатива relay.
- [ ] **SSH-логин-уведомления** (через бота/Telegram — позже).
- [ ] **agents-diet/links-check периодически** — не настроено расписание.

### VS Code (staged)
- [ ] **VS Code staged** — решение владельца 21.12: «ок, упрёмся в работе — подумаем» → пока не делаем, вернуться по необходимости. План: короткоживущий токен 1MCP + аудит gateway; Tier R (Kilo Code/Continue — один, после аудита, pin, auto-update off); Perplexity с лимитами для узкого токена; Tier W → HITL-очередь; DSH-очередь + карантинная память; red-team; auth внутри code-server; all-scope/all-tools не давать.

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
