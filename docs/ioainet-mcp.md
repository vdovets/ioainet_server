# MCP-прокси ioainet: выбор, что своё отбрасываем, как всё заводим

Ответ на вопрос владельца: «это готовые серверные инструменты-контейнеры, которые
подхватывают другие MCP и оптимизируют проксируя через себя, или своё?»
Коротко: **да, готовые есть**; своё писать не нужно. Решение: поставить
готовый MCP-прокси/агрегатор контейнером **с точки 0**, все MCP-серверы (Яндекс 360,
наши доменные, сторонние) заводить **через него**. Факты о кандидатах сверены
19.12.2026 по GitHub API/README (см. `scripts`-заметки в history; ссылки в §1).

---

## 1. Кандидаты (готовые MCP-агрегаторы)

| Проект | Лицензия / язык / звёзды / активность (19.12.2026) | Что умеет (по README/докам) | Зависимости | Вывод |
|---|---|---|---|---|
| **1MCP Agent** (`1mcp-app/agent`) | Apache-2.0, TypeScript, 549★, pushed 2026-12-19 | «Unified MCP server aggregates multiple MCP servers into one»: stdio/HTTP/SSE/Streamable HTTP; `mcp.json` + `config.toml`; теги, фильтры, пресеты, `disabledTools`; **ленивая загрузка инструментов** (`tool_list` / `tool_schema` / `tool_invoke`) и CLI `instructions → inspect → run`; OAuth 2.1 со стороны клиента + админ-консоль; официальный образ `ghcr.io/1mcp-app/agent`, compose с портом `127.0.0.1:3050`; телеметрия включена по умолчанию (отключается `DO_NOT_TRACK=1`/`1mcp telemetry disable`) | один контейнер + конфиг/том (без внешней БД) | **ВЫБОР ioainet** |
| TBXark/mcp-proxy | MIT, Go, 758★, active | один HTTP-сервер агрегирует несколько MCP-серверов (stdio/SSE/Streamable HTTP), `config.json`, Docker-образ | один контейнер | запасной «тонкий прокси» (ленивости/фильтров в README не заявлено) |
| MetaMCP (`metatool-ai/metamcp`) | MIT, TypeScript, 2762★, active | агрегатор/оркестратор/middleware/gateway: UI, неймспейсы, эндпоинты, выбор инструментов | **Postgres** + app (compose), тяжелее; в README отмечена задержка сопровождения | не основной: лишняя БД/бэкап, но богатый UI |
| Docker MCP Gateway (`docker/mcp-gateway`) | MIT, Go, 1673★, active | CLI-плагин `docker-mcp`: MCP-серверы в изолированных контейнерах, каталог, секреты, OAuth, динамическое обнаружение | Docker CLI plugin / экосистема Docker Desktop (независимо работает, но больше движущихся частей) | не основной; можно рассмотреть позже |
| MCPJungle (`mcpjungle/MCPJungle`) | MPL-2.0, Go, 1663★, active | реестр+шлюз MCP-серверов, CLI `register --url`, группы инструментов | БД (см. compose) | не основной |
| mcp-hub (`ravitemer/mcp-hub`) | MIT, JS, 531★, active | центральный менеджер MCP-серверов: динамическое управление/мониторинг, HTTP-эндпоинт, auth | один контейнер | запасной вариант |
| mcpo (`open-webui/mcpo`) | MIT, Python, 4448★, active | MCP→OpenAPI прокси (для OpenAPI-клиентов) | один контейнер | не нужен: DSH — MCP-нативный |

**Выбор:** `mcp-proxy` = **1MCP Agent** (`ghcr.io/1mcp-app/agent:<пин>`), один контейнер в
`proxy_net`, порт наружу не публикуется (внутри `mcp-proxy:3050`), телеметрия выключена,
ленивая загрузка включена. Конфиг — `infra/mcp-proxy/mcp.json` (+ `config.toml`), секреты —
через env-подстановки `${VAR}` из файлов 600/Portainer Env, не литералами.
Проверено по README/докам: транспорты HTTP/stdin, `headers`/`env`, `disabledTools`,
теги/пресеты, официальный Docker-образ. Версия образа — точный тег/digest, не `latest`.

---

## 2. Что «наше» отбрасываем, что оставляем и как это оказывается в прокси

| Наше (offlinenet / план) | Что это | Решение | Как в ioainet |
|---|---|---|---|
| `spiral-gateway` (контейнер в `dsh`) | Самописный MCP-шлюз с 4 мета-инструментами (`mcp_servers`, `mcp_tools`, `mcp_call`, `mcp_status`) вокруг Яндекс/Plane/search | **Отбрасываем код** | 1MCP даёт встроенную ленивую загрузку (`tool_list`/`tool_schema`/`tool_invoke`) + пресеты/фильтры; DSH подключается к одному эндпоинту `http://mcp-proxy:3050/mcp` |
| `yandex-mcp` (планировавшийся свой шлюз) | Прокси к Яндекс 360 | **Не пишем** | Яндекс 360 уже даёт MCP-серверы (Streamable HTTP, `Authorization: OAuth <токен>`); регистрируем их напрямую в 1MCP как upstream с `headers`; отдельный контейнер не нужен |
| `dsh-laptop-proxy-1` / сенсор-прокси (4 инструмента) | Самописная «ленивая» обёртка над Perplexity MCP на ноутбуке | **Отбрасываем обёртку** | на ноутбуке остаётся сторонний `perplexity-web-mcp` (как в offlinenet) + SSH-reverse тоннель; в 1MCP — upstream по HTTP через тоннель; экономию схем даёт ленивая загрузка 1MCP |
| `stratum-mcp` | Свой MCP-сервер (2 инструмента к данным проекта) | **Оставляем логику**, адаптируем → `ioainet-mcp` | доменный сервер, не прокси: upstream `http://ioainet-mcp:<порт>/mcp` в 1MCP |
| `search-mcp` | Свой MCP-сервер поиска (SearXNG + история) | **Оставляем** | upstream `http://search-mcp:8080/mcp` в 1MCP (SearXNG остаётся за ним) |
| MCP-клиент в DSH (профиль) | `@deepseek-ai/dsh-mcp-client` с одним шлюзом | Без своего кода: одна запись на 1MCP | `http://mcp-proxy:3050/mcp` (внутренняя сеть); при необходимости — OAuth/заголовок |
| `tgbridge`, `ingress`, `stt`, `searxng` | Не MCP-серверы (Telegram/HTTP/ASR/поиск) | — | в прокси не заводятся |

Вывод: **своего шлюза/прокси не будет** — только 1MCP; свои остаются лишь доменные
MCP-серверы (`ioainet-mcp`, `search-mcp`) и сторонний Perplexity MCP на ноутбуке.

---

## 3. Какие MCP-серверы заводим в 1MCP (сразу, с точки 0)

| Имя в 1MCP | Сервер | Транспорт / как подключаем | Секреты (имена переменных) | Зачем |
|---|---|---|---|---|
| `yandex-calendar` | Яндекс 360 MCP — Календарь | remote HTTP (Streamable HTTP), путь `/v1/calendar/mcp`; полный URL взять из рабочего профиля offlinenet при настройке | `YANDEX_CALENDAR_TOKEN` (OAuth) | календари, события, участники; замена Plane |
| `yandex-mail` | Яндекс 360 MCP — Почта | remote HTTP `/v1/mail/mcp` | `YANDEX_MAIL_TOKEN` | папки, письма, черновики |
| `yandex-disk` | Яндекс 360 MCP — Диск | remote HTTP `/v1/disk/mcp` | `YANDEX_DISK_TOKEN` | поиск/файлы/ссылки |
| `yandex-telemost` | Яндекс 360 MCP — Телемост | remote HTTP `/v1/telemost/mcp` | `YANDEX_TELEMOST_TOKEN` | встречи, чаты |
| `yandex-admin` | Яндекс 360 MCP — Админ | remote HTTP `/v1/admin/mcp` | `YANDEX_ADMIN_TOKEN` | сотрудники, группы, подразделения |
| `yandex-wiki` | Яндекс Вики MCP (`dsh-yandex-wiki`/официальный) | remote HTTP/плагин — уточнить при настройке | `YANDEX_WIKI_TOKEN` | база знаний, ТЗ, документация |
| `context7` | Context7 MCP | remote HTTP (`https://mcp.context7.com/mcp` по докам), опц. ключ | `CONTEXT7_API_KEY` (если нужен) | актуальная документация библиотек |
| `serena` | Serena (oraios/serena) | локальный MCP: отдельный контейнер `serena` (LSP, общий workspace) или stdio в 1MCP | — | навигация по коду на уровне символов, экономия токенов |
| `playwright` | Playwright MCP | локальный: контейнер с Chromium/stdio; тяжёлый образ | — | headless-браузер/скриншоты/проверка сайтов |
| `sequential-thinking` | Sequential Thinking MCP | stdio/лёгкий контейнер | — | пошаговое планирование сложных задач |
| `docker-mcp` (или `portainer`) | Docker/Portainer MCP | HTTP/stdio через **Portainer API** или ограниченный `socket-proxy` (не сырой `docker.sock`) | `PORTAINER_TOKEN` | логи/статус/перезапуск — только разрешённые операции |
| `search` | наш `search-mcp` → SearXNG | HTTP `http://search-mcp:8080/mcp` | — | поиск + история запросов |
| `ioainet-mcp` | наш мост к данным проекта (адаптация `stratum-mcp`) | HTTP `http://ioainet-mcp:<порт>/mcp` | — | данные проекта (реестры, планы, факты) |
| `perplexity` | Perplexity Pro MCP на ноутбуке (`perplexity-web-mcp`) | HTTP через SSH-reverse тоннель (напр. `http://172.21.0.1:8410/...`; точный адрес — при настройке) | — (сессия на ноутбуке) | второе мнение/Pro-поиск с домашнего IP |

Заметки:
- У Яндекс 360 — **пять** сервисов (Календарь, Почта, Диск, Телемост, Админ) — полная
  аналогия с offlinenet; токен на каждый сервис, формат `Authorization: OAuth <токен>`
  (из `docs/yandex360.md` старого проекта). Точные хосты/URL проверить при настройке
  (в старой документации указаны пути `/v1/.../mcp`).
- Упаковка локальных MCP (решение 19.12, детали — [ioainet-software-choices.md](ioainet-software-choices.md)): **Serena** — отдельный контейнер в родном HTTP-режиме (`uv`, GPL-3.0+, workspace, лимиты); **Playwright MCP** — официальный образ `mcr.microsoft.com/playwright/mcp` (pin/digest), `--headless --isolated --port 8931`, HTTP/SSE, внутренние `--allowed-hosts`; **Sequential Thinking** — stdio внутри 1MCP (пакет предустановлен в тонком образе, pin, без отдельного порта). В 1MCP — как upstream (`type: http`/`stdio`).
- Для опасных инструментов (перезапуск, запись) — `disabledTools`/пресеты ролей; доступ
  к 1MCP — только из `proxy_net` (наружу порт не публикуется; NPM-маршрута нет).
- Политика токенов: 1MCP-ленивая загрузка (3 мета-инструмента вместо всех схем) +
  пресеты/теги по ролям + отключение лишних инструментов.

---

## 4. Как добавить новый MCP (runbook, 0 своего кода)

1. **Решение/PR:** зачем сервер, транспорт, кто использует (роль/пресет), какие
   инструменты запретить; для сетевых/секретов — R-28 (T3).
2. **Контейнер (если локальный):** `infra/<mcp>/docker-compose.yml` в `proxy_net`, без
   публикации портов; pinned образ/тег; `mem/cpu/pids`-лимиты, healthcheck, restart,
   `no-new-privileges`; секреты — файлами 600/Portainer Env.
3. **Конфиг 1MCP:** в `infra/mcp-proxy/mcp.json` добавить `mcpServers.<имя>`:
   `type` (`http`/`stdio`), `url`/`command`, `headers`/`env` с `${VAR}` (без значений!),
   `tags`, при необходимости `disabledTools`/`presets`.
4. **Секреты:** положить значение в env-файл/Portainer Env `mcp-proxy` (не в git).
5. **Применить:** перезапуск/перезагрузка `mcp-proxy` скриптом (`docker compose up -d
   mcp-proxy` / через Portainer API), проверить лог и health.
6. **Проверить:** через 1MCP мета-инструменты `tool_list`/`tool_schema` (или CLI
   `1mcp inspect <имя>`) видны инструменты; сделать тестовый вызов; DSH — **новая сессия**
   (сброс кэша схем инструментов).
7. **Портал:** обновить страницу `stacks/mcp-proxy.html` (источник, серверы, инструменты,
   имена секретов, кто использует), запись в историю/релизы; для нового контейнера —
   монитор Kuma.
8. **Откат:** убрать запись/образ из git и перезапустить; старый конфиг — в истории.

---

## 5. Что это даёт

- **Один эндпоинт** для DSH (и для code-server/других MCP-клиентов): новые MCP
  добавляются записью в 1MCP, клиенты не перенастраиваются.
- **Экономия токенов** без своего кода: ленивые `tool_list` → `tool_schema` →
  `tool_invoke` + пресеты/фильтры (аналог того, что делал `spiral-gateway`, но
  готовый и сопровождаемый).
- **Меньше своего кода:** ушли `spiral-gateway`, `yandex-mcp`, сенсор-обёртка; остались
  только доменные MCP (`ioainet-mcp`, `search-mcp`) и сторонний Perplexity на ноутбуке.
- **Изоляция секретов:** токены — в env 1MCP/файлах 600, не в git и не в HTML.

## 6. Риски и запасные варианты

- 1MCP — молодой проект (549★, но активный): пиннинг версии/диджеста, тест после
  обновления, откат на прошлый тег; при проблемах — запасной `TBXark/mcp-proxy`
  или `mcp-hub` (ленивость тогда придётся заменить фильтрами/пресетами).
- Точные URL/формат авторизации Яндекс 360 MCP и Контекст7 проверить на месте (в
  старом контуре рабочие профили DSH уже содержат их — взять оттуда URL, без секретов).
- Тяжёлые MCP (Playwright/браузер, Serena с LSP) — ресурсы/диск; отдельные контейнеры
  и лимиты; Ollama-модели и браузеры не в restic.
- 1MCP-контейнер видит все токены — доступ только из `proxy_net`, без NPM-маршрута;
- 1MCP-контейнер видит все токены — доступ только из `proxy_net`, без NPM-маршрута;
  R-28 на включение широких инструментов (Docker/Portainer MCP, файловые).

## 7. Профили и безопасность MCP (по 2 мнению 02–08, 19.12; 01/09/10 утверждены)

- **Профили 1MCP:** не давать всем агентам всё. `read-only` (Context7, Вики, поиск, Serena-навигация) — по умолчанию; `dev` (Serena, Sequential); `ops` (Docker/Portainer) — отдельно и с подтверждением; **`vscode-ro`** (утверждено 09) — для Kilo Code/Continue: Context7 + Serena read-only + при необходимости Sequential; Playwright, 5 Яндекс MCP, мост к данным, Docker/Portainer — **только DSH** (или отдельная сессия с HITL).
- **Авторизация:** включить auth/пресеты/`disabledTools` в 1MCP; не полагаться на `allow-unauthenticated-network`; порт только в `mcp`/`proxy_net`, наружу не публиковать; `init: true`/`restart`/лимиты; проверить healthcheck/подстановку `${VAR}` и отключение телеметрии на практике.
- **Минимум прав:** Docker/Portainer MCP — read-only/не ставить; в socket-proxy отдельный read-only (GET) и узкий write; Playwright — изолированная сеть/egress-allowlist, блок RFC1918/метаданных, без секретов; Serena — только workspace/read-only навигация; Яндекс 360 — отдельные OAuth-токены с минимальными scope (по возможности сервисный аккаунт), не один общий токен; Вики — чтение, запись только HITL/скриптом.
- **Аудит инструментов:** описания tools — недоверенный ввод; при установке/обновлении — diff описаний, allowlist, проверка скрытых инструкций; версии/дайджесты pin; SBOM/Trivy/Grype в бэклог; canary/red-team тесты; HITL на изменяющие/отправляющие вызовы; журнал вызовов с маскированием секретов (логи недоступны агенту); egress-контроль.
- **Perplexity через ноутбук:** считать внешней зависимостью и каналом exfiltration; только `sensor_ask`/`sensor_call`, без передачи секретов/файлов; недоступен при выключенном ноутбуке; не давать его VS Code-агенту.
- **Yandex Wiki:** уже в 1MCP; как вторичный глоссарий — чтение; синхронизация Git→Вики — отдельным скриптом/HITL, не агентом.
