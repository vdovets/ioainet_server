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

## 8. Реализация 4.2 (20.12.2026)

- **Стек `mcp-proxy`** (Portainer id=14): `mcp-proxy` — `ioainet/mcp-proxy:0.41.0` (официальный
  `ghcr.io/1mcp-app/agent:v0.41.0` pinned digest + `@modelcontextprotocol/server-sequential-thinking@2.2.2`),
  `mcp-gateway` — `nginx:1.27-alpine` pinned digest. Наружу порты не публикуются.
- **Сети:** 1MCP — `ioainet_proxy_net` (internal, клиенты) + `ioainet_mcp_egress_net` (отдельная bridge-сеть
  только для 1MCP, выход в интернет для Context7); `mcp-gateway` — только `ioainet_proxy_net`.
  DSH подключён к `ioainet_proxy_net` и ходит в 1MCP через шлюз `http://mcp-gateway:3050/mcp`.
- **Почему шлюз:** 1MCP v0.41.0 проверяет `Host` (allowlist: `externalUrl`) и отклоняет HTTP-issuer для
  не-localhost (`Issuer URL must be HTTPS`), а CLI-токен выпускает локально под `externalUrl`.
  `externalUrl=http://localhost:3050`, nginx-шлюз переписывает `Host` на `localhost:3050` и проксирует
  Streamable HTTP без буферизации (таймауты 3600с). Трафик — только внутри изолированной сети, TLS не
  терминируется. Конфиг шлюза: `infra/mcp-proxy/gateway-nginx.conf`.
- **Auth:** `[auth] enabled=true`, `sessionTtl=10080` (7 суток), `enableScopeValidation=true`; CLI-токен
  (все теги) выдаётся локальным эндпоинтом внутри контейнера; admin-консоль выключена; `/mcp` без токена — 401.
  Токен для DSH хранится в Portainer stack env `MCP_PROXY_TOKEN` (в compose — `${MCP_PROXY_TOKEN}`, в git
  и файлах compose значения нет); в `cordis.patch.yml` DSH — `Authorization: !!js '`Bearer ${process.env.MCP_PROXY_TOKEN}`'`.
- **Бэкенды сейчас:** `context7` (https://mcp.context7.com/mcp, анонимно) и `sequential-thinking` (stdio);
  теги `ro/docs/thinking/vscode-ro/dsh`; пресеты `dsh` и `vscode-ro` (файл `presets.json`); lazy-loading:
  мета-инструменты `tool_list`/`tool_schema`/`tool_invoke`.
- **Безопасность:** user 1000:1000, `cap_drop ALL`, `no-new-privileges`, лимиты 1 CPU/1G/256 pids;
  `read_only` выключен (1MCP пишет служебный каталог при старте), `/tmp` — tmpfs; docker.sock не монтируется;
  логи json-file 10m×3; egress-сеть не содержит других контейнеров (доменный allowlist — долг).
- **DSH:** профиль `cordis.patch.yml`, запись `mcp-1mcp` (`@deepseek-ai/dsh-mcp-client`, `serverName: oneup`,
  `transport: streamable-http`, `url: http://mcp-gateway:3050/mcp`). Проверено из контейнера DSH: initialize 200,
  `tools/list` = 3 мета-инструмента, `tool_list` видит context7 + sequential-thinking, `tool_invoke` 200/result.
- **Скрипты:** `ioainet-mcp-deploy.sh` (сборка образа, сеть, конфиги, стек, проверки, откат),
  `ioainet-mcp-maintenance.sh backup|restart|update-compose`, `ioainet-mcp-dsh-integrate.sh` (DSH+1MCP с бэкапом/откатом),
  `ioainet-mcp-token-refresh.sh` (ротация CLI-токена + пересоздание DSH + проверка MCP).
- **Обслуживание/долги:** токен живёт 7 суток — перед истечением запускать `ioainet-mcp-token-refresh.sh`
  (автозапуск на VPS не настроен); Yandex 360/Playwright/Serena ещё не подключены (нужны токены владельца/отдельные
  контейнеры); изменяющие инструменты — только после политики HITL; allowlist egress по доменам — позже.

## 9. Автообновление токенов и узкий токен VS Code (20.12.2026, 4.3+)

- **Автообновление на VPS:** systemd `ioainet-mcp-token-rotate.timer` (Mon,Thu 04:10 Europe/Moscow, Persistent=true) → `/usr/local/sbin/ioainet-mcp-token-rotate.sh` (в репо — `scripts/ioainet-mcp-token-rotate-host.sh`); юниты — `infra/mcp-proxy/systemd/`. Установка/прогон — `scripts/ioainet-43-host-setup.sh`. Токен Portainer — `/root/.ioainet-portainer-token` (600, root); статус — `/var/lib/ioainet/mcp-token-status.json`, лог — `/var/log/ioainet-mcp-token-rotate.log`, бэкапы — `/opt/backups/mcp-token-*` (700/600).
- **Как работает:** 1MCP 0.41.0 (file credential store) при внешней записи сессии меняет epoch, поэтому `mcp-proxy` на ~10–25с останавливается; временный контейнер через `OAuthStorageService` создаёт две сессии (DSH — все теги из `mcp.json`; VS Code — scopes `tag:docs`, `tag:thinking` по preset `vscode-ro`), прокси запускается, Portainer PUT обновляет env `MCP_PROXY_TOKEN` стека `dsh`, DSH пересоздаётся и проверяется `initialize`; узкий токен проверяется preset'ами (`vscode-ro` → 200, `dsh` → 403), сохраняется в `/opt/stacks/mcp-proxy/secrets/vscode-ro-token` (600, ioainet:ioainet); старые cli-сессии удаляются (best-effort); при ошибке — откат stack env + сессий из бэкапа и рестарт.
- **Проверено 20.12.2026:** `Result=success`, `minted dsh_scopes=5 vscode_scopes=tag:docs,tag:thinking`, `dsh_mcp_initialize=ok status=200`, `vscode_preset_status=200`, `dsh_preset_with_narrow_token_status=403`, `old_cli_sessions_removed=9`; DSH MCP initialize после меток autoheal/пересозданий — 200.
- **Риски/альтернатива (T3, второе мнение):** используется внутренний API хранилища 1MCP (не публичный OAuth consent); при обновлении 1MCP перепроверить. Более «чистый» путь — включить admin-консоль и выдать scoped-токен через OAuth consent владельца (остаётся альтернативой/долгом). На время ротации mcp-proxy недоступен; токен DSH живёт 7 суток, ротация 2 раза в неделю; бэкапы содержат сессии (только root 700/600).
- **VS Code:** URL `http://mcp-gateway:3050/mcp?preset=vscode-ro` (code-server в `ioainet_proxy_net`), заголовок `Authorization: Bearer` из `vscode-ro-token`; расширения Kilo Code/Continue пока не устанавливались (только после аудита по реестру). Ручной `scripts/ioainet-mcp-token-refresh.sh` оставлен для внеплановой ротации.

## 10. Yandex 360 и Perplexity (20.12.2026, 4.4)

- **Yandex 360:** в `mcp.json` добавлены 5 remote HTTP серверов (`yandex_disk`, `yandex_calendar`, `yandex_mail`, `yandex_telemost`, `yandex_admin`) на `https://mcp.360.yandex.net/v1/<service>/mcp` с заголовком `Authorization: OAuth ${YANDEX_*_TOKEN}` (значения — в env стека Portainer `mcp-proxy`, 5 переменных; в git только `${VAR}`). Теги: `ro`, `yandex`, `yandex-<service>`, `dsh`; в `presets.json` — отдельные пресеты `yandex-*`; пресет `vscode-ro` и узкий токен Yandex не видят (проверено). Admin-сервер включён в DSH-пресет; токен без прав администратора организации (по старому отчёту). Токены взяты из старого шлюза offlinenet-хоста (SSH `agent@82.23.177.216:2222`, root-only конфиг; значения не печатались/не коммитились).
- **Perplexity (перенос с ноутбука):** на VPS пользователь `pplx-bridge` (shell-less, без пароля), `authorized_keys`: `restrict,port-forwarding,permitlisten="172.21.0.1:8410"` (ключ устройства `ioainet_tunnel_win_ed25519`); sshd drop-in `99-ioainet.conf`: `AllowUsers ioainet pplx-bridge`, `GatewayPorts clientspecified`; ufw: `172.21.0.0/16 → 172.21.0.1:8410/tcp`. Ноутбук запускает `pwm serve-mcp` локально (127.0.0.1:8000) и reverse SSH на VPS (`-R 172.21.0.1:8410:127.0.0.1:8000`, задача Windows `ioainet-pplx-bridge`, скрипт `infra/mcp-proxy/pplx-bridge.ps1`, ключ `ioainet_tunnel_win_ed25519.txt`). 20.12 ~19:50 MSK по требованию владельца возвращён старый туннель для old offlinenet: задача `dsh-laptop-bridge` снова Enabled и работает через `C:\Users\vdove\ioainet\tunnel-offlinenet.bat` (вызывает `bridge.bat -All`, reverse 172.20.0.1:8410/8411 на бывший хост); вторая задача `ioainet-pplx-bridge` переведена на `C:\Users\vdove\ioainet\tunnel-ioainet.bat` (вызывает `pplx-bridge.ps1 -All`); обе AtLogOn (vdove, Highest, MultipleInstances IgnoreNew), bat-файлы лежат в `C:\Users\vdove\ioainet\`. Оба проекта теперь зависят от включённого ноутбука.
- **Relay:** сервис `perplexity-relay` в стеке `mcp-proxy` (`infra/mcp-proxy/perplexity-relay.mjs`, тот же pinned-образ, read_only, cap_drop ALL, user 1000, без портов наружу) слушает 8410 внутри сетей `ioainet_proxy_net` + `ioainet_mcp_egress_net`; отдаёт 4 стабильных инструмента (`sensor_usage/ask/tools/call`), initialize/tools/list отвечают локально (при выключенном ноутбуке 1MCP остаётся healthy), `tools/call` → `http://172.21.0.1:8410/mcp` с таймаутом 180с; 1MCP видит его как сервер `perplexity` (теги `ro,perplexity,dsh`). Ошибка relay при недоступном туннеле — понятный JSON-RPC error. Замеры 20.12 ~19:50 MSK (из mcp-proxy): upstream pwm `tools/list` = **34 инструмента / 27 482 байта JSON**; relay = **4 инструмента / 1 383 байта** (≈20× меньше); клиент 1MCP в lazy-режиме видит только 3 мета-инструмента (`tool_list/tool_schema/tool_invoke`), схемы 34/4 грузятся по запросу. Через relay `sensor_usage` проходит (200; квота Pro 200/Deep Research 20).
- **Скрипты:** `scripts/ioainet-44-mcp-migrate.sh` (бэкап → env/конфиг/relay → PUT стека → rotate → проверки → откат), `scripts/ioainet-44-perplexity-tunnel.sh` (пользователь/sshd/ufw с бэкапом и откатом); `scripts/ioainet-mcp-maintenance.sh` сохраняет env стека при update-compose. Бэкапы: `/opt/backups/44-mcp-20261220T160555Z`, `/opt/backups/44-perplexity-20261220T155435Z`, `/opt/backups/mcp-token-20261220T160623Z`.
- **Проверено (20.12.2026 ~20:00 MSK):** DSH-токен видит `yandex_disk/calendar/mail/telemost/admin` и `perplexity`; оба пути Perplexity работают: old gateway `laptop/sensor_usage` 200 и новый relay `sensor_usage` 200 (Pro 200, Deep Research 20); relay 4 инструмента против 34 upstream; узкий vscode-токен Yandex/Perplexity не видит; новый туннель слушает только 172.21.0.1:8410, старый туннель 172.20.0.1:8410/8411 снова слушается для old offlinenet; verify-core/infra/dsh OK, 16 контейнеров (15 healthy, beszel-agent running).
- **Почему vscode-ro не видит Yandex/Perplexity:** preset `vscode-ro` и узкий токен имеют scopes `tag:docs,tag:thinking`; Yandex-серверы размечены `ro,yandex,yandex-<svc>,dsh`, Perplexity — `ro,perplexity,dsh`, поэтому узкий токен их не получает (и не должен: mail/disk/admin — запись/бизнес-данные, Perplexity расходует квоту и зависит от ноутбука). При необходимости — отдельный пресет/тег и отдельный токен через ротацию, не all-scope.
- **Кому доступен Perplexity в новом проекте (20.12.2026 ~21:20 MSK):** сервер `perplexity` (теги `ro,perplexity,dsh`) виден DSH-токену/пресету `dsh` и любому MCP-клиенту с этими тегами; узкий vscode-ro (`tag:docs,tag:thinking`) — нет; остальные сервисы проекта (portal, Kuma, Dozzle, Beszel, code-server с узким токеном) в MCP не ходят и Perplexity не получают. Чтобы дать доступ ещё какому-то сервису — отдельный пресет/тег и отдельный токен (ротация), это политика/HITL; «всем сервисам сразу» не выдавать (квота/утечка/зависимость от ноутбука).
- **Bat-файлы туннелей (20.12 ~21:20 MSK):** канонические версии добавлены в репо `infra/laptop-tunnels/tunnel-offlinenet.bat` и `tunnel-ioainet.bat`, копии лежат на OneDrive Desktop (`C:\Users\vdove\OneDrive\Desktop\`); рабочие копии задач — `C:\Users\vdove\ioainet\`; задачи AtLogOn прежние. Ссылки на скачивание — raw GitHub (репо приватное, открывать под своей учёткой) и файлы на Desktop.
- **Ограничение Perplexity (20.12.2026 22:00 MSK, владелец):** зависимость от ноутбука не убрать — Perplexity требует частный IP; массовые IP блокируются. Оба проекта спрашивают только через ноутбук; это архитектурное ограничение. **VS Code:** владелец хочет все инструменты + Perplexity; по второму мнению (`docs/sessions/2026-12-20-second-opinion-vscode-all-tools.md`) не давать Tier X/all-scope; staged: VS Code Tier R + Perplexity с лимитами, Tier W предложения с HITL, Tier X только DSH; отдельный токен/аудит/egress.
- **Остаточные риски/долги:** токены Yandex в env контейнера видны root через `docker inspect` (как и DSH-токен); egress-allowlist по доменам — долг; Perplexity зависит от включённого ноутбука владельца (relay отвечает локально, вызовы — ошибка с таймаутом), old-проект — ещё и от старого хоста (туннель возвращён), новый — от VPS+ноутбука; prompt injection из почты/файлов — не давать изменяющие инструменты без HITL/подтверждения; admin Яндекса — только DSH-пресет; еgress-сеть теперь содержит и relay (только внутренние сети, наружу портов нет).

## 11. 4.5 (20.12.2026 23:25 MSK): egress-allowlist, DNS-форвардер, HITL для mutating MCP

**Egress-allowlist.** `mcp-proxy` больше НЕ в `ioainet_mcp_egress_net` (нет прямого интернета: сети `ioainet_proxy_net` + internal `ioainet_mcp_egress_ctl_net` 172.22.0.0/24). Единственный внешний выход — `egress-proxy` (`infra/mcp-proxy/egress-proxy.mjs`, CONNECT-only, allowlist точных имён `mcp.360.yandex.net`, `mcp.context7.com`, порт 443; запрет IP-литералов/странных форм; резолв в прокси + отклонение loopback/RFC1918/link-local/ULA/CGNAT; dial по резолвленному IP; cap 64 соединения; `/health`; лог allow/deny без секретов; static IP 172.22.0.11 в ctl-сети). `mcp-proxy` env: `NODE_USE_ENV_PROXY=1`, `HTTPS_PROXY=http://egress-proxy:3128`, `HTTP_PROXY=...`, `NO_PROXY=perplexity-relay,mcp-gateway,hitl-gate,localhost,127.0.0.1` (Node 24.24: глобальный fetch и node:http/https уважают прокси; 1MCP использует свой fetch с `dns.lookup`+`lookup` — через прокси работает). **DNS-форвардер** `egress-dns` (172.22.0.10, ctl+egress сети; UDP/53 → 1.1.1.1/8.8.8.8): Docker embedded DNS на internal-сетях не резолвит внешние имена (проверено `EAI_AGAIN`), а 1MCP резолвит имена бэкендов до запроса; `dns: ["172.22.0.10"]` на mcp-proxy/hitl-gate; внутренние имена (perplexity-relay, mcp-gateway, hitl-gate) резолвит обычный Docker DNS. Проверено: прямой fetch из mcp-proxy без прокси → `ENETUNREACH`; CONNECT-матрица: context7/yandex 200; example.com, порт 80, `1.1.1.1`, `127.0.0.1`, `[::1]`, `localhost`, plain GET → 403; все 8 серверов (87 инструментов) видны, read-only вызовы (context7, sequential-thinking, perplexity, yandex_*) OK; лог прокси показывает allow на context7/yandex. Скрипты: `scripts/ioainet-egress-allowlist-setup.sh` (создаёт ctl-сеть с subnet, раскладывает `egress-proxy.mjs`/`egress-dns-proxy.mjs` в `/opt/stacks/mcp-proxy/egress/`, PUT стека, проверки, откат), `scripts/ioainet-egress-allowlist-test.sh` (8 серверов/read-only). Бэкап: `/opt/backups/45-egress-20261220T201325Z`. Второе мнение: `docs/sessions/2026-12-20-second-opinion-egress-allowlist.md`. Долги: DOCKER-USER/INPUT-обвязка для egress-proxy (только 443), egress-dns (только DNS), relay (только 172.21.0.1:8410); IPv6/rebinding-тесты; healthcheck прокси по разрешённому CONNECT.

**HITL для mutating MCP.** В `mcp.json` для 5 Yandex-серверов `disabledTools` = 35 изменяющих инструментов (admin create/update/delete/add/remove; calendar create/update/delete/move/add/remove/respond; disk create_folder/create_file/copy/move/update_public_permissions/delete/create_public_link; mail create_draft/update_draft/delete/add/remove/move; telemost create/update/update_cohosts/add/remove_cohosts). Прямой вызов через 1MCP → `not_found` (проверено). Добавлен сервер `hitl` (`http://hitl-gate:8420/mcp`, теги hitl,dsh; `NO_PROXY` включает hitl-gate) и контейнер `hitl-gate` (`infra/mcp-proxy/hitl-gate.mjs`; non-root 1000:1000, read_only, cap_drop ALL, no-new-privileges, лимиты; сети `ioainet_proxy_net` + ctl; `dns: 172.22.0.10`; токены Yandex из env стека — только гейту; egress через egress-proxy). Инструменты гейта: `hitl_request {server, tool, args}` — только статический mutating-allowlist из `infra/mcp-proxy/hitl-policy.json` (5 upstream URL + 35 инструментов), создаёт pending в `/opt/stacks/mcp-proxy/hitl/queue/<id>.json` (точные args, canonical JSON, `argsHash=sha256(server+tool+args+policyHash)`, `policyHash`, TTL 900с, requester=via-1MCP), НЕ исполняет; `hitl_status`, `hitl_cancel`, `hitl_list`. Человек одобряет вне MCP: на VPS `sudo /usr/local/sbin/ioainet-hitl.py list|show <id>|approve <id>|deny <id> "причина"` (репо `scripts/ioainet-hitl.py`; root; проверяет pending, policyHash, argsHash, TTL, отсутствие решения; пишет `decisions/<id>.json` в root-owned каталог, смонтированный в гейт read-only). Worker гейта (каждые 1.5с) исполняет ТОЛЬКО approve с совпавшим argsHash+policyHash один раз (pending→executing→done/failed; deny→denied без вызова; expired; hash_mismatch), вызывает upstream MCP (initialize → notifications/initialized → tools/call с OAuth-токеном гейта), результат в `results/<id>.json` (redaction значений токенов), аудит JSONL `audit/audit.log` (request/denied/executing/done/expired/hash_mismatch/policy_changed). Каталоги: queue/results/audit — 750 1000:1000, decisions — 755 root:root. E2E (`scripts/ioainet-hitl-test.sh`): deny → result=null; approve → исполнение (пустые args → upstream invalid_argument, status failed, результат записан; побочных действий нет); повторное одобрение → CLI rc=1; неразрешённый инструмент → ОТКАЗ; прямой mutating через 1MCP → not_found; подмена args в очереди → CLI отказ (pending до TTL, затем expired); аудит-события request/denied/executing/done. Установка: `scripts/ioainet-hitl-setup.sh` (бэкап stack+mcp.json+allowlist → файлы/каталоги/CLI → PUT стека → restart mcp-proxy для перечитывания mcp.json → проверки → e2e → откат). Бэкап: `/opt/backups/45-hitl-20261220T202412Z`. Второе мнение: `docs/sessions/2026-12-20-second-opinion-hitl.md`. Остаточные риски/долги: агент имеет sudo на VPS → разделение approver'а процедурное (нужен отдельный аккаунт без sudo); аудит не WORM; requester анонимен; общие OAuth-токены Yandex у гейта (нужны минимальные сервисные аккаунты); схемы upstream не закреплены; лимит pending; red-team prompt-injection; multi-step = заявка на шаг. `hitl-gate` добавлен в allowlist host-watchdog.

**VS Code шаг 1.** code-server выведен из `portainer_default` в `ioainet_code_net` (bridge, только NPM+code; egress для расширений/LLM сохранён), NPM добавлен в сеть; `infra/code/docker-compose.yml` и `infra/nginx/docker-compose.yml` обновлены; скрипт `scripts/ioainet-vscode-isolate-setup.sh` (идемпотентный, ждёт пересоздания по сетям, ретраит 409 при откате; бэкап `/opt/backups/45-vscode-isolate-20261220T202713Z`). Проверено: code→portainer:9443 → 000; npm→code healthz 200; code→интернет 405; снаружи 403; тоннель 302→auth; verify-core/infra/dsh OK. Осталось: короткоживущий токен/аудит, Tier R + Perplexity с лимитами, Tier W→HITL-очередь, расширение Kilo Code/Continue после аудита, DSH-очередь/карантин памяти/red-team.
