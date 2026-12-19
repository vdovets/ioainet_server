# ioainet: стеки, входы/выходы, 10 правил (проект на 19.12.2026)

Основа — живой снимок `offlinenet.io` ([offlinenet-map.md](offlinenet-map.md)) и решения
владельца ([ioainet-decisions.md](ioainet-decisions.md)). Проекты разведены полностью:
`ioainet` — чистый старт на `212.108.82.12`, `ioainet.io`, без Plane и BTC.

---

## 1. Что исключаем, что заменяем, что добавляем

| Было в offlinenet | Решение | В ioainet |
|---|---|---|
| `plane` (13 контейнеров: web/admin/space/live/api/worker/beat-worker/migrator/proxy/db/redis/mq/minio) | не будет | — |
| `plane-hook` (node) | не будет | — |
| `btc` (btc-dashboard, btc-collector, btc-db TimescaleDB) | не будет | — |
| сети `plane_default`, `btc_btc_internal` | не будет | остаётся `proxy_net` (+ свои сети только где нужно) |
| образ `stratum/dsh` (кастомный) | не нужен: DSH «из коробки» на старте | официальный DSH (уточнить способ: пакет/образ); `stratum/btc-*` не будет |
| таймеры `plane-*`, `btc-db-dump`, дампы Plane/BTC | не будет | бэкап-контур свой (restic + офсайт) |
| веб-маршруты `plane.`, `btc.` | не будет | — |
| задачи/планирование в Plane | заменяется | **Яндекс Календарь 360 + MCP-шлюз `yandex-mcp`** |
| `x-ui` (VPN 3x-ui, публичный 8443) | не переносим | «наш тоннель» (WireGuard/Tailscale/SSH — уточнить) |
| `counter`, `school`, `spiral-site`, `stub` | не переносим (относятся к offlinenet) | при необходимости — свои аналоги отдельно |
| `ollama` | не в MVP | позже отдельным решением (диск 240 ГБ) |

---

## 2. Все стеки старого контура — что это и что делает

Живой offlinenet: 43 контейнера / 23 compose-группы. Колонка «В ioainet» — судьба стека.

| Стек (compose) | Контейнеры / образы | Что это и что делает | В ioainet |
|---|---|---|---|
| `infra` | `npm` (jc21/nginx-proxy-manager:2.17.1); `autoheal` (willfarrell/autoheal:1.2.0) | Точка входа: HTTP/HTTPS 80/443, TLS Let's Encrypt, маршрутизация по домену, Access List, HSTS/block-exploits. `autoheal` перезапускает unhealthy-контейнеры с меткой `autoheal=true` (нужен `docker.sock`) | **NPM — да.** `autoheal` — только через ограниченный `docker-socket-proxy` или без него |
| `monitor` | `kuma` (louislam/uptime-kuma:2.5.12); `dozzle` (amir20/dozzle:v8.14.12) | Uptime Kuma: мониторы HTTP/SSH/push, статус-страница, алерты. Dozzle: просмотр логов контейнеров (читает `docker.sock:ro`) | **Да**, доступ только через тоннель. Dozzle — через socket-proxy или не ставить |
| `beszel` | `beszel` (henrygd/beszel:0.21.2); `beszel-agent` (0.21.2, host-сеть) | Лёгкий мониторинг ресурсов хоста: CPU/RAM/диск/сеть/температуры; агент читает хост и `docker.sock` | Опционально; агент — без прямого `docker.sock` |
| `portal` | `portal` (nginx:1.27-alpine) | Статический портал владельца `core.*`: панель ссылок, админ-страницы, реестры, документация (69 страниц в offlinenet) | **Да** (`core.ioainet.io`), только через тоннель; состав страниц — по мере переноса |
| `dsh` | `dsh` (stratum/dsh:0.2.2-rc.5-pwm3); `dsh-laptop-proxy-1` (node:22-alpine); `memory-index` (stratum/dsh); `spiral-gateway` (stratum/dsh) | Агентская среда DSH: веб-интерфейс (3080), сессии/инструменты, плагины; `laptop-proxy` — мост к ноутбуку (SOCKS/XRDP, 8410/8411 на 172.20.0.1); `memory-index` — ночной индекс памяти; `spiral-gateway` — MCP-шлюз с мета-инструментами `mcp_servers/mcp_tools/mcp_call` | **DSH — официальный, «из коробки»** (без кастомного образа); `memory-index`/`laptop-proxy`/`spiral-gateway` — по решению, шлюз переиспользуем как основу `yandex-mcp` |
| `tgbridge` | `tgbridge` (stratum/dsh:…pwm) | Telegram-мост: тонкий клиент к DSH (HTTP `/api`, WS `/api/remote.mux`), свой HTTP :8098 (`/health`, `/tags`, `/notify`, `/inventory/*`), тема Telegram = сессия; секреты в `tgbridge/secrets` | **Да**, новый бот `@ioainet_tg_bot`; код бота — из offlinenet как основа |
| `tgbridge-test` | `tgbridge-test` (stratum/dsh:…pwm) | Второй экземпляр бота для полигона/тестов | Позже, по желанию |
| `stt` | `stt` (onerahmet/openai-whisper-asr-webservice, digest, faster-whisper small) | Распознавание речи: голосовые Telegram → текст (`:9000/asr`) | Опционально (после MVP) |
| `search` | `search` (searxng/searxng, digest) | Свой метапоиск (SearXNG), JSON-API | Опционально |
| `search-mcp` | `search-mcp` (node:22-alpine) | MCP-инструмент поиска для агента + история запросов | Опционально |
| `stratum-mcp` | `stratum-mcp` (node:24-alpine) | MCP-мост к данным проекта (2 инструмента), токены `secrets/tokens.json` | Опционально / заменить своим мостом |
| `plane` | 13 контейнеров: `plane-web/admin/space/live`, `plane-api/worker/beat-worker/migrator` (backend), `plane-proxy`, `plane-plane-db` (postgres:15.7), `plane-plane-redis` (valkey), `plane-plane-mq` (rabbitmq), `plane-plane-minio` (pgsty/silo) | Система задач/планирования Plane CE: проекты, задачи, циклы, комментарии, уведомления; своя БД/Redis/очередь/объекты | **Исключено.** Вместо — Яндекс Календарь 360 + `yandex-mcp` |
| `plane-hook` | `plane-hook` (node:22-alpine) | Приём вебхуков/событий Plane и связка с агентом | **Исключено** вместе с Plane |
| `ingress` | `ingress` (node:22-alpine) | Единая дверь внешних событий: HMAC по сырому телу, ключ на источник (`X-Source`/`X-Key-Id`), `Idempotency-Key`, лимит 256 КБ, rate limit, карантин в `inbox/events/` → карточка в Telegram | Опционально, позже (если понадобятся внешние события) |
| `counter` | `counter` (python:3.13-slim) | Счётчик посещений журнала + GeoIP (публичная статистика) | Не переносим (журнал offlinenet.tech) |
| `btc` | `btc-dashboard` (stratum/btc-dashboard:0.2.1), `btc-collector` (stratum/btc-collector:0.1.2), `btc-db` (timescale/timescaledb:2.31.2-pg17) | Крипто-дашборд и сбор рыночных данных в TimescaleDB; сеть `btc_btc_internal` (БД+коллектор) | **Исключено** |
| `code` | `code` (codercom/code-server:4.146.0) | VS Code Server в браузере | Опционально; только через тоннель; наружу не публиковать |
| `school` | `school` (nginx:1.27-alpine) | Статический сайт ai-school | Не переносим |
| `spiral-site` | `spiral-site` (nginx:1.27-alpine) | Витрина Spiral Stratum | Не переносим (если не нужно) |
| `stub` | `stub` (nginx:1.27-alpine) | Заглушки доменов stratum.is / stratumuniverse / stratumworld | Не нужен: сайты/зоны — на хостинге reg.ru |
| `ollama` | `ollama` (ollama/ollama:latest) | Локальный LLM, порт только 172.20.0.1:11434, том моделей | Не в MVP (240 ГБ; модели — вне основного диска) |
| `x-ui` | `x-ui` (ghcr.io/mhsanaei/3x-ui:v3.12.0) | Резервный VPN (Xray/REALITY): публичный 8443, панель 127.0.0.1:2053 | Не переносим; вместо — «наш тоннель» |
| `(без compose)` | `portainer` (portainer/portainer-ce:2.45.5) | Управление стеками/контейнерами по API/UI, live compose | Опционально; доступ только через тоннель; токен API в секретах |

Сети offlinenet: `proxy_net` (все публичные сервисы), `plane_default` (Plane),
`btc_btc_internal` (BTC), `x-ui_xui_net`, `ollama_default`, `host` (beszel-agent).
В ioainet остаётся `proxy_net` (своя подсеть `172.21.0.0/24` в `172.21.0.0/16`) и,
если появятся, отдельные сети под конкретные стеки.

---

## 3. Предлагаемый стартовый набор ioainet (MVP-кандидат)

Финальный список уточняется владельцем (после проработки проекта и второго мнения).

| # | Стек / компонент | Что внутри | Зачем | Доступ | Данные |
|---|---|---|---|---|---|
| 1 | `infra` | `npm` + (опц.) socket-proxy | Единственный внешний HTTP(S)-вход и TLS | 80/443 снаружи | `/opt/stacks/infra/npm` |
| 2 | `tunnel` (тип уточнить) | WireGuard на хосте или контейнер (Tailscale/SSH-туннель — альтернатива) | Вся админ-плоскость только из тоннеля | UDP 51820 (или выбранный) + SSH | конфиг на хосте, ключи в секретах |
| 3 | `monitor` | `kuma`, (опц.) `dozzle` | Мониторинг сервисов, статус, алерты в TG/почту | Только тоннель | `/opt/stacks/monitor` |
| 4 | `portal` | `portal` (nginx) | Внутренний портал владельца `core.ioainet.io` | Только тоннель | `/opt/stacks/portal/html` |
| 5 | `tgbridge` | мост к DSH, новый бот `@ioainet_tg_bot` | Telegram-интерфейс владельца; алерты/отчёты | Исходящий к Telegram | `tgbridge/{app,data,secrets}` |
| 6 | `dsh` | официальный DSH «из коробки» (уточнить форму) | Агент/сессии/инструменты | Только тоннель (`agents.ioainet.io`) | `/srv/ioainet/volume`, профиль на хосте |
| 7 | `yandex-mcp` (новый) | Node-шлюз (по образцу `spiral-gateway`): мета-инструменты `mcp_servers/mcp_tools/mcp_call`; внутри — клиенты к MCP Яндекс 360 | Замена Plane: Яндекс Календарь 360 (события, участники, напоминания), при необходимости Почта/Диск/Телемост; изолирует токены OAuth | Только внутри `proxy_net` (агент → шлюз → Яндекс 360 по HTTPS) | секреты OAuth в `/opt/stacks/yandex-mcp/secrets`, данных локально нет |
| 8 | `backup` (хост, не контейнер) | `stratum-backup`-аналог: restic + офсайт + freshness + restore-drill | Бэкапы стеков и данных | — | `/opt/backups/restic` → Яндекс Диск, своя папка `ioainet-backups` |
| 9 | публичный сайт | `ioainet.tech` (портал проекта) — хостинг reg.ru или наш сервер (уточнить) | Лицо проекта, юр. страница | Публично | — |

**Опционально/позже (отдельными решениями):** `searxng` + `search-mcp`, `stt`,
`stratum-mcp` (свой MCP-мост к данным проекта), `ingress`, `tgbridge-test`, `beszel`,
`code` (через тоннель), `ollama` (вне MVP).

**Не переносится:** `plane`, `plane-hook`, `btc`, `counter`, `school`, `spiral-site`,
`stub`, `x-ui`; кастомные образы `stratum/dsh`, `stratum/btc-*`.

### 3.1 Как работает замена Plane (Яндекс Календарь 360 + MCP)

- **Яндекс Календарь 360** — внешний сервис (аккаунт организации/владельца). Хранит
  события, встречи, напоминания, участников. Данные — в Яндексе; бэкапы локально не
  нужны (при желании — периодический экспорт событий через API).
- **`yandex-mcp`** — небольшой локальный MCP-шлюз на `proxy_net` (без публикации порта):
  - вход: только внутренние клиенты (`dsh`, `tgbridge`, скрипты) по `http://yandex-mcp:<port>/mcp`;
  - выход (исходящий HTTPS): официальные MCP-эндпоинты Яндекс 360 (Streamable HTTP,
    `Authorization: OAuth <токен>`), в первую очередь Календарь (`/v1/calendar/mcp`),
    при необходимости Почта/Диск/Телемост;
  - инструменты календаря: календари, события, участники (из `docs/yandex360.md` старого
    проекта: «календари, события, участники»);
  - токены OAuth — по одному на сервис, только в файлах секретов (600), не в git;
  - наружу порт не публикуется; нет собственной БД, нет своей сети (только `proxy_net`).
- **Задачи/напоминания:** события календаря читаются агентом через шлюз; таймеры/скрипты
  (утренние/вечерние обзоры, напоминания) вызывают шлюз и шлют алерты в `@ioainet_tg_bot`
  и на `ioainet_alert@stratum.is`. Роли/ответственные — через календари/участников.
- **Почта:** домен `@ioainet.io` — на хостинге reg.ru; основная почта проекта —
  `@stratum.is` со своей системой адресов; отдельный сборщик забирает письма из ящиков
  зоны `@ioainet.io` и раскладывает по своим папкам/правилам (пример адреса:
  `ioainet_alert@stratum.is`).

---

## 4. Карта входов и выходов ioainet (каждый подписан)

### 4.1 Публичная зона (интернет → сервер)

| Вход снаружи | Порт | Проходит | Выход (куда) | Что это | Публично? |
|---|---|---|---|---|---|
| `ioainet.tech`, `www.ioainet.tech` | 80/443 | NPM | `site`/статика (наш сервер, если хостинг выбран наш) | Портал проекта, юр. страница | **Да** (уточнить хостинг) |
| `ioainet.io`, `www.ioainet.io`, `ioainet.com/.ru/.space/.store/.today` (+ `www`) | 80/443 | хостинг reg.ru (A-записи на reg.ru) | Сайты/лендинги на хостинге reg.ru | Домены бренда | Публично (не наш сервер) |
| `core.ioainet.io` | 443 | NPM | `portal:80` | Внутренний портал владельца | Нет: только тоннель (ACL «Tunnel only») |
| `agents.ioainet.io` | 443 | NPM | `dsh:3080` | Веб-агент DSH | Нет: только тоннель |
| `status.ioainet.io` | 443 | NPM | `kuma:3001` | Статус/мониторинг | Нет: только тоннель |
| `logs.ioainet.io` | 443 | NPM | `dozzle:8080` | Логи контейнеров | Нет: только тоннель |
| `nginx.ioainet.io` | 443 | NPM | `npm:81` | Админка NPM | Нет: только тоннель; порт 81 на хосте не публикуется |
| `mcp.ioainet.io` / `hooks.ioainet.io` | 443 | NPM | `yandex-mcp` / `ingress` (если появятся) | API/MCP/события | По умолчанию нет: только тоннель (или по ключу — отдельным решением) |
| Всё остальное (`*`) | — | NPM default deny | — | — | 404/закрыто |
| Тоннель (WireGuard и т.п.) | UDP 51820 (уточнить) | хост | внутренние адреса/порты | Админ-доступ | Открыт только для тоннеля, ключи у владельца/агента |
| SSH (если останется) | 22/2222 | sshd | хост | Администрирование | По решению: только тоннель/IP-allowlist (стремиться — только тоннель) |

Правило: NPM-маршруты админ-сервисов дополнительно закрыты Access List «Tunnel only»
(разрешён только адрес тоннеля), чтобы даже сканирование из интернета не открывало
даже форму логина. NPM admin (81), Portainer (9443), Dozzle и пр. на хосте
публикуются только на `127.0.0.1`.

### 4.2 Выходы сервера в интернет (исходящие)

| Куда | Зачем | Кто инициирует |
|---|---|---|
| Telegram API (`api.telegram.org`, HTTPS) | бот `@ioainet_tg_bot`, алерты | `tgbridge`, скрипты |
| Яндекс 360 MCP / API (HTTPS) | Календарь (и при необходимости Почта/Диск) | `yandex-mcp` |
| Яндекс Диск (REST, HTTPS) | офсайт-бэкапы, своя папка | `stratum-offsite`-аналог (таймер) |
| GitHub (`github.com`, SSH/HTTPS) | репозиторий `vdovets/ioainet_server`, CI, deploy | скрипты/деплой |
| Let's Encrypt (80/443) | сертификаты | NPM |
| SMTP Яндекс 360 (`@stratum.is`) | письма-алерты/отчёты | скрипты |
| Реестры образов/пакеты/обновления ОС/Trivy DB | установка и патчи | Docker/apt/trivy |
| API моделей (DeepSeek и др.) | работа агента | `dsh` (свои ключи) |

### 4.3 Внутренние связи и порты (вход → выход)

| Сервис | Вход (кто → куда) | Выход (куда) |
|---|---|---|
| `npm` | 80/443 интернет/тоннель | `portal:80`, `dsh:3080`, `kuma:3001`, `dozzle:8080`, `site:80` (и др. по тоннелю) |
| `portal` | NPM (тоннель) | `tgbridge:8098` (`/tags/export`, `/inventory/*`, `/scripts/*` — если эти функции будут) |
| `dsh` | NPM (тоннель) → `:3080` | `tgbridge` (API/WS), `yandex-mcp` (MCP), поиск/STT/MCP — если включены; интернет по API моделей |
| `tgbridge` | исходящий Telegram API; внутренние вызовы `/notify`, `/inventory` | `dsh:3080` (`/api`, WS `/api/remote.mux`); `stt:9000/asr` (если включён) |
| `yandex-mcp` | `dsh`/`tgbridge`/скрипты → `:PORT/mcp` (только `proxy_net`) | Яндекс 360 MCP (HTTPS, OAuth) |
| `kuma` | NPM (тоннель); push-эндпоинты от таймеров; опрос сервисов изнутри | Telegram `@ioainet_tg_bot`, почта `ioainet_alert@stratum.is` |
| `dozzle` | NPM (тоннель) | Docker API через socket-proxy (не сырой `docker.sock`) |
| `backup` (таймеры) | файлы `/opt/stacks`, `/srv/ioainet/volume`, юниты | `/opt/backups/restic` → Яндекс Диск (своя папка) |
| `dispatcher` (если переносим) | метрики хоста/контейнеров (без сырого docker.sock — через proxy) | JSON в `portal/html/{admin,dispatcher}/status.json` |
| `yandex-mcp` / `dsh` / `tgbridge` | секреты из `/run/secrets*` (`:ro`) | — (наружу значения не пишутся) |

---

## 5. Десять админ-правил (полностью)

1. **Админ-операции — только скриптами/командами, без ИИ (0 токенов).** Нет скрипта —
   сначала пишем скрипт (PR), потом запускаем. ИИ выбирает операцию и читает итог.
2. **Защищённая операция:** бэкап → применение → проверка → откат при сбое. Журнал —
   `var/ops-journal.log`; обёртка `scripts/op-guard.sh --name <имя> --backup … --run … --verify … --rollback …`.
3. **Каждое изменение — через PR.** Перед PR: `scripts/pr-ready.mjs`, `scripts/one-gate.mjs`
   (линки, секреты, `portal-sync`, тесты). Запись в `docs/history/`, при необходимости —
   в журнал выкладок и релизный тег `<проект>-v<версия>`.
4. **Секреты:** только файлы 600 на хосте или Portainer Env; не печатать env/файлы/токены;
   ротация окном (два ключа), старый отзывается только после проверки нового; 2FA на
   панелях и регистраторах; перед коммитом — `check-secrets.sh`.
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

**Дополнительно для ioainet (решения владельца):** админ-плоскость только из тоннеля;
`docker.sock` не монтируется в прикладные контейнеры (только ограниченный
`docker-socket-proxy` или без него); внешний dead-man — когда появится вторая
независимая машина; все пароли/ключи — свои; проекты offlinenet и ioainet не смешиваются.
