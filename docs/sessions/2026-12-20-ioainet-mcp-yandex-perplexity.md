# Сессия 20.12.2026 ~19:10 MSK: Yandex 360 MCP + перенос Perplexity MCP в 1MCP ioainet

## Решение R-28 (T3)
- Факты: 1MCP 0.41.0 на VPS (5 бэкендов не было), 5 OAuth-токенов Yandex 360 найдены в старом шлюзе на бывшем offlinenet-хосте (через SSH agent@82.23.177.216:2222), Perplexity pwm работал на ноутбуке владельца через обратный туннель на старый хост (172.20.0.1:8410); admin-инструменты Kuma/Beszel недоступны без логина владельца.
- Интернет и второе мнение: запрошено через штатный MCP Perplexity (сенсор `laptop`, `sensor_ask`): для Perplexity — обратный SSH-туннель на новый VPS с отдельным shell-less пользователем, `permitlisten`, ufw-ограничением и локальным relay; для Яндекса — отдельные пресеты/теги, токены только в secret env, code-server не получает Yandex/Perplexity; главные риски — prompt injection из почты/файлов, утечка токенов, зависимость от ноутбука.
- Долг egress-allowlist и HITL для изменяющих инструментов остаётся; admin Яндекса подключён только в DSH-пресет, токен без прав админа организации.

## Сделано (агент)
- **1MCP stack `mcp-proxy` (id=14, endpoint 3):** обновлён compose (env-ссылки `${YANDEX_*_TOKEN}` + сервис `perplexity-relay`), `mcp.json` (5 upstream: disk/calendar/mail/telemost/admin, URL `https://mcp.360.yandex.net/v1/.../mcp`, заголовок `OAuth ${VAR}`; `perplexity` → `http://perplexity-relay:8410/mcp`), `presets.json` (dsh, vscode-ro + отдельные yandex-*, perplexity). Теги yandex/perplexity только `ro,yandex*,dsh`; `vscode-ro` остаётся docs/thinking.
- **Токены Yandex 360:** перенесены из старого шлюза в env стека Portainer `mcp-proxy` (5 переменных `YANDEX_*_TOKEN`; в git только `${VAR}`; в контейнере `printenv` — 5 YANDEX_*_TOKEN). Файл `secrets/yandex360_tokens.txt` — локальный 600, gitignored.
- **Relay Perplexity:** `infra/mcp-proxy/perplexity-relay.mjs` в контейнере `perplexity-relay` (ioainet/mcp-proxy:0.41.0, read_only, cap_drop ALL, user 1000, без портов наружу, relay работает только во внутренних сетях). Отдаёт 4 инструмента (sensor_usage/ask/tools/call), initialize/tools/list отвечают локально, tools/call → upstream `http://172.21.0.1:8410/mcp` с таймаутом.
- **Туннель Perplexity:** на VPS создан пользователь `pplx-bridge` (nologin), `authorized_keys`: `restrict,port-forwarding,permitlisten="172.21.0.1:8410"` (ключ устройства `ioainet_tunnel_win_ed25519`); sshd drop-in `99-ioainet.conf`: `AllowUsers ioainet pplx-bridge`, `GatewayPorts clientspecified`; ufw: `172.21.0.0/16 → 172.21.0.1:8410/tcp`. Туннель слушает только на docker-bridge egress-сети (не 0.0.0.0), публичного 8410 нет.
- **Ноутбук владельца:** новый скрипт `C:\Users\vdove\ioainet\pplx-bridge.ps1` (в репо `infra/mcp-proxy/pplx-bridge.ps1`), задача `ioainet-pplx-bridge` (AtLogOn; sensor pwm + reverse tunnel на VPS). Старая задача `dsh-laptop-bridge` остановлена и отключена (оставлена для отката), старый туннель на бывший хост снят (старый хост: 8410/8411 больше не слушаются).
- **Скрипты:** `scripts/ioainet-44-mcp-migrate.sh` (бэкап → конфиг/env → PUT стека → rotate → проверки → откат), `scripts/ioainet-44-perplexity-tunnel.sh` (пользователь/sshd/ufw с бэкапом и откатом), `scripts/ioainet-mcp-maintenance.sh` теперь сохраняет env стека при update-compose.
- **Бэкапы:** `/opt/backups/44-mcp-20261220T160555Z`, `/opt/backups/44-perplexity-20261220T155435Z`, `/opt/backups/mcp-token-20261220T160623Z`.
- **Токены 1MCP:** перевыпущены (`systemctl start ioainet-mcp-token-rotate.service`, Result=success, статус `20261220T160623Z`); DSH-токен видит 6 MCP-серверов, узкий vscode-токен — нет (проверено).

## Проверено
- `verify-core`, `verify-infra`, `verify-dsh` — OK; порты снаружи 2222/80/443.
- Контейнеры: 16 (15 healthy; `beszel-agent` running), `perplexity-relay` healthy; метка `autoheal=true` на 13 (добавлен relay).
- Через 1MCP (DSH-токен): `tool_list` по каждому серверу OK для `yandex_disk/calendar/mail/telemost/admin` и `perplexity`; `tool_invoke` Perplexity `sensor_usage` — 200 (199 Pro-поисков осталось), `yandex_calendar.calendar.list_calendars` — 200. Узкий vscode-токен: Yandex/perplexity скрыты.
- Perplexity через relay после снятия старого туннеля: `sensor_usage` 200 (туннель только на новый VPS).
- Kuma: `user=1`, `monitor=0`, `notification=0`; Beszel: `users=1`, `_superusers=1`, `systems=0` — шаги владельца в UI не выполнены (агент не создаёт админов/пароли и не обходит UI).

## Осталось владельцу
1. **Kuma:** войти `https://status.ioainet.io` (тоннель+Authelia 2FA), добавить мониторы (portal/auth/dsh/npm/kuma/dozzle/beszel; code/mcp-gateway — push/внутренний маршрут) и уведомления Telegram `@ioainet_tg_bot` + почта `ioainet_alert@stratum.is`.
2. **Beszel:** войти `https://beszel.ioainet.io` → Add System → Name `ioainet`, Host/IP `/beszel_socket/beszel.sock` (SSH-режим), проверить `up`.
3. **Долги** (см. `docs/ioainet-plan-tree.md` §9): NPM Access List для core; restic OAuth-приложение владельца; решение о переносе restic-репо; egress-allowlist 1MCP; Playwright/Serena не подключать без явной команды/T3; Kilo Code/Continue — после аудита `docs/registries/vscode-plugins.md`; autoheal broad allowlist; code-server auth none/Portainer API видимость; 2FA Hostkey/recovery; Telegram SSH-уведомления; NPM-сессия агента (проверить срок); долги по плану 1.3/5/6/7/8.

## Откат
- Ноутбук: `Disable-ScheduledTask ioainet-pplx-bridge` + остановить его, включить/запустить `dsh-laptop-bridge` (старый скрипт/ключ на месте). Это вернёт Perplexity на старый хост и сломает новый relay.
- VPS: `/opt/backups/44-perplexity-20261220T155435Z/99-ioainet.conf` → `/etc/ssh/sshd_config.d/`, `sshd -t && systemctl reload ssh`; удалить ufw-правило `8410` при необходимости; `userdel pplx-bridge` (и его home) по решению.
- 1MCP: `/opt/backups/44-mcp-20261220T160555Z/mcp-proxy-data.tar.gz` → `/opt/stacks/`, вернуть stack-файл из бэкапа Portainer (или `git revert` коммита 4.4 + `ioainet-mcp-maintenance.sh update-compose`), затем `systemctl start ioainet-mcp-token-rotate.service`.
