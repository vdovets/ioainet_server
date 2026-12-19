# ioainet: стеки, входы/выходы, 10 правил (обновлено 19.12.2026)

Основа — живой снимок `offlinenet.io` ([offlinenet-map.md](offlinenet-map.md)),
решения владельца ([ioainet-decisions.md](ioainet-decisions.md)) и разбор
сессии-задумки ([ioainet-idea-session.md](ioainet-idea-session.md)).
Проекты разведены полностью: `ioainet` — чистый старт на `212.108.82.12`,
`ioainet.io`. Plane и BTC подтверждённо исключены.

---

## 1. Что исключаем, что заменяем, что добавляем

| Было в offlinenet | Решение | В ioainet |
|---|---|---|
| `plane` (13 контейнеров: web/admin/space/live/api/worker/beat-worker/migrator/proxy/db/redis/mq/minio) | не будет (подтверждено) | — |
| `plane-hook` (node) | не будет | — |
| `btc` (btc-dashboard, btc-collector, btc-db TimescaleDB) | не будет (подтверждено) | — |
| сети `plane_default`, `btc_btc_internal` | не будет | остаётся `proxy_net` (+ свои сети только где нужно) |
| образ `stratum/dsh` (кастомный) | не нужен: DSH «из коробки» (подтверждено) | официальный DSH; `stratum/btc-*` не будет |
| `tgbridge` | на старте не ставим; позже — адаптация под ioainet (база кода из offlinenet) | отдельный стек `tgbridge` (позже), бот `@ioainet_tg_bot` |
| таймеры `plane-*`, `btc-db-dump`, дампы Plane/BTC | не будет | бэкап-контур свой (restic + офсайт) |
| веб-маршруты `plane.`, `btc.` | не будет | — |
| задачи/планирование в Plane | заменяется | **Яндекс Календарь 360 + MCP** (полная аналогия с offlinenet: Календарь, Почта, Диск, Телемост, Админ; оптимизированные правила) |
| `x-ui` (VPN 3x-ui, публичный 8443) | заменяем **тоннелем** — технически грамотнее | SSH-reverse тоннель «как offlinenet» (laptop-bridge + свой `bridge.bat` с автозагрузкой); при необходимости позже WireGuard; публичный 8443 отсутствует |
| `counter` (python:3.13-slim) | напоминание: счётчик посещений журнала offlinenet.tech + GeoIP | сейчас не нужен (своего публичного журнала нет) |
| `school` (nginx:1.27-alpine) | **переносим**: `school.ioainet.io` — аналог, та же задумка и функционал | стек `school` в целевом наборе |
| `spiral-site` (nginx:1.27-alpine) | **ведём с нового сервера** | стек `spiral-site` в целевом наборе (домен уточнить) |
| `ollama` (ollama/ollama) | **ставим**: памяти 32 ГБ хватает | стек `ollama` в целевом наборе; порт только внутренний; модели — отдельный том, вне restic |
| `code` (code-server:4.146.0) | по задумке — VS Code Server в контейнере рядом с DSH | стек `code` в целевом наборе (доступ только тоннель) |
| `stub`, `counter`, журнал offlinenet.tech | не переносим | `ioainet.tech` пока не нужен (хостинг reg.ru; сайт позже) |
| `stratum-mcp`, `search`/`search-mcp`, `stt`, `ingress`, `beszel` | опционально/позже | по отдельным решениям |

---

## 2. Все стеки старого контура — что это и что делает

Живой offlinenet: 43 контейнера / 23 compose-группы. Колонка «В ioainet» — судьба стека.

| Стек (compose) | Контейнеры / образы | Что это и что делает | В ioainet |
|---|---|---|---|
| `infra` | `npm` (jc21/nginx-proxy-manager:2.17.1); `autoheal` (willfarrell/autoheal:1.2.0) | Точка входа: HTTP/HTTPS 80/443, TLS Let's Encrypt, маршрутизация, Access List, HSTS/block-exploits. `autoheal` перезапускает unhealthy (нужен `docker.sock`) | **NPM — да.** `autoheal` — только через ограниченный `docker-socket-proxy` или без него |
| `monitor` | `kuma` (louislam/uptime-kuma:2.5.12); `dozzle` (amir20/dozzle:v8.14.12) | Uptime Kuma: мониторы HTTP/SSH/push, статус-страница, алерты. Dozzle: просмотр логов контейнеров (`docker.sock:ro`) | **Да**, только через тоннель. Dozzle — через socket-proxy |
| `beszel` | `beszel` (henrygd/beszel:0.21.2); `beszel-agent` (host-сеть, `docker.sock`) | Лёгкий мониторинг ресурсов хоста: CPU/RAM/диск/сеть | Опционально; агент — без прямого `docker.sock` |
| `portal` | `portal` (nginx:1.27-alpine) | Статический портал владельца `core.*`: панель, кабинеты, документация (69 страниц) | **Да** (`core.ioainet.io`), только через тоннель; берём только админ-серверную часть (см. §6) |
| `dsh` | `dsh` (stratum/dsh:…pwm3); `dsh-laptop-proxy-1` (node:22-alpine); `memory-index`; `spiral-gateway` | DSH web (3080): сессии/инструменты/плагины; `laptop-proxy` — мост к ноутбуку (8410/8411 на 172.20.0.1); `memory-index` — ночной индекс памяти; `spiral-gateway` — MCP-шлюз (`mcp_servers/mcp_tools/mcp_call`) | **DSH — официальный «из коробки»**; `laptop-proxy`/мост — по решению (тоннель «комбайн»); шлюз → основа `yandex-mcp`; `memory-index` — по решению |
| `tgbridge` | `tgbridge` (stratum/dsh:…pwm) | Telegram-мост: HTTP `/api`, WS `/api/remote.mux`, :8098 (`/health`, `/tags`, `/notify`, `/inventory/*`), тема = сессия | Позже (адаптация кода из offlinenet), бот `@ioainet_tg_bot`; на старте не ставим |
| `tgbridge-test` | `tgbridge-test` | Второй экземпляр бота для полигона | Позже, по желанию |
| `stt` | `stt` (openai-whisper-asr-webservice, digest, small) | Распознавание речи (`:9000/asr`) | Опционально (после MVP) |
| `search` | `search` (searxng, digest) | Свой метапоиск, JSON-API | Опционально |
| `search-mcp` | `search-mcp` (node:22-alpine) | MCP-инструмент поиска + история | Опционально |
| `stratum-mcp` | `stratum-mcp` (node:24-alpine) | MCP-мост к данным проекта | Опционально / свой аналог |
| `plane` | 13 контейнеров: web/admin/space/live, api/worker/beat-worker/migrator, proxy, postgres:15.7, valkey, rabbitmq, pgsty/silo | Система задач/планирования Plane CE | **Исключено.** Вместо — Яндекс Календарь 360 + `yandex-mcp` |
| `plane-hook` | `plane-hook` (node:22-alpine) | Вебхуки/события Plane → агент | **Исключено** |
| `ingress` | `ingress` (node:22-alpine) | Дверь внешних событий: HMAC, ключ на источник, Idempotency-Key, 256 КБ, rate limit, карантин в `inbox/events/` | Опционально позже |
| `counter` | `counter` (python:3.13-slim) | Счётчик посещений журнала offlinenet.tech + GeoIP; NPM `counter.offlinenet.io` (публичный), соль в secrets, GeoIP ~850 МБ (вне restic), обновление раз в месяц | Не нужен (журнала на ioainet нет) |
| `btc` | `btc-dashboard` (stratum/btc-dashboard:0.2.1), `btc-collector` (stratum/btc-collector:0.1.2), `btc-db` (timescaledb:2.31.2-pg17) | Крипто-дашборд и сбор данных в TimescaleDB; сеть `btc_btc_internal` | **Исключено** |
| `code` | `code` (codercom/code-server:4.146.0) | VS Code Server в браузере | **Да/кандидат** (по задумке: VS Code + Kilo Code/Continue), только тоннель |
| `school` | `school` (nginx:1.27-alpine) | Статический сайт ai-school | **Да** — `school.ioainet.io`, аналог (та же задумка/функционал) |
| `spiral-site` | `spiral-site` (nginx:1.27-alpine) | Витрина Spiral Stratum | **Да** — ведём с нового сервера |
| `stub` | `stub` (nginx:1.27-alpine) | Заглушки доменов stratum.* | Не нужен (сайты на reg.ru) |
| `ollama` | `ollama` (ollama/ollama:latest) | Локальная LLM (в старом: только 172.20.0.1:11434) | **Да** (решение владельца); внутренний порт, модели вне restic |
| `x-ui` | `x-ui` (ghcr.io/mhsanaei/3x-ui:v3.12.0) | Резервный VPN Xray/REALITY: публичный 8443, панель 127.0.0.1:2053 | Не переносим — заменяем тоннелем (безопаснее: нет публичного VPN-порта/панели) |
| `(без compose)` | `portainer` (portainer/portainer-ce:2.45.5) | Управление стеками/контейнерами, live compose | **Да, первый стек** — `127.0.0.1:9443`/тоннель, API-токен |

Сети offlinenet: `proxy_net`, `plane_default`, `btc_btc_internal`, `x-ui_xui_net`,
`ollama_default`, `host` (beszel-agent). В ioainet — `proxy_net` (`172.21.0.0/24`
в `172.21.0.0/16`) + отдельные сети под конкретные стеки при необходимости.

---

## 3. Целевой набор ioainet (MVP-кандидат)

Финальный список уточняется владельцем (после проработки проекта и второго
мнения Perplexity).

### 3.1 Стеки и компоненты

| # | Стек / компонент | Что внутри | Зачем | Доступ | Данные |
|---|---|---|---|---|---|
| 1 | **`portainer` (первый стек)** | `portainer/portainer-ce:2.45.5` | Управление стеками с первого дня, live compose, API-токен | `127.0.0.1:9443`/тоннель; наружу нет | том `portainer_data` |
| 2 | `infra` | `npm` (jc21/nginx-proxy-manager:2.17.1); `autoheal` — через socket-proxy/без | Единственный внешний HTTP(S)-вход, TLS, маршруты, ACL «Tunnel only» | 80/443 публично (только публичные сайты) | `/opt/stacks/infra/npm` |
| 3 | `tunnel` (bridge) | SSH-reverse тоннель «как offlinenet»: `laptop-bridge` (laptop `bridge.bat`/`bridge.ps1`, серверная часть) — режимы `-All`, `-Sensor`, `-Tunnel`, `-Status`, `-InstallTask`, `-Stop`, `-RemoveTask`; автозагрузка задачей Планировщика; в будущем, если решим, WireGuard | Вся админ-плоскость только через тоннель; «комбайн» на всё + автозагрузка | SSH 22/2222 публично пока (только ключ); админ-порты 127.0.0.1 | ключи у владельца/агента (по одному на устройство) |
| 4 | `monitor` | `kuma` (uptime-kuma:2.5.12); `dozzle` (через socket-proxy) | Мониторы, статус, алерты → @ioainet_tg_bot + ioainet_alert@stratum.is; логи | только тоннель | `/opt/stacks/monitor` |
| 5 | `portal` | `portal` (nginx:1.27-alpine) | Внутренний портал `core.ioainet.io` — ведём проект с первого дня | только тоннель (ACL «Tunnel only» + 127.0.0.1) | `/opt/stacks/portal/html` (сборка из источников) |
| 6 | `dsh` | официальный DSH «из коробки» (не `stratum/dsh`); новый профиль; общий `/srv/ioainet/volume` (`projects/`, `memory/`, `.skills/`) | Агент/сессии/инструменты/плагины; рядом с code-server | `agents.ioainet.io` только через тоннель | профиль на хосте, секреты 600 |
| 7 | `yandex-mcp` | Node-шлюз (по образцу `spiral-gateway`): `mcp_servers`/`mcp_tools`/`mcp_call`; клиенты к MCP Яндекс 360 | Замена Plane: **Календарь, Почта, Диск, Телемост, Админ** (полная аналогия с offlinenet); оптимизированные правила экономии токенов — из offlinenet | только `proxy_net`; выход HTTPS OAuth | секреты OAuth по одному на сервис; своей БД нет |
| 8 | `code` | `code-server:4.146.0` (по задумке — с Kilo Code/Continue) | VS Code в браузере рядом с DSH, общий workspace | только тоннель | `/opt/stacks/code/{projects,data}` |
| 9 | `school` | `nginx:1.27-alpine` (статика) | Сайт `school.ioainet.io` — аналог ai-school, та же задумка/функционал | NPM → `school:80`; доступ — как в offlinenet (ACL/решение) | `/opt/stacks/school` |
| 10 | `spiral-site` | `nginx:1.27-alpine` (статика) | Витрина Spiral — ведём с нового сервера | NPM → `spiral-site:80`; домен уточнить | `/opt/stacks/spiral-site/html` |
| 11 | `ollama` | `ollama/ollama:latest` | Своя локальная LLM (памяти 32 ГБ хватает) | только внутренний (`ollama:11434`/172.21.0.1, не интернет) | том моделей (вне restic) |
| 12 | `socket-proxy` | напр. `tecnativa/docker-socket-proxy` (ограниченный набор API) | `docker.sock` без прямого монтирования в прикладные контейнеры | только внутри сети | — |
| 13 | `tgbridge` (позже) | мост к DSH, бот `@ioainet_tg_bot`; код — из offlinenet с переработкой | Telegram-интерфейс, алерты/отчёты | исходящий к Telegram; :8098 не публикуется | `tgbridge/app`, `data`, `secrets` |
| 14 | `backup` (хост) | restic + таймеры backup/freshness/restore-drill; офсайт на Яндекс Диск | Бэкапы стеков и данных | — | `/opt/backups/restic` → своя папка `ioainet-backups` |
| 15 | `dispatcher` (хост) | host-сборщик раз в 60 с → JSON в portal | `/admin.html`, `/dispatcher.html` (живые) | только тоннель | `/var/lib/ioainet/...` |

### 3.2 Новые кандидаты из сессии-задумки

Из вложения ([ioainet-idea-session.md](ioainet-idea-session.md)); решаем после MVP.

| Кандидат | Что это | Зачем | Замечание |
|---|---|---|---|
| `serena` (MCP) | LSP-навигация по коду | Поиск функций/классов без чтения файлов целиком — экономия токенов | контейнер в `proxy_net`; доступ к workspace |
| `context7` (MCP) | актуальная документация библиотек | Снижает галлюцинации по API | лёгкий; можно remote |
| `playwright` (MCP) | headless-браузер | Проверка своих сайтов/дашбордов, скриншоты в Telegram | тяжёлый образ (~ГБ+), диск/память |
| `docker-mcp` / Portainer MCP | перезапуск/логи через API | Безопаснее сырого `docker.sock` | только через socket-proxy/Portainer API с ограничениями |
| `sequential-thinking` (MCP) | пошаговое планирование | Сложные задачи | лёгкий |
| `yandex-wiki` (MCP) | Яндекс Вики | Внешняя база знаний/ТЗ | позже |
| `new-api` | шлюз ключей/моделей | Централизованно ключи/квоты | опционально; своих ключей достаточно |
| `forgejo`/`gitea` | локальный Git | Ветки/история для агентов | позже/обсудить (вторая БД); сейчас GitHub |
| SOPS+age | шифрование секретов в файлах | Секреты в git в зашифрованном виде | CLI, без контейнера; базово — файлы 600 |
| Memory Bank | `memory/{projectbrief,activeContext,TASKS}.md`, `.skills/`, `projects/` | Общая память агентов | соглашение в `/srv/ioainet/volume` |
| Плагины DSH (session guard, экономия токенов) | сторож смысла/размера сессии, заметки, `/pin` и др. | Не раздувать контекст, вести несколько сессий | плагины/правила, не контейнеры |
| DesktopCommanderMCP | доступ к процессам/хосту | широкие права | **НЕ сейчас** (только отдельным решением) |
| Obsidian | заметки | заменяется Memory Bank + Яндекс Wiki | не ставим |
| SQLite | лёгкое хранилище | внутри приложений/портала | отдельный сервер не нужен |

### 3.3 Тоннель «как offlinenet» (рекомендация)

- В offlinenet `x-ui` даёт публичный VPN-порт 8443 — лишняя поверхность атаки; для
  админ-доступа **технически грамотнее SSH-reverse тоннель** (его поднимает
  ноутбук/устройство на сервер), без публичного VPN-порта и без панели 3x-ui.
- В старом контуре уже есть готовый «комбайн»: `infra/laptop-bridge/laptop/bridge.bat`
  (Windows: распаковывает встроенный PowerShell, UAC, режимы `-All`/`-Sensor`/
  `-Tunnel`/`-Status`/`-InstallTask`/`-Stop`/`-RemoveTask`, задача
  `dsh-laptop-bridge` с автозапуском при входе, `RestartCount 3` и цикл
  переподключения) + `bridge.ps1` (обратные форварды `-R 8410/-R 8411`, SOCKS
  `-D 1080`, RDP `-L 13389`, `ServerAliveInterval=30`).
- Для ioainet: новый `bridge.bat` «комбайн» с параметрами под ioainet
  (IP `212.108.82.12`, порт/пользователь/ключ — позже; `BridgeIp 172.21.0.1`,
  те же/новые порты 8410/8411; `GatewayPorts clientspecified`; ufw разрешает
  8410/8411 только из `172.21.0.0/16`); **автозагрузка** — задачей Планировщика
  (`-InstallTask`). Публичных портов у тоннеля нет.
- **Про другие машины:** ключ — это файл, он не привязан к «железу»: на другой
  машине достаточно положить тот же ключ (или лучше — отдельный ключ на каждое
  устройство в `authorized_keys` одного пользователя) и запустить тот же
  `bridge.bat`/аналог. Для отзыва — удалить строку ключа. Пока SSH остаётся
  публичным (только ключ, `fail2ban`), вход с новой машины не зависит от
  работающего тоннеля; позже решим (IP-allowlist/WireGuard/только тоннель).
- Админки: NPM Access List «Tunnel only» + админ-порты на `127.0.0.1` (NPM admin 81,
  Portainer 9443) — из интернета даже форма логина не открывается.

---

## 4. Карта входов и выходов ioainet (каждый подписан)

### 4.1 Публичная зона (интернет → сервер)

| Вход снаружи | Порт | Проходит | Выход (куда) | Что это | Публично? |
|---|---|---|---|---|---|
| `school.ioainet.io` | 80/443 | NPM | `school:80` | Школа — аналог ai-school, та же задумка/функционал | NPM-маршрут есть; доступ — как в offlinenet (ACL `Ioainet_admin` или решение) |
| `spiral.<домен>` (уточнить, напр. `spiral.ioainet.io`) | 80/443 | NPM | `spiral-site:80` | Витрина Spiral (ведём с нового сервера) | да (как в offlinenet) |
| `www.ioainet.io`, `www.ioainet.com/.ru/.space/.store/.tech/.today` | 80/443 | хостинг reg.ru | сайты/лендинги reg.ru | Домены бренда; `ioainet.tech` пока не нужен | публично (не наш сервер) |
| `ioainet.tech` | — | — | — | Пока не нужен | нет |
| `core.ioainet.io` | 443 | NPM | `portal:80` | Внутренний портал/журнал проекта | **Нет: только тоннель** (ACL «Tunnel only») |
| `agents.ioainet.io` | 443 | NPM | `dsh:3080` | Веб-агент DSH | Нет: только тоннель |
| `status.ioainet.io` | 443 | NPM | `kuma:3001` | Статус/мониторинг | Нет: только тоннель |
| `logs.ioainet.io` | 443 | NPM | `dozzle:8080` | Логи контейнеров | Нет: только тоннель |
| `nginx.ioainet.io` | 443 | NPM | `npm:81` | Админка NPM | Нет: только тоннель; 81 на 127.0.0.1 |
| `mcp.ioainet.io` / `hooks.ioainet.io` (если появятся) | 443 | NPM | `yandex-mcp` / `ingress` | API/MCP/события | по умолчанию нет (только тоннель) |
| Portainer 9443 | — | 127.0.0.1 | `portainer:9443` | Управление стеками | только тоннель/SSH-форвард |
| Тоннель (SSH reverse «как offlinenet»; позже, возможно, WireGuard) | — | хост | внутренние порты | Вся админ-плоскость | ключи у владельца/агента |
| SSH 22/2222 | 2222 | sshd | хост | Администрирование | **пока публично, только ключ**; позже решим (IP-allowlist/тоннель) |

Правило: NPM-маршруты админ-сервисов закрыты Access List «Tunnel only» (разрешён
только адрес тоннеля/127.0.0.1), а порты админок (81, 9443, 8080, 3001, 3080, JSON)
не публикуются в интернет. NPM обходит ufw через Docker — политика «только 80/443
+ 2222 (пока)», всё остальное — на 127.0.0.1/внутри сети; `DOCKER-USER` и security
group провайдера — дополнительно.

### 4.2 Выходы сервера в интернет (исходящие)

| Куда | Зачем | Кто инициирует |
|---|---|---|
| Telegram API | бот `@ioainet_tg_bot`, алерты, отчёты | `tgbridge` (позже), скрипты |
| Яндекс 360 MCP/API (HTTPS) | Календарь, Почта, Диск, Телемост, Админ | `yandex-mcp` |
| Яндекс Диск (REST, HTTPS) | офсайт-бэкапы, своя папка `ioainet-backups` | таймер бэкапа |
| GitHub | репо `vdovets/ioainet_server`, CI, деплой | скрипты/деплой |
| Let's Encrypt (80/443) | сертификаты | NPM |
| SMTP `@stratum.is` | письма-алерты/отчёты на `ioainet_alert@stratum.is` | скрипты |
| Реестры образов, apt, Trivy DB | установка и патчи | Docker/apt/trivy |
| API моделей (DeepSeek и др.) | работа агента | `dsh` (свои ключи) |

### 4.3 Внутренние связи и порты (вход → выход)

| Сервис | Вход (кто → куда) | Выход (куда) |
|---|---|---|
| `npm` | 80/443 интернет/тоннель | `portal:80`, `dsh:3080`, `kuma:3001`, `dozzle:8080`, `school:80`, `spiral-site:80`, (позже) `site` |
| `portal` | NPM (тоннель) | `tgbridge:8098` (`/tags/export`, `/inventory/*`, `/scripts/*` — если эти функции будут) |
| `dsh` | NPM (тоннель) → `:3080` | `yandex-mcp` (MCP); `ollama:11434` (если нужно); поиск/STT/MCP — если включены; интернет по API моделей |
| `yandex-mcp` | `dsh`/`tgbridge`/скрипты → `:PORT/mcp` (только `proxy_net`) | Яндекс 360 MCP (HTTPS, OAuth): Calendar, Mail, Disk, Telemost, Admin |
| `code` | NPM (тоннель) → `:8080` | общий `/srv/ioainet/volume` (`projects/`, `memory/`, `.skills/`); MCP-клиенты к `yandex-mcp` (по желанию) |
| `school` / `spiral-site` | NPM → `:80` | статика из `/opt/stacks/...` |
| `ollama` | `dsh`/скрипты → `:11434` (внутри) | локальные модели; без выхода в интернет |
| `kuma` | NPM (тоннель); push-эндпоинты от таймеров; опрос сервисов изнутри | Telegram `@ioainet_tg_bot`, почта `ioainet_alert@stratum.is` |
| `dozzle` | NPM (тоннель) | Docker API через socket-proxy |
| `portainer` | тоннель/`127.0.0.1:9443` + API-токен | Docker API (том `portainer_data`; по возможности через ограниченный доступ) |
| `backup` (таймеры) | файлы `/opt/stacks`, `/srv/ioainet/volume`, юниты | `/opt/backups/restic` → Яндекс Диск (своя папка) |
| `dispatcher` | метрики хоста/контейнеров (docker — через proxy) | JSON в `portal/html/{admin,dispatcher}/status.json` |
| `tunnel` | ноутбук/устройство → `ssh 2222` (публично пока) | обратные форварды 8410/8411 на `172.21.0.1`; локальные SOCKS/RDP/админ-форварды; задача автозагрузки |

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

**Дополнительно для ioainet:** админ-плоскость только через тоннель (SSH пока
публично, только ключ); `docker.sock` — только через ограниченный socket-proxy или
без него; внешний dead-man — когда появится вторая независимая машина; все
пароли/ключи свои; проекты не смешиваются; **портал-первым** — см. [portal-rules.md](portal-rules.md).

---

## 6. Портал core.ioainet.io: берём только админ-серверную часть

Из 69 страниц offlinenet для ioainet нужны только связанные с администрированием
сервера (остальные — бот/Plane/BTC/журнал/Stratum One — не берём). Подробно —
[portal-pages.md](portal-pages.md) и правила — [portal-rules.md](portal-rules.md).

**Берём (адаптируем):** панель (`index`), карта портала (`sitemap`), документы;
ресурсы, мониторинг, диспетчерская, админ, бэкапы, DNS, почта, восстановление,
движок и задачи; безопасность, правила, скрипты, инвентаризация, движок
инвентаризации, контроль, GitHub, сверка, релизы/выкладки, тесты сервера, тесты
безопасности, реестр кода; инциденты, долги, репозитории, оплаты, сессии/координация.
**Не берём:** всё про Plane, BTC, журнал offlinenet.tech, бота (бот появится позже —
тогда и страницы), Spiral/Stratum One, аналитику (позже).
**Новое:** страницы стеков (по одной на стек, начиная с Portainer), решения (ADR),
входы/выходы и порты, установка сервера.
