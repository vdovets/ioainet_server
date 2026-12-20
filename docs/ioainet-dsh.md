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
- NPM Advanced config (`infra/nginx/advanced/dsh.conf`) — только администратор NPM: владелец вставляет в UI
  (`http://127.0.0.1:8081` через тоннель → Hosts → dsh.ioainet.io → Advanced → Save) или запускает
  `bash scripts/ioainet-npm-owner-apply-advanced.sh` (скрытый ввод; применяет auth/core/infra/dsh).
- До применения Advanced: снаружи `403` (ACL), через тоннель `401` напрямую DSH. После Advanced:
  через тоннель `302 → https://auth.ioainet.io` (forward-auth), вход с 2FA, затем DSH.
- **Launch URL** (одноразовый токен входа DSH) — `/root/dsh-launch-url.txt` (600, root). Не печатать в чат/логи;
  выдаётся владельцу по защищённому каналу. После рестарта/обновления перечитывается из логов контейнера.
  Если ссылка не нужна/утекла — рестарт контейнера меняет токен (скрипт `restart`).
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
  npm→dsh:3080, через тоннель `302 → auth`, auth 200, TLS валиден. До Advanced часть проверок (302) падает —
  это ожидаемое состояние до действия владельца. `verify-core`/`verify-infra` остаются зелёными.

## Особенности сервера
- `docker build` на сервере — только с `--network host`: в дефолтной `bridge`-сети контейнеры не резолвят внешние
  имена (DOCKER-USER DROP для DNS); в user-defined сетях (`ioainet_net`) DNS работает, поэтому DSH в рантайме
  имеет egress.
- Порты наружу — только 2222/80/443 (UFW); DSH наружу не публикуется.
