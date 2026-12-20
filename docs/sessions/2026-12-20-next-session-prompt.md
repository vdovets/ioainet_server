# Промт для новой сессии ioainet (состояние на 20.12.2026 13:24 MSK)

Продолжи работу над ioainet. Сначала прочитай:
- `docs/ioainet-plan-tree.md` (особенно §9 «Долги»)
- `docs/ioainet-monitoring.md`
- `docs/ioainet-mcp.md` §9
- `docs/sessions/2026-12-20-ioainet-43-plus-final.md`
- `docs/sessions/2026-12-20-ioainet-beszel-agent.md`

Контекст: репозиторий `/root/ioainet_io`, последний коммит `c4c051d` (main, pushed); VPS `212.108.82.12`, SSH 2222, пользователь `ioainet`, ключ `/root/ioainet_server_key`. Секреты не печатать в чат и не коммитить; админ-операции — скриптами с бэкапом/проверкой/откатом. NPM-сессия агента истекает `2026-12-20T23:06Z`: для новых изменений NPM нужен `bash scripts/ioainet-npm-agent-login.sh` (2FA владельца). Агент не создаёт админов/пароли.

Уже сделано (не переделывать без причины):
- 4.3+ закрыто: autoheal-метки на существующих стеках + e2e-тест, HSTS для code/status/logs/beszel, SQLite online-бэкап Kuma/Beszel + restore-drill, systemd-ротация токенов 1MCP (Mon,Thu 04:10 Europe/Moscow), узкий `vscode-ro` токен, `beszel-agent` через Unix-сокет (без docker.sock/TCP).
- autoheal=true на 12 контейнерах; `verify-core/infra/dsh` OK; внешний скан портов — только 2222/80/443.
- На 13:24 MSK 20.12.2026: Kuma `user=1`, `monitor=0`, `notification=0`; Beszel `systems=0`, `users=1`, `_superusers=1`; `beszel-agent` running; плановая ротация токенов ещё не запускалась (следующий запуск 21.12.2026 04:10 MSK).

Сделай по шагам:
1. Проверь актуальное состояние сам: `git status/log`, `verify-core`, `verify-infra`, `verify-dsh`, health контейнеров, метки autoheal, порты, systemd-таймеры, Kuma/Beszel DB counts. Не опирайся на этот текст как на свежие факты.
2. Проверь действия владельца в UI:
   - Beszel: Add System — Name `ioainet`, Host/IP `/beszel_socket/beszel.sock` (SSH-режим; KEY/TOKEN/HUB_URL не нужны). Должно стать `systems>=1`, система в статусе `up`.
   - Kuma: мониторы и уведомления (Telegram `@ioainet_tg_bot`, почта `ioainet_alert@stratum.is`): `monitor`/`notification` должны быть >0.
   Если сделано — зафиксируй факты, обнови docs/portal/chronos/journal; если нет — не создавай админов/пароли и не обходи UI, перечисли оставшиеся шаги владельцу.
3. После 21.12.2026 04:10 MSK проверь первый плановый запуск `ioainet-mcp-token-rotate.service`: `systemctl status`/таймер, `/var/lib/ioainet/mcp-token-status.json`, `/var/log/ioainet-mcp-token-rotate.log`; DSH MCP initialize 200, `vscode` preset 200, `dsh` preset с узким токеном 403; `mcp-proxy`/`dsh` healthy. Откат уже реализован в скрипте.
4. Проверь свежесть SQLite backup/restore-drill по логам/статусу; тяжёлые прогоны — только при необходимости или явном запросе.
5. VS Code: Kilo Code/Continue — только из `docs/registries/vscode-plugins.md` после аудита; MCP — только с узким токеном (`/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, URL `http://mcp-gateway:3050/mcp?preset=vscode-ro`); all-scope токен DSH не давать.
6. Долги Yandex 360/Playwright/Serena не подключать без явной команды владельца и T3-шлюза (нужны OAuth-токены/контейнеры/HITL).
7. В конце: фактологический отчёт, обнови docs/plan/portal/chronos/journal, коммит+push; в ответе — строки «Простыми словами» и «Без ИИ».
