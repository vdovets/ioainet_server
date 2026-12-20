# Промт новой сессии ioainet (21.12.2026 ~02:55 MSK, состояние 5.2)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-52.md`
- `docs/sessions/2026-12-21-ioainet-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–16, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.2 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — отдельный пользователь `ioainet-tunnel` (bat `infra/tunnel/ioainet-tunnel.bat` на ноутбуке `OneDrive\Desktop\ioainet_io\`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized); OCR — `node /workspace/scripts/image-info.mjs --ocr <файл>`.

Сделано 21.12 02:45–02:55 (не переделывать):
- **План 1.3.1 закрыт:** `scripts/ioainet-ssh-tunnel-setup.sh` — пользователь `ioainet-tunnel` (nologin, без sudo/docker, ключ устройства `ioainet_tunnel_win_ed25519` с permitopen), глобальный `GatewayPorts no`; `Match User ioainet-tunnel` — `AllowTcpForwarding local`, `PermitOpen` 127.0.0.1:9443/81/443/3389 + `*.ioainet.io` 80/443 + 212.108.82.12 80/443; `Match User pplx-bridge` — `clientspecified`, `PermitListen 172.21.0.1:8410`; `sshd -t/-T` OK; проверено: shell запрещён, forward 9443 HTTP 200, :80 отклонён, remote forward отклонён (rc=255), pplx 8410 слушает/relay OK, verify-core OK; бэкап `/opt/backups/ssh-tunnel-20261220T234536Z`.
- **План 1.3.2 частично:** bat переведён на `ioainet-tunnel`, добавлен `-L 127.0.0.1:13389:127.0.0.1:3389` (+9443/8081/8443, -D 1080), README обновлён, bat выложен на ноутбук и проверен; тест входа в XRDP — после 5.1.
- Ранее в 5.1: restic OAuth refresh (app `ioainet_io_disk+docs`, полный бэкап `cecf167f`), HITL hardening (`hitl-approver`, hash-chain+chattr +a, requester, maxPending=20, pinnedSchemas v2 35, e2e OK), перекрёстный мониторинг 2 серверов (Kuma push peer + таймер 60с, heartbeat UP), egress healthcheck локальный `/health`, 8 MCP OK; решения владельца: Hostkey почта-уведомления — потом, SMTP не единственный канал (TG/Телемост), VS Code staged — позже, боты — пока как есть.

Следующие шаги (по порядку):
1. 21.12 04:10 MSK — проверить плановую ротацию 1MCP (`/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, 9 серверов+hitl, egress/hitl); при необходимости тестовый rotate.
2. Долги §B по плану: host-watchdog (Kuma heartbeat/алерт при cap/сбое таймера; soak DRY_RUN 24ч); HITL residual (минимальные сервисные OAuth-токены upstream, red-team prompt-injection, multi-step-подтверждение, вопрос sudo у агента); Playwright/Serena; agents-diet/links-check периодически; Kuma email (ждать SMTP/релей); SSH-логин-уведомления (позже с ботом); Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL старого хоста; почта/домены/DMARC.
3. Hostkey: проверить порты 465/587 с VPS (после ответа Hostkey); если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, закрыть долг; иначе не блокер.
4. Глобальный план: 1.3.3 (файл-комбайн по потребности), 5.1 XRDP+XFCE (порт 3389 только 127.0.0.1, тест через `-L 13389`), далее school/spiral/counter/journal/ioainet.tech/VPN (T3 — второе мнение Perplexity).
5. В конце: отчёт `docs/sessions/2026-12-21-ioainet-53.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–16, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ».
