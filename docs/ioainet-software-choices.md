# Оптимальный софт: DSH, SSO, упаковка MCP, файл-комбайн, ключ GitHub

Решения владельца 19.12.2026: DSH — «самый свежий уже доступный релиз»; SSO, упаковку
локальных MCP, формат файла-комбайна для macOS/Linux и ключ GitHub — «подбери
оптимальный софт». Ниже — выбор с фактами (проверено 19.12.2026) и обоснованием; на
новом сервере пока ничего не установлено.

## 1. DSH — официальный свежий релиз

- **Релиз:** `@deepseek-ai/dsh@0.3.0-rc.4` — на 19.12.2026 это `latest` и `next` в npm
  (проверено `npm view @deepseek-ai/dsh`); установленная в текущей среде версия для
  справки — `0.2.2-rc.5`.
- **Требования:** Node.js `^24.22.3 || >=26.13.1` (из манифеста npm-пакета
  `0.3.0-rc.4`), распакованный размер ~10,9 МБ. На новом сервере ставим официальный
  Node (например, официальный образ `node:24.22.3-bookworm-slim` с закреплённым
  digest), затем официальный npm-пакет DSH.
- **Как ставим (без своего кода):** тонкий контейнер из официального Node-образа:
  `npm i -g @deepseek-ai/dsh@0.3.0-rc.4` (или `dsh` из официального пакета), `dsh web`,
  профиль/данные в томе `dsh_home` (например, `/opt/stacks/dsh/home`), workspace —
  `/srv/ioainet/volume` → `/workspace`. Никакого `stratum/dsh` и никакой сборки из
  исходников; базовый образ и пакет — точные версии/digest. Альтернатива — хостовая
  установка через systemd тем же официальным пакетом; для единообразия стеков и
  сетевой изоляции выбираем контейнер.
- **Почему не ждём «стабильную»:** владелец сказал «ставим самый свежий уже доступный
  релиз»; `latest` указывает на `0.3.0-rc.4`, это предрелиз — фиксируем версию, а
  обновления делаем по процедуре: копия профиля/стенд → `dsh --version`, загрузка
  профиля/плагинов, `/health`, пробный вопрос, MCP-инструменты → потом прод; откат —
  прежний тег/бэкап профиля. Не тянем `next`/`latest` автоматически.
- **Совместимость:** наши `@stratum/*` (28 пакетов) и внешние плагины — проверять на
  `0.3.0-rc.4` до установки (см. [registries/dsh-plugins.md](registries/dsh-plugins.md),
  [registries/our-dsh.md](registries/our-dsh.md)). Официальные бандлы (session-search,
  terminal, tool-worktree, plugin-market) брать версии под `0.3.0-rc.4`; внешние
  плагины с `engines.dsh <0.3.0` (`dsh-fast`, `dsh-manage-session`, `dsh-genui`) на
  новом сервере не загрузятся до обновления авторами.
- **Доступ:** `dhs.ioainet.io` → `dsh:3080` только через тоннель + SSO 2FA (имя в зоне — `dhs`; `agents` — резерв под идею).
  DSH-профиль `web`; MCP-клиент — один, на `http://mcp-proxy:3050/mcp` (1MCP).

## 2. SSO с 2FA — Authelia (SQLite, forward-auth)

Кандидаты: **Authelia** (выбор), Authentik (2026.11.1, тяжелее: сервер+worker+Postgres+
Redis — избыточно для одного сервера), NPM Access List (только Basic Auth — 2FA не даёт;
оставляем для `school` как сейчас), «что-то ещё» — не проверено/не нужно.

- **Выбор: Authelia `4.39.28`** (последний GitHub-релиз на 19.12.2026; в старом
  контуре был проверен `4.38` и конфиг уже есть в `/workspace/infra/auth`,
  `/workspace/docs/authelia.md`). 2FA: TOTP (Google Authenticator/Aegis/1Password),
  WebAuthn (в старом конфиге `webauthn.disable: true`; на новом можно включить при
  желании); forward-auth для NPM (`auth_request /api/verify`, редирект на
  `auth.ioainet.io`); правила `two_factor`/`deny` по доменам.
- **Хранилище:** **SQLite** `/data/db.sqlite3` в томе `auth_data` (сессии, бан-лист,
  TOTP-секреты) + `/data/users_database.yml` (argon2id-хеши; пароль не передаём, хеш
  считает скрипт `authelia-user.mjs` локально) — внешняя БД/Redis не нужны (как в
  старом одно-контейнерном compose). Конфиг `configuration.yml` монтируется **ro** из
  репозитория (`/opt/stacks/sso/config`), изменяемые данные — только том.
- **Кого закрываем (уровень C):** `core`, `dhs`, `status`, `logs`, `nginx`, `auth`,
  `code`, `portainer` (через reverse-proxy-маршрут), `dozzle`, `beszel`, `forgejo`,
  `new-api`; `ioainet.tech` — позже, когда появится. `auth.ioainet.io` — сам SSO-портал
  (только тоннель; иначе не зайти при закрытом SSH). `school` — NPM Access List (как
  сейчас), максимум — +SSO; `spiral.stratum.is` — публично.
- **Интеграция:** NPM Advanced config на каждый защищённый Proxy Host: `auth_request`,
  `error_page 401`, `auth_request_set $user`, заголовки `Remote-User/Email/Groups`,
  WebSocket (для DSH) — `proxy_set_header Upgrade/Connection` и длинные таймауты.
  API-маршруты с токеном (если понадобятся, например Portainer API) — отдельный
  location с `satisfy any` и allow только `172.21.0.0/16`, не открывая публично.
- **Периметр:** портов наружу нет; только `proxy_net` (NPM ходит на `http://sso:9091`);
  доступ к `auth.ioainet.io` — только через тоннель (чтобы страница входа не была
  публичной). NPM-админка — собственная 2FA.
- **Эксплуатация:** бэкап `auth_data` + `configuration.yml`; создание/сброс
  пользователя — скриптом; recovery: отключить 2FA/сбросить TOTP через CLI или
  восстановление тома; ротация паролей/ключей; 2FA на внешних аккаунтах (reg.ru, GitHub,
  Яндекс 360, Telegram, Forgejo) — отдельно.
- **Почему не Authentik:** для 1–3 пользователей и 10–15 веб-точек Authelia проще,
  один контейнер + SQLite, уже есть проверенный конфиг/скрипт; Authentik — если
  понадобятся OIDC-приложения/много пользователей и роли.

## 3. Упаковка локальных MCP (serena / playwright / sequential-thinking)

| Сервер | Транспорт/упаковка (выбор) | Почему и детали |
|---|---|---|
| **Serena** | **Отдельный контейнер `mcp-serena`, HTTP-режим** (родной HTTP-транспорт Serena; `--transport`/конфиг — по её документации), порт только в `proxy_net`; в 1MCP — upstream HTTP | Serena сама поддерживает запуск MCP-сервера в HTTP-режиме (README); управляется `uv`, нужен LSP/workspace; GPL-3.0-or-later (отдельный процесс/контейнер — не линкуем код; лицензия отмечена в аудите); монтируем `/srv/ioainet/volume` (для чтения/правок — по политике), лимиты CPU/RAM; наружу порт не публикуется |
| **Playwright MCP** | **Отдельный контейнер из официального образа `mcr.microsoft.com/playwright/mcp`** (закрепить тег + digest), `--headless --browser chromium --no-sandbox --port 8931 --host 0.0.0.0` внутри `proxy_net`, `--isolated`, `--allowed-hosts` — только внутренние имена (не `*`); upstream SSE/HTTP в 1MCP | Официальный образ уже содержит Chromium/Playwright; `--port` включает HTTP/SSE-транспорт (README Playwright MCP); порт наружу не публикуем; память/диск/CPU-лимиты; профиль браузера — `--isolated` или отдельный том (вне restic); сеть — по минимуму |
| **Sequential Thinking** | **stdio внутри 1MCP**: официальный npm-пакет `@modelcontextprotocol/server-sequential-thinking` (точная версия) предустановлен в тонкий образ `infra/mcp-proxy/Dockerfile` (`FROM ghcr.io/1mcp-app/agent:<пин>` + `npm i -g ...@<pin>`); 1MCP запускает его как stdio-сервер; **без отдельного HTTP-порта** | Сервер лёгкий, без состояния/сети/файлов; отдельный контейнер не нужен; нельзя `npx -y` в рантайме (воспроизводимость/сеть) — ставим в образ на сборке; если политика потребует изоляции — обернуть `supergateway`/`mcp-proxy` в отдельном контейнере |
| **Perplexity MCP** | не локальный: сторонний `perplexity-web-mcp` на ноутбуке + SSH-reverse тоннель; upstream в 1MCP | как в offlinenet; свой сенсор-прокси не нужен (ленивость 1MCP) |
| **1MCP-прокси** | `ghcr.io/1mcp-app/agent:<пин>` + см. выше; `DO_NOT_TRACK=1`, ленивые `tool_list`/`tool_schema`/`tool_invoke`, теги/пресеты/`disabledTools`; только `proxy_net`, наружу не публикуется; `mcp.json`/`config.toml` в git без секретов (`${VAR}`), значения — env 600/Portainer | единый MCP-эндпоинт для DSH и code |

Итог: **HTTP-контейнеры** для Serena/Playwright (им нужны workspace/браузер и они
поддерживают HTTP), **stdio внутри 1MCP** для Sequential Thinking (крошечный, без
состояния), всё остальное — remote HTTP (Яндекс 360, Вики, Context7) или наш/сторонний
HTTP (`ioainet-mcp`, `search-mcp`, Perplexity через тоннель). Все версии — точные.

## 4. Файл-комбайн для нового устройства (Windows / macOS / Linux)

**Выбор: самораспаковывающиеся одноразовые скрипты с одноразовым SSH-ключом
ограниченного действия (forced command).** Публичный endpoint регистрации НЕ создаём —
периметр не расширяем; используется уже публичный пока SSH 2222.

- **Единый генератор:** `scripts/device-kit.mjs --device <имя> --os win|mac|linux`;
  создаёт файл в защищённом каталоге и отправляет владельцу (SMTP/через тоннель), не
  кладёт приватные ключи в git/портал. Для каждого устройства — своя запись в
  `devices.html`.
- **Одноразовый вход:** сервер генерирует временную пару ключей (TTL ~15–30 мин,
  single-use) и добавляет публичную часть в `authorized_keys` пользователя `ioainet`
  с опциями `restrict,command="/usr/local/sbin/ioainet-enroll <id>"` (helper проверяет
  токен/TTL, принимает новый pub-ключ, добавляет его с комментарием
  `ioainet-device:<имя>`, удаляет временную строку и токен, пишет журнал). Файл комбайна
  содержит временный приватный ключ (или токен) и НЕ содержит постоянных секретов.
- **Что делает скрипт на устройстве:** генерирует постоянный `ed25519`-ключ
  (`~/.ssh/id_ed25519_ioainet_<имя>`); через `ssh` с временным ключом передаёт pub-ключ
  в forced command; настраивает `~/.ssh/config` (`Host ioainet`, host
  `212.108.82.12`, port `2222`, user `ioainet`, IdentityFile); устанавливает и
  запускает тоннель с автозагрузкой; проверяет статус; удаляет временный ключ и
  временные файлы; выводит «готово». Файл-комбайн владелец удаляет после запуска.
- **Windows:** `.bat` (как старый «комбайн» с встроенным PowerShell base64) + `bridge.ps1`
  (режимы `-All/-Sensor/-Tunnel/-Status/-InstallTask/-Stop/-RemoveTask`, задача
  Планировщика, автозагрузка, `RestartCount 3`, reconnect loop; обратные форварды
  8410/8411 на `172.21.0.1`, SOCKS 1080, RDP 13389, `ServerAliveInterval=30`).
- **macOS:** `.command` (двойной клик; POSIX/bash; `ssh-keygen`, `ssh`; перед запуском
  может понадобиться снять карантин `xattr -d com.apple.quarantine` или
  «Открыть» из контекстного меню; `chmod +x`). Автозагрузка — LaunchAgent
  `~/Library/LaunchAgents/com.ioainet.bridge.plist` (`RunAtLoad`, `KeepAlive`), тоннель —
  `bridge.sh --all`.
- **Linux:** `.sh` (`chmod +x`, запуск из терминала). Автозагрузка — user-юнит
  `~/.config/systemd/user/ioainet-bridge.service` (`Restart=always`, `RestartSec=10`,
  `WantedBy=default.target`; `loginctl enable-linger <user>` для работы без входа).
  Общий POSIX-скрипт `bridge.sh` — та же логика, что `bridge.ps1` (без PowerShell).
- **Ограничения/безопасность:** временный ключ ограничен одной командой и временем;
  приватные ключи не печатаются в лог/чат/портал; в письме — только файл(ы) комбайна
  (лучше архив с паролем/через менеджер паролей по решению); после закрытия SSH
  публичного enroll придётся делать через тоннель/другой доверенный канал —
  зафиксировано в карте безопасности; повторить вход можно новым комбайном; отзыв —
  строка ключа на `devices.html`/`authorized_keys`.
- **Почему не публичный HTTPS enroll endpoint:** любая публичная точка регистрации
  ключей — новая поверхность атаки; три текущие точки входа (80/443 NPM, SSH 2222)
  минимальны; одноразовый ключ + forced command проще проверить.

## 5. Ключ записи в GitHub

Старая проблема (прошлый контур): PAT без `Contents: write` и deploy key, привязанный
к другому репозиторию. Для `vdovets/ioainet_server` — минимальные права и разделение:

**Выбор (рекомендация):**
1. **Deploy key с правом записи** на репозиторий `vdovets/ioainet_server` (отдельная
   пара `ed25519`, только на сервер; private key — файл 600
   `/opt/stacks/git/secrets/id_ed25519_github_ioainet`, public — в GitHub → Settings →
   Deploy keys → Add deploy key → «Allow write access»). Используется для `git push/pull`
   по SSH; отозвать можно в настройках репозитория; доступа к другим репозиториям и к
   GitHub API не даёт.
2. **Fine-grained PAT** для API/PR/релизов (если нужны `gh`/API скрипты): только
   `vdovets/ioainet_server`, права **Contents: Read and write**, **Pull requests:
   Read and write**, **Metadata: Read** (при необходимости Actions: Read; ничего
   лишнего), срок 90 дней, хранить `secrets/gh-token` 600/Portainer Env; перед PR —
   проверить `gh auth status`/API; по истечении — ротация. Не classic PAT.
3. Альтернатива при развитии автоматизации — **GitHub App** (короткоживущие
   installation-токены, тонкие права, аудит); дороже в настройке, но лучше для CI/
   нескольких сервисов. Пока достаточно deploy key + fine-grained PAT.

**Настройка/ротация:** ключ генерировать на сервере (`ssh-keygen -t ed25519 -a 100 -C
"ioainet-deploy" -f ...`), публичный добавить в GitHub, `~/.ssh/config` `Host github.com`
с `IdentityFile`; проверить `ssh -T git@github.com` и `git push` в тестовую ветку;
старый ключ/токен отзывать только после успешной проверки нового; секреты не в git/
чате; перед коммитом — `check-secrets.sh`. Владелец добавит ключ/токен — до этого
коммиты остаются локальными; push ждёт.

## Сводка

| Вопрос | Выбор | Запасной/альтернатива |
|---|---|---|
| DSH | Официальный `@deepseek-ai/dsh@0.3.0-rc.4`, Node `^24.22.3 \|\| >=26.13.1`, тонкий контейнер из официального Node-образа | хостовая systemd-установка тем же пакетом; откат на прошлый тег |
| SSO 2FA | Authelia `4.39.28`, SQLite в томе `auth_data`, конфиг ro из git, NPM forward-auth | Authentik (если появятся OIDC/много пользователей), NPM ACL только для `school` |
| Serena | Отдельный контейнер, HTTP-режим, upstream в 1MCP; GPL-3.0+ учтена | stdio в 1MCP, если HTTP-образ неудобен |
| Playwright MCP | Официальный образ `mcr.microsoft.com/playwright/mcp` (pin/digest), HTTP/SSE `--port 8931`, headless/isolated, внутренние `--allowed-hosts` | — |
| Sequential Thinking | stdio внутри 1MCP, пакет предустановлен в тонком образе (pin) | `supergateway`-обёртка отдельным контейнером |
| Файл-комбайн | Одноразовый SSH-ключ + forced command; Windows `.bat`+PowerShell, macOS `.command`+launchd, Linux `.sh`+systemd user; общий `bridge.sh`; генератор `device-kit.mjs` | публичный enroll-endpoint — отклонён |
| GitHub | Deploy key (write) для git + fine-grained PAT для API/PR (90 дней); при росте — GitHub App | только deploy key, если API не нужен |
