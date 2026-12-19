---
id: 04a
block: Код стеков/контейнеров — скелет и MCP-слой
status: получен
request: ../requests/04a-stacks-core.md
received: 2026-12-19 18:37 MSK (15:37 UTC)
channel: MCP laptop/sensor_ask (Perplexity Pro)
mode: standard
conversation: 9ae4a011-96b7-4d1c-ab0a-6a9ba427c316
quota_left: Pro 195 | Research 20 | Labs 25 | Agent 0 (по ответу)
verified: false
---

# Ответ 2 мнения 04a — Код стеков/контейнеров — скелет и MCP-слой

## Дословный ответ

Ядро в целом разумное. Главные проблемы: 1MCP по сути становится привилегированным «ключом ко всему», docker.sock и общий workspace дают пути к root, а единая плоская сеть стирает границы между сервисами. Ниже разбор по блокам. Часть версий (dsh 0.3.0-rc.4, Node 24.22.3, code-server 4.146.0, Authelia 4.39.28) я не смог подтвердить. В найденных данных последняя Authelia — 4.39.20 (на 26.05.2026). Проверьте теги в реестре до фиксации.[1]

## 1) Замечания по блокам

**Сети.** Одна плоская сеть означает, что взлом любого контейнера (code-server, Playwright, MCP) открывает доступ ко всем остальным. Разделите её на несколько:
- `edge`: NPM, Authelia, portal и всё, что публикуется через прокси.
- `mcp`: 1MCP, Serena, Playwright, dsh. Сеть `internal: true`, выход наружу только через отдельный egress-контейнер или прокси, где это нужно.
- `docker-api`: только socket-proxy и его клиенты (Dozzle, Portainer-MCP). Сеть `internal: true`.
- `mon`: Kuma, Dozzle.

Playwright, которому нужен интернет, держите в отдельной сети. Он не должен видеть Portainer, Authelia и admin-порты. Свой диапазон задайте в `ipam` явно, чтобы не пересечься с тоннелем и VPN.

**Порты.**
- Публиковать наружу нужны только NPM 80/443. Порт 81 админки NPM привяжите к `127.0.0.1:81` или уберите в тоннель.
- SSH «пока» наружу: поставьте key-only, `PasswordAuthentication no`, fail2ban или нестандартный порт. Ограничение по IP, если он статичен, лучше.
- Docker обходит UFW через iptables. Правила фаервола пишите в цепочку `DOCKER-USER`, а не только в UFW.
- Привязывайте порты к `127.0.0.1:` явно, где это нужно. `expose:` вместо `ports:` для внутренних сервисов.

**Portainer.** Он получает полный доступ к Docker, это root-эквивалент. Закройте его тоннелем и Authelia, а лучше только тоннелем. Не давайте ему Authelia-forward как единственную защиту, потому что у него есть своя авторизация. Включите там 2FA или хотя бы сложный пароль. Portainer лучше ставить отдельным compose-проектом вне основного стека: если ядро сломается, управление останется.

**NPM + Authelia.** Для NPM forward-auth настраивается вручную в Advanced через `auth_request`. Это самое хрупкое место стека. В Authelia 4.39 используйте актуальный endpoint authz (`/api/authz/auth-request`), а не устаревший `/api/verify`. Старые инструкции для NPM показывают именно `/api/verify`. Настройте `trusted proxies` по документации Authelia на подсеть NPM, иначе IP и схема подделываются через заголовки. Сам сайт Authelia в NPM не должен проходить через forward-auth. Рассмотрите Caddy или Traefik, где forward-auth описывается декларативно и лежит в git. NPM хранит конфиг в БД и SQLite, так что в git он плохо ложится.[2][3]

**Authelia.** SQLite в томе подойдёт для одного владельца. Нужно:
- Секреты (`session`, `storage encryption`, `jwt`) через `*_FILE` или `secrets:`, не через env.
- Бэкап тома: потеря `storage encryption key` делает БД нечитаемой.
- Правила доступа `default_policy: deny`, `two_factor` для admin-доменов.
- Notifier `filesystem` годится только на старте. Заранее решите, как вы восстановите доступ при потере TOTP (резервные коды, offline).

**Tunnel (SSH-reverse с ноутбука).** Это самый острый блок:
- Reverse-форвард с ноутбука на сервер даёт серверу (и значит скомпрометированному контейнеру) доступ к ноутбуку и RDP. Ограничьте на сервере `GatewayPorts no`, `PermitListen`/`PermitOpen` и отдельного пользователя с `restrict` и `command="/bin/false"` в `authorized_keys`.
- Форварды слушают только на loopback сервера. Контейнерам нужен доступ к ним через `host.docker.internal`/`host-gateway` (отдельный bind на IP docker-моста). Это явно спроектируйте, иначе «Perplexity MCP с ноутбука» не заработает из контейнера.
- Тоннель с ноутбука не контейнер, а клиент. Контейнер «tunnel» в списке, видимо, означает серверную сторону. Тогда это не контейнер, а настройка sshd и systemd. Не заводите под него сервис.
- RDP и SOCKS в одном тоннеле сильно расширяют поверхность. Разнесите ключи и права.
- Клиент: `autossh` или systemd/Task Scheduler с `ServerAliveInterval`, `ExitOnForwardFailure=yes`.

**Portal.** Статика nginx. Подойдёт `read_only: true`, `cap_drop: [ALL]`, tmpfs для `/var/cache`, `/run`. Это самый простой блок. Можно слить с NPM (отдавать статику оттуда) или с Authelia-доменом.

**socket-proxy.** Паттерн верный, но проверьте набор прав. Для Dozzle достаточно `CONTAINERS=1`, `EVENTS=1`, `INFO=1`, остальное 0, `POST=0`. Для Portainer-MCP, который должен управлять контейнерами, нужно другое, более широкое. Поэтому делайте два экземпляра: read-only для мониторинга и отдельный, более узкий, для действий. Сам прокси должен иметь `read_only: true`, `cap_drop: ALL`, `no-new-privileges`. Сокет монтируйте `:ro`. Это не защищает от записи через API, но снижает риск. Не публикуйте порт 2375 вообще, только в сети `docker-api`.

**backup (restic).** Хост-таймеры лучше, чем контейнер. Нужно:
- Пароль репозитория из файла, а не из env.
- Хранить копию пароля вне сервера: при потере сервера бэкап станет бесполезен.
- `restic check` по таймеру и тестовое восстановление.
- Консистентность SQLite: останавливайте писателей или используйте `sqlite3 .backup`.
- Внешний диск: проверьте, что он смонтирован, до записи (иначе бэкап уйдёт в каталог на системном диске). Одна копия на внешнем диске, лежащем рядом, не офсайт. Добавьте второй репозиторий (S3/Backblaze/другой сервер).
- Бэкапить тома, git и конфиги, но не `docker.sock` и кэши. Исключите образы и кэш Playwright.

**dsh.** «Официальный пакет в тонком образе» нормально, но:
- Пакет `@deepseek-ai/dsh@0.3.0-rc.4` — release candidate. Я его не смог проверить, закрепите версию и lockfile (`npm ci`) и проверьте, что пакет действительно существует.
- Образ собирайте всё же своим Dockerfile на один `RUN npm ci`, иначе `npm install` при старте контейнера нарушит пин и воспроизводимость.
- Общий writable workspace с code-server и dsh означает, что агент пишет в тот же каталог, что и IDE. Это нормально для работы, но тогда у агента не должно быть секретов в этом каталоге и доступа к docker.sock.
- API-ключ DeepSeek: через `secrets`, не в томе промпта/сессий. Сессии могут содержать чувствительные данные, поэтому включайте их в шифрованный бэкап.
- Запуск от не-root `user: "1000:1000"`, `read_only`, tmpfs для `/tmp`.

**mcp-proxy (1MCP).** Что известно из документации:
- Образ: два варианта, `latest` (с uv, bun) и `lite` (только npm/pnpm/yarn). Если все stdio-серверы на Node, берите `lite`. Если нужен `uvx`, берите полный. Пин по digest, не по `latest`.[4]
- В Docker нужно `ONE_MCP_HOST=0.0.0.0` и, судя по примерам, `--allow-unauthenticated-network` или `ONE_MCP_ALLOW_UNAUTHENTICATED_NETWORK=true`. Это означает, что порт без аутентификации. Если вы публикуете его хоть куда-то, включайте авторизацию 1MCP. Порт только в сети `mcp`, без `ports:`. Для доступа с ноутбука идите через тоннель и Authelia/токен, а не открытый порт.[4]
- Ленивая загрузка (`tool_list`/`tool_schema`/`tool_invoke`) уменьшает размер схем в контексте, но не уменьшает число бэкенд-соединений и процессов, и не чинит осиротевшие процессы. Не считайте её экономией RAM. Нужны `init: true` и `restart` на уровне контейнера, чтобы зомби stdio-процессы не копились.[5]
- Стабильность: один сбой бэкенда не должен ронять остальные. Проверьте на практике, как 1MCP ведёт себя при недоступном remote-сервере при старте. Режим async loading полезен, чтобы старт не блокировался.[5]
- Конфиг `mcp.json` в git без секретов: используйте подстановку переменных окружения. Проверьте, что 1MCP поддерживает `${VAR}` именно в тех полях, где вы хотите (в `headers`, `env`). Если нет, генерируйте `mcp.json` при старте шаблоном (`envsubst`) в tmpfs.
- Телеметрия off: проверьте реальное поведение (например, перехватом исходящих соединений), не только флагом.

**code-server.** Это самый рискованный блок после Portainer: терминал с правами пользователя прямо внутри. Нужно:
- Не монтировать docker.sock и не давать ему доступ в сеть `docker-api`.
- Расширения из Open VSX (в code-server нет Microsoft Marketplace), фиксируйте список и версии, ставьте при сборке образа, а не из UI. Установка расширений из UI отключается политикой.
- Auth самого code-server оставьте включённым (пароль из файла) в дополнение к Authelia. Двойная защита важна, потому что WebSocket через forward-auth иногда ломается.
- Если нужен доступ к Docker CLI, то только через socket-proxy в read-only.

**monitor (Kuma + Dozzle).** Dozzle через socket-proxy с read-only API подойдёт. У Dozzle нет собственной аутентификации по умолчанию, поэтому он обязательно за Authelia или только в тоннеле. Kuma хранит SQLite в томе, включите в бэкап. «dispatcher — JSON-метрики» в вашем описании недоопределён. Если это самописный сервис, ему нужны те же `read_only`, `cap_drop`, лимиты.

## 2) Рекомендуемые паттерны

Общий блок для всех сервисов (YAML-якорь):

```yaml
x-hardened: &hardened
  restart: unless-stopped
  init: true
  security_opt: ["no-new-privileges:true"]
  cap_drop: [ALL]
  read_only: true
  logging:
    driver: json-file
    options: { max-size: "10m", max-file: "3" }

networks:
  edge:       { ipam: { config: [{ subnet: 172.30.10.0/24 }] } }
  mcp:        { internal: true, ipam: { config: [{ subnet: 172.30.20.0/24 }] } }
  docker-api: { internal: true }
  mon:        { internal: true }
  mcp-egress: {}   # только для сервисов, которым нужен интернет

secrets:
  deepseek_key: { file: ./secrets/deepseek_key }   # chmod 600, вне git
```

Пример 1MCP:

```yaml
  mcp-proxy:
    <<: *hardened
    image: ghcr.io/1mcp-app/agent@sha256:<digest>
    user: "10001:10001"
    networks: [mcp, mcp-egress]
    expose: ["3050"]
    environment:
      ONE_MCP_HOST: 0.0.0.0
      ONE_MCP_PORT: "3050"
      ONE_MCP_CONFIG: /config/mcp.json
      ONE_MCP_CONFIG_DIR: /config
    volumes:
      - ./1mcp/config:/config:ro
      - mcp_state:/state
    tmpfs: [/tmp]
    healthcheck:
      test: ["CMD", "node", "-e", "fetch('http://127.0.0.1:3050/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 60s
    mem_limit: 1g
    pids_limit: 512
    cpus: 1.0
    depends_on:
      serena:      { condition: service_healthy }
      playwright:  { condition: service_healthy }
```

Эндпоинт `/health` проверьте по документации 1MCP, я его не подтвердил. Если конкретный путь неизвестен, проверяйте TCP-порт.

Playwright MCP:

```yaml
  playwright:
    image: mcr.microsoft.com/playwright/mcp@sha256:<digest>
    networks: [mcp, mcp-egress]
    init: true
    ipc: host        # заменить на shm_size: "1gb", если образ позволяет
    shm_size: 1gb
    security_opt: ["no-new-privileges:true"]
    mem_limit: 3g
    pids_limit: 512
    cpus: 2.0
    command: ["--headless","--isolated","--port","8931","--host","0.0.0.0","--allowed-hosts","playwright:8931"]
```

Флаги проверьте по `--help` образа выбранного тега: у Playwright MCP защита по `--allowed-hosts` (DNS-rebinding) появилась относительно недавно, и без неё доступ по имени контейнера может отдавать 403.

Секреты: используйте `secrets:` и `*_FILE`, где образ это поддерживает. Если нет, делайте entrypoint-обёртку, которая читает файл в env только для процесса. Не кладите ключи в `environment:` через `.env` в одном месте: `docker inspect` покажет их любому с доступом к Docker.

Зависимости: `depends_on: condition: service_healthy` управляет только порядком старта, он не перезапускает при падении зависимости. 1MCP должен переживать недоступность бэкендов и подключаться позже. Порядок «portainer первым стеком» оставьте как отдельный проект.

Обновления: фиксируйте `image: name:tag@sha256:...`. Делайте обновление вручную по расписанию с Renovate или скриптом, который предлагает diff в git. Не используйте Watchtower автообновление для ядра. Перед обновлением Authelia, Kuma, NPM — бэкап тома. Для отката храните прежний digest в git.

## 3) Ошибки и риски

- **Плоская сеть.** Один взломанный MCP или Playwright имеет доступ к Authelia, Portainer и Docker API. Нужна сегментация.
- **Playwright как точка SSRF.** Headless-браузер, управляемый LLM, может ходить на внутренние адреса (`172.30.x`, `127.0.0.1` хоста, cloud metadata, тоннельные форварды на ноутбук). Нужны egress-правила: блок RFC1918 и ваших подсетей в `DOCKER-USER`, оставив только интернет. Это самый реальный вектор.
- **Prompt injection.** LLM-агент (dsh) с доступом к Яндекс 360 (почта, диск, календарь), Вики и Docker/Portainer MCP может быть направлен вредоносным контентом страницы или письма. Разделите профили 1MCP (presets): «чтение» и «администрирование». Docker/Portainer MCP не должен быть в профиле, который видит dsh по умолчанию, и действия с записью требуют подтверждения человеком.
- **Яндекс OAuth-токены.** Они живут в заголовках конфига 1MCP. Токены истекают, поэтому нужен процесс ротации и хранения вне git. Минимальные scope. Не пишите их в `mcp.json` в git, даже в зашифрованном виде без плана.
- **Docker/Portainer MCP через socket-proxy.** Любая запись в Docker API (создать контейнер с bind-mount `/`) равна root на хосте. Для MCP оставляйте только чтение.
- **Тоннель с ноутбука.** Компрометация сервера даёт обратный путь на ноутбук (RDP). Ограничьте `PermitListen` и не оставляйте форвард RDP постоянно включённым.
- **Лимиты.** 8 vCPU и 32 ГБ хватит, но без лимитов Playwright и code-server съедят память и убьют остальное OOM-killer'ом. Задайте `mem_limit`, `cpus`, `pids_limit`, и `oom_score_adj` для критичных сервисов (Authelia, NPM). Добавьте swap или `vm.overcommit` по необходимости. Диск 240 ГБ: следите за ростом `/var/lib/docker`, логами, кэшем Playwright, образами. Включите `docker system prune` по таймеру с осторожностью (не трогать тома) и ротацию логов на уровне daemon.json.
- **Healthcheck.** Минимальные образы часто не содержат `curl`/`wget`, поэтому healthcheck молча «unhealthy». Используйте `node -e`, `wget` из busybox либо встроенный бинарник сервиса (`authelia healthcheck` существует). Для NPM и Kuma проверьте, что есть встроенный healthcheck, не дублируйте.
- **Тома.** Смешение bind и named томов без плана. Дайте правила: данные сервисов в named-томах, конфиги ro bind из git, секреты в `./secrets`. Следите за UID владельцев (SQLite Authelia, Kuma). Не монтируйте весь `/home` или корень workspace в несколько контейнеров с записью.
- **Authelia 4.39.28** и **Node 24.22.3**: версии нужно подтвердить на реестрах. Если тега нет, `pull` упадёт, и это лучше выяснить до реализации. Так же проверьте, что Node 24 — LTS (у чётных версий LTS обычно с октября).
- **Сроки LE:** NPM продлевает сертификаты сам. Проверьте, что порт 80 остаётся доступным для HTTP-01 при ваших фаервол-правилах.

## 4) Упрощение

- **Упаковка MCP.** Принцип верный в части: remote HTTP (Яндекс, Вики, Context7) — это просто записи в `mcp.json`, контейнеров не надо. Playwright и Serena как отдельные HTTP-контейнеры уместны, так как им нужны тяжёлые зависимости и изоляция. Sequential Thinking как stdio внутри 1MCP допустим, он лёгкий и без побочных эффектов. Но тогда образ 1MCP должен содержать пакет с пином, иначе `npx -y` скачает его при старте. Заранее установите его в образ и вызывайте бинарь напрямую, не `npx -y`. Это же касается Context7, если вы запускаете его локально, а не remote: у Context7 есть remote-эндпоинт, и он проще.
- **Serena.** Serena работает с кодом проекта и нужен ей доступ к workspace. Там её права на запись должны совпадать с политикой агента. Если её LSP-серверам нужны языковые рантаймы, образ получается тяжёлым, поэтому держите его отдельным. Проверьте поддерживаемый HTTP-транспорт (streamable HTTP или SSE) у выбранной версии и что 1MCP умеет подключаться именно к нему.
- **Что убрать на первом этапе:**
  - контейнер tunnel (это настройка sshd + клиентский скрипт);
  - portal как отдельный контейнер (статика в NPM или в Authelia-домене);
  - Dozzle или Kuma: оставьте один из них на старте (Kuma для аптайма, `docker logs` для логов);
  - второй socket-proxy: начните с одного read-only;
  - отдельный `dispatcher`, пока не определено, что он делает.
- **Структура репозитория:** один `compose.yaml` на слой (`core`, `mcp`, `tools`) через `include:`, общий `x-hardened`, `.env.example` без значений, `secrets/` в `.gitignore`, `digests.lock` с пинами. Portainer — отдельный проект.
- **Порядок внедрения:** сначала сети, NPM, Authelia и бэкап с тестовым восстановлением, потом тоннель, потом 1MCP с одним безопасным бэкендом (Context7). Остальные MCP добавляйте по одному, начиная с чтения. Playwright и Docker/Portainer MCP — в последнюю очередь, после настройки egress-правил.

Какой «наш поисковый MCP и мост к данным» вы имеете в виду: самописные сервисы? От их аутентификации и доступа к БД зависит, в какую сеть их ставить, и это стоит уточнить до проекта.

https://marketplace.microsoft.com/et-ee/product/cloudimg1647283583153.nginx-proxy-manager-authelia
https://docs.maintenant.dev/features/mcp/
https://github.com/1mcp-app/agent
https://www.authelia.com/integration/proxies/skipper/
https://docs.1mcp.app/guide/installation
https://github.com/mcp-research/1mcp-app__agent
https://go.libhunt.com/authelia-latest-version
https://docs.1mcp.app/reference/architecture
https://docs.1mcp.app/
https://docs.1mcp.app/guide/getting-started
https://www.scribd.com/document/596285884/Setup-Authelia-to-Work-With-Nginx-Proxy-Manager
https://github.com/orgs/authelia/packages/container/package/authelia
https://lobehub.com/mcp/mostafaraafat91-mcp-playwright
https://www.reddit.com/r/unRAID/comments/11dz08v/has_anyone_put_authelia_in_front_of_nginx_proxy/
https://wiki.opensourceisawesome.com/books/authelia/page/install-authelia-for-authentication-in-front-of-your-web-apps/revisions/80/changes

## Маршрутизация/квота (метаданные ответа)

Routing: auto | pro | standard intent
Reason: Standard query — pro healthy (195/300)
Quota: Pro 195 | Research 20 | Labs 25 | Agent 0
Downgraded: No

[Conversation ID: 9ae4a011-96b7-4d1c-ab0a-6a9ba427c316]
