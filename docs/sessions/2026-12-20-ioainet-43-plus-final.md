# Сессия 20.12.2026 (4.3+ закрытие долгов)

## Сделано (агент, VPS 212.108.82.12)
- **autoheal-метки:** `autoheal=true` на npm, authelia, portal, dsh, mcp-proxy, mcp-gateway, portainer (host compose). Все пересозданы+healthy. e2e: временный unhealthy-контейнер перезапущен, удалён. Бэкап `/opt/backups/43-autoheal-20261220T033518Z`. Скрипты `ioainet-43-autoheal-apply.sh`, `ioainet-43-autoheal-test.sh`.
- **HSTS:** code/status/logs/beszel — `hsts_enabled=true`, `hsts_subdomains=false`; заголовок `max-age=63072000; preload` (preload-токен не активен без отправки в список; includeSubDomains выкл.). Снаружи 403, тоннель 302→auth. Скрипт `ioainet-43-web-hsts.sh`; роль агента NPM возвращена `[]`; бэкап `/opt/backups/43-hsts-20261220T033739Z`.
- **Токены 1MCP:** systemd `ioainet-mcp-token-rotate.timer` (Mon,Thu 04:10 Europe/Moscow, Persistent=true) + `/usr/local/sbin/ioainet-mcp-token-rotate.sh` (репо `ioainet-mcp-token-rotate-host.sh`). Ротация: стоп mcp-proxy (~10–25с, 1MCP 0.41.0 epoch), сессии DSH all-scope + VS Code (`tag:docs`,`tag:thinking`), PUT env dsh, пересоздание DSH, MCP initialize 200, vscode preset 200, dsh preset с узким 403, старые cli-сессии удалены; откат env+сессий при ошибке. Узкий токен `/opt/stacks/mcp-proxy/secrets/vscode-ro-token` (600 ioainet:ioainet). Установка/прогон `ioainet-43-host-setup.sh`; статус `/var/lib/ioainet/mcp-token-status.json`.
- **SQLite:** `ioainet-backup-restic.sh` — online backup API + integrity_check для Kuma/Beszel, tar исключает `*.db/-wal/-shm`; restore-drill проверяет `beszel-db.sqlite3`/`kuma-db.sqlite3`. Backup OK snapshot 78db877e (64с); restore-drill из offsite OK snapshot 9da0d785 (26с); в снапшоте только `.sqlite3` без `-wal/-shm`.
- **Инвентаризация:** `docs/snapshots/ioainet-inventory-2026-12-19.md` закоммичена как исторический снимок (пометка добавлена).
- **Проверки:** `verify-core/infra/dsh` OK; DSH MCP initialize 200; метки autoheal=true на 11 контейнерах; внешний скан — только 2222/80/443; autoheal лог — только selftest.

## Осталось владельцу (агент сделать не может)
1. **Kuma:** админ создан (`kuma.db`, user=1), но мониторов/уведомлений 0/0 — добавить мониторы (portal/auth/dsh/npm/kuma/dozzle/beszel; code/mcp-gateway — push/внутренний маршрут) и алерты Telegram `@ioainet_tg_bot` + почта `ioainet_alert@stratum.is` в UI `https://status.ioainet.io`.
2. **Beszel:** админ создан (`users=1`, `_superusers=1`), но `systems=0` — Add System (лучше WebSocket-режим) в `https://beszel.ioainet.io`; KEY/TOKEN/HUB_URL передать через 600-файл/Portainer Env (не в чат). После этого агент развернёт `henrygd/beszel-agent:0.21.2` pinned digest без docker.sock, LISTEN не публиковать, проверить внешний скан.
3. **VS Code:** расширения Kilo Code/Continue — только после аудита (`docs/registries/vscode-plugins.md`); MCP-токен готов (`vscode-ro-token`, URL `http://mcp-gateway:3050/mcp?preset=vscode-ro`, Bearer).
4. **Долги (после второго мнения):** Yandex 360/Playwright/Serena не подключать сейчас; Yandex — нужны OAuth-токены владельца, Playwright/Serena — отдельные контейнеры; HITL до изменяющих инструментов.
5. **NPM-сессия агента** истекает 2026-12-20T23:06Z; для новых изменений NPM — `bash scripts/ioainet-npm-agent-login.sh` (2FA владельца).
6. **Остаточный риск autoheal:** allowlist разрешает POST restart любому контейнеру (id заранее неизвестен); позже — отдельный socket-proxy/более узкий watchdog.

## Документы
- `docs/ioainet-mcp.md` §9 (токены/узкий токен), `docs/ioainet-monitoring.md` (4.3+), `docs/ioainet-stacks.md` (4.3+), `docs/ioainet-dsh.md`, `docs/ioainet-plan-tree.md` §9, портал `infra/portal/html/{plan,stacks}.html`.
