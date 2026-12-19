# Карта инфраструктуры offlinenet.io — снимок на 19.12.2026

Источники фактов (приоритет — живой контур):
- живой сервер `stratum` (SSH read-only): `docker ps/inspect`, `npm` SQLite, `ss -ltn`, `ufw`, `systemctl`, `/opt/stacks`;
- репозиторий `vdovets/Stratum` (`/workspace`): `infra/`, `scripts/`, `docs/` (в т.ч. `docs/reports/2026-12-18-stack-inventory.md`, `docs/admin-scripts.md`, `docs/portal/registry.json`);
- сырой снимок: [snapshots/offlinenet-2026-12-19.md](snapshots/offlinenet-2026-12-19.md).

Где документ расходится с живым — см. §8. Секретов и значений env здесь нет.

---

## 0. Сводка

| Параметр | Живой offlinenet.io (19.12.2026) |
|---|---|
| Провайдер / хост | Hostkey (Германия), hostname `stratum`, KVM (oVirt) |
| IP | `82.23.177.216` |
| Железо | 6 vCPU / 12 GB RAM (11 Gi доступно) / диск 151G, занято 69G (48%) |
| ОС | Ubuntu 26.04.1 LTS, ядро `7.0.0-48-generic`, TZ Europe/Berlin |
| Docker | 43 работающих контейнера, 23 compose-проекта (группы), 8 сетей, 19 томов (включая анонимные) |
| Вход | Nginx Proxy Manager (NPM): 80/443, маршруты по домену, Let's Encrypt |
| SSH | порт 2222, пользователь `agent`, только ключ, sudo без пароля |
| Портал владельца | `core.offlinenet.io` (Access List `Stratum_admin`), 69 страниц |
| Агент | DSH web `agents.offlinenet.io` + Telegram-мост `tgbridge` (тонкий клиент) |
| Мониторинг | Uptime Kuma (+push), Beszel, Dozzle, портал `/admin.html` и `/dispatcher.html` |
| Бэкапы | restic ежедневно + офсайт на Яндекс Диск + restore-drill ежемесячно |
| Автоматика | 52 systemd-таймера (бэкапы, патчи, тривви, сбор метрик, отчёты, алерты) |

Блок-схема: [architecture.svg](architecture.svg), Mermaid-версия: [architecture.md](architecture.md).

---

## 1. Сервер и правила админ-части

### 1.1 Железо, ОС, базовая настройка

| Что | Значение (живое) |
|---|---|
| Hostname | `stratum` |
| ОС / ядро | Ubuntu 26.04.1 LTS / Linux 7.0.0-48-generic |
| CPU / RAM / диск | 6 vCPU / 11Gi (5.1Gi занято) / 151G (69G занято) |
| Swap | 4G раздел `/dev/dm-0` + 4G `/swapfile` (1.4G занято) |
| TCP / swap | `tcp_congestion_control=bbr`, `vm.swappiness=10` |
| Документация о железе | `docs/architecture-map.md` (03.12) — 6 vCPU / 12 ГБ / 160 ГБ; живое — 151G на `/` |

Docker daemon (`/etc/docker/daemon.json`):
```json
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true,
  "default-address-pools": [ { "base": "172.20.0.0/16", "size": 24 } ]
}
```
То есть контейнеры получают адреса из `172.20.0.0/16`, основная сеть
`proxy_net` = `172.20.0.0/24`, шлюз `172.20.0.1`.

### 1.2 Доступы

| Кто/куда | Как |
|---|---|
| Владелец → сервер | `ssh -p 2222 -i ~/.ssh/id_ed25519_hostkey_de agent@82.23.177.216` |
| Агент (контейнер `dsh`) → сервер | ключ `/run/secrets/ssh/id_ed25519_stratum` (на хосте `/opt/stacks/dsh/secrets/ssh/`), тот же пользователь `agent`, sudo без пароля |
| Сервер → GitHub | deploy key `id_ed25519_github` (`/opt/stacks/dsh/secrets/ssh/`), публичный ключ в `ops/ssh/id_ed25519_github.pub` |
| Агент → Portainer | API-токен в `/opt/stacks/dsh/secrets/portainer-token`, смонтирован в `dsh` как `/run/secrets/portainer-token:ro` |
| Агент → NPM | API через контейнер `npm` (скрипты `npm-*`) |
| Панели | NPM `nginx.offlinenet.io` (2FA включена), Portainer через портал/SSH-туннель (публичный маршрут выключен 18.12), Kuma `status.offlinenet.io`, Beszel `beszel.offlinenet.io`, Dozzle `logs.offlinenet.io` (ACL) |
| 2FA внешних сервисов | Hostkey (SMS), reg.ru (Google Authenticator), NPM (включена 13.12) |

Ключевое правило: пароли и ключи не ходят через чат и git; секреты живут в файлах
на хосте (`/opt/stacks/*/secrets/`, режим 600) и в менеджере паролей владельца;
API-ответы с секретами маскируются (`scripts/lib/secret-mask.mjs`).

### 1.3 Сеть, файрвол, слушающие порты

UFW активен: входящие по умолчанию запрещены; открыты 2222/tcp, 80/tcp, 443/tcp (v4+v6).
Дополнительно разрешены только из `172.20.0.0/16` порты на `172.20.0.1`: 8099 (BTC-дашборд), 8410/8411 (мост ноутбука), 11434 (Ollama).
`fail2ban` активен, `auditd` — правила на passwd/shadow/group/sudoers/sshd (6 правил), `unattended-upgrades` включён.

Фактические слушающие порты (живое, `ss -ltn`):

| Адрес:порт | Кто | Комментарий |
|---|---|---|
| `0.0.0.0:80`, `0.0.0.0:443` (+v6) | NPM (Docker publish) | единственный внешний HTTP(S)-вход |
| `0.0.0.0:2222` (+v6) | sshd | только ключ (`PermitRootLogin prohibit-password`, `PasswordAuthentication no`) |
| `0.0.0.0:8443` (+v6) | `x-ui` (3x-ui) | публичный порт Xray/панель по REALITY; **Docker publish обходит ufw — учитывать!** |
| `127.0.0.1:2053` | `x-ui` панель | только loopback |
| `127.0.0.1:3389` | xrdp | только loopback, наружу закрыт |
| `172.20.0.1:11434` | Ollama | публикация только на docker-bridge, из интернета недоступна |
| `172.20.0.1:8099` | btc-dashboard | только из docker-сети (правило ufw) |
| `172.20.0.1:8410`, `:8411` | мост ноутбука (`dsh-laptop-proxy-1`) | только из docker-сети |

SSH-конфиг: основной файл разрешает пароли/root, но применимый override
`/etc/ssh/sshd_config.d/20-stratum.conf` задаёт `Port 2222`, `PasswordAuthentication no`,
`PubkeyAuthentication yes`, `PermitRootLogin prohibit-password`. Проверять `sshd -T`,
а не только основной файл.

### 1.4 Автоматика хоста (systemd)

52 таймера (живое `systemctl list-timers`). По назначению:

| Группа | Таймеры (примеры) | Что делают |
|---|---|---|
| Бэкапы | `stratum-backup` (03:30), `backup-freshness` (ежечасно), `backup-drift` (05:22), `plane-db-dump` (03:00), `plane-minio-mirror` (03:05), `btc-db-dump` (03:10), `restore-drill` (15-е 04:30) | restic, офсайт, свежесть/дрейф, дампы БД, учебное восстановление |
| Безопасность/патчи | `trivy-scan` (вс 05:00), `stratum-host-patches` (1-е вс 04:30), `audit` (09:04), `audit-snapshot` (1-е число), `stratum-token-rotation` (04:21), `dmarc` (сб 08:00), `stratum-antivirus-reminder` (09:03) | сканы, обновления с бэкапом/откатом, аудит и снимки |
| Наблюдение | `stratum-dispatcher-collect` (каждые 60 с), `stratum-dispatcher-alert` (каждые ~2 мин), `stratum-dispatcher-digest` (03:00), `host-pulse`, `log-watch`, `portal-pulse` | сбор метрик хоста/контейнеров/PSI/swap, алерты и дайджесты, пульс портала |
| Поддержка портала | `registry`, `tasks-status`, `plane-engine`, `plane-reconcile`, `analytics-refresh`, `memory-search`, `memory-freshness`, `first-runs-remind`, `github-cycle`, `pr-behind`, `journal-*`, `debt-sweep`, `circle`, `savings-weekly`, `agents-diet` | реестры, генерация/обновление страниц, отчёты, порядок в репозитории |
| Прочее | `motd-news`, `apt-daily*`, `geoip-update` (1-е число), `e2scrub_all`, `fstrim`, `systemd-tmpfiles-clean` | стандартное обслуживание ОС |

Юниты/скрипты регламента лежат в `infra/reglament/` (44 файла) и `infra/backup/` (19 файлов);
список операций с проверкой и откатом — `docs/admin-scripts.md`.

### 1.5 Правила (что считается «правилами сервера»)

Формальный реестр — `docs/rules/registry.json` (30 правил R-01…R-30), карта — страница
портала `/rules.html` (генерируется `scripts/rules-map.mjs`). Смысловые блоки:

| Блок | Правила |
|---|---|
| Git/CI | R-01…R-10 (public, main защищён, ruleset, squash, 8 проверок, тег релиза), R-11…R-13 (версии/T-ID), R-16 (мёртвые ссылки), R-18…R-21 (gh-политика, отставшие PR), R-24 (релиз = тег) |
| Параллельные сессии | R-14, R-15, R-20, R-22 (сборка из worktree чистой main, префлайт) |
| Спираль/стражи | R-23 (закрытие сессии тремя стражами) |
| Безопасность | R-29 (маскировать ответы API с секретами); правило «секреты не в чат/git»; `check-secrets.sh` перед коммитом |
| Подход к работе | R-25 (норма), R-26/R-27 (сначала софт; ИИ — для суждения; строка «Без ИИ»), R-28 (экспертный шлюз хотелок T1/T2/T3: факты скриптами → интернет → второе мнение → решение с рисками/откатом) |
| Инфраструктура | R-30 / `docs/stacks-policy.md`: каждая строка compose объяснена; репо ↔ Portainer; правка блока сервиса сверяется; бэкап+`rollback.sh` до изменения; секреты не литералами |

Административные практики (из `AGENTS.md`, `docs/admin-scripts.md`, `docs/security.md`):

1. **Админ-операции — только скриптами/командами, без ИИ** (0 токенов). Нет скрипта — сначала пишем скрипт (PR), потом запускаем.
2. **Схема защитной операции:** бэкап → применение → проверка → откат при сбое; журнал — `var/ops-journal.log`; обёртка `scripts/op-guard.sh --name <имя> --backup … --run … --verify … --rollback …`.
3. **Каждое изменение — через PR** с прогоном `scripts/pr-ready.mjs` / `one-gate.mjs` (линки, секреты, `portal-sync`, тесты) и записью в `docs/history/`, при необходимости — в журнал выкладок.
4. **Секреты:** только файлы 600 на хосте или Portainer env; не печатать env/файлы; ротация окном (два ключа); старый секрет отзывается только после проверки нового; 2FA на панелях и регистраторах.
5. **Экспертный шлюз (R-28):** прод/сеть/порты/DNS/секреты/данные/удаление/миграция/бэкап/архитектура — T3 (факты + интернет + второе мнение Perplexity + единое решение с «почему не очень», рисками, альтернативами, откатом, стоимостью). Решение владельца — с записью.
6. **Наблюдаемость изменения:** после применения — `docker ps`, health/curl, логи, для DSH — вход; откат по таймеру при провале проверки.
7. **Один источник истины по стекам** — Portainer stack file на сервере; в репозитории — рабочая копия `infra/<стек>/docker-compose.yml`; расхождение ловит `node scripts/compose-drift.mjs --check`.
8. **Литеральные секреты в compose запрещены** — `compose-secrets-scan.mjs --check`; секреты — через Portainer Env/env-файлы, монтируемые файлами `:ro`.
9. **Выкладка/рестарт DSH** — через безопасные скрипты (`dsh-restart-guard.mjs`, `dsh-spiral-restart.sh`) с проверкой/авто-откатом; пересоздание контейнера меняет IP — учитывать.
10. **Токен-экономия:** детерминированную часть делают скрипты и таймеры; ИИ — только анализ; длинные промты — файлом.

---

## 2. Стеки контейнеров (живое: 43 контейнера, 23 группы)

По данным `docker ps/inspect` на 19.12.2026 (сверено с `docs/reports/2026-12-18-stack-inventory.md`).
Сети: `proxy_net` (все публичные), `plane_default`, `plane-hook` (подключён и к `proxy_net`),
`btc_btc_internal`, `x-ui_xui_net`, `ollama_default`, `beszel` использует `host` для агента.

| Группа (compose) | Контейнеры и образы | Назначение | Данные/тома | Сеть/вход |
|---|---|---|---|---|
| `infra` | `npm` — `jc21/nginx-proxy-manager:2.17.1`; `autoheal` — `willfarrell/autoheal:1.2.0` | вход, TLS/Let's Encrypt, маршруты, Access List, авто-рестарт unhealthy с меткой `autoheal=true` | `/opt/stacks/infra/npm/{data,letsencrypt}` | 80/443 публично; autoheal с `docker.sock` |
| `monitor` | `kuma` — `louislam/uptime-kuma:2.5.12`; `dozzle` — `amir20/dozzle:v8.14.12` | мониторинг/алерты; просмотр логов | `/opt/stacks/monitor/kuma`; dozzle с `docker.sock:ro` | proxy_net; `status.offlinenet.io`, `logs.offlinenet.io` (ACL) |
| `beszel` | `beszel` — `henrygd/beszel:0.21.2`; `beszel-agent` — `henrygd/beszel-agent:0.21.2` | ресурсы хоста (CPU/RAM/диск/сеть) | `/opt/stacks/beszel/{data,agent_data}` | beszel в proxy_net, агент в host + `docker.sock` |
| `portal` | `portal` — `nginx:1.27-alpine` | статический портал владельца (69 страниц + live JSON) | `/opt/stacks/portal/html`, `nginx.conf` | proxy_net; `core.offlinenet.io` (ACL), `docs.stratum.is` |
| `dsh` | `dsh` — `stratum/dsh:0.2.2-rc.5-pwm3`; `dsh-laptop-proxy-1` — `node:22-alpine`; `memory-index` — `stratum/dsh:…pwm3`; `spiral-gateway` — `stratum/dsh:…pwm3` | агентская среда DSH (web), мост ноутбука (SOCKS/XRDP-туннели), ночной индекс памяти, шлюз Spiral | `/srv/stratum/volume→/workspace`; `/opt/stacks/dsh/home→/root/.dsh`; `/opt/stacks/dsh/secrets→/run/secrets:ro`; `pwm-config`; `laptop-proxy/index.mjs`; `spiral-gateway.config.json`, `plane.env` | proxy_net; `agents.offlinenet.io`; порты 8410/8411 опубликованы только на `172.20.0.1` (хост), не в интернет |
| `tgbridge` | `tgbridge` — `stratum/dsh:0.2.2-rc.5-pwm` | Telegram-мост (тонкий клиент к DSH): HTTP `/api`, WS `/api/remote.mux`, `/health` :8098, `/tags`, `/notify`, `/inventory/*` | `tgbridge/{app,data}`; секреты `tgbridge/secrets`; workspace и `dsh/home` смонтированы | proxy_net; наружу — через Telegram (исходящий long-poll/вебхук — внутри моста) |
| `tgbridge` | `tgbridge` — `stratum/dsh:0.2.2-rc.5-pwm` | Telegram-мост (тонкий клиент к DSH): HTTP `/api`, WS `/api/remote.mux`, `/health` :8098, `/tags`, `/notify`, `/inventory/*` | `tgbridge/{app,data}`; секреты `tgbridge/secrets`; workspace и `dsh/home` смонтированы | proxy_net; наружу — исходящее соединение к Telegram API; порт 8098 не публикуется |
| `stt` | `stt` — `onerahmet/openai-whisper-asr-webservice` (digest `fd36d1c44e45…`, faster-whisper small) | распознавание голоса (голосовые в боте) | `/opt/stacks/stt/cache` (исключается из restic) | proxy_net, `http://stt:9000/asr` |
| `search` | `search` — `searxng/searxng` (digest `7d1e975e820c…`) | свой метапоиск, JSON-API | `/opt/stacks/search/config`, том `search_cache` | proxy_net; `searxng.offlinenet.io` (ACL) |
| `search-mcp` | `search-mcp` — `node:22-alpine` | MCP-инструмент поиска и история запросов для агента | `/srv/stratum/volume/infra/search-mcp→/app`, `/opt/stacks/search-mcp/data` | proxy_net; `http://search-mcp:8080/mcp`; `/history` через NPM → `searxng.offlinenet.io/history` |
| `stratum-mcp` | `stratum-mcp` — `node:24-alpine` (healthy) | MCP-мост к данным проекта (2 инструмента) | `infra/stratum-mcp→/app`, `/opt/stacks/stratum-mcp/data`, `secrets/tokens.json` | proxy_net; `mcp.offlinenet.io`, `api.stratum.is` |
| `plane` | `plane-web-1` (`makeplane/plane-frontend:stable`), `plane-admin-1` (plane-admin), `plane-space-1` (plane-space), `plane-live-1` (plane-live), `plane-api-1`/`plane-worker-1`/`plane-beat-worker-1`/`plane-migrator-1` (plane-backend), `plane-proxy-1` (plane-proxy), `plane-plane-db-1` (`postgres:15.7-alpine`), `plane-plane-redis-1` (`valkey/valkey:7.2.11-alpine`), `plane-plane-mq-1` (`rabbitmq:3.13.6-management-alpine`), `plane-plane-minio-1` (`pgsty/silo:RELEASE.2026-09-16…`) | система задач/планирования Plane CE (13 контейнеров) | тома `plane_pgdata`, `plane_redisdata`, `plane_rabbitmq_data`, `plane_uploads`, `plane_logs_*`, `plane_proxy_config/data`, анонимный том данных MinIO | `plane_default`; `plane-proxy` также в proxy_net; `plane.offlinenet.io` |
| `plane-hook` | `plane-hook` — `node:22-alpine` (healthy) | приём событий Plane (вебхуки/интеграция с агентом) | `plane-hook/{app,secrets}` + `tgbridge.env` | `plane_default` + `proxy_net`; внутренний вызов, наружу не публикуется |
| `ingress` | `ingress` — `node:22-alpine` | единая публичная дверь внешних событий: HMAC по сырому телу, ключи по источникам, дедуп, лимит 256 КБ, rate limit, карантин в `inbox/events/` | `infra/ingress→/app`, `/srv/stratum/volume→/workspace`, `inbox/ingress-keys→/run/secrets/ingress-keys:ro` | proxy_net; `hooks.offlinenet.io` (v1 `/v1/events`), наружу 8099 не публикуется |
| `counter` | `counter` — `python:3.13-slim` | счётчик посещений журнала + GeoIP (публичная статистика) | `/opt/stacks/counter/{app,data}`, `secrets/counter-salt` | proxy_net; `counter.offlinenet.io` (публичный) |
| `btc` | `btc-dashboard` — `stratum/btc-dashboard:0.2.1`; `btc-collector` — `stratum/btc-collector:0.1.2`; `btc-db` — `timescale/timescaledb:2.31.2-pg17` | крипто-дашборд и сбор рыночных данных | `/opt/stacks/btc/{pgdata,data,secrets/db_password,backup}`; сеть `btc_btc_internal` (db+collector), дашборд+коллектор также в proxy_net | `btc.offlinenet.io` (ACL) → `btc-dashboard:8099`; БД наружу не смотрит |
| `code` | `code` — `codercom/code-server:4.146.0` | VS Code Server | `/opt/stacks/code/{projects,data}` | proxy_net; `code.offlinenet.io` — **выключен в NPM 18.12** (0) |
| `school` | `school` — `nginx:1.27-alpine` | статический сайт школы (ai-school) | `/opt/stacks/school/{html,nginx.conf}` | proxy_net; `ai-school.offlinenet.io` (ACL) |
| `spiral-site` | `spiral-site` — `nginx:1.27-alpine` | витрина Spiral Stratum | `/opt/stacks/spiral-site/html` | proxy_net; `spiral.stratum.is` |
| `stub` | `stub` — `nginx:1.27-alpine` | заглушки доменов (stratum.is и др.) | `/opt/stacks/stub/html` | proxy_net; stratum.is, stratumuniverse.com, stratumworld.com, one/ai.stratum.is |
| `ollama` | `ollama` — `ollama/ollama:latest` | локальный LLM | том `ollama_ollama-models` | `ollama_default`; опубликован только `172.20.0.1:11434` (не интернет) |
| `x-ui` | `x-ui` — `ghcr.io/mhsanaei/3x-ui:v3.12.0` | резервный VPN (Xray/REALITY), панель 3x-ui | `/opt/stacks/x-ui/db` | `x-ui_xui_net`; `0.0.0.0:8443` публично (inbound REALITY), панель `127.0.0.1:2053` |
| `(без compose)` | `portainer` — `portainer/portainer-ce:2.45.5` | управление стеками/контейнерами | том `portainer_data`; `docker.sock` | proxy_net; публичный маршрут `infra.offlinenet.io` выключен 18.12; доступ через портал/туннель |

Тома Docker (живое): `portainer_data`, `ollama_ollama-models`, `search_cache`,
`plane_pgdata`, `plane_redisdata`, `plane_rabbitmq_data`, `plane_uploads`,
`plane_logs_api`, `plane_logs_beat-worker`, `plane_logs_migrator`, `plane_logs_worker`,
`plane_proxy_config`, `plane_proxy_data` + анонимные тома (данные MinIO и т.п.).

Кастомные образы — локальные, не из публичного реестра: `stratum/dsh`, `stratum/btc-dashboard`,
`stratum/btc-collector`. Их Dockerfile есть в репозитории:
`infra/dsh/Dockerfile`, `projects/crypto/btc-collector/Dockerfile`,
`projects/crypto/btc-dashboard/Dockerfile`. Для нового сервера их нужно собрать/положить
в реестр — это один из главных пробелов клонирования (см. recommendations).

Размеры `/opt/stacks` (живое): `dsh` 1.7G, `counter` 848M, `stt` 464M, `btc` 311M,
`infra` 164M, `monitor` 43M, `plane` 35M, `tgbridge` 28M, `tgbridge-test` 24M,
`portal` 24M, остальные < 8M.

---

## 3. Вход и DNS

### 3.1 Nginx Proxy Manager (живые proxy_host, 19.12.2026)

Все домены `*.offlinenet.io` → A `82.23.177.216` (reg.ru, ns1/ns2.hosting.reg.ru).
Сертификаты — Let's Encrypt (учётные записи/файлы в `/opt/stacks/infra/npm/letsencrypt`).
Access List `Stratum_admin` (id=1) — единственный список (Basic Auth), используется
на `core`, `logs`, `searxng`, `btc`, `ai-school`.

| ID | Домен(ы) | Куда (схема://имя:порт) | Сертификат | ACL | Вкл | Внешний ответ 19.12 |
|---|---|---|---|---|---|---|
| 1 | nginx.offlinenet.io | http://npm:81 | npm-1 | — | да | 200 (логин NPM, 2FA) |
| 3 | status.offlinenet.io | http://kuma:3001 | npm-3 | — | да | 302 → /dashboard |
| 4 | core.offlinenet.io | http://portal:80 | npm-4 | 1 | да | 401 (ACL) |
| 6 | agents.offlinenet.io | http://dsh:3080 | npm-6 | — | да | 401 (вход DSH) |
| 7 | beszel.offlinenet.io | http://beszel:8090 | npm-8 | — | да | 200 |
| 8 | logs.offlinenet.io | http://dozzle:8080 | npm-9 | 1 | да | 401 (ACL) |
| 12 | searxng.offlinenet.io | http://search:8080 | npm-12 | 1 | да | 401 (ACL) |
| 13 | btc.offlinenet.io | http://btc-dashboard:8099 | npm-13 | 1 | да | 401 (ACL) |
| 14 | counter.offlinenet.io | http://counter:8080 | npm-14 | — | да | 200 (публичный) |
| 15 | mcp.offlinenet.io | http://stratum-mcp:8090 | npm-17 | — | да | 404 (без токена) |
| 17 | plane.offlinenet.io | http://plane-proxy-1:80 | npm-18 | — | да | 200 |
| 23 | hooks.offlinenet.io | http://ingress:8099 | npm-22 | — | да | 404 (ожидает /v1/events + ключ) |
| 24 | ai-school.offlinenet.io | http://school:80 | npm-23 | 1 | да | 401 (ACL) |
| 2 | infra.offlinenet.io | https://portainer:9443 | npm-2 | — | **нет** | TLS unrecognized name (выключен 18.12) |
| 5 | code.offlinenet.io | http://code:8080 | npm-5 | — | **нет** | TLS unrecognized name (выключен 18.12) |
| 9 | stratum.is, www.stratum.is | http://stub:80 | npm-10 | — | да | 200 |
| 10 | stratumuniverse.com, www | http://stub:80 | npm-15 | — | да | — |
| 11 | stratumworld.com, www | http://stub:80 | npm-16 | — | да | — |
| 18/19/20 | one / docs / ai .stratum.is | stub:80 / portal:80 / stub:80 | npm-19 | — | да | docs → портал |
| 21 | api.stratum.is | http://stratum-mcp:8090 | npm-19 | — | да | 404 (без токена) |
| 22 | spiral.stratum.is | http://spiral-site:80 | npm-20 | — | да | 200 |

Примечания:
- NPM слушает 80/443; upstream-контейнеры доступны по DNS-именам в `proxy_net` (адрес контейнеров может меняться — в NPM включён upstream keepalive/DNS-скрипт `npm-upstream-keepalive.sh`).
- `tasks.offlinenet.io` в живой БД отсутствует (был удалён); в старых картах может встречаться.
- Админки Portainer и code-server закрыты внешне 18.12 (`npm-admin-exposure.sh`); заходить через SSH-туннель/VPN.
- `status.offlinenet.io` — Kuma с публичной статус-страницей; `hooks/` и `mcp/` — API по ключам, без cookie.

### 3.2 DNS (сверка 03.12.2026 + живое)

| Зона | Регистратор / NS | Что |
|---|---|---|
| `offlinenet.io` | reg.ru, `ns1.hosting.reg.ru` / `ns2.hosting.reg.ru` | корень, `www`, `mail/smtp/pop/www.mail/ftp` → 31.31.196.78 (шаред-хостинг reg.ru); MX `mx1/mx2.hosting.reg.ru`; SPF `v=spf1 ip4:31.31.196.78 ip4:82.23.177.216 a mx include:_spf.hosting.reg.ru ~all`; DKIM `_domainkey` (2048); DMARC `v=DMARC1; p=none; aspf=r; sp=none` |
| `*.offlinenet.io` | reg.ru | 11 сервисных A + резервные имена (12: chat, desktop, grafana, n8n, memory, vpn, obsidian, backup, gate, hermes, sql, term — без маршрутов в NPM) + 3 странности (`billing-ping→127.0.0.1`, `offlinenet.ru.offlinenet.io`, `offlinenet.online.offlinenet.io` — к удалению) |
| `stratum.is` | Orangewebsite / icedns | A → 82.23.177.216; поддомены one/docs/ai/api/spiral/bot.spiral; почта — Яндекс 360 |
| `stratumuniverse.com`, `stratumworld.com` | Orangewebsite / icedns | A → 82.23.177.216, заглушка, HTTPS |

Правило: MX/SPF/DKIM/DMARC/mail не трогать без отдельного решения; новое имя —
A-запись → хост в NPM + сертификат → строка в реестре `DM-…` (и в `matrix.md`) →
проверка curl/Kuma.

---

## 4. Как всё работает в связке

### 4.1 Публикация сервиса (HTTP)
`пользователь → DNS (*.offlinenet.io → 82.23.177.216) → NPM :443 (TLS, HSTS, block-exploits, при необходимости ACL Stratum_admin) → proxy_net → контейнер:порт → ответ`.
Контейнеры не публикуют порты на хост (кроме NPM 80/443, x-ui 8443, loopback-портов);
межконтейнерное общение — по именам сервисов в `proxy_net`.

### 4.2 Агент DSH и Telegram
- Браузер владельца → `agents.offlinenet.io` → `dsh:3080` (вход по токену, cookie-сессия).
- Telegram → `tgbridge` (тонкий клиент, отдельный контейнер; исходящее соединение к Telegram, внутренний HTTP-сервер :8098) → HTTP `/api` + WebSocket `/api/remote.mux` → `dsh`. Тема Telegram = сессия DSH; ответ виден и в вебе, и в теме.
- `tgbridge` и `dsh` делят том `/srv/stratum/volume` (workspace) и `/opt/stacks/dsh/home` (`/root/.dsh`), но у моста свои секреты (`/opt/stacks/tgbridge/secrets`), а полный набор секретов DSH (`/opt/stacks/dsh/secrets`) мосту не смонтирован (после инцидента 30.11 исправлено).
- `tgbridge-test` — второй экземпляр для полигона (отдельные `app/data/secrets`, тот же workspace/home).
- `memory-index` (тот же образ DSH) по таймеру строит индекс памяти; `spiral-gateway` — шлюз Spiral к Plane (`dsh/spiral-gateway.config.json`, `plane.env`).
- `dsh-laptop-proxy-1` — прокси к ноутбуку (SOCKS/XRDP-туннели), слушает 8410/8411 на `172.20.0.1`.

### 4.3 Внешние события, MCP, поиск, речь
- `hooks.offlinenet.io/v1/events` → `ingress:8099`: проверка `X-Source`/`X-Key-Id`/`X-Signature` (HMAC по сырому телу), `Idempotency-Key`, лимит тела 256 КБ, rate limit → файл в `/srv/stratum/volume/inbox/events/…` → карточка в Telegram-теме «Входящие» → ход агента только по человеку или белому списку пассивных типов (контракт — `docs/ingress.md`).
- `mcp.offlinenet.io` (и `api.stratum.is`) → `stratum-mcp:8090` — MCP-мост к данным проекта, доступ по токенам (`secrets/tokens.json`), наружу только HTTPS через NPM.
- Агент → `search-mcp:8080/mcp` → `searxng:8080` (JSON) — поиск; история запросов на `searxng.offlinenet.io/history` (через прокси-локацию портала/поиска).
- Голосовые Telegram → `tgbridge` → `stt:9000/asr` (whisper small) → текст агенту.
- Локальная модель: `ollama` на `172.20.0.1:11434` (только из docker-сетей/с хоста).

### 4.4 Задачи и события Plane
`plane.offlinenet.io` → `plane-proxy-1:80` → `plane-web/admin/space/live` → `plane-api` → `plane-plane-db` (Postgres) + `plane-plane-redis` + `plane-plane-mq` (RabbitMQ) + `plane-plane-minio` (объекты). `plane-hook` (node) — приём вебхуков/ad-hoc интеграций с агентом. Таймеры `plane-engine`, `plane-pm`, `plane-am`, `plane-reconcile` двигают задачи/напоминания.

### 4.5 BTC-контур
`btc-collector` (сбор данных) и `btc-dashboard` (`btc.offlinenet.io`, ACL) → `btc-db`
(TimescaleDB, том `/opt/stacks/btc/pgdata`). `btc_btc_internal` связывает только
`btc-db` + `btc-collector`; БД наружу не публикуется. Дамп `pg_dump -Fc` — таймер
`btc-db-dump` (03:10) в `/opt/stacks/btc/backup`.

### 4.6 Наблюдение и админ-петля
- Kuma (по `docs/architecture-map.md` на 03.12 — 17 мониторов, 16 на публичной странице; актуальный список — в самой Kuma) проверяет HTTP-сервисы, SSH, push-статусы
  бэкапа/свежести; алерты — Telegram (и почта для части отчётов). HTTP-мониторы
  уведомляют об истечении сертификата за 21 день.
- Портал `core` собирает live-данные: host-сборщик `stratum_dispatcher_collect.py`
  (таймер раз в 60 с) пишет `/var/lib/stratum/dispatcher/status.json`,
  `admin-status.json`, историю `history.ndjson` и копии в
  `/opt/stacks/portal/html/{dispatcher,admin}/status.json`; страницы `/admin.html` и
  `/dispatcher.html` забирают их со своего origin. `/tags/export`, `/inventory/*`,
  `/scripts/state|toggle` портал проксирует в `tgbridge:8098`.
- Dozzle показывает логи контейнеров (`docker.sock:ro`, доступ через ACL); Beszel —
  ресурсы (`beszel-agent` в host-сети + `docker.sock`).
- Бэкап-петля: `stratum-backup.timer` (03:30) → `stratum-backup.sh` → restic в
  `/opt/backups/restic` (+ забывание 7 дней/4 недели/6 месяцев) → `stratum-offsite.py`
  архивирует репозиторий частями по 250 МБ с манифестом/sha256 на Яндекс Диск
  (7 комплектов, REST API; WebDAV больше не используется) → push в Kuma.
  `backup-freshness.timer` ежечасно проверяет возраст последнего снимка (порог 36 ч),
  `backup-drift.timer` — дрейф/расхождения, `restore-drill.timer` (15-е, 04:30) —
  учебное восстановление (файлы, sha256, `PRAGMA integrity_check`, scratch-восстановление
  Plane/BTC, MinIO).
- Патчи/безопасность: `unattended-upgrades` (ежедневно), `stratum-host-patches.timer`
  (полный `apt upgrade` в 1-е воскресенье 04:30, без авто-перезагрузки, с бэкапом и
  откатом), `trivy-scan.timer` (вс 05:00, отчёт `/var/lib/stratum/trivy-report.md`),
  `audit.timer`/`access-audit.sh`, `auditd`.
- Управление стеками: Portainer держит live compose (`/data/compose/<id>/docker-compose.yml`)
  и отдаёт API по токену; агент/скрипты применяют изменения через
  `scripts/portainer-stack.mjs export|deploy|delete|status`, сверяют дрейф
  `compose-drift.mjs`, секреты — `compose-secrets-scan/migrate.mjs`. Изменения — только
  через PR и бэкап/откат, с записью в `docs/history/`.

---

## 5. Портал `core.offlinenet.io` — админ-наработки

Сборка: `docs/portal/build.py` + `docs/portal/registry.json` (69 страниц, 7 групп),
статические HTML в `/opt/stacks/portal/html`, выкладка — скриптами
(`scripts/deploy-portal-dispatcher.mjs`, `scripts/deploy-tgbridge.sh --portal-only` и др.),
проверка — `portal-live-check.mjs`, синхронизация — `portal-sync.mjs`.
Доступ — NPM Access List `Stratum_admin`; ничего не индексируется.

Админ-страницы (группа «Инфраструктура» и связанные «Контроль»):

| Страница | Что даёт (источник данных) |
|---|---|
| `/admin.html` | Живая админ-панель: ОС/ядро/uptime, apt-обновления и unattended-upgrades, Trivy (кол-во critical/high/fixable), ufw-правила и режим «самообучение только рекомендации», fail2ban (jails/баны), systemd-таймеры. Источник: `/admin/status.json` от host-сборщика раз в 60 с |
| `/dispatcher.html` | Диспетчерская: PSI/steal, RAM/swap/zswap, контейнеры, алерты по порогам, таймеры и возраст бэкапа. Источник: `/dispatcher/status.json` (тот же сборщик) |
| `/resources.html` | Сервер: внешние кабинеты (GitHub, Hostkey, reg.ru, Orangewebsite, Яндекс 360, DeepSeek, Google AI Studio, Telegram), домены, стеки, панели, документы, схема инфраструктуры, железо/ОС (из `docs/inventory.md`) |
| `/monitoring.html` | Снимок публичной страницы Kuma (состояние/uptime), каналы алертов, антивирусное напоминание, Beszel, Dozzle |
| `/backup.html` | Расписание таймеров бэкапов и регламент проверок (`docs/backup-checks.md`) |
| `/dns.html`, `/mail.html` | DNS-зона/странности; почта, адреса, алиасы, правила сортировки тем |
| `/recovery.html` | Пошаговое восстановление сервера/бэкапов (`docs/recovery.md`) |
| `/engine.html` | «Движок и задачи»: регламент без модели — systemd-таймеры, `infra/reglament/run.sh`, реестр задач с последним запуском и «Сэкономлено» |
| `/security.html`, `/rules.html` | Безопасность/доступы/ключи/2FA/ACL/что делать при утечке; карта всех правил с проверками (`docs/portal/rules.md` ← `docs/rules/registry.json`) |
| `/scripts.html` | Каталог всех скриптов (`docs/scripts/registry.json`) + реальные выключатели операционных (таймеры, админ-операции, уведомления); API `/scripts/state`, `/scripts/toggle` |
| `/inventory.html`, `/inventory-engine.html` | Инвентаризация: правила/механика, снимок файлов/модулей, кнопка запуска (`/inventory/run`, `/inventory/schedule`), движок инвентаризации (скан, реестр, хеши, отчёт) |
| `/control.html`, `/plugins.html`, `/releases.html`, `/github.html` | Контроль и аудит DSH-плагинов; версии/выкладки/теги; правила GitHub-цикла |
| `/code-review.html`, `/registry.html`, `/sessions.html`, `/coordination.html` | Реестр кода с тестами/ревью; реестр тем и расхождений; параллельные сессии и «кто что трогает» |
| `/recon.html`, `/incidents.html`, `/backlog.html`, `/commands.html`, `/knowledge.html`, `/analytics.html` | Сверка контура (реестр, матрица, пробелы); инциденты; долги/улучшения/задачи; готовые фразы агенту; карта знаний; аналитика/графики |
| `/plane.html`, `/mcp.html`, `/tools.html`, `/models.html`, `/memory.html`, `/dsh.html`, `/catalog.html` | Plane; MCP-мост; инструменты агента (Perplexity/плагины/мосты); модели; память (Hit@1/Hit@5/MRR); возможности DSH; каталог плагинов/скиллов/промтов |
| `/payments.html`, `/recipes.html`, `/crypto.html`, `/journal.html`, `/documents.html`, `/sitemap.html` | Продления/напоминания, рецепты для `/ask`, BTC-проект, журнал offlinenet.tech, индекс документов, карта портала |

Портал держит «единый список страниц» в `registry.json`; меню и карта собираются из него,
страница без строки реестра роняет сборку. HTML отдаётся с `Cache-Control: no-store`
(nginx-конфиг стека `portal`), JS — только на живых страницах (tags/admin/dispatcher).

---

## 6. Практики и скрипты (что наработано)

Репозиторий `vdovets/Stratum`: `scripts/` — 385 файлов, `infra/reglament/` — 44 юнита,
`infra/backup/` — 19 файлов. Каталог операций с проверкой и откатом —
`docs/admin-scripts.md` (страница `/scripts.html` — автокаталог).

| Назначение | Ключевые точки входа |
|---|---|
| Управление стеками | `scripts/portainer-stack.mjs export|deploy|delete|status`, `scripts/ct-exec.mjs` |
| Защищённые операции | `scripts/op-guard.sh --name … --backup … --run … --verify … --rollback …` |
| Перед PR/релизом | `scripts/pr-ready.mjs`, `scripts/one-gate.mjs`, `scripts/preflight.sh`, `scripts/check-secrets.sh`, `scripts/links-check.mjs`, `scripts/portal-sync.mjs --check` |
| Дрейф/секреты compose | `scripts/compose-drift.mjs --check`, `scripts/compose-secrets-scan.mjs --check`, `scripts/compose-secrets-migrate.mjs --plan|--apply|--rollback` |
| Сеть NPM | `scripts/npm-admin-exposure.sh --apply|--status|--rollback`, `scripts/npm-upstream-keepalive.sh --status|--check|--apply|--rollback|--smoke`, `scripts/proxy-net-ensure.sh --check|--apply|--rollback` |
| Бэкапы/восстановление | `/usr/local/bin/stratum-backup.sh`, `stratum-offsite.py`, `backup-freshness.sh`, `install-restore-drill.sh`, `plane-db-dump.sh`, `plane-minio-mirror.sh`, `install-plane-data-backup.sh` |
| Хост/безопасность | `scripts/access-audit.sh`, `scripts/auditd-install.sh --apply|--status|--rollback`, `scripts/host-patch-upgrade.sh --apply|--status|--rollback`, `scripts/trivy-install-scan.sh --apply|--scan|--status`, `scripts/trivy-triage.mjs`, `scripts/deploy-host-patches.mjs` |
| Секреты/токены | `scripts/plane-secrets-rotate.mjs`, `scripts/plane-minio-rotate.mjs`, `scripts/beszel-key-rotate.mjs`, `scripts/secret-shape.sh`, `scripts/lib/secret-mask.mjs` |
| Инвентарь/портал | `scripts/inventory.mjs --write`, `scripts/maps-sync.mjs --write`, `scripts/rules-map.mjs --write`, `scripts/scripts-catalog.mjs --write`, `scripts/portal-live-check.mjs`, `scripts/deploy-portal-dispatcher.mjs` |
| DSH/бот | `scripts/deploy-tgbridge.sh [--portal-only]`, `scripts/dsh-restart-guard.mjs`, `scripts/dsh-restart-dsh.sh`, `scripts/dsh-spiral-restart.sh`, `scripts/dsh-install-plugins.sh` |
| Наблюдение/диспетчер | `scripts/deploy-dispatcher.mjs`, `scripts/deploy-dispatcher-alerts.mjs`, `scripts/dispatcher-alert-tg.mjs`, `scripts/dispatcher-digest.mjs`, `scripts/portal-pulse.mjs`, `scripts/host-pulse` (таймер) |
| Регламент/порядок | `node scripts/session-ritual.mjs --start|--check`, `scripts/agents-rule-guard.mjs`, `scripts/agents-diet.mjs`, `scripts/idea-gate.mjs`, `scripts/knowledge-map.mjs` |
| Журнал/публичный сайт | `scripts/journal-deploy.sh`, `scripts/journal-publish.sh` (выкладка `offlinenet.tech`) |

Практика «как устроено»: тяжёлая детерминированная работа — systemd-таймеры и скрипты
(0 токенов ИИ); ИИ-агент вызывает только обёртки, читает итог; каждое действие имеет
бэкап, проверку и откат; результаты пишутся в `docs/history/` и `var/`.

---

## 7. Что это значит для клонирования (кратко)

Подробный план — [clone-plan-ioainet.md](clone-plan-ioainet.md), рекомендации и пробелы —
[recommendations.md](recommendations.md). Главное:

1. Клонируется **рецепт и скелет**, не секреты и не история сессий.
2. Новые значения: домен `ioainet.io`, IP `212.108.82.12`, новый `proxy_net`
   (не пересекающийся по подсети с площадками), новые ключи/токены/пароли/ACL.
3. Стартовый минимум: базовая ОС/SSH/ufw/fail2ban + Docker + NPM + портал +
   агент (DSH) + Kuma + Dozzle + бэкапы/офсайт + restore-drill. Остальное — по
   отдельным решениям (Plane, BTC, x-ui, school, ingress, ollama, journal, MCP).
4. Кастомные образы `stratum/*` собрать из `infra/dsh/Dockerfile`,
   `projects/crypto/btc-*/Dockerfile` (или завести registry) — без них compose не стартует.

---

## 8. Расхождения документации и живого (на 19.12.2026)

| Документ | Что написано | Живое |
|---|---|---|
| `docs/architecture-map.md` (03.12) | 14 стеков, 6 vCPU/12 ГБ/160 ГБ, 17 сервисов | 43 контейнера, 23 группы (добавлены Plane 13 + plane-hook, ingress, school, spiral-site, ollama, x-ui, spiral-gateway, memory-index, dsh-laptop-proxy); диск 151G |
| `docs/inventory.md` (06.12) | перечень стеков без Plane/ingress/school/x-ui/ollama | см. §2 |
| `docs/dns-map.md` (03.12) | `infra/core/logs/...`, планы | `infra.offlinenet.io` и `code.offlinenet.io` выключены в NPM 18.12; `hooks.offlinenet.io`, `ai-school.offlinenet.io`, `mcp.offlinenet.io`, `plane.offlinenet.io` добавлены позже |
| `docs/access.md` | Portainer/Code через домены | публичные маршруты выключены (доступ через портал/туннель) |
| `docs/backup-checks.md` / `docs/recovery.md` | часть деталей до Plane | добавлены `plane-db-dump` (03:00), `plane-minio-mirror` (03:05), `restore-drill` (15-е), `backup-drift` (05:22) |

Вывод: перед клонированием сверяться с живым сервером/снимком (`scripts/collect-offlinenet-inventory.sh`),
а не переписывать старые карты.
