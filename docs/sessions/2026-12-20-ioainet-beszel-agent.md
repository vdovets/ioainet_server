# Сессия 20.12.2026: beszel-agent через Unix-сокет

## Сделано (агент)
- В стек `beszel` (id=26) добавлен сервис `beszel-agent` (pinned `henrygd/beszel-agent:0.21.2@sha256:343254226…`): `network_mode: host`, user `1000:1000`, `read_only`, `cap_drop: ALL`, лимиты 0.25 CPU/128M/64 pids, без `docker.sock`.
- Агент слушает только Unix-сокет `/beszel_socket/beszel.sock`; TCP 45876/8090 на хосте не открыты. `KEY_FILE` = публичный ключ Hub (не секрет; получен из существующего `/opt/stacks/beszel/data/id_ed25519`, значение не печатается).
- Hub получил том `/opt/stacks/beszel/socket:/beszel_socket`; каталоги `/opt/stacks/beszel/socket` и `/opt/stacks/beszel/agent-data` — 1000:1000, 700.
- Скрипт развёртывания/откат: `scripts/ioainet-43-beszel-agent.sh`; бэкап stack-файла/env: `/opt/backups/43-beszel-agent-20261220T034617Z`.
- Compose в репо: `infra/beszel/docker-compose.yml`. Документы/портал обновлены.

## Проверено
- `beszel` Hub — healthy; `beszel-agent` — running; оба с меткой `autoheal=true`.
- Сокет создан хостом, виден в Hub (том смонтирован); `docker inspect` подтверждает отсутствие `docker.sock` и TCP-портов (`docker port` пусто; `ss -ltn` без 45876/8090).
- SSH-проверка ключом Hub через Unix-сокет (Python-relay) вернула метрики агента: CPU/mem/network, `v:0.21.2`; лог агента: `SSH connection established`.
- `verify-core/infra/dsh` OK; внешний скан — только 2222/80/443; autoheal-лог без перезапусков реальных контейнеров.
- Kuma/Beszel БД: Kuma `monitor=0`, `notification=0`; Beszel `systems=0` (до Add System владельцем).

## Осталось владельцу
1. **Beszel:** открыть `https://beszel.ioainet.io` через тоннель+2FA → Add System → Name `ioainet`, Host/IP `/beszel_socket/beszel.sock` (SSH-режим; KEY/TOKEN/HUB_URL не нужны). Проверить, что система появилась и статус `up`.
2. **Kuma:** добавить мониторы и алерты (Telegram `@ioainet_tg_bot`, почта `ioainet_alert@stratum.is`); админ уже создан, сейчас 0/0.
3. **VS Code:** расширения Kilo Code/Continue — после аудита; узкий MCP-токен и URL уже готовы.
4. **Долги:** Yandex 360/Playwright/Serena — после второго мнения не подключать сейчас; NPM-сессия агента до 2026-12-20T23:06Z.
