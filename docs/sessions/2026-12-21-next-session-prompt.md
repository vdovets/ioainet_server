# Промт новой сессии ioainet (21.12.2026 ~01:40 MSK, состояние 4.9)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-49.md`
- `docs/sessions/2026-12-21-ioainet-48.md`, `-47.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–14, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 4.9 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222`; ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized); OCR — `node /workspace/scripts/image-info.mjs --ocr <файл>`.

Сделано 21.12 01:26–01:40 (не переделывать):
- Hostkey: A `mail.stratum.is` и PTR `212.108.82.12 → mail.stratum.is` проверены (01:27 MSK); ответ Hostkey отправлен владельцем. Порты с VPS до smtp.yandex.ru 25/465/587/2525 на 01:28 MSK ещё timeout — ждём Hostkey. После открытия: порты → тест Kuma email → SMTP AUTH `ioainet_smtp` (`secrets/yandex_ioainet_smtp.env`).
- GitHub PAT: новый забран с ноутбука (`OneDrive\Desktop\github_token.txt.txt`, 93 Б) → `secrets/github_pat` (600); проверено `GET /user` 200 (vdovets, email github@stratum.is), repo admin/push/maintain; `/user/emails` и `/actions/permissions` 403 (fine-grained без этих прав — не долг). Social preview закрыт ранее.
- Hostkey API/письмо: разобрана документация (API-ключ `ioainet_io_agent`: Invapi + панель сервера, показывается один раз/хэш, IP ACL 82.23.177.216/32, уведомление о входе Email → security@ioainet.io, «История использования» — логины). Тест login выполнен 01:30 MSK (`scripts/ioainet-hostkey-api.sh status` → OK). Проверено: ioainet.io на reg.ru — catch-all (RCPT 250 на несуществующий адрес); `info@ioainet.io` IMAP (`mail.hosting.reg.ru:993`) логинится, INBOX 0 писем; `security@ioainet.io` login NO AUTHENTICATIONFAILED → ящик security@, вероятно, не создан/не форвардится. Нужно: создать ящик/алиас/форвард `security@ioainet.io` в reg.ru ЛИБО в Hostkey сменить email уведомлений на читаемый; в «История использования» ключа проверить логин от 01:30 (IP 82.23.177.216).
- Файл `Hostkey_SMTP_тикет.txt` на OneDrive Desktop обновлён (3198 Б). Отчёт `docs/sessions/2026-12-21-ioainet-49.md`; план §14.
- Боты Телемост/Telegram — в конец очереди (решение владельца).

Следующие шаги (по порядку):
1. Спросить владельца про Hostkey: пришёл ли ответ/открылись ли порты 465/587 (проверить с VPS), создан ли `security@ioainet.io`/форвард или сменён email в ключе; проверить «История использования» ключа. Если порты открыты — тест Kuma email и SMTP AUTH `ioainet_smtp`, затем закрыть долг. Если отказ — T3-альтернатива (релей/внешний SMTP).
2. 21.12 04:10 MSK — проверить плановую ротацию 1MCP (`/var/lib/ioainet/mcp-token-status.json`, сессии, vscode-ro токен, 9 серверов+hitl, egress/hitl).
3. Закрывать техдолги `docs/ioainet-debts.md` §B: host-watchdog Kuma heartbeat/soak; HITL (limit pending/audit hash-chain/approver без sudo/WORM/pinning/requester-id/red-team/multi-step); egress DOCKER-USER/INPUT+IPv6/rebinding/healthcheck; VS Code staged; Playwright/Serena; agents-diet/links-check периодически; план 1.3.x/5.x/6.x/7.x/8.x; SSH-уведомления. T3 — второе мнение Perplexity.
4. Боты (Телемост relay `hooks.ioainet.io` T3, DSH API/HITL-кнопки, алерты, Telegram `@ioainet_tg_bot`) — в конце очереди.
5. В конце: отчёт `docs/sessions/2026-12-21-ioainet-50.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–14, chronos, prompt; коммит+push; «Простыми словами» и «Без ИИ».
