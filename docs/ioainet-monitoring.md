# ioainet — 4.3: code-server и наблюдение (20.12.2026)

Состояние на 20.12.2026 ~06:10 MSK. Шаг 4.3 выполнен в **агентской части**: развёрнуты code-server, мониторинг и autoheal; всё за тоннелем + Authelia 2FA, портов наружу нет. Действия владельца (первые входы в Kuma/Beszel, расширения VS Code, алерты, Beszel-agent) — в конце.

## Стеки (Portainer, endpoint local id=3)

| Стек | id | Контейнеры | Образы (pinned digest) |
|---|---|---|---|
| `code` | 24 | `code` | `codercom/code-server:4.146.0` (`sha256:fc708b18…`) |
| `monitor` | 25 | `kuma`, `dozzle`, `autoheal` | `louislam/uptime-kuma:2.5.12` (`8e4b6bef…`), `amir20/dozzle:v8.14.12` (`0df89c90…`), `willfarrell/autoheal@sha256:32c8af3a…` (pinned `latest`; тег 1.2.0 не умеет `DOCKER_SOCK=tcp://` — проверял файл) |
| `beszel` | 26 | `beszel` (Hub) | `henrygd/beszel:0.21.2` (`b0be90bd…`) |

Compose — `infra/code/docker-compose.yml`, `infra/monitor/docker-compose.yml`, `infra/beszel/docker-compose.yml`. Деплой — `scripts/ioainet-43-deploy.sh` (бэкап списков Portainer → создание → healthy → проверки → откат удалением созданных стеков). Последний успешный бэкап: `/opt/backups/43-deploy-20261220T030417Z`.

## Сети и доступ

- `code`: `portainer_default` (NPM + Portainer — только NPM может достучаться до `code:8080`; egress для расширений/LLM) + `ioainet_proxy_net` (будущий MCP-клиент к `mcp-gateway`). В `ioainet_net` НЕ входит — изоляция от portal/auth/dsh.
- `kuma`: `ioainet_net` (NPM, опрос portal/auth/dsh/npm/dozzle/beszel).
- `dozzle`: `ioainet_net` + `ioainet_proxy_net` (NPM + socket-proxy).
- `autoheal`: только `ioainet_proxy_net`.
- `beszel`: `ioainet_net`.

Порты наружу не публикуются (`PortBindings` пуст). Единственный вход — NPM: `code.ioainet.io` → `code:8080`, `status.ioainet.io` → `kuma:3001`, `logs.ioainet.io` → `dozzle:8080`, `beszel.ioainet.io` → `beszel:8090` (хосты NPM id=11/12/13/14, LE-сертификаты id=6/10/11/12, ACL «Tunnel only» id=1, `allow_websocket_upgrade=true`, advanced_config — `infra/nginx/advanced/web-sso.conf`: `authelia-location` + `tunnel-only` + `proxy.conf` + `authelia-authrequest`, заголовки WebSocket, `proxy_buffering off`; таймауты и `proxy_http_version` берутся из `proxy.conf` — дублировать в location нельзя, nginx ругается «duplicate directive»).
Authelia `infra/auth/configuration.yml`: добавлены правила `code/status/logs/beszel.ioainet.io: two_factor`, применено `scripts/ioainet-authelia-apply-config.sh`.
Создание хостов — `scripts/ioainet-43-web-setup.sh` (бэкап NPM → временная роль admin агентской учётки id=2 → POST сертификатов/хостов → возврат `roles=[]` → проверки; бэкап `/opt/backups/43-web-20261220T030859Z`). Удаление хостов 4.3 без сертификатов — `scripts/ioainet-43-web-cleanup.sh` (сертификаты переиспользуются, LE rate limit).

Проверено: снаружи все 4 домена → **403** (ACL); через SSH-тоннель → **302 → auth.ioainet.io**; `verify-core/infra/dsh` — OK; NPM из контейнера: `code:8080/healthz` 200, `kuma:3001` 302, `dozzle:8080` 200, `beszel:8090` 200; Beszel `/api/health` 200.

## Безопасность контейнеров

- Все: non-root (`code`/`kuma`/`autoheal`/`beszel` 1000:1000, `dozzle` 65532:65532), `cap_drop: ALL`, `no-new-privileges`, лимиты CPU/RAM/pids, логи json-file 10m×3, без `docker.sock`.
- `code`, `dozzle`, `autoheal`, `beszel` — `read_only: true` + tmpfs `/tmp`; `code` дополнительно `init: true`.
- code-server: `--auth none` — единственный вход NPM+Authelia; `--disable-telemetry --disable-update-check`; home `/opt/stacks/code/home` (1000:1000, 700), workspace `/srv/ioainet/volume` → `/home/coder/workspace`.
- Dozzle: Docker API только через `tcp://socket-proxy-clients:2375`; `DOZZLE_ENABLE_ACTIONS=false`, `DOZZLE_ENABLE_SHELL=false`, `DOZZLE_NO_ANALYTICS=true`, `DOZZLE_AUTH_PROVIDER=none` (за Authelia); per-container allowlist `socket-proxy.allow.get/head` — только `/_ping`, `/version`, `/info`, `/containers/*`, `/events*` (без POST).
- autoheal: `DOCKER_SOCK=tcp://socket-proxy-clients:2375`; per-container allowlist GET `/containers/json`, POST `/containers/*/restart`; лечит только контейнеры с меткой `autoheal=true`; интервал 10с, старт 30с, только running.
- Kuma/Beszel: не root; Kuma-данные `/opt/stacks/monitor/kuma-data`, Beszel `/opt/stacks/beszel/data` (1000:1000, 700).

## Проверки

- Все 5 контейнеров `healthy`; `docker inspect` подтвердил: нет опубликованных портов, нет `docker.sock`, `cap_drop=["ALL"]`, non-root; сети по назначению; `read_only=true` у code/dozzle/autoheal/beszel.
- Логи `dsh`, `mcp-proxy`, `mcp-gateway`, `authelia`, `npm`, `portal`, `portainer`, `socket-proxy*`, `code`, `kuma`, `dozzle`, `autoheal`, `beszel`: скан по шаблонам секретов (`sk-…`, `Bearer …`, `api_key=…`, `MCP_PROXY_TOKEN=…`, `password=…`) — **0 совпадений**.
- socket-proxy-clients: per-container allowlist'ы для dozzle/autoheal зарегистрированы; запросов с 403/denied нет. Dozzle: «Connected to Docker», healthcheck OK.
- `verify-core`, `verify-infra`, `verify-dsh` — OK (внешний скан портов 2222/80/443).

## Что осталось владельцу

1. **Kuma (сделано 20.12.2026 ~19:55 MSK через Chrome владельца):** добавлены 7 мониторов — Portal (`http://portal/`), Authelia (`http://authelia:9091/api/health`), DSH (TCP `dsh:3080`), NPM (`http://npm/`), Kuma (TCP `localhost:3001`), Dozzle (`http://dozzle:8080/`), Beszel (`http://beszel:8090/api/health`); все UP. Уведомление «Alert ioainet (email)» (SMTP Yandex, 465/TLS, отправитель `stratum@stratum.is`, получатель `Alert_ioainet_io@stratum.is`) сохранено, включено по умолчанию и привязано ко всем 7 мониторам. **Блокер доставки:** с VPS `smtp.yandex.ru` (77.88.21.158) недоступен (25/465/587 — timeout), Kuma не может отправить тест; со старого хоста `stratum@stratum.is → Alert_ioainet_io@stratum.is` тест прошёл (`refused {}`). Нужно решение: тикет провайдеру на egress к `smtp.yandex.ru:465` или T3-релей через старый хост/ноутбук. Telegram `@ioainet_tg_bot` — по-прежнему долг (в Kuma не настраивался). Мониторы code/mcp-gateway из сети Kuma недоступны — push/внутренний маршрут в долг.
2. **Beszel (сделано 20.12.2026 ~19:45 MSK через Chrome владельца):** Add System выполнен: Name `ioainet`, Host/IP `/beszel_socket/beszel.sock`, статус `up`, метрики приходят (`Agent 0.21.2`, CPU/память/диск). При записи выявлен баг SSO: PocketBase шлёт `Authorization: <raw token>`, Authelia authz падал с `invalid scheme` → 401/302 на POST. Исправлено в NPM-сниппете `/opt/stacks/nginx/snippets/authelia-location.conf` (`proxy_set_header Authorization ""` в authz-location; сессия проверяется по cookie, к upstream заголовок идёт как надо); бэкап `/opt/backups/44-beszel-sso-20261220T164431Z`; скрипт `scripts/ioainet-44-beszel-sso-fix.sh`; `nginx -t` + reload успешно; после фикса Add System прошёл.
3. **code-server**: открыть `https://code.ioainet.io` через тоннель+2FA; проверить UI/терминал/workspace; установка Kilo Code/Continue — только из реестра `docs/registries/vscode-plugins.md` после аудита (сейчас расширения не устанавливались); MCP в VS Code — только с узким tag-scoped токеном 1MCP (preset `vscode-ro`), all-scope CLI-токен DSH в VS Code не давать (токен уже выдаётся/ротируется автоматически).
4. **Dozzle**: открыть `https://logs.ioainet.io` через тоннель+2FA; просмотр логов read-only, без actions/shell.
5. **autoheal**: метки `autoheal=true` уже стоят у npm, authelia, portal, dsh, mcp-proxy, mcp-gateway, portainer, code, kuma, dozzle, beszel, beszel-agent; e2e-тест пройден. Остаточный риск: autoheal имеет POST restart на любой контейнер в рамках socket-proxy allowlist — отдельный socket-proxy/watchdog позже.

## Остаточные риски и долги

- code-server `auth=none`: защищён только NPM+Authelia; контейнер видит Portainer API (порт 9443) в `portainer_default` (учётных данных/токенов у него нет). Не добавлять code-server в `ioainet_net` и не публиковать порт.
- autoheal: per-container allowlist разрешает POST `/containers/*/restart` для любого контейнера (id заранее неизвестен); компрометация autoheal = DoS-перезапуск. Остаточный риск принят; следующие шаги — отдельный socket-proxy/более узкий фильтр или отказ от autoheal в пользу внешнего health-watchdog.
- HSTS включён 20.12.2026 для code/status/logs/beszel (`hsts_enabled=true`, `hsts_subdomains=false`); NPM 2.17 отдаёт `Strict-Transport-Security: max-age=63072000; preload` (preload-токен не активен без отправки в preload-list; includeSubDomains выключен) — проверено через тоннель.
- SQLite Kuma/Beszel — онлайн-бэкап 20.12.2026 (`scripts/ioainet-backup-restic.sh`): backup API + integrity_check, из tar исключены `*.db/-wal/-shm`, restore-drill проверяет `beszel-db.sqlite3` и `kuma-db.sqlite3` (Kuma инициализирована, `kuma.db` появилась 20.12 ~06:25 MSK; последний backup snapshot 78db877e, restore-drill OK 9da0d785/26s).
- NPM-сессия агента действует до 2026-12-20T23:06Z; для следующих изменений NPM — `bash scripts/ioainet-npm-agent-login.sh` (нужен 2FA владельца).
- `scripts/ioainet-43-web-setup.sh` рассчитан на чистые 4 хоста (при существующих хостах прерывается); повторный запуск — через `ioainet-43-web-cleanup.sh` (удаляет хосты, сертификаты оставляет).
- **Состояние 20.12.2026 ~20:00 MSK:** Kuma — `monitor=7`, `notification=1` (email, привязано ко всем 7), все мониторы UP; отправка почты заблокирована сетью VPS (см. выше). Beszel — `systems=1` (`ioainet`, статус `up`). SSO-фикс общий для 4 SSO-хостов (code/status/logs/beszel); проверки `verify-core/infra/dsh` после фикса — OK.

## Обновление 4.3+ (20.12.2026)

- **autoheal-метки:** `autoheal=true` добавлены существующим стекам (npm, authelia, portal, dsh, mcp-proxy, mcp-gateway) и portainer (host compose); все пересозданы+healthy; e2e-тест: временный unhealthy-контейнер с меткой перезапущен autoheal (лог: `found to be unhealthy - Restarting`), удалён. Скрипты: `scripts/ioainet-43-autoheal-apply.sh`, `scripts/ioainet-43-autoheal-test.sh`; бэкап `/opt/backups/43-autoheal-20261220T033518Z`.
- **HSTS:** скрипт `scripts/ioainet-43-web-hsts.sh` (бэкап NPM `/opt/backups/43-hsts-20261220T033739Z`); роль агента NPM возвращена `[]`; снаружи 403, тоннель 302→auth, HSTS-заголовок проверен у всех 4 доменов.
- **Токены 1MCP:** авто-ротация systemd-таймером Mon,Thu 04:10 Europe/Moscow (установлен; тестовый запуск OK; DSH и VS Code токены обновлены, узкий `vscode-ro` токен — `/opt/stacks/mcp-proxy/secrets/vscode-ro-token` 600; подробности — `docs/ioainet-mcp.md` §9).
- **SQLite:** backup/restore-drill обновлены и прогнаны; последний backup OK (snapshot 78db877e, 64s), restore-drill из offsite OK (26s).
- **Проверки:** `verify-core/infra/dsh` OK; DSH MCP initialize 200; метки autoheal=true на 12 контейнерах; external scan портов — только 2222/80/443.
- **beszel-agent (20.12.2026 06:46 MSK):** добавлен в стек `beszel` (id=26) сервисом `henrygd/beszel-agent:0.21.2@sha256:343254226…`: `network_mode: host`, user `1000:1000`, `read_only`, `cap_drop: ALL`, без `docker.sock`; `LISTEN=/beszel_socket/beszel.sock` (Unix-сокет, TCP 45876/8090 на хосте не слушаются), `KEY_FILE=/run/secrets/beszel-hub.pub` (публичный ключ Hub, не секрет); Hub получил том `/opt/stacks/beszel/socket:/beszel_socket`. Проверено: контейнер running, сокет виден хосту и Hub, SSH-подключение ключом Hub через сокет возвращает метрики (`v:0.21.2`, CPU/mem/network), внешний скан — только 2222/80/443. Скрипт: `scripts/ioainet-43-beszel-agent.sh`; бэкап `/opt/backups/43-beszel-agent-20261220T034617Z`. Владельцу — Add System (SSH, Host/IP `/beszel_socket/beszel.sock`).

## Проверка 20.12.2026 13:25 MSK (факты, без изменений)

- `verify-core`, `verify-infra`, `verify-dsh` — OK; внешний скан — только 2222/80/443; слушают TCP: 2222/80/443 (0.0.0.0 и ::), 81 и 9443 (127.0.0.1).
- Контейнеры: 15 (14 healthy; `beszel-agent` — running); метка `autoheal=true` на 12; без метки — `autoheal`, `socket-proxy`, `socket-proxy-clients`; лог autoheal — только selftest `autoheal-selftest-142835` (06:38 MSK), реальных перезапусков нет.
- Kuma (БД/`integrity_check ok`): `user=1`, `monitor=0`, `notification=0` — мониторы/уведомления владельцем ещё не добавлены.
- Beszel (БД/`integrity_check ok`): `users=1`, `_superusers=1`, `systems=0` — Add System владельцем ещё не выполнен.
- Ротация токенов 1MCP: `ioainet-mcp-token-rotate.timer` active/waiting, следующий запуск **21.12.2026 04:10 MSK** (`Persistent=yes`); первый плановый запуск ещё не выполнялся; тестовый прогон 20.12 06:34 MSK — `status=ok` (`/var/lib/ioainet/mcp-token-status.json`: `20261220T033410Z`); DSH MCP initialize — 200; `vscode-ro-token` на месте (600, 40 байт, 06:34 MSK).
- Бэкапы: последний backup 20.12 06:38 MSK (`status=ok`, `snapshot=78db877e`), restore-drill 20.12 06:39 MSK (`status=ok`, `snapshot=9da0d785`, 26с); следующий backup 21.12 03:30 MSK, restore-drill 01.01.2027 04:30 MSK; свежесть в пределах RPO ≤24ч, тяжёлые прогоны не запускались.
- VS Code: расширения не устанавливались (в `code-server/extensions` только `extensions.json`); Kilo Code/Continue — только после аудита по `docs/registries/vscode-plugins.md`; узкий MCP-токен готов.
- Долги Yandex 360/Playwright/Serena не подключались (ждут OAuth/T3/явной команды владельца).

## Обновление 20.12.2026 ~20:00 MSK (Kuma/Beszel через тоннель, SSO-фикс)

- **Kuma/Beszel UI:** выполнено в уже залогиненном профиле Chrome владельца `C:\ioainet\chrome-core` через CDP (headless; отдельный профиль, не основной Chrome; без обхода паролей/создания админов). Kuma: 7 мониторов + email-уведомление; Beszel: система `ioainet` (`up`).
- **SSO-фикс (T3, сеть/прокси):** Authelia authz-подзапрос не должен видеть клиентский `Authorization`; иначе PocketBase (Beszel) ломает запись. Изменён только сниппет `authelia-location.conf` в NPM bind-mount (`/opt/stacks/nginx/snippets/`); бэкап `/opt/backups/44-beszel-sso-20261220T164431Z`; `docker exec npm nginx -t` OK, reload OK; скрипт с откатом `scripts/ioainet-44-beszel-sso-fix.sh`; копия в репо `infra/nginx/snippets/authelia-location.conf`.
- **SMTP-блокер:** `smtp.yandex.ru` (77.88.21.158) с VPS недоступен по 25/465/587 (timeout; с хоста и из контейнеров); `smtp.yandex.com/by/kz` — тот же IP; IPv6 нет. Со старого хоста отправка `stratum@stratum.is → Alert_ioainet_io@stratum.is` прошла (SMTP creds из `/opt/stacks/dsh/secrets/yandex-smtp`, пароль не печатался). Kuma хранит SMTP-пароль в своей SQLite (бэкапы уже покрывают Kuma DB).
- **Долги:** email-доставка Kuma (решение по egress/релею, T3); Telegram `@ioainet_tg_bot`; мониторы code/mcp-gateway (push/внутренний маршрут); Kuma «Тест» при недоступном SMTP висит до таймаута соединения.
- **SMTP-вывод 20.12.2026 ~21:20 MSK:** оба VPS — HOSTKEY B.V. (AS57043): старый 82.23.177.216 (Франкфурт) шлёт напрямую `smtp.yandex.ru:465` паролем приложения, без релея; новый 212.108.82.12 (Амстердам) не может (Hostkey по умолчанию блокирует исходящие SMTP-порты TCP 24/25/387/465/587/2525 на всех VPS; открываются запросом в поддержку с указанием домена). Нужен тикет Hostkey с доменом `stratum.is`; готовый текст/проверка — `docs/ioainet-hostkey-smtp-ticket.md`. Альтернатива — T3-релей через старый хост/ноутбук.
- **Решение владельца 20.12.2026 22:00 MSK:** SMTP Hostkey снова в долгах; API/MCP Hostkey не решают; риск — 1 жалоба на спам → блокировка сервера без обсуждения; не полагаться на почту Hostkey. Telegram `@ioainet_tg_bot`, SSH-уведомления и мониторы code/mcp-gateway — отложены в конец (мониторы не плодить); Kuma email-доставка остаётся заблокированной до отдельного решения (T3-релей/внешний провайдер/тикет).

## Push-монитор mcp-gateway (20.12.2026 ~22:30 MSK)

- Добавлен push-монитор `mcp-gateway (push)` id=8 (type push, interval 60s, default notification id=1 — email «Alert ioainet (email)»).
- Host script `/usr/local/sbin/ioainet-mcp-gateway-push.sh` + systemd timer `ioainet-mcp-gateway-push.timer` (каждые 30с): проверяет `docker inspect` health `mcp-gateway` и `mcp-proxy`, затем шлёт heartbeat через Kuma API (`docker exec -i kuma node`). Push URL с токеном — `/etc/ioainet/kuma-mcp-gateway-push-url` (600, root), не печатается.
- Бэкап Kuma DB: `/opt/backups/44-kuma-push-20261220T193145Z`; скрипты репо: `scripts/ioainet-44-kuma-push-setup.sh`, `scripts/ioainet-44-mcp-gateway-push-host.sh`.
- Проверено: Kuma healthy, 8 активных мониторов, heartbeat монитора 8 — status=1 OK (свежий), timer active; Kuma останавливалась ~1 мин для вставки монитора. При сбое таймера/сервиса push-монитор уходит в DOWN (нет heartbeat).
- Email-доставка Kuma по-прежнему заблокирована SMTP Hostkey (риск блокировки по жалобе; владелец напишет письмо, спросить позже); push-монитор от почты не зависит. Монитор `code.ioainet.io` пока не добавляем (в конец).

## 4.5: autoheal → host-watchdog (20.12.2026 22:55 MSK)

- Контейнер `autoheal` удалён из стека `monitor` (Portainer stack id 25; PUT без сервиса, лишний контейнер удалён явно; `kuma`/`dozzle` healthy). В `socket-proxy-clients` больше нет клиентов с `socket-proxy.allow.post` — POST restart из proxy_net → 403 (проверено из `perplexity-relay` node).
- Вместо него: root systemd timer `ioainet-host-watchdog.timer` (30с, `AccuracySec=1s`, `OnBootSec=90s`) → `/usr/local/sbin/ioainet-host-watchdog.sh` (репо `scripts/ioainet-host-watchdog-host.sh`). Перезапуск ТОЛЬКО при одновременных условиях: label `autoheal=true`, `health=unhealthy` (`running`), имя в root-owned `/etc/ioainet/host-watchdog.allowlist` (0644 root:root; список: authelia, beszel, beszel-agent, code, dozzle, dsh, egress-dns, egress-proxy, hitl-gate, kuma, mcp-gateway, mcp-proxy, npm, perplexity-relay, portainer, portal). Cooldown 120с, cap 3 перезапуска за 1800с, `docker restart -t 10` с таймаутом, state `/var/lib/ioainet-host-watchdog/<name>.restarts`, hardening unit (`ProtectSystem=strict`, `NoNewPrivileges`, `PrivateTmp`, `RestrictAddressFamilies=AF_UNIX`, `StateDirectory`), лог в journald. DRY_RUN через env `WATCHDOG_DRY_RUN=1`.
- Установка: `scripts/ioainet-host-watchdog-setup.sh` (бэкап stack/env/inspect/host-файлов → установка → PUT monitor → проверки → e2e → откат при ошибке); тест: `scripts/ioainet-host-watchdog-test.sh` (временные unhealthy-контейнеры: allowlisted перезапущен ровно 1 раз; без метки/без allowlist не тронуты; cooldown/cap/DRY_RUN/пустой allowlist → rc!=0; временные удаляются). Скрипты/юниты — `infra/host-watchdog/*`. Бэкап: `/opt/backups/45-host-watchdog-20261220T195424Z`.
- Остаточные долги: heartbeat/алерт Kuma при cap/сбое таймера, soak DRY_RUN 24ч; `systemd-analyze verify` показывает pre-existing warning по `/etc/systemd/system/ssh.socket.d/10-ioainet-port.conf` (`''2222''`).
- Второе мнение: `docs/sessions/2026-12-20-second-opinion-autoheal-watchdog.md` (Perplexity, standard; запрошено 20.12 ~22:50 MSK).
