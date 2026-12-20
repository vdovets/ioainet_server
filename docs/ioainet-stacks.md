# ioainet: стеки, входы/выходы, правила (обновлено 19.12.2026, раунд 3)

Основа — живой снимок `offlinenet.io` ([offlinenet-map.md](offlinenet-map.md)),
решения владельца ([ioainet-decisions.md](ioainet-decisions.md)), разбор
сессии-задумки ([ioainet-idea-session.md](ioainet-idea-session.md)) и анализ MCP
([ioainet-mcp.md](ioainet-mcp.md)). Проекты разведены полностью: `ioainet` — чистый
старт на `212.108.82.12`, `ioainet.io`. Plane/BTC/x-ui/кастомный DSH подтверждённо
исключены.

---

## 1. Что исключаем, что заменяем

| Было в offlinenet | Решение | В ioainet |
|---|---|---|
| `plane` (13 контейнеров), `plane-hook`, сеть `plane_default`, таймеры plane-* | не будет (подтверждено) | — |
| `btc` (dashboard/collector/db), сеть `btc_btc_internal`, таймер `btc-db-dump`, дампы | не будет (подтверждено) | — |
| `x-ui` (VPN 3x-ui, публичный 8443), сеть `x-ui_xui_net` | заменяем **SSH-reverse тоннелем** (технически грамотнее: нет публичного VPN-порта/панели) | тоннель «как offlinenet»: `laptop-bridge` + свой `bridge.bat` с автозагрузкой; при необходимости позже WireGuard |
| образ `stratum/dsh` (кастомный), `stratum/btc-*` | не используем | официальный DSH «из коробки»; свои образы — только `ioainet/*` или официальные |
| `stub` (заглушки stratum.*) | не переносим | сайты зон — на хостинге reg.ru |
| `spiral-gateway` (свой MCP-шлюз, 4 мета-инструмента) | **отбрасываем код** | 1MCP Agent — готовый прокси-контейнер с ленивой загрузкой (`tool_list`/`tool_schema`/`tool_invoke`) и пресетами/фильтрами |
| `yandex-mcp` (планировавшийся свой шлюз) | **не пишем** | 5 официальных MCP-серверов Яндекс 360 (Streamable HTTP, `Authorization: OAuth <токен>`) регистрируются в 1MCP |
| `dsh-laptop-proxy-1` / сенсор-обёртка (4 инструмента) | **отбрасываем обёртку** | сторонний Perplexity MCP на ноутбуке + SSH-тоннель; в 1MCP — upstream HTTP, экономия схем — за счёт ленивой загрузки 1MCP |
| `stratum-mcp` (свой MCP к данным проекта) | **оставляем логику**, адаптируем → `ioainet-mcp` | доменный MCP-сервер; upstream HTTP в 1MCP |
| `search-mcp` (свой MCP поиска + история) | **оставляем** | upstream HTTP в 1MCP (SearXNG остаётся за ним) |
| `counter` (python:3.13-slim) | **нужен**: позже перенос журнала на `stratum.today` + счётчик + Яндекс Метрика | стек `counter` возвращается (разворачиваем заранее; старый журнал работает до переноса) |
| `ioainet.tech` (сайт/юр. страница) | пока не нужен; **самый последний шаг общего плана — после бота** | финальный этап |
| Cursor IDE, DesktopCommanderMCP, Infisical, Obsidian, SQLite-сервер | не берём (подтверждено) | — |

---

## 2. Все стеки старого контура — что это и что делает

Живой offlinenet: 43 контейнера / 23 compose-группы. Колонка «В ioainet» — судьба стека.

| Стек (compose) | Контейнеры / образы | Что это и что делает | В ioainet |
|---|---|---|---|
| `infra` | `npm` (jc21/nginx-proxy-manager:2.17.1); `autoheal` (willfarrell/autoheal:1.2.0) | Точка входа: 80/443, TLS LE, маршрутизация, Access List, HSTS; `autoheal` перезапускает unhealthy (нужен `docker.sock`) | **Да.** `autoheal` — только через ограниченный `docker-socket-proxy` |
| `monitor` | `kuma` (louislam/uptime-kuma:2.5.12); `dozzle` (amir20/dozzle:v8.14.12) | Uptime Kuma: мониторы, статус-страница, push, алерты. Dozzle: логи контейнеров (`docker.sock:ro`) | **Да**, только через тоннель; Dozzle — через socket-proxy |
| `beszel` | `beszel` (henrygd/beszel:0.21.2); `beszel-agent` (host-сеть, Unix-сокет) | Лёгкий мониторинг ресурсов хоста: CPU/RAM/диск/сеть | **Да**: агент без прямого `docker.sock`, TCP-порт не публикуется |
| `portal` | `portal` (nginx:1.27-alpine) | Статический портал владельца `core.*`: панель, кабинеты, документация (69 страниц) | **Да** (`core.ioainet.io`), только тоннель; только админ-серверная часть (§6) |
| `dsh` | `dsh` (stratum/dsh:…pwm3); `dsh-laptop-proxy-1` (node:22-alpine); `memory-index`; `spiral-gateway` | DSH web (3080): сессии/инструменты/плагины; `laptop-proxy` — мост/сенсор к ноутбуку; `memory-index` — ночной индекс памяти; `spiral-gateway` — MCP-шлюз | **DSH — официальный «из коробки»**; `spiral-gateway`/сенсор-обёртка — отбрасываем; свой шлюз — 1MCP; `memory-index` — по решению (Memory Bank в `/srv/ioainet/volume/memory`) |
| `tgbridge` | `tgbridge` (stratum/dsh:…pwm) | Telegram-мост: HTTP `/api`, WS `/api/remote.mux`, :8098 (`/health`, `/tags`, `/notify`, `/inventory/*`), тема = сессия | **Этап 2–3** (после скелета и обживания); адаптация кода `projects/tgbridge`, бот `@ioainet_tg_bot`, свой образ/деплой |
| `tgbridge-test` | `tgbridge-test` | Второй экземпляр бота для полигона | **Да** (целевой набор; вместе с tgbridge) |
| `stt` | `stt` (openai-whisper-asr-webservice, digest, small) | Распознавание речи (`:9000/asr`) | **Да** |
| `search` | `search` (searxng, digest) | Свой метапоиск, JSON-API | **Да** |
| `search-mcp` | `search-mcp` (node:22-alpine) | MCP-инструмент поиска + история | **Да** (через 1MCP) |
| `stratum-mcp` | `stratum-mcp` (node:24-alpine) | MCP-мост к данным проекта | **Да**, свой аналог `ioainet-mcp` (через 1MCP) |
| `plane` | 13 контейнеров | Система задач/планирования Plane CE | **Исключено.** Вместо — Яндекс 360 + MCP |
| `plane-hook` | `plane-hook` (node:22-alpine) | Вебхуки/события Plane → агент | **Исключено** |
| `ingress` | `ingress` (node:22-alpine) | Дверь внешних событий: HMAC, ключ на источник, Idempotency-Key, 256 КБ, rate limit, карантин в `inbox/events/` | **Да** |
| `counter` | `counter` (python:3.13-slim) | Счётчик посещений журнала + GeoIP; публичный маршрут; соль в secrets, GeoIP ~850 МБ (вне restic), обновление раз в месяц | **Да** (под будущий журнал `stratum.today` + Метрика; разворачиваем заранее) |
| `btc` | `btc-dashboard`, `btc-collector`, `btc-db` (timescaledb) | Крипто-дашборд и сбор данных; сеть `btc_btc_internal` | **Исключено** |
| `code` | `code` (codercom/code-server:4.146.0) | VS Code Server в браузере | **Да**, только тоннель (по задумке: VS Code + DSH/Kilo Code/Continue) |
| `school` | `school` (nginx:1.27-alpine) | Статический сайт ai-school | **Да** — `school.ioainet.io`, аналог (та же задумка/функционал); **за NPM Access List, как сейчас** |
| `spiral-site` | `spiral-site` (nginx:1.27-alpine) | Витрина Spiral Stratum | **Да** — ведём с нового сервера; домен **`spiral.stratum.is`** (DNS A → новый IP) |
| `stub` | `stub` (nginx:1.27-alpine) | Заглушки доменов stratum.* | Не нужен (сайты на reg.ru) |
| `ollama` | `ollama` (ollama/ollama) | Локальная LLM, :11434 внутрь | **Да**, порт только внутренний; модели отдельный том, вне restic |
| `auth`? (был в списке кандидатов) | — | — | **SSO с 2FA** (`sso`, Authelia/аналог) — добавляем (см. §3) |

---

## 3. Единая целевая карта ioainet (всё сразу; этапы — только по зависимостям)

Владелец: **берём всё сразу** — ниже единый целевой набор (MVP+), без «когда-нибудь».
Этапы отражают порядок разворачивания (зависимости/безопасность), а не отказ.
MCP-прокси — **с точки 0** (вместе со скелетом), чтобы всё сразу сшивалось в систему.

### 3.1 MCP-слой (подробно — [ioainet-mcp.md](ioainet-mcp.md))

- **`mcp-proxy`** = 1MCP Agent (`ghcr.io/1mcp-app/agent:<пин>`), один контейнер в
  `proxy_net`, `http://mcp-proxy:3050/mcp`, наружу не публикуется, телеметрия off
  (`DO_NOT_TRACK=1`). Ленивые мета-инструменты `tool_list`/`tool_schema`/`tool_invoke`,
  теги/пресеты/`disabledTools`, OAuth 2.1 для клиентов (при необходимости).
- **Своё отбрасываем:** `spiral-gateway`, `yandex-mcp`, сенсор-обёртку ноутбука.
- **Своё оставляем (доменные MCP-серверы):** `ioainet-mcp` (быв. `stratum-mcp`),
  `search-mcp`; сторонний `perplexity-web-mcp` на ноутбуке (через SSH-тоннель).
- **Заводим в 1MCP сразу:** 5 MCP Яндекс 360 (Календарь, Почта, Диск, Телемост, Админ) +
  `yandex-wiki`, `context7`, `serena`, `playwright`, `sequential-thinking`,
  `docker-mcp`/`portainer`, `search`, `ioainet-mcp`, `perplexity`.

### 3.2 Стеки/компоненты (целевая карта)

| # | Стек / компонент | Что это, зачем | Этап | Доступ / примечание |
|---|---|---|---|---|
| 1 | **`portainer`** | Управление стеками/контейнерами, live compose, API-токен; **первый стек**; с него ведём портал | 1 | `127.0.0.1:9443` / тоннель; страница `stacks/portainer` |
| 2 | `infra` | NPM: внешний вход 80/443, TLS LE, маршруты, Access List | 1 | публично только 80/443; админка 81 на 127.0.0.1/тоннель |
| 3 | `portal` | Внутренний портал/журнал `core.ioainet.io`; меню-дерево как проводник; версии/хеши/антидубли | 1 | только тоннель; правила [portal-rules.md](portal-rules.md) |
| 4 | `tunnel` | **Не контейнер, а host-компонент:** sshd + клиент на ноутбуке (SSH-reverse «как offlinenet» + `bridge.bat`/`.ps1`/`.sh` с автозагрузкой; `GatewayPorts no`, `permitlisten`, отдельный shell-less пользователь) + **файл-комбайн нового устройства** (одноразовый SSH-ключ с forced-command → свой постоянный ключ → ssh config → bridge → проверка → удалить; macOS `.command`+launchd, Linux `.sh`+systemd user). Не плодить контейнер `tunnel` по 2 мнению 04a | 1 | SSH 2222 пока публично (только ключ); тоннель без публичных портов; генератор `device-kit.mjs`; форварды только на внутренний адрес, не на общий bridge |
| 5 | `sso` | **Authelia 4.39.28**: TOTP/WebAuthn, forward-auth для закрытых веб-точек; SQLite в томе `auth_data`, `users_database.yml`, конфиг ro из git, без Postgres/Redis; NPM-админка — 2FA | 1 | страница `access.html`; `auth.ioainet.io` — только тоннель; [ioainet-software-choices.md](ioainet-software-choices.md) |
| 6 | `socket-proxy` | Ограниченный Docker API (вместо сырого `docker.sock`) для Dozzle/Portainer/autoheal/Docker MCP | 1 | только внутри `proxy_net` |
| 7 | `backup` (хост) | restic 03:30 → `/opt/backups/restic` → Яндекс Диск (своя папка `ioainet-backups`), freshness + restore-drill | 1 | свои пароль/токен; модели ollama/GeoIP/браузеры вне restic |
| 8 | `dsh` | **Официальный** `@deepseek-ai/dsh@0.3.0-rc.4` (npm latest/next 19.12.2026; Node `^24.22.3 \|\| >=26.13.1`) в тонком контейнере из официального Node-образа — без `stratum/dsh` и своей сборки; агент/сессии; workspace `/srv/ioainet/volume` (`projects/`, `memory/`, `.skills/`) | 1 | **`dsh.ioainet.io`** (фактическое имя в DNS) — только тоннель (+SSO 2FA); `agents.ioainet.io` — резерв под идею, НЕ DSH; обновление — копия профиля → проверка → прод |
| 9 | **`mcp-proxy`** | **1MCP Agent** (`ghcr.io/1mcp-app/agent:<пин>`, `DO_NOT_TRACK=1`): единый MCP-эндпоинт, ленивые `tool_list`/`tool_schema`/`tool_invoke`, пресеты/`disabledTools`; в тонком образе предустановлен Sequential Thinking; все MCP через него | 1 | только `proxy_net`; `http://mcp-proxy:3050/mcp`; наружу не публикуется; [ioainet-mcp.md](ioainet-mcp.md) |
| 10 | `code` | code-server (VS Code в браузере); **Kilo Code — единственный визуальный агент (VS Code-расширение)**, Continue — автодополнение **по потребности**; Cline/OpenCode/Roo/Copilot — не в старте; общий workspace, но worktree по задачам (`main` read-only) | 1 | только тоннель (+SSO 2FA); без docker.sock/privileged/полного `/srv`, non-root, `cap_drop: ALL`, `no-new-privileges`, лимиты, отдельный LLM-ключ; пресет 1MCP `vscode-ro`; расширения — только из реестра и после аудита |
| 11 | `monitor` | Kuma (мониторы/push/алерты) + Dozzle (логи через socket-proxy) | 1 | только тоннель; алерты в @ioainet_tg_bot + `ioainet_alert@stratum.is` |
| 12 | `dispatcher` (хост) | Сборщик 60 с → JSON в `portal/html/{admin,dispatcher}` | 1 | только тоннель; docker-метрики через socket-proxy |
| 13 | `ingress` | Дверь внешних событий: HMAC, ключ на источник, Idempotency-Key, лимиты, карантин | 1 | только тоннель/HTTPS с ключом; страница `stacks/ingress` |
| 14 | `searxng` | Метапоиск (JSON-API) | 2 | внутри; без публичного маршрута |
| 15 | `search-mcp` | Наш MCP поиска + история; upstream в 1MCP | 2 | внутри; MCP `search-mcp:8080/mcp` |
| 16 | `ioainet-mcp` | Наш MCP-мост к данным проекта (адаптация `stratum-mcp`); upstream в 1MCP | 2 | внутри |
| 17 | `yandex-mcp` (5 серверов) | 5 официальных MCP Яндекс 360: Календарь, Почта, Диск, Телемост, Админ — **не контейнер, а upstream-записи в 1MCP** | 2 | только через 1MCP; OAuth-токены по сервисам в secrets |
| 18 | `yandex-wiki` (MCP) | Яндекс Вики MCP (dsh-yandex-wiki/официальный); **плюс вторичный внешний глоссарий/«где что лежит»** — Git→Вики, не канон, без секретов ([ioainet-wiki.md](ioainet-wiki.md)) | 2 | через 1MCP; токен с мин. правами; запись — только скрипт/HITL |
| 19 | `context7` (MCP) | Context7 MCP — документация библиотек | 2 | через 1MCP; опц. ключ |
| 20 | `serena` (MCP) | Serena — LSP-навигация по коду (экономия токенов) | 2 | **отдельный контейнер в HTTP-режиме** (родной HTTP Serena, `uv`, GPL-3.0+ учтена), общий workspace, лимиты; upstream HTTP в 1MCP |
| 21 | `playwright` (MCP) | Playwright MCP — браузер/скриншоты (Chromium) | 2 | **официальный образ** `mcr.microsoft.com/playwright/mcp` (pin/digest), HTTP/SSE `--port 8931`, headless/isolated, внутренние `--allowed-hosts`; upstream в 1MCP; тяжёлый |
| 22 | `sequential-thinking` (MCP) | Sequential Thinking MCP — пошаговое планирование | 2 | **stdio внутри 1MCP** (пакет предустановлен в тонком образе, pin; без отдельного порта) |
| 23 | `docker-mcp` (MCP) | Docker/Portainer MCP через Portainer API или ограниченный socket-proxy | 2 | через 1MCP; только разрешённые операции |
| 24 | `perplexity` (MCP на ноутбуке) | Сторонний `perplexity-web-mcp` на ноутбуке через SSH-reverse тоннель; upstream в 1MCP | 2 | только через тоннель/1MCP |
| 25 | `ollama` | Своя локальная LLM; модели — отдельный том | 2 | внутренний `:11434`; вне restic |
| 26 | `school` | `school.ioainet.io` — аналог ai-school | 2 | NPM + Access List (как сейчас); SSO 2FA при желании |
| 27 | `spiral-site` | Витрина Spiral; домен **`spiral.stratum.is`** (DNS A → новый IP) | 2 | публично (как сейчас) |
| 28 | `beszel` (+agent) | Лёгкий мониторинг ресурсов хоста | 2 | только тоннель; агент без `docker.sock` |
| 29 | `stt` | ASR (whisper-asr-webservice) | 2 | внутри; страница `stacks/stt` |
| 30 | `new-api` | Шлюз ключей/моделей (LLM API gateway) | 2 | только тоннель; свои ключи |
| 31 | `forgejo`/`gitea` | Локальный Git-сервер (зеркало/резерв GitHub) | 2 | только тоннель; 2FA; свои учётки |
| 32 | SOPS+age | Шифрование секретов (CLI на хосте, не контейнер) | 2 | локально; ключ age в менеджере паролей; в git — только шифртекст |
| 33 | `counter` | Счётчик посещений + GeoIP (под будущий журнал `stratum.today`; позже Яндекс Метрика) | 2 | развернуть заранее; GeoIP вне restic; данные `/opt/stacks/counter/data` |
| 34 | `tgbridge-test` | Полигон второго бота | 2 | внутри; страница `stacks/tgbridge-test` |
| 35 | **`tgbridge`** | Новый бот `@ioainet_tg_bot`; код `projects/tgbridge` под ioainet | **2–3** (после скелета и обживания) | только тоннель; свой токен/том; `/health` 8098 внутрь |
| 36 | **Сайт `ioainet.tech` + юр. страница** | Публичный сайт проекта и юридическая страница | **финал** (после бота, последний шаг) | хостинг reg.ru; контент позже |
| 37 | Журнал `stratum.today` + Метрика | Перенос журнала на новый сервис; счётчик уже готов; Яндекс Метрика | после всего | отдельный поздний этап |
| 38 | **`chronos`** (утверждено 19.12) | «Хронос»: локальный append-only журнал событий + страница `chronos.html` + синхронизация в **3 приватных календаря** Яндекс Календаря (DSH · сессии — синий; VS Code · работа — зелёный; Сервер · жизнь — оранжево-красный); только sanitized-метаданные/ссылки, без секретов/логов/ПД; Яндекс Календарь — зеркало, не источник; детали/сценарии — [ioainet-chronos.md](ioainet-chronos.md) | 2 | внутренний порт/только тоннель+SSO; OAuth-токен в secrets; ~десятки МБ RAM; в restic |
| 39 | **`vpn`** (утверждено 19.12: два стека) | Amnezia Premium — основной; WireGuard/AmneziaWG и Xray VLESS+REALITY/3x-ui (панель loopback); **оба в долг, активируем в конце работ по стекам**; имена/порты не выбраны (не `vpn`); новые ключи/UUID; изолированные сети | в конец работ по стекам (долг) | один активный VPN-порт по решению; Xray лучше 443, но 443 занят NPM/Authelia — оставляем; 8443 только по решению с риском; имена поддоменов придумаем отдельно (не `vpn`); DNS не заводить; [ioainet-desktop-vpn.md](ioainet-desktop-vpn.md), 2-е мнение 11 |
| 40 | **`desktop`** (утверждено 19.12: XRDP сейчас) | XRDP+XFCE, только loopback 3389; доступ через SSH-тоннель `-L 13389`; позже Guacamole (не сейчас) — только за тоннелем+2FA; отдельный пользователь без sudo, лимиты, без секретов/docker.sock | 2–3 (после доступа; не публиковать порт) | 3389 наружу не открывать; `desktop.ioainet.io` — DNS-резерв без A до Guacamole; [ioainet-desktop-vpn.md](ioainet-desktop-vpn.md) |

### 3.3 Кандидаты из задумки — все включены (подтверждено)

| Кандидат | Решение | Где в карте |
|---|---|---|
| `searxng` + `search-mcp` | берём | №14, №15 |
| `stt` | берём | №29 |
| `ingress` | берём | №13 |
| `beszel` | берём | №28 |
| `tgbridge-test` | берём | №34 |
| свой MCP-мост к данным | берём (адаптация `stratum-mcp`) | №16 (`ioainet-mcp`) |
| `serena` | берём | №20 |
| `context7` | берём | №19 |
| `playwright` | берём | №21 |
| docker/portainer MCP | берём | №23 |
| `sequential-thinking` | берём | №22 |
| `yandex-wiki` | берём | №18 |
| `new-api` | берём | №30 |
| `forgejo`/`gitea` | берём | №31 |
| `SOPS+age` | берём | №32 |
| Cursor IDE, DesktopCommanderMCP, Infisical, Obsidian, SQLite-сервер | **не берём** (подтверждено) | — |

### 3.4 Тоннель и новое устройство (детали)

- SSH-reverse как offlinenet: на сервере `GatewayPorts clientspecified`, ufw
  8410/8411 только с `172.21.0.0/16` на `172.21.0.1`; на устройстве `bridge.bat` +
  `bridge.ps1` (режимы `-All`/`-Sensor`/`-Tunnel`/`-Status`/`-InstallTask`/`-Stop`/
  `-RemoveTask`, задача Планировщика с автозапуском, `RestartCount 3`, reconnect loop).
- **Файл-комбайн нового устройства** (одноразовый вход, без публичного enroll-endpoint):
  сервер генерирует временную пару ключей (TTL 15–30 мин, single-use), публичная часть —
  в `authorized_keys` пользователя `ioainet` с опциями
  `restrict,command="/usr/local/sbin/ioainet-enroll <id>"`; helper проверяет токен/TTL,
  принимает **новый постоянный pub-ключ** устройства, добавляет его с комментарием
  `ioainet-device:<имя>`, удаляет временную строку и токен, пишет журнал.
  Скрипт из письма: генерирует `ed25519`-ключ на устройстве (`~/.ssh/id_ed25519_ioainet_<имя>`),
  через временный ssh-ключ передаёт pub-ключ в forced command, пишет `~/.ssh/config`
  (`Host ioainet`, host `212.108.82.12`, port `2222`, user `ioainet`), ставит/запускает
  тоннель с автозагрузкой, проверяет `-Status`, удаляет временный ключ/временные файлы;
  файл-комбайн владелец удаляет. Форматы: Windows `.bat`+PowerShell/Планировщик,
  macOS `.command`+launchd (`com.ioainet.bridge.plist`), Linux `.sh`+systemd user
  (`ioainet-bridge.service`, `enable-linger`), общий POSIX `bridge.sh`; генератор
  `scripts/device-kit.mjs`; страница `devices.html` (список/отзыв). Приватные ключи не
  в логах/портале/git; после закрытия публичного SSH enroll — через тоннель/доверенный канал.

### 3.5 Реестры плагинов и второе мнение

- **Три реестра:** [registries/README.md](registries/README.md) (аудит-правила),
  [registries/vscode-plugins.md](registries/vscode-plugins.md),
  [registries/dsh-plugins.md](registries/dsh-plugins.md),
  [registries/our-dsh.md](registries/our-dsh.md); полные списки:
  `our-scripts-full.md` (384 файла), `our-rules-full.md` (30 правил). Без аудита
  (12 пунктов README) и решения/PR плагины/расширения на новом сервере не ставим;
  каждый кандидат получает статус в реестре.
- **Оптимальный софт:** [ioainet-software-choices.md](ioainet-software-choices.md) —
  DSH `0.3.0-rc.4`, Authelia `4.39.28`, упаковка Serena/Playwright/Sequential Thinking,
  файл-комбайн (одноразовый SSH-ключ + forced command), GitHub deploy key + fine-grained PAT.
- **Второе мнение (итог 19.12):** [second-opinion/map.md](second-opinion/map.md) — **11 запросов** (01–10, включая 04a/04b), ответы — файлами в `responses/` (дословно, `verified:false`), запросы — в `requests/`; 02–08 отправлены вручную 18:35–18:41 по указанию владельца (расписание удалено); разбор — [second-opinion/analysis.md](second-opinion/analysis.md). **01/09/10 утверждены**; 02–08 — мнение в analysis, ждут решения владельца. Карточка — `docs/sessions/2026-12-19-ioainet-second-opinion.md`.

---

### 3.6 Утверждено 19.12 по второму мнению (01/09/10) и предложения

- **01 (утверждено):** до Portainer — hardening хоста, SSH только ключ, тоннель, офлайн ключ age и пароль restic; Portainer — только `127.0.0.1`/тоннель; NPM+Authelia остаются (проверить `authz` endpoint/trusted proxies, без Custom Locations; бэкап SQLite Authelia); backup+restore-drill; внешний скан портов IPv4/IPv6; `DOCKER-USER`; MCP — пресеты/минимум прав; Docker/Portainer MCP read-only или не ставить; Ollama/STT/new-api/Forgejo/счётчик/Яндекс-MCP — в целевой карте, но по этапам.
- **09 (утверждено, с уточнением владельца):** оба контура **по мере потребности**; у нас **1 визуальный (Kilo Code в code-server, VS Code-расширение) + 1 консольный (DSH)**; Continue — автодополнение по потребности; Cline/OpenCode/Roo/Copilot — не в старте. `memory/tasks/`, worktree/ветка на задачу, main read-only, один писатель, 2–3 параллельно; `AGENTS.md`/`.skills` через конфиг; память пишет DSH; пресет 1MCP `vscode-ro`; опасные MCP — только DSH; изоляция code-server и отдельный LLM-ключ; «Approve Always» для изменяющих MCP не включать.
- **10 (утверждено):** `ioainet-ops` (Git `memory/`+`.skills/`), структура `memory/`/front matter/owner/claim/append-only/lessons/sessions/archive, FTS-кэш вне Git; топ-10 P0/P1/P2 — в чек-листы (restore/офлайн-ключи, аварийный доступ/2FA, MCP least privilege/egress, секреты; изоляция/мониторинг/бюджеты/152-ФЗ; пины/IaC/аудит/Telegram allowlist).
- **Вики** — вторичный глоссарий, Git→Вики, без секретов ([ioainet-wiki.md](ioainet-wiki.md)); **Хронос** — `chronos` + 3 календаря, на согласовании ([ioainet-chronos.md](ioainet-chronos.md)).

---

## 4. Карта входов и выходов ioainet (каждый подписан)

### 4.1 Публичная зона (интернет → сервер)

| Вход снаружи | Порт | Проходит | Выход (куда) | Что это | Публично? |
|---|---|---|---|---|---|
| `spiral.stratum.is` | 80/443 | NPM | `spiral-site:80` | Витрина Spiral (с нового сервера) | да (как сейчас) |
| `school.ioainet.io` | 80/443 | NPM | `school:80` | Школа — аналог ai-school | **за NPM Access List** (как сейчас); + SSO 2FA при желании |
| `www.ioainet.*` (зоны) | 80/443 | хостинг reg.ru | сайты/лендинги reg.ru | Домены бренда | публично (не наш сервер) |
| `ioainet.tech` | — | — | — | Сайт+юр. страница — финальный шаг после бота | пока нет |
| `core.ioainet.io` | 443 | NPM | `portal:80` | Внутренний портал/журнал | **только тоннель** (+SSO 2FA) |
| `dsh.ioainet.io` | 443 | NPM | `dsh:3080` | Веб-агент DSH (в зоне запись `dsh`) | только тоннель (+SSO 2FA) |
| `agents.ioainet.io` | — | — | резерв | Идея владельца; НЕ DSH; маршрут/сервис не назначать до решения | — |
| `status.ioainet.io` | 443 | NPM | `kuma:3001` | Статус/мониторинг | только тоннель (+SSO 2FA) |
| `logs.ioainet.io` | 443 | NPM | `dozzle:8080` | Логи контейнеров | только тоннель (+SSO 2FA) |
| `nginx.ioainet.io` | 443 | NPM | `npm:81` | Админка NPM | только тоннель; 81 на 127.0.0.1 |
| `auth.ioainet.io` | 443 | NPM | `sso` (Authelia) | SSO-портал 2FA | только тоннель |
| `code.ioainet.io` | 443 | NPM | `code:8080` | VS Code Server | только тоннель (+SSO 2FA) |
| `portainer` 9443 | — | 127.0.0.1 | `portainer:9443` | Управление стеками | только тоннель/SSH-форвард (+2FA) |
| `forgejo`, `new-api`, `beszel`, `mcp`, `hooks` | 443 | NPM/внутрь | соответствующие | Админ/служебные | только тоннель (+SSO 2FA); наружу нет |
| Тоннель (SSH reverse) | — | хост | внутренние порты | Вся админ-плоскость | ключи у владельца (файл-комбайн) |
| SSH 2222 | 2222 | sshd | хост | Администрирование | **пока публично, только ключ**; позже — закрыть |

Правило: NPM-маршруты админ-сервисов закрыты «Tunnel only»/SSO 2FA; порты админок
(81, 9443, 8080, 3001, 3080 и др.) не публикуются в интернет. NPM обходит ufw через
Docker — политика «наружу только 80/443 + 2222 (пока)», остальное — `127.0.0.1`/внутри
сети; `DOCKER-USER`/security group провайдера — дополнительно.

### 4.2 Выходы сервера в интернет (исходящие)

| Куда | Зачем | Кто инициирует |
|---|---|---|
| Telegram API | бот `@ioainet_tg_bot`, алерты, отчёты | `tgbridge` (этап 2–3), скрипты |
| Яндекс 360 MCP/API (HTTPS) | Календарь, Почта, Диск, Телемост, Админ | `mcp-proxy` (1MCP) по токенам |
| Яндекс Вики MCP (HTTPS) | база знаний | `mcp-proxy` |
| Context7 MCP (HTTPS) | документация | `mcp-proxy` |
| Яндекс Диск (REST, HTTPS) | офсайт-бэкапы, своя папка `ioainet-backups` | таймер бэкапа |
| GitHub | репо `vdovets/ioainet_server`, CI, деплой | скрипты/деплой |
| Let's Encrypt (80/443) | сертификаты | NPM |
| SMTP `@stratum.is` | алерты/отчёты на `ioainet_alert@stratum.is` | скрипты |
| Реестры образов, npm/uv/GitHub-релизы MCP | установка/обновление MCP | Docker/1MCP/контейнеры MCP |
| API моделей (DeepSeek и др.) | работа агента и new-api | `dsh`/`new-api` (свои ключи) |
| Perplexity (через ноутбук) | второе мнение | Perplexity MCP на ноутбуке (трафик с ноутбука) |

### 4.3 Внутренние связи и порты (вход → выход)

| Сервис | Вход (кто → куда) | Выход (куда) |
|---|---|---|
| `npm` | 80/443 интернет/тоннель | `portal:80`, `dsh:3080`, `kuma:3001`, `dozzle:8080`, `school:80`, `spiral-site:80`, `code:8080`, `sso`, позже `site` |
| `portal` | NPM (тоннель) | `tgbridge:8098` (`/tags/export`, `/inventory/*`, `/scripts/*` — если будут) |
| `dsh` | NPM (тоннель) → `:3080` | **`mcp-proxy:3050/mcp`** (один MCP-эндпоинт); `ollama:11434`; интернет по API моделей |
| `mcp-proxy` (1MCP) | `dsh`, `code`, скрипты → `:3050/mcp` (только `proxy_net`) | upstream MCP: Яндекс 360 (HTTPS/OAuth), yandex-wiki, context7, serena, playwright, sequential-thinking, docker-mcp, search-mcp, ioainet-mcp, perplexity (через тоннель) |
| `yandex-mcp` | — (не контейнер) | — (5 upstream-записей в 1MCP) |
| `search-mcp` / `search` | `mcp-proxy` → `search-mcp:8080/mcp` | `searxng` (JSON-API) |
| `ioainet-mcp` | `mcp-proxy` → `ioainet-mcp:<порт>/mcp` | данные проекта (файлы/реестры) |
| `serena` / `playwright` / `sequential-thinking` / `docker-mcp` | `mcp-proxy` | workspace/браузер/Portainer API/socket-proxy |
| `perplexity` (ноутбук) | `mcp-proxy` → тоннель (`172.21.0.1:8410/…`) | ноутбук → Perplexity |
| `code` | NPM (тоннель) → `:8080` | общий `/srv/ioainet/volume`; MCP-клиенты к `mcp-proxy` |
| `school` / `spiral-site` | NPM → `:80` | статика |
| `ollama` | `dsh`/`new-api`/скрипты → `:11434` | локальные модели |
| `stt` | `dsh`/скрипты → `:9000` | ASR |
| `kuma` | NPM (тоннель); push от таймеров; опрос сервисов | Telegram `@ioainet_tg_bot`, почта `ioainet_alert@stratum.is` |
| `dozzle` / `beszel` | NPM (тоннель) | Docker API через socket-proxy |
| `portainer` | тоннель/`127.0.0.1:9443` + API-токен | Docker API (том `portainer_data`) |
| `forgejo` | NPM (тоннель) | локальные репозитории/зеркала |
| `new-api` | NPM (тоннель) | API моделей (свои ключи), `ollama` |
| `counter` | NPM (позже публично для `stratum.today`) | GeoIP (вне restic), данные `/opt/stacks/counter/data` |
| `sso` (Authelia) | NPM forward-auth (auth_request) | `portal`, `dsh`, `code`, `kuma`, `dozzle`, `nginx`, `forgejo`, `new-api` |
| `backup` (таймеры) | файлы `/opt/stacks`, `/srv/ioainet/volume`, юниты | `/opt/backups/restic` → Яндекс Диск (своя папка) |
| `dispatcher` | метрики хоста/контейнеров (docker через proxy) | JSON в `portal/html/{admin,dispatcher}/status.json` |
| `tunnel` | устройство → `ssh 2222` (публично пока) | обратные форварды 8410/8411 на `172.21.0.1`; локальные SOCKS/RDP/админ-форварды; задача автозагрузки |
| `tgbridge` | NPM (тоннель)/`dsh` | Telegram API (этап 2–3) |

---

## 5. Правила администрирования (10 базовых + новые для ioainet)

1. **Админ-операции — только скриптами/командами, без ИИ (0 токенов).** Нет скрипта —
   сначала пишем скрипт (PR), потом запускаем. ИИ выбирает операцию и читает итог.
2. **Защищённая операция:** бэкап → применение → проверка → откат при сбое. Журнал —
   `var/ops-journal.log`; обёртка `scripts/op-guard.sh --name <имя> --backup … --run … --verify … --rollback …`.
3. **Каждое изменение — через PR.** Перед PR: `scripts/pr-ready.mjs`, `scripts/one-gate.mjs`
   (линки, секреты, `portal-sync`, тесты). Запись в `docs/history/`, при необходимости —
   в журнал выкладок и релизный тег `<проект>-v<версия>`.
4. **Секреты:** только файлы 600 на хосте или Portainer Env; не печатать env/файлы/токены;
   ротация окном (два ключа), старый отзывается только после проверки нового; 2FA на
   панелях и регистраторах; перед коммитом — `check-secrets.sh`. В MCP-конфиге — только
   `${VAR}`, значения — в env.
5. **Экспертный шлюз (R-28):** прод/сеть/порты/DNS/секреты/данные/удаление/миграция/
   бэкап/архитектура — T3: факты скриптами → интернет → второе мнение Perplexity → единое
   решение с «почему не очень», рисками, альтернативами, откатом и стоимостью.
6. **Наблюдаемость изменения:** после применения — `docker ps`, healthcheck/`curl`, логи,
   для DSH — вход; авто-откат по таймеру при провале проверки (особенно рестарт DSH).
7. **Один источник истины по стекам** — Portainer stack file на сервере; в репозитории —
   рабочая копия `infra/<стек>/docker-compose.yml`; расхождение ловит
   `compose-drift.mjs --check`; каждая строка compose объяснена.
8. **Литеральные секреты в compose запрещены** — `compose-secrets-scan.mjs --check`;
   секреты — через Portainer Env/env-файлы, монтируемые `:ro`.
9. **Выкладка/рестарт DSH** — через безопасные скрипты (`dsh-restart-guard.mjs`,
   `dsh-restart-dsh.sh`, `dsh-spiral-restart.sh`) с проверкой и авто-откатом; пересоздание
   контейнера меняет IP — учитывать.
10. **Токен-экономия:** детерминированную часть делают скрипты и таймеры (0 токенов);
    ИИ — только анализ/суждение; длинные промты — файлом; «сначала софт» (R-26).

**Новое для ioainet:**
11. **MCP — только через `mcp-proxy` (1MCP):** свой шлюз не пишем; новый MCP — запись в
    `mcp.json` + секрет в env + рестарт + проверка + страница портала; опасные инструменты —
    `disabledTools`/пресеты; 1MCP — только `proxy_net`, наружу не публикуется.
12. **Доступ максимально закрытый + 2FA:** админ/служебные поддомены — только тоннель;
    NPM Access List для `school` (как сейчас); SSO 2FA (TOTP/WebAuthn) для закрытых
    веб-точек; NPM-админка и все внешние аккаунты — 2FA; карта — `access.html`.
13. **Новое устройство — только файлом-комбайном:** одноразовый SSH-ключ с forced-command (TTL, single-use, без публичного endpoint), свой ключ на устройстве, `authorized_keys` (строка на устройство), `~/.ssh/config`, `bridge.bat`/`bridge.sh` + автозагрузка, проверка `-Status`, временные файлы удалить; отзыв —
    страница «Устройства».
14. **Портал: версии, хеши, антидубли** — по [portal-rules.md](portal-rules.md): page-hash,
    `/versions.html`, теги, снимки, деплой с чистого дерева, канонические страницы,
    проверка повторов, советчик смысла.
15. **`docker.sock` — только socket-proxy;** внешний dead-man — когда появится вторая
    независимая машина; все пароли/ключи свои; проекты не смешиваются; **портал-первым**.

---

## 6. Портал core.ioainet.io: берём только админ-серверную часть

Из 69 страниц offlinenet для ioainet нужны только связанные с администрированием
сервера (остальные — бот/Plane/BTC/журнал/Stratum One — не берём). Подробно —
[portal-pages.md](portal-pages.md), правила — [portal-rules.md](portal-rules.md).

**Берём (адаптируем):** `index`, `sitemap`, `documents`, `decisions`, `resources`,
`monitoring`, `dispatcher`, `admin`, `backup`, `dns`, `mail`, `recovery`, `engine`,
`security`, `rules`, `scripts`, `inventory`, `inventory-engine`, `control`, `github`,
`recon`, `releases`, `server-tests`, `security-tests`, `code-review`, `incidents`,
`backlog`, `repositories`, `payments`, `sessions`/`coordination`, `stacks/*` (по странице
на стек, начиная с Portainer), `ingress`, `exposure`, `install`.
**Новое:** `access.html` (карта доступа/2FA), `security.html` (карта безопасности
сервера), `stacks/mcp-proxy` + `mcp.html` (MCP-слой), `devices.html` (устройства/ключи,
файл-комбайн), `versions.html` (версии/хеши всех сервисов).
**Не берём:** всё про Plane, BTC, журнал offlinenet.tech, бота (появится на этапе 2–3 —
тогда и страницы), Spiral/Stratum One (витрина — отдельный сайт `spiral.stratum.is`),
аналитику (позже).


---

**Правила визуального управления (19.12, [ioainet-operations-rules.md](ioainet-operations-rules.md)):** владелец управляет через Portainer/UI, агент — API/UI, терминал — только break-glass; compose с комментариями, pinned digest, бэкап→проверка→откат, HITL, «завалить невозможно» — организационно-технически. Этот файл — карта стеков; полный регламент — по ссылке.

---

## 4.3 Реализация (20.12.2026): code-server и наблюдение

Развёрнуты стеки (Portainer, endpoint local id=3): **`code`** id=24 (`codercom/code-server:4.146.0` pinned digest; user 1000:1000, cap_drop ALL, read_only, no-new-privileges, лимиты; `--auth none`; сети `portainer_default` + `ioainet_proxy_net`; workspace `/srv/ioainet/volume`→`/home/coder/workspace`), **`monitor`** id=25 (`kuma` `louislam/uptime-kuma:2.5.12` pinned; `dozzle` `amir20/dozzle:v8.14.12` pinned — read_only, user 65532, Docker API через `socket-proxy-clients:2375` с per-container allowlist только чтения; `autoheal` pinned digest `willfarrell/autoheal@sha256:32c8af3a…` — тег 1.2.0 не умеет TCP `DOCKER_SOCK`, allowlist GET `/containers/json` + POST `/containers/*/restart`, лечит только `autoheal=true`), **`beszel`** id=26 (`henrygd/beszel:0.21.2` pinned, Hub; user 1000, read_only). Порты наружу не публикуются; доступ только NPM + Authelia 2FA: `code.ioainet.io`→code:8080 (host id=11, cert 6), `status.ioainet.io`→kuma:3001 (12/10), `logs.ioainet.io`→dozzle:8080 (13/11), `beszel.ioainet.io`→beszel:8090 (14/12); ACL «Tunnel only», WebSocket, advanced `infra/nginx/advanced/web-sso.conf`. Authelia: правила two_factor для 4 доменов. Проверено: снаружи 403, через тоннель 302→auth, все healthy, без портов/docker.sock, лог-скан секретов 0 совпадений, verify-core/infra/dsh OK. Владельцу осталось: Kuma мониторы+алерты (админ создан), Beszel Add System→beszel-agent (админ создан, systems=0), расширения VS Code (Kilo Code/Continue после аудита); узкий MCP-токен для VS Code уже выдаётся/ротируется автоматически; подробно — [ioainet-monitoring.md](ioainet-monitoring.md), [ioainet-mcp.md](ioainet-mcp.md) §9.

### 4.3+ (20.12.2026 ~06:45 MSK)

- **autoheal:** `autoheal=true` на npm, authelia, portal, dsh, mcp-proxy, mcp-gateway, portainer (host compose); все пересозданы+healthy; e2e selftest (временный unhealthy-контейнер перезапущен, удалён) — OK; скрипты `ioainet-43-autoheal-apply.sh`, `ioainet-43-autoheal-test.sh`.
- **HSTS:** code/status/logs/beszel — `hsts_enabled=true`, `hsts_subdomains=false`; заголовок `max-age=63072000; preload` (preload-токен не активен без отправки в список; includeSubDomains выкл.), снаружи 403/тоннель 302→auth; скрипт `ioainet-43-web-hsts.sh`.
- **SQLite:** `ioainet-backup-restic.sh` — online backup API + integrity_check для Kuma/Beszel, tar исключает `*.db*`; restore-drill проверяет `beszel-db.sqlite3`/`kuma-db.sqlite3`; backup snapshot 78db877e OK, restore-drill 9da0d785 OK (26с).
- **Токены 1MCP:** systemd `ioainet-mcp-token-rotate.timer` (Mon,Thu 04:10 Europe/Moscow) обновляет DSH all-scope и узкий VS Code (`tag:docs`,`tag:thinking`) токены; остановка mcp-proxy ~10–25с; статус `/var/lib/ioainet/mcp-token-status.json`; установка `scripts/ioainet-43-host-setup.sh`; подробно — `docs/ioainet-mcp.md` §9.
- **beszel-agent (20.12.2026 06:46):** добавлен сервисом в стек `beszel` (id=26): `network_mode: host`, user 1000, read_only, cap_drop ALL, без `docker.sock`; только Unix-сокет `/beszel_socket/beszel.sock`, TCP 45876/8090 не слушаются; `KEY_FILE` — публичный ключ Hub; SSH через сокет проверен (возвращает метрики `v:0.21.2`). Скрипт `scripts/ioainet-43-beszel-agent.sh`; бэкап `/opt/backups/43-beszel-agent-20261220T034617Z`. Владельцу — Add System в UI (Host/IP `/beszel_socket/beszel.sock`); `systems=0` до этого шага.
