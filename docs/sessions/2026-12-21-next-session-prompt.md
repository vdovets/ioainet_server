# Промт новой сессии ioainet (21.12.2026 ~02:45 MSK, состояние 5.1)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-51.md`
- `docs/sessions/2026-12-21-ioainet-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–16, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.1 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized); OCR — `node /workspace/scripts/image-info.mjs --ocr <файл>`.

Сделано 21.12 02:00–02:45 (не переделывать):
- **restic OAuth:** приложения «backups» из offlinenet.io не нашлось; получен refresh-токен для своего app `ioainet_io_disk+docs` через OAuth code-flow; `/etc/ioainet/rclone.conf` + `/root/yandex-token` обновлены (600), бэкап `/opt/backups/restic-oauth-20261220T230721Z`; `ioainet-backup-restic.sh` проверяет `rclone lsd yd:ioainet-backups` (auto-refresh); полный бэкап OK (snapshot `cecf167f`); репо остаётся `ioainet-backups/restic` (решение владельца).
- **HITL hardening:** `scripts/ioainet-hitl-hardening-setup.sh`; пользователь `hitl-approver` (без sudo/docker, forced-command, ключ владельца `id_ed25519_hostkey_de`), CLI без root, `chattr +a` + hash-chain аудит, requester-контекст, `maxPending=20`, `pinnedSchemas` v2 (35 инструментов), e2e OK; бэкап `/opt/backups/hitl-hardening-20261220T231107Z`.
- **Мониторинг 2 серверов:** `scripts/ioainet-peer-monitor-setup.sh` — Kuma push `old-host (peer)` (new VPS, id 10) и `ioainet-vps (peer)` (old host, id 32), таймеры `ioainet-peer-check.timer` 60с, heartbeat UP; бэкап `/opt/backups/peer-monitor-20261220T231333Z`.
- **Egress:** healthcheck egress-proxy — локальный `/health` (решение владельца: серверы мониторят друг друга); backstop переустановлен/проверен, 8 MCP-серверов OK, Perplexity работает; `ioainet-egress-firewall-setup.sh` ждёт обновление healthcheck при async-обновлении Portainer; бэкап `/opt/backups/egress-fw-20261220T231526Z`.
- **Решения владельца:** Hostkey «История использования» ок, почта-уведомления — в долги/потом; SMTP не единственный канал (будут Telegram/Телемост); VS Code staged — позже; боты/уведомления — пока как есть, идём по глобальному плану; долги §B — делаем.

Следующие шаги (по порядку):
1. 21.12 04:10 MSK — проверить плановую ротацию 1MCP (`/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, 9 серверов+hitl, egress/hitl); при необходимости тестовый rotate.
2. Долги §B по плану: host-watchdog (Kuma heartbeat/алерт при cap/сбое таймера; soak DRY_RUN 24ч); HITL residual (минимальные сервисные OAuth-токены upstream, red-team prompt-injection, multi-step-подтверждение, вопрос sudo у агента); Playwright/Serena; agents-diet/links-check периодически; SSH-логин-уведомления (позже с ботом); Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL старого хоста; почта/домены/DMARC.
3. Hostkey: проверить порты 465/587 с VPS (после ответа Hostkey); если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, закрыть долг; иначе не блокер (TG/Телемост в плане).
4. Глобальный план 1.3.x / 5.x / 6.x / 7.x / 8.x: XRDP/Guacamole, school, spiral, counter, journal, ioainet.tech, VPN (T3 — второе мнение Perplexity). Боты Телемост/Telegram — в конце очереди по решению владельца.
5. В конце: отчёт `docs/sessions/2026-12-21-ioainet-52.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–16, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ».
