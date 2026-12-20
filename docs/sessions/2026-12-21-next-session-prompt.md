# Промт новой сессии ioainet (21.12.2026 ~01:25 MSK, состояние 4.8)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-48.md`
- `docs/sessions/2026-12-21-ioainet-47.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–13, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 4.8 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222`; ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized); OCR — `node /workspace/scripts/image-info.mjs --ocr <файл>`.

Сделано 21.12 01:05–01:25 (не переделывать):
- PTR: A `mail.stratum.is → 212.108.82.12` проверена (DNS отвечает). PTR в Hostkey ещё НЕ выставлен (reverse ENOTFOUND). Владельцу: в окне «Записи PTR DNS, по одной на строку» вписать ОДНУ строку `mail.stratum.is` → «Обновить PTR»; не `stratum.is`/`ioainet.io` (их A — другие IP). Затем ответ Hostkey готовым текстом (обновлён `var/import/Hostkey_SMTP_tiket.txt` / на рабочем столе `Hostkey_SMTP_тикет.txt`, 3113 Б). После — проверить reverse DNS, порты 465/587 с VPS, Kuma email-тест, SMTP AUTH с `ioainet_smtp` (секрет `secrets/yandex_ioainet_smtp.env`).
- GitHub social preview — ЗАКРЫТО: владелец загрузил вручную; `og:image` репозитория = наш `assets/stratum/branding/github-social-preview-1280x640.png` (sha256 709ebc59b2cc…, 1280×640).
- PAT: `ioainet_io.txt` (OneDrive Desktop\ioainet_io на ноутбуке) с `ioainet_io_GitHub_PAT`; извлечён в `secrets/github_pat` и `/root/.config/ioainet/github_pat`; проверен → 401 Bad credentials (старый, отозван 20.12). Recovery-коды — не PAT. Для API-автоматизации нужен новый PAT от владельца (в `C:\Users\vdove\ioainet\github_token.txt`). Вопрос владельца «почему не приходит письмо при входе по ключу» — уточнить сервис (GitHub email в Settings→Emails/спам или Hostkey-уведомления на security@ioainet.io; MX ioainet.io принимает оба адреса, RCPT 250). GitHub PAT письмом не приходит.
- Kuma: добавлен монитор id 9 `code (NPM)` (https://code.ioainet.io, accepted 200-399+403, heartbeat UP 200, email-уведомление привязано; бэкап `/opt/backups/46-kuma-code-20261220T221136Z`, скрипт `scripts/ioainet-kuma-code-monitor-setup.sh`). Всего 9 мониторов.
- Единый реестр долгов: `docs/ioainet-debts.md` (A владелец/решения, B техдолги, C закрыто, D как вести). Владелец: «долгов было больше — главное пиши».
- Боты Телемост/Telegram — в конец очереди (решение владельца 21.12 01:05): бот `ioainet_io_bot` создан (secrets/telemost_bot.json, self/get 200), но relay/webhook/HITL-кнопки/алерты/Telegram — позже.
- Файлы владельца: `Yandex доступы_внешних приложений.txt` (13477 Б) и `Hostkey_SMTP_тикет.txt` (3113 Б) на OneDrive Desktop обновлены.

Следующие шаги (по порядку):
1. Спросить владельца: выставлен ли PTR и отправлен ли ответ Hostkey (или дать доступ к панели). Если PTR есть — проверить `dns.reverse('212.108.82.12')` = `mail.stratum.is`; после ответа Hostkey — проверить порты 465/587, Kuma email, SMTP AUTH `ioainet_smtp`; при отказе — T3-альтернатива.
2. 21.12 04:10 MSK — проверить плановую ротацию 1MCP (`/var/lib/ioainet/mcp-token-status.json`, сессии, vscode-ro токен, 9 серверов+hitl, egress/hitl).
3. Закрывать техдолги из `docs/ioainet-debts.md` §B: host-watchdog Kuma heartbeat/soak; HITL (limit pending/audit hash-chain/approver без sudo/WORM/pinning/requester-id/red-team/multi-step); egress DOCKER-USER/INPUT+IPv6/rebinding/healthcheck; VS Code staged; Playwright/Serena; agents-diet/links-check периодически; план 1.3.x/5.x/6.x/7.x/8.x; SSH-уведомления. T3 — второе мнение Perplexity.
4. Боты (Телемост relay `hooks.ioainet.io` T3, DSH API/HITL-кнопки, алерты, Telegram `@ioainet_tg_bot`) — в конце очереди, после долгов.
5. GitHub: если владелец даст новый PAT — забрать с ноутбука в секреты, проверить; иначе social preview закрыт, API не нужен.
6. В конце: отчёт `docs/sessions/2026-12-21-ioainet-49.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–13, chronos, prompt; коммит+push; «Простыми словами» и «Без ИИ».
