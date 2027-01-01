# DSH Web (`dsh.ioainet.io`) — развёртывание и обслуживание

Официальный DeepSeek Harness `@deepseek-ai/dsh@0.3.0-rc.4` (npm), тонкий контейнер, доступ только через тоннель + SSO.
Шаг плана 4.1 (`docs/ioainet-plan-tree.md`).

## Состав
- Образ: `ioainet/dsh:0.3.0-rc.4`, собирается на сервере из `infra/dsh/Dockerfile`
  (`node:24.22.3-bookworm-slim` pinned digest + официальный npm-пакет; `dsh --version` = 0.3.0-rc.4).
  Инструменты для агента: bash, git, ripgrep, python3, jq, curl, procps. Non-root `1000:1000`, `init: true`,
  `no-new-privileges`, лимиты 1 CPU / 1G / 512 pids, логи json-file 10m×3.
- Стек Portainer: `dsh` (id=6), `infra/dsh/docker-compose.yml`: контейнер `dsh` в `ioainet_net`, статический IP
  `172.19.0.50`, порт 3080 не публикуется наружу.
- Запуск: `dsh --profile web --host 172.19.0.50 --port 3080 --no-open --public-url https://dsh.ioainet.io/
  --trusted-host dsh.ioainet.io`. DSH требует конкретный bind-IP (0.0.0.0 отклоняется); Host-fence принимает
  `dsh.ioainet.io`. NPM проксирует с сохранением Host (`infra/nginx/advanced/dsh.conf`, WebSocket + long timeout).
- Тома: `/opt/stacks/dsh/home` → `/home/node/.dsh` (профиль, сессии, настройки; 1000:1000, 700) и
  `/srv/ioainet/volume` → `/workspace` (рабочая папка; 1000:1000, 700). Ключи моделей владелец вводит в UI DSH
  (хранятся в профиле; в чат/логи/git не попадают).

## Доступ и защита
- DNS `dsh.ioainet.io → 212.108.82.12`; NPM proxy host id=5 → `http://dsh:3080`, LE-сертификат id=5
  (автообновление), ACL «Tunnel only» id=1, `allow_websocket_upgrade=true`.
- Authelia: правило `dsh.ioainet.io: two_factor` в `infra/auth/configuration.yml` (применено).
- Сессия Authelia (01.01.2027): `inactivity: 1h`, `expiration: 12h`, `remember_me: 1M` (было `5m`/`1h` — DSH разлогинивался после 5 минут простоя и просил 2FA снова; причина подтверждена логом `Session ... exceeded configured session inactivity`). Применение на хосте: `sudo bash scripts/ioainet-authelia-apply-config-host.sh` (бэкап → validate-config → restart → health/маршруты, автооткат). Галочка «Remember me» на входе даёт сессию до 1 месяца без повторного 2FA.
- NPM Advanced config (`infra/nginx/advanced/dsh.conf`) применён 20.12.2026 05:05 MSK: forward-auth Authelia активен (WebSocket-заголовки; таймауты 3600с — через `infra/nginx/snippets/proxy-dsh.conf`). Повторить/обновить: `bash scripts/ioainet-auth-prepare.sh` (синхронизирует сниппеты) → `bash scripts/ioainet-npm-apply-dsh-advanced-tempadmin.sh` (временная роль admin агентской учётки NPM, бэкап БД, откат `advanced_config=""` при ошибке, возврат роли `[]`; по плану 4.1 «владелец/скрипт временной роли»). Владелец также может применить/обновить в NPM UI (Hosts → dsh.ioainet.io → Advanced → Save) или `bash scripts/ioainet-npm-owner-apply-advanced.sh`. Важно: не включать одновременно `/snippets/proxy.conf` и свои `proxy_http_version`/`proxy_read_timeout`/`proxy_send_timeout` — nginx падает на дублях; для DSH используется `proxy-dsh.conf`.
- Доступ сейчас: снаружи `403` (ACL), через тоннель `302 → https://auth.ioainet.io` (forward-auth), вход с 2FA, затем DSH. `verify-dsh` OK 20.12.2026 05:06 MSK; `verify-core`/`verify-infra` OK.
- **Launch URL** (одноразовый токен входа DSH) — `/root/dsh-launch-url.txt` (600, root) на сервере; локальная копия для владельца — `var/dsh-launch-url.txt` (600, gitignored), в чат/логи не печатается. После рестарта/обновления перечитывается из логов контейнера.
  Если ссылка не нужна/утекла — рестарт контейнера меняет токен (скрипт `restart`).
- **Вход владельца подтверждён 20.12.2026 05:11 MSK:** владелец прошёл Authelia 2FA и ввёл ключ DeepSeek; `.credentials.yaml` создан (600), в логе DSH `[llm-deepseek-api-key] ... loaded 2 model(s)`; `verify-dsh` OK.
- Сам DSH проверен внутри: обмен launch token → `303` + Set-Cookie, UI `/` → `200`, `<title>DeepSeek Harness</title>`.

## Обслуживание (`scripts/ioainet-dsh-maintenance.sh`)
- `backup [label]` — tar.gz профиля `/opt/stacks/dsh/home` + sha256 в `/opt/backups/dsh-<label>-<TS>/` (600/700).
- `restart` — бэкап профиля → `POST /api/endpoints/3/docker/containers/dsh/restart` через Portainer API →
  ожидание healthy → HTTP-проверка `Host: dsh.ioainet.io` → перечитать launch URL. Проверено 20.12.2026 05:01 MSK
  (HTTP 204, healthy, HTTP 401 без токена — ожидаемо).
- `update <version> [--force]` — бэкап профиля и stack-файла → сборка `ioainet/dsh:<version>` (`--network host`,
  `dsh --version` в образе) → PUT стека через Portainer API → healthy → проверка версии в контейнере и HTTP →
  перечитать launch URL → обновить `infra/dsh/Dockerfile` и `docker-compose.yml` (закоммитить). При ошибке —
  автоматический откат stack-файла на прежний. Поток проверен `update 0.3.0-rc.4 --force` 20.12.2026 05:00 MSK.
- Журнал: `var/ops-journal.log`; chronos-события: `var/chronos/events.jsonl` (локальный MVP-1; стек `chronos`
  в плане позже).
- Restic (03:30) включает `/opt/stacks` (в т.ч. `/opt/stacks/dsh/home`) и `/srv/ioainet/volume`; локальные
  бэкапы профиля `/opt/backups/dsh-*` — дополнительный слой перед обновлением.

## Ручное восстановление профиля (если новая версия повредила профиль)
1. Остановить контейнер: через Portainer API `POST /api/endpoints/3/docker/containers/dsh/stop`.
2. Сохранить текущий профиль: `sudo mv /opt/stacks/dsh/home /opt/stacks/dsh/home.broken-<TS>`.
3. Распаковать бэкап: `sudo tar -C /opt/stacks/dsh -xzf /opt/backups/dsh-<label>-<TS>/home.tar.gz` (права
   1000:1000, 700; проверить `sha256sum -c manifest.sha256`).
4. Запустить: Portainer API `POST .../containers/dsh/start`, дождаться healthy; `bash scripts/ioainet-dsh-maintenance.sh restart`
   (обновит launch URL и проверит HTTP). Либо `update <прежняя версия>` — откат стека.

## Проверки
- `bash scripts/ioainet-verify-dsh.sh` — DNS, снаружи HTTPS 403/HTTP 301, healthy, нет портов наружу,
- `bash scripts/ioainet-verify-dsh.sh` — DNS, снаружи HTTPS 403/HTTP 301, healthy, нет портов наружу, npm→dsh:3080, через тоннель `302 → auth`, auth 200, TLS валиден. Проверено OK 20.12.2026 05:06 MSK; `verify-core`/`verify-infra` остаются зелёными.

## Особенности сервера
- `docker build` на сервере — только с `--network host`: в дефолтной `bridge`-сети контейнеры не резолвят внешние
  имена (DOCKER-USER DROP для DNS); в user-defined сетях (`ioainet_net`) DNS работает, поэтому DSH в рантайме
  имеет egress.
- Порты наружу — только 2222/80/443 (UFW); DSH наружу не публикуется.

## MCP-клиент (шаг 4.2, 20.12.2026)

- DSH подключён к единому шлюзу 1MCP: запись `mcp-1mcp` в `/opt/stacks/dsh/home/profiles/web/cordis.patch.yml`
  (`@deepseek-ai/dsh-mcp-client`, `serverName: oneup`, `transport: streamable-http`,
  `url: http://mcp-gateway:3050/mcp`, `toolCallTimeoutMs: 90000`, `reconnect.enabled: true`).
- Заголовок: `Authorization: Bearer ${process.env.MCP_PROXY_TOKEN}`; значение — в Portainer stack env `MCP_PROXY_TOKEN`
  (CLI-токен 1MCP, TTL 7 суток; в compose только `${MCP_PROXY_TOKEN}`, в git не попадает).
- Сеть: DSH в `ioainet_net` (172.19.0.50) + `ioainet_proxy_net` (internal; доступ к `mcp-gateway:3050`).
- Скрипты: `scripts/ioainet-mcp-dsh-integrate.sh` (подключение с бэкапом профиля/stack-файла и авто-откатом),
  `scripts/ioainet-mcp-token-refresh.sh` (ротация токена + пересоздание DSH + проверка MCP).
- Проверено: из контейнера DSH initialize → 200 + session, `tools/list` = `tool_list/tool_schema/tool_invoke`,
  `tool_list` видит context7 и sequential-thinking, `tool_invoke` sequential-thinking → 200/result;
  `verify-core`, `verify-infra`, `verify-dsh` — OK.
- Важно: при смене токена/профиля DSH пересоздаётся (стек PUT через Portainer API); launch URL обновляется
  в `/root/dsh-launch-url.txt` (600). Новые MCP-инструменты могут требовать новой сессии DSH для сброса кэша схем.

## Автообновление токена 1MCP (20.12.2026)
- На VPS включён systemd-таймер `ioainet-mcp-token-rotate.timer` (Mon,Thu 04:10 Europe/Moscow): обновляет env `MCP_PROXY_TOKEN` стека dsh, пересоздаёт DSH и проверяет MCP initialize; статус `/var/lib/ioainet/mcp-token-status.json`, лог `/var/log/ioainet-mcp-token-rotate.log`; установка — `scripts/ioainet-43-host-setup.sh`. Подробно — `docs/ioainet-mcp.md` §9. Ручной `scripts/ioainet-mcp-token-refresh.sh` остаётся для внеплановой ротации.

## Переезд проектных сессий ioinet (28.12.2026)

- Перенесены только 14 проектных сессий `--root-ioainet_io--` из
  `var/dsh-sessions-ioainet-20261227.tar.gz` в `/opt/stacks/dsh/home/sessions/`
  (`ioainet:ioainet`, каталоги 700, файлы 600, без `session.lock`). 1245 `/workspace`
  и 14 crypto не переносились.
- Глобальные правила: `/opt/stacks/dsh/home/AGENTS.md` (600). Скрипт переноса:
  `scripts/ioainet-dsh-sessions-migrate.sh` (бэкап в `/opt/backups/dsh-sessions-migrate-*`).
- Канонический путь проекта в DSH — `/workspace/ioainet_io`
  (`infra/dsh/docker-compose.yml`: `working_dir: /workspace/ioainet_io`, только том
  `/srv/ioainet/volume:/workspace`). Старый путь `/root/ioainet_io` оставлен алиасом:
  в образе DSH создан симлинк `/root/ioainet_io -> /workspace/ioainet_io` и `chmod 755 /root`.
  Так старые сессии с `cwd=/root/ioainet_io` и текущие с `/workspace/ioainet_io` дают
  один `realpath` и одну группу в UI.
- Объединение двух записей workspace (14 старых + текущая сессия) выполняется
  `scripts/ioainet-dsh-workspace-merge-apply.sh` после простоя сессии
  (`scripts/ioainet-dsh-apply-when-idle.cjs`): бэкап stack/profile/workspace.json → stop →
  слияние в один workspace `/workspace/ioainet_io` → Portainer PUT нового compose →
  healthy → проверка symlink/workspace.json/списка сессий/HTTP; при ошибке откат stack и
  `workspace.json`. Статус — `var/dsh-workspace-merge.status`.
- Токен-диета: установлен `dsh-fast` 0.2.45 (профиль `web`, pnpm 10.28.0 добавлен в
  `infra/dsh/Dockerfile`); встроенные `compaction-basic`/`command-compact`/`tool-result-pruner`
  уже в пресете `standard`. `@stratum/token-tweaks` в npm не найден (404) и в рабочем
  пространстве отсутствует — используется встроенный контур; вернуться, если пакет появится.
- Замер `fast_report` (текущая сессия): system 2847 + tool schema 8660 ≈ 11.5k токенов
  (цель ≤25k), surface 210569, cache hit 99%, компакций 0 на момент замера.
- VS Code-DSH: чек-лист — `docs/ioainet-vscode-dsh.md` (проект общий, расширения пока не
  ставились, `vscode-ro`/HITL проверены, сценарий DSH→VS Code проверен).
- Обслуживание: `scripts/ioainet-dsh-image-rebuild.sh` пересобирает образ с pnpm и
  symlink-алиасом `/root/ioainet_io` без пересоздания контейнера (бэкап тега `*-backup-*`).
- Заголовки старых сессий: `scripts/ioainet-dsh-titles-cache-rebuild.mjs` собирает
  `storages/session_projcache` из последних событий `session/title`; скрипт
  `scripts/ioainet-dsh-titles-cache-apply.sh` делает бэкап кэша, останавливает DSH,
  запускает rebuild через Node 24 образа (multi-frame zstd), стартует DSH и проверяет
  `session/list` через `scripts/ioainet-dsh-verify-titles.cjs`. Статус —
  `var/dsh-titles-cache.status`. Проверено на копии профиля: 15/15 сессий с title.
