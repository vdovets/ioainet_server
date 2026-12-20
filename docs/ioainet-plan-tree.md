# Дерево плана ioainet: блок → подблок → шаги

Статус: рабочее дерево; после **каждого шага** отмечаем `[x]`, пишем дату/итог и короткое
сообщение владельцу. Статусы: `[x]` сделано, `[ ]` не начато, `[~]` в работе/ждёт.
Правила: [ioainet-operations-rules.md](ioainet-operations-rules.md). Открытие сессии 2:
[docs/sessions/2026-12-19-ioainet-stack-rules-2.md](sessions/2026-12-19-ioainet-stack-rules-2.md).

## 0. Готово / старт

### 0.1 reg.ru и почта
- [x] `info@ioainet.io` открыт; `security@ioainet.io` — псевдоним; вебмастер сменён на `info@`.
- [x] 14 A-записей → `212.108.82.12`, TTL 300: agents, auth, beszel, code, core, git, hooks, infra, logs, new-api, nginx, status, school, **dsh**; `dsh.ioainet.io` — DSH; `agents` — резерв под идею.
- [x] DKIM (`dkim._domainkey`) и DMARC (`p=none; aspf=r; sp=none`) опубликованы; `billing-ping` оставлен.
- [x] **DMARC `rua=mailto:info@ioainet.io`** — добавлен и подтверждён публичным DNS (вечер 19.12).

### 0.2 GitHub
- [x] Deploy key добавлен, remote SSH, push выполнен.
- [x] PAT получен; `node scripts/github-repo-setup.mjs` применён: описание, топики, 10 labels, защита `main` (без force-push/удаления).
- [ ] Social preview загрузить вручную (`assets/stratum/branding/github-social-preview-1280x640.png`); PAT отозвать после настройки.
- [ ] Закрепить за сессией 2 свежий `HEAD` и проверить `git status`/`origin/main`.

### 0.3 Правила, Хронос, доступ
- [x] Правила визуального управления — [ioainet-operations-rules.md](ioainet-operations-rules.md); сессия 2 — [промт](sessions/2026-12-19-ioainet-stack-rules-2.md).
- [x] Chronos MVP-1 `scripts/chronos-event.mjs`; 3 календаря (Яндекс/iOS CalDAV) — позже.
- [~] **Hostkey:** сервер `212.108.82.12` (id `21258`, VPS 8 vCore/32GB/240GB NVMe, NL, `rent`); API-токен `ioainet_io_agent` в `secrets/hostkey_api_key` работает (155 прав на сервер 21258). 20.12.2026 00:33 MSK: переустановка завершена (`reinstall: ""`, OS `Ubuntu 26.04`, snapshots пусты); SSH `root@22` по ключу работает (hostname `ioainet-io`); host key сменился → `KNOWN_HOSTS=/root/ioainet_io/var/known_hosts`; пароль root был просрочен и сменён `scripts/ioainet-root-key-install.sh` (новый — в `secrets/root_password`). Промт сессии 4 — [2026-12-20-ioainet-stack-rules-4.md](sessions/2026-12-20-ioainet-stack-rules-4.md). На сервере: `ioainet` нет, UFW нет, TZ Amsterdam, Docker CE 29.10.2 уже установлен и активен, `/opt/stacks` нет.

## 1. Доступ и периметр

### 1.1 Hostkey / SSH
- [x] 1.1.1 Ключ `ioainet-server-access-20261219` установлен на `root@212.108.82.12:22` (20.12.2026 00:33 MSK: скрипт `ioainet-root-key-install.sh` зашёл по паролю root из `secrets/root_password`, сменил просроченный пароль и добавил ключ; вход по ключу проверен — `KEY_LOGIN_OK`, `ioainet-io`).
- [x] 1.1.2 Проверить `ssh -p 2222 ioainet@212.108.82.12` (только ключ), `hostname`, ОС, RAM/диск, TZ `Europe/Moscow`. (20.12.2026 00:37 MSK: вход `ioainet@2222` по ключу работает, hostname `ioainet-io`, Ubuntu 26.04.1 LTS, 8 vCPU/30Gi RAM/216G свободно, TZ `Europe/Moscow`; `root@22` закрыт.)
- [x] 1.1.3 Снапшот «clean-01» у провайдера; зафиксировать консоль/снимок для отката. (20.12.2026 00:36 MSK: создан через Hostkey API — `Snapshot with name clean-01 sucessfully created`.)
- [x] 1.1.4 Read-only инвентаризация: порты, UFW, Docker, `sshd -T`, свободные порты 80/443/2222/3389. (20.12.2026: `docs/snapshots/ioainet-inventory-2026-12-20.md`; на входе sshd 22/root, UFW нет, Docker CE 29.10.2 + Compose 5.8.1, 80/443/2222 свободны.)

### 1.2 Hardening хоста
- [x] 1.2.1 Обновления ОС; `unattended-upgrades` только безопасность; `fail2ban`/`chrony`. (20.12.2026 00:37 MSK: dist-upgrade выполнен; chrony/fail2ban/ufw/unattended-upgrades установлены; автообновление security-origins, автоперезагрузка выключена.)
- [x] 1.2.2 SSH: только ключ, `PermitRootLogin no`, `PasswordAuthentication no`, `AllowUsers ioainet`; вторая сессия до закрытия. (20.12.2026: root@22 закрыт, sshd на 2222, PermitRootLogin no, AllowUsers ioainet, MaxAuthTries 3; вторая сессия проверена, таймер отката остановлен. 01:15 MSK: найден override `50-cloud-init.conf` (`PasswordAuthentication yes`) — исправлен, добавлен `00-ioainet-auth.conf`; `sshd -T` теперь `passwordauthentication no`, reload выполнен.)
- [x] 1.2.3 UFW/провайдер: снаружи 2222/80/443; `DOCKER-USER` (IPv4/IPv6); проверить внешним сканом. (20.12.2026: UFW deny incoming, открыты 2222/80/443; DOCKER-USER v4+v6: allow 80/443 + established/bridge, остальное DROP; внешний скан — открыты только 2222/80/443.)
- [~] 1.2.4 Пользователь `ioainet` с sudo по необходимости; агент — не root; 2FA на Hostkey; recovery-коды офлайн. (20.12.2026: пользователь `ioainet` создан с sudo; 2FA Hostkey и recovery-коды — за владельцем.)
- [~] 1.2.5 Уведомление о каждом SSH-входе по ключу (sshrc/PAM → email/Telegram) — после доступа; Hostkey сам при SSH-входе письмо не шлёт. (20.12.2026: `/etc/ssh/sshrc` пишет вход в journald tag `ioainet-ssh`; Telegram-бот не настроен — `/etc/ioainet/notify.conf` пуст.)

### 1.3 Тоннель / мост
- [ ] 1.3.1 Отдельный shell-less пользователь тоннеля, `GatewayPorts no`, `permitlisten`; проверить `sshd -T`.
- [~] 1.3.2 `bridge.sh`/`.ps1`/`.bat` с `-L 13389`, при необходимости `-D 1080`; тест входа в будущий XRDP. (20.12.2026: готов простой `infra/tunnel/ioainet-tunnel.bat` — локальные форварды `-L 9443` Portainer, `-L 8081→81` NPM, `-L 8443→443`, `-D 1080` SOCKS5; ключ устройства `ioainet_tunnel_win_ed25519`; проверено: Portainer 200, NPM 200, core 200, SOCKS core 200. Reverse-мост/`-L 13389` — позже.)
- [ ] 1.3.3 Файл-комбайн нового устройства (одноразовый ключ) — по потребности; запись в `chronos`.

## 2. Первые контейнеры

> **20.12.2026 01:14 MSK — полный сброс по требованию владельца (без бэкапа):** containers `portainer`/`npm`/`portal`, их тома (`portainer_data`, `npm_data`, `npm_letsencrypt`), сети/образы и `/opt/stacks` удалены; аккаунты Portainer/NPM и их секреты удалены. Сохранены хост-hardening, SSH 2222 и тоннель. Следующий шаг: чистый Portainer → регистрация админа владельцем → API-токен владельца → дальнейшие стеки через Portainer API.

### 2.1 Portainer
- [x] 2.1.1 Проверить актуальный тег+digest `portainer/portainer-ce`; compose с комментариями, pinned digest, healthcheck, лимиты; 9443 только `127.0.0.1`/тоннель. (20.12.2026 01:19 MSK: чистый Portainer 2.45.6 поднят заново, healthy, loopback `https://127.0.0.1:9443` → 200; администратор НЕ создан — ждёт регистрации владельца; секреты аккаунтов не создавались. 20.12.2026 02:10 MSK: владелец создал администратора и API-токен — шаг закрыт.)
- [x] 2.1.2 Бэкап/откат; поднять через bootstrap; 2FA; свой admin; отдельный API-токен для агента (600). (20.12.2026 01:35 MSK: владелец САМ создал администратора Portainer и API-токен; токен сохранён в `secrets/portainer_api_token` 600, проверен через API: admin, Role 1; endpoint local id=3; 2FA в Portainer CE нет. 20.12.2026 02:10 MSK: шаг принят — bootstrap/токен/проверка есть.)
- [x] 2.1.3 Проверить: UI через тоннель, порт снаружи закрыт, контейнер healthy, запись в `chronos`. (20.12.2026 01:35 MSK: Portainer healthy, 127.0.0.1:9443 отвечает 200, снаружи закрыт; UI у владельца; `chronos`-тома нет. 20.12.2026 02:10 MSK: запись — `var/ops-journal.log`; chronos-тома на машине пока нет.)

### 2.2 Nginx Proxy Manager (NPM)
- [x] 2.2.1 Compose: 80/443 наружу; админка 81 только loopback/тоннель; pinned digest; комментарии; `DOCKER-USER`; бэкап/откат. (20.12.2026 01:35 MSK: NPM развёрнут через Portainer API стеком `nginx` — stack id=1, endpoint id=3, через токен владельца; контейнер healthy, 80/443 наружу, 81 на 127.0.0.1; администратор NPM НЕ создан — ждёт регистрации владельцем.)
- [x] 2.2.2 Поднять; свой admin/2FA; Let's Encrypt; проверить 80→443, сертификаты, внешний скан. (20.12.2026 01:35 MSK: NPM поднят; администратор НЕ создан — регистрацию и 2FA делает владелец; 20.12.2026 02:13 MSK: владелец создал admin+2FA; LE для core.ioainet.io выдан через агентскую сессию NPM (id=1, до 2027-03-19); core: HTTP→HTTPS 301, снаружи HTTPS 403; внешний скан — только 2222/80/443.)
- [x] 2.2.3 **NPM-хост `core.ioainet.io`** (тоннель/SSO/ACL) и базовый proxy на будущий portal — сразу после NPM. (20.12.2026 02:13 MSK: ACL «Tunnel only» id=1 (127.0.0.1/32, 172.16.0.0/12, 212.108.82.12/32), LE cert id=1, proxy host id=1 core→portal:80 (ssl_forced, ACL, HTTP/2); создано скриптом `ioainet-npm-core-setup.sh` через агентскую сессию; бэкап `/opt/backups/npm-20261219T231150Z`.)

### 2.3 core.ioainet.io (сразу после NPM)
- [x] 2.3.1 Поднять лёгкий `portal` (страницы `core`, `stacks`, `control`, `chronos`); только внутри; NPM-хост `core`. (20.12.2026 02:12 MSK: стек `portal` id=2 развёрнут через Portainer API (endpoint 3), контейнер healthy; статика `/opt/stacks/portal/html`; порт наружу не публикуется; скрипт `ioainet-deploy-portal-via-portainer.sh`.)
- [x] 2.3.2 Доступ: тоннель + SSO 2FA (Authelia — шаг 3.1); до этого NPM ACL «Tunnel only». (20.12.2026 02:13 MSK: ACL «Tunnel only» активен; через тоннель 200; Authelia SSO 2FA — этап 3.1.)
- [x] 2.3.3 Проверить: `core` открывается через тоннель, снаружи 401/403, TLS валиден; запись в `chronos`. (20.12.2026 02:13 MSK: снаружи HTTPS 403 / HTTP 301, через тоннель 200 (forward и SOCKS), TLS Let's Encrypt валиден (до 2027-03-19), порты 2222/80/443; запись — `var/ops-journal.log`; скрипт `ioainet-verify-core.sh`.)
- [~] 2.3.4 Страница прогресса: ссылка на это дерево/статусы; обновлять после каждого шага. (20.12.2026 02:13 MSK: на `core.html` добавлен блок «Статус» за 20.12.2026; автообновление статусов по шагам — позже.)

## 3. Каркас админки и данных

### 3.1 Authelia
- [x] 3.1.1 Compose с pinned digest; SQLite+storage key в бэкапе; конфиг ro из Git; секреты 600/Env. (20.12.2026 02:48 MSK: стек `auth` id=4 развёрнут через Portainer API, `authelia` healthy; секреты 600, `validate-config` OK, бэкап NPM `/opt/backups/npm-20261219T234809Z`.)
- [~] 3.1.2 NPM forward-auth для `core`/`dsh`/админок; trusted proxies/authz endpoint; без Custom Locations; тест 2FA. (20.12.2026 03:05 MSK: `core` — включено и проверено: через тоннель 302 → `auth.ioainet.io`, `auth` 200 (Authelia), снаружи оба 403, TLS валиден, ACL-зеркало совпадает, порты 2222/80/443; Advanced-конфиг `core` вставлен владельцем в NPM UI. 20.12.2026 03:15 MSK: Portainer за NPM `infra.ioainet.io` — готово: стек `nginx` id=1 + сеть `portainer_default`, LE id=4, proxy host id=4 → https://portainer:9443 (WebSockets, ACL); по прямому разрешению владельца («дал полные права в сессии») агент применил `infra.conf` через временную роль admin агентской учётки (БД-бэкап `/opt/backups/npm-tempadmin-20261220T001320Z`, `roles` возвращены `[]`, GET /users → 403); Authelia: добавлено правило `infra.ioainet.io` two_factor, применено (`ioainet-authelia-apply-config.sh`); `verify-infra` OK (302→auth, снаружи 403), `verify-core` OK. 20.12.2026 03:35 MSK: владелец зарегистрировал TOTP (код подтверждения личности выдан из файлового уведомления `/opt/stacks/auth/data/notification.txt`, SMTP-нотификатор не настроен) и вошёл с 2FA: `core` через тоннель 200 (портал), `infra` Portainer API 200 — тест 2FA пройден. Осталось: `dsh`/остальные админки; 3.1.3 бэкап/restore.)
- [x] 3.1.3 Backup/restore Authelia+SQLite; проверить вход после восстановления. (20.12.2026 03:42 MSK: скрипт `scripts/ioainet-authelia-backup-drill.sh`; бэкап `/opt/backups/authelia-20261220T004259Z` — SQLite online-backup + storage key + session secret + config/users + notification + stack-file, manifest sha256, 700/600; restore-drill: integrity ok, totp=1, validate-config OK, storage encryption SUCCESS, временный контейнер `--network none` health OK, `/api/firstfactor` HTTP 401 на неверный пароль; production не тронут; verify-core+verify-infra OK. Полный вход владелец проверяет пароль+TOTP при реальном восстановлении.)

### 3.2 socket-proxy
- [x] 3.2.1 Read-only для Dozzle/Kuma; отдельный узкий write для Portainer; `2375` не публиковать. (20.12.2026 03:48 MSK: стек `socket-proxy` id=5 через Portainer API, healthy: `socket-proxy` — UNIX-сокет `/var/lib/ioainet/socket-proxy/docker.sock` (allowlist для Portainer: containers/images/networks/volumes/events/info/version/exec/build; swarm/plugins/secrets/configs/nodes запрещены) и `socket-proxy-clients` — TCP 2375 только во внутренней сети `ioainet_proxy_net` (per-container allowlists метками `socket-proxy.allow.*` для Dozzle/Kuma/autoheal; наружу не публикуется); образ `wollomatic/socket-proxy:1.14.0` pinned digest; `user 65534:987`, `read_only`, `cap_drop ALL`, лимиты; бэкап Portainer `/opt/backups/portainer-pre-socketproxy-20261220T004742Z`. autoheal — при развёртывании наблюдения (4.3), сейчас не запущен.)
- [x] 3.2.2 Проверить, что прямой `docker.sock` не используется; Portainer — через прокси/API. (20.12.2026 03:48 MSK: Portainer пересоздан с mount `/var/lib/ioainet/socket-proxy -> /var/run:ro` (не `/var/run/docker.sock`), healthy; API containers/version/info/stacks 200, стеки nginx/portal/auth/socket-proxy видны; тест прокси: `_ping`/version OK, `/swarm` и `POST /swarm/init` → 403, `POST /exec/.../start` → 200; прямой сокет :ro только у `socket-proxy` и `socket-proxy-clients`; verify-core+verify-infra OK.)

### 3.3 Бэкап и восстановление
- [x] 3.3.1 restic: пароль/ключ офлайн, внешний диск/Яндекс Диск, 3-2-1; расписание. (20.12.2026 04:21 MSK: владелец выдал OAuth-токен со страницы MCP Диска (client_id `da1cbaa895264f08a7f883ba39427032`) — токен проверен: HTTP 200, аккаунт stratum@stratum.is, папка `ioainet-backups` есть; секреты `/root/.restic-pass` и `/root/yandex-token` (600). Установлены restic 0.18.1 + rclone 1.60.1 (`scripts/ioainet-restic-setup.sh`); rclone remote `yd` в `/etc/ioainet/rclone.conf` (600, узел refresh_token=unused + expiry 2099, чтобы rclone не делал refresh); репозитории `/opt/backups/restic` и offsite `rclone:yd:ioainet-backups/restic`; таймеры: бэкап ежедневно 03:30 MSK, restore-drill 1-го числа 04:30 MSK; старые папки Диска `stratum-backups`/`stratum-restic` не тронуты.)
- [x] 3.3.2 `restic check` + пробный restore в отдельную папку; записать RTO/RPO; алерт при сбое. (20.12.2026 04:22 MSK: первый бэкап `6589e337` (staging 576K, 49с), copy + restic check local/remote OK, retention 7 daily/4 weekly/6 monthly + prune; restore-drill из offsite `72737b47`: 25с, MANIFEST sha256 OK, SQLite integrity ok (Authelia, NPM), portainer.db, portal/html и auth config в tar, letsencrypt live — OK. RPO ≤ 24ч (ежедневно 03:30 или ручной запуск); RTO текущего объёма ~25с (цель ≤ 30 мин); статусы `/var/lib/ioainet/backup-status.json` и `restore-drill-status.json`, лог `/var/log/ioainet-restic.log`; проверка токена перед каждым бэкапом (401 → стоп с понятной ошибкой). Алерт при сбое: systemd fail + статус + journald; внешний канал (Kuma/Telegram/почта) — на этапе наблюдения/бота, пока нет.)
- [x] 3.3.3 Проверить восстановление NPM/Portainer/portal; только после этого — DSH. (20.12.2026: проверено restore-drill из offsite: NPM `database.sqlite` integrity ok + keys/данные/letsencrypt в tar; Portainer `portainer.db` в tar; portal `html/index.html` и конфиг Authelia в tar; staging SQLite online-backup и короткий stop/start Portainer; полный restore-drill выполнен; можно переходить к DSH 4.1.)

## 4. Агенты и код

### 4.1 DSH (`dsh.ioainet.io`)
- [x] 4.1.1 Тонкий образ официального DSH (pin версии/digest); workspace `/srv/ioainet/volume`; секреты 600/Env. (20.12.2026 04:44–04:52 MSK: образ `ioainet/dsh:0.3.0-rc.4` собран на сервере (`docker build --network host`, т.к. дефолтная bridge-сеть контейнеров без DNS из-за DOCKER-USER; user-defined сети DNS ок); база `node:24.22.3-bookworm-slim` pinned digest + официальный npm `@deepseek-ai/dsh@0.3.0-rc.4` (`dsh --version` = 0.3.0-rc.4); `infra/dsh/Dockerfile`, `docker-compose.yml`; стек `dsh` id=6 через Portainer API: статический IP 172.19.0.50 в `ioainet_net` (DSH требует конкретный IP, 0.0.0.0 запрещён), `--trusted-host dsh.ioainet.io --public-url https://dsh.ioainet.io/`, порт наружу не публикуется; `/opt/stacks/dsh/home` и `/srv/ioainet/volume` 1000:1000 700; healthy; HTTP 401 на `172.19.0.50:3080` с Host dsh.ioainet.io; launch URL сохранён в `/root/dsh-launch-url.txt` (600); секреты моделей владелец вводит в UI)
- [x] 4.1.2 NPM-хост `dsh.ioainet.io` → dsh:3080; только тоннель+SSO; проверить вход/сессии через тоннель. (20.12.2026 04:55–05:07 MSK: NPM-хост id=5 + LE-сертификат id=5 (до 2027-03-20), ACL «Tunnel only» id=1, `allow_websocket_upgrade=true`, forward http://dsh:3080; правило Authelia `dsh.ioainet.io: two_factor` применено; Advanced-конфиг `infra/nginx/advanced/dsh.conf` применён скриптом временной роли admin агентской учётки NPM `scripts/ioainet-npm-apply-dsh-advanced-tempadmin.sh` (по плану 4.1 «владелец/скрипт временной роли»; бэкап БД `/opt/backups/npm-tempadmin-20261220T020532Z`, роль возвращена `[]`, GET /api/users → 403; первая попытка выявила дубли `proxy_http_version`/`proxy_read_timeout` с `snippets/proxy.conf` → скрипт откатил конфиг, добавлен `infra/nginx/snippets/proxy-dsh.conf` с таймаутами 3600с; после исправления PUT 200/reload OK); `verify-dsh` OK: снаружи 403, через тоннель 302→auth, auth 200, TLS валиден, dsh healthy/без портов; verify-core/verify-infra OK. DSH UI проверен по launch token: 303 + Set-Cookie → 200 «DeepSeek Harness»; launch URL выдан владельцу локально в `var/dsh-launch-url.txt` (600, gitignored, не в чат/логи). Вход с Authelia 2FA и ключи моделей — владелец.)
- **4.1.2 подтверждение владельца (20.12.2026 05:11 MSK, «готово»):** владелец вошёл в DSH через Authelia 2FA и ввёл ключ модели; профиль: `/opt/stacks/dsh/home/.credentials.yaml` 600, 983 байта, mtime 05:11; лог DSH: `[llm-deepseek-api-key] model listing from https://api.deepseek.com/models loaded 2 model(s), skipped 0 row(s)`; `verify-dsh` повторно OK (снаружи 403, тоннель 302→auth, TLS, healthy, без портов).
- [x] 4.1.3 Safe restart/backup; обновление — копия профиля → проверка → откат; запись в `chronos`. (20.12.2026 05:00–05:02 MSK: `scripts/ioainet-dsh-maintenance.sh` — `backup [label]` (tar.gz профиля /opt/stacks/dsh/home + sha256 в /opt/backups/dsh-*), `restart` (бэкап → restart через Portainer API → healthy → HTTP → launch URL в /root/dsh-launch-url.txt 600; проверено: HTTP 204, healthy), `update <version> [--force]` (бэкап профиля и stack-файла → сборка образа `--network host` → `dsh --version` → PUT стека через Portainer API → healthy/версия в контейнере/HTTP → автооткат stack-файла при ошибке; проверено `update 0.3.0-rc.4 --force`: HTTP 200, healthy); профиль входит в restic (opt-stacks + /srv/ioainet/volume); ручное восстановление — `docs/ioainet-dsh.md`; chronos-события — `var/chronos/events.jsonl` (локальный MVP-1, стек chronos позже). DSH внутри проверен: launch token → 303 + Set-Cookie → UI 200 `<title>DeepSeek Harness</title>`. ОСТАЛОСЬ по 4.1: NPM Advanced-конфиг владельцем → verify-dsh → вход/ключи моделей владельцем.)

### 4.2 1MCP
- [x] 4.2.1 1MCP Agent внутри `proxy_net`; конфиг без секретов; профили/пресеты; наружу не публиковать. (20.12.2026 ~05:55 MSK: стек `mcp-proxy` id=14 через Portainer API; официальный `ghcr.io/1mcp-app/agent:v0.41.0` pinned digest + `@modelcontextprotocol/server-sequential-thinking@2.2.2` (образ `ioainet/mcp-proxy:0.41.0`); 1MCP в `ioainet_proxy_net` (internal) + отдельная egress-сеть `ioainet_mcp_egress_net`; клиентский вход — nginx-шлюз `mcp-gateway` (nginx 1.27-alpine pinned, только proxy_net, read_only/non-root/cap_drop, переписывает Host на `localhost:3050` из-за host allowlist 1MCP); порты наружу не публикуются; конфиг `/opt/stacks/mcp-proxy/config/{mcp.json,config.toml,presets.json}` без секретов: Context7 (анонимно) + sequential-thinking, теги/пресеты `vscode-ro`/`dsh`, auth OAuth 2.1 + tag-scope validation + lazy tools (`tool_list/tool_schema/tool_invoke`), admin-консоль выкл.; user 1000:1000, cap_drop ALL, no-new-privileges, лимиты (read_only выкл.: 1MCP пишет при старте), без docker.sock; скрипты `ioainet-mcp-deploy.sh`, `ioainet-mcp-maintenance.sh` (`backup|restart|update-compose`), `ioainet-mcp-token-refresh.sh`; проверено: healthy, `/health/ready` 200, `/mcp` без токена 401, Host через шлюз→401, CLI-токен, initialize, lazy tools, tool_list (context7+sequential-thinking), tool_invoke OK; `verify-core`/`verify-infra`/`verify-dsh` OK.)
- [x] 4.2.2 Проверить MCP-инструменты, права, egress; без docker.sock у агента; HITL на изменяющее. (20.12.2026 ~05:55 MSK: DSH подключён к 1MCP через `http://mcp-gateway:3050/mcp` (`@deepseek-ai/dsh-mcp-client`, `mcp-1mcp`, `serverName=oneup`, Bearer из Portainer stack env `MCP_PROXY_TOKEN`, CLI-токен 7 суток; профиль DSH `cordis.patch.yml`, сеть `ioainet_proxy_net`; скрипт `ioainet-mcp-dsh-integrate.sh` с бэкапом/откатом). Проверено из контейнера DSH: DNS `mcp-gateway` → 172.20.0.4, initialize 200 + session, tools/list = 3 мета-инструмента, tool_list видит оба backend, tool_invoke sequential-thinking 200/result. Секреты в compose/git не попали; egress только у `mcp-proxy` в отдельной сети (allowlist по доменам — долг); docker.sock агенту не монтируется. HITL: подключены только read-only инструменты; изменяющие MCP (Yandex и др.) — только после политики HITL/подтверждений. Ротация токена: `ioainet-mcp-token-refresh.sh` (проверено).)

### 4.3 code-server / наблюдение
- [x] 4.3.1 code-server: только тоннель+SSO; non-root/cap_drop/лимиты; Kilo Code/Continue по реестру. (20.12.2026 ~06:10 MSK, агентская часть: стек `code` id=24 healthy, `codercom/code-server:4.146.0` pinned digest; user 1000:1000, cap_drop ALL, no-new-privileges, read_only+tmpfs, лимиты, без docker.sock; сети portainer_default+ioainet_proxy_net (в ioainet_net не входит); workspace `/srv/ioainet/volume`→`/home/coder/workspace`, home `/opt/stacks/code/home`; `--auth none` (единственный вход NPM+Authelia), `--disable-telemetry --disable-update-check`; NPM code.ioainet.io id=11, LE cert id=6, ACL «Tunnel only», advanced `infra/nginx/advanced/web-sso.conf`; Authelia rule two_factor; снаружи 403, через тоннель 302→auth; verify-core/infra/dsh OK; бэкапы Portainer `/opt/backups/43-deploy-20261220T030417Z`, NPM `/opt/backups/43-web-20261220T030859Z`. Скрипты: `ioainet-43-deploy.sh`, `ioainet-43-web-setup.sh`, `ioainet-43-web-cleanup.sh`. ОСТАЛОСЬ владельцу: Kilo Code/Continue — только после аудита по реестру (сейчас не устанавливались); MCP в VS Code — нужен узкий tag-scoped токен 1MCP `vscode-ro`, all-scope CLI-токен не давать.)
- [x] 4.3.2 Dozzle/Kuma/Beszel: тоннель+SSO; health/алерты; проверить, что секреты не текут в логи. (20.12.2026 ~06:10 MSK, агентская часть: стек `monitor` id=25 healthy — kuma `louislam/uptime-kuma:2.5.12` pinned, dozzle `amir20/dozzle:v8.14.12` pinned (read_only, user 65532, Docker API через socket-proxy-clients; per-container allowlist GET/HEAD только чтение; auth none за Authelia; actions/shell выкл.), autoheal pinned digest `willfarrell/autoheal@sha256:32c8af3a…` (тег 1.2.0 не умеет TCP DOCKER_SOCK; GET /containers/json + POST /containers/*/restart, лечит только `autoheal=true`; user 1000, read_only); стек `beszel` id=26 — Hub `henrygd/beszel:0.21.2` pinned (user 1000, read_only, healthcheck `/beszel health`); NPM status.ioainet.io id=12, logs.ioainet.io id=13, beszel.ioainet.io id=14, LE cert 10/11/12, ACL, advanced web-sso.conf; Authelia rules two_factor; снаружи 403, тоннель 302→auth; портов наружу нет; все healthy; лог-скан секретов 0 совпадений; socket-proxy allowlists активны, 403/denied нет; Beszel `/api/health` 200; verify-core/infra/dsh OK. Долги/владельцу: Kuma admin+мониторы+алерты (Telegram @ioainet_tg_bot, email ioainet_alert@stratum.is), Beszel admin + Add System → beszel-agent (KEY/TOKEN/HUB_URL; без docker.sock, LISTEN не публиковать), autoheal-метки существующим стекам (dsh/mcp-proxy/gateway/authelia/npm/portal/portainer), HSTS для новых хостов, online-backup SQLite Kuma/Beszel. Подробно — `docs/ioainet-monitoring.md`.)


## 5. Desktop

### 5.1 XRDP
- [ ] 5.1.1 XRDP+XFCE: `port=tcp://127.0.0.1:3389`; ufw 3389 не открывать; отдельный непривилегированный пользователь.
- [ ] 5.1.2 Пароль пользователя — владелец; лимиты; без docker.sock/секретов/полного `/srv`; отключить лишний проброс.
- [ ] 5.1.3 Через тоннель `-L 127.0.0.1:13389:127.0.0.1:3389` проверить RDP; внешний скан 3389 закрыт.

### 5.2 Guacamole (позже)
- [ ] 5.2.1 Только при реальной потребности; внутренняя сеть; за тоннелем+Authelia; `desktop` DNS-резерв без A.
- [ ] 5.2.2 Проверить производительность; при плохой — разбирать сеть/тоннель, не публиковать 3389.

## 6. Витрины, школа, журнал

### 6.1 school
- [ ] 6.1.1 school-стек; NPM Access List; TLS; проверить снаружи/изнутри; без админ-доступа наружу.
- [ ] 6.1.2 Проверить учебные материалы/прогресс; запись в `chronos`.

### 6.2 spiral.stratum.is
- [ ] 6.2.1 Перенести сайт; DNS A в зоне `stratum.is` → `212.108.82.12` (отдельно, с TTL/откатом).
- [ ] 6.2.2 Проверить TLS/страницы; старый сайт не ломать до переключения.

### 6.3 journal / counter / sites
- [ ] 6.3.1 counter: деплой только после решения; DNS-резерв `counter` без маршрута; публичный доступ — по ACL/SSO.
- [ ] 6.3.2 Витрины/страницы портала — по [portal-rules.md](portal-rules.md); версии/хеши/антидубли.
- [ ] 6.3.3 `ioainet.tech` + юр. страница — **в самом конце**, после бота/журнала; reg.ru.

## 7. VPN (долг; в конец работ по стекам)

### 7.1 Имена/порты
- [ ] 7.1.1 Придумать имена **без `vpn`/`vpn-*`** (РКН/блокировки); DNS не заводить до решения.
- [ ] 7.1.2 Решить порты/SNI/режим: 443/NPM/Authelia не трогать; 8443 только по решению; target/SNI — валидный.
- [ ] 7.1.3 Отдельное 2-е мнение/проверка; stop/go-критерии; внешний скан IPv4/IPv6.

### 7.2 Стеки
- [ ] 7.2.1 WireGuard/AmneziaWG: отдельная сеть, ключи на устройство, только интернет, без доступа к docker-сетям/админкам.
- [ ] 7.2.2 Xray/3x-ui: панель loopback/тоннель; новые UUID; один активный VPN-порт; DOCKER-USER.
- [ ] 7.2.3 Проверить: снаружи только разрешённый порт; из VPN нет доступа к внутренним; отзыв ключа/UUID работает.

## 8. Финал и аудит

### 8.1 Проверки
- [ ] 8.1.1 Внешний скан TCP/UDP IPv4/IPv6; только 2222/80/443 (+ VPN-порт по решению).
- [ ] 8.1.2 Restore-drill всех критичных данных; 2FA/аварийный доступ; PAT/ключи/сессии — ревизия.
- [ ] 8.1.3 Секреты не в Git/README/логах; `links-check`/`scripts`/тесты; backup/rollback актуальны.

### 8.2 Приёмка
- [ ] 8.2.1 Обновить карты/README/`chronos`; закрыть долги; отчёт владельцу с прогрессом.
- [ ] 8.2.2 Решить, когда закрывать публичный SSH 2222 (после проверки тоннеля/аварийного доступа).
- [ ] 8.2.3 Финальный статус: что работает, что отложено, где риски; портал — витрина.

## Как отмечать прогресс

1. После шага: `[ ]` → `[x]`, допиши `(дата, итог)`; если ждёт — `[~]` и причину.
2. Владельцу: 1 строка «сделано → проверено → следующий шаг»; значимое — событие в `chronos`.
3. Перед изменением — правила/бэкап/откат; без подтверждения владельца не трогать DNS/порты/443/секреты.
4. Если шаг нельзя сделать без владельца — явно написать, что нужно (ключ/пароль/доступ), и не выдумывать.

## 9. Долги (владелец + агент)

- [ ] **core.ioainet.io — дополнительный NPM Access List (логин/пароль).** Владелец записал себе в долги 20.12.2026 02:17 MSK; агент принял к исполнению позже (не сейчас). Текущая защита — ACL «Tunnel only» (IP-allowlist, без логина) + тоннель; следующий шаг по глобальному плану — Authelia SSO 2FA (шаг 3.1). Сделать Access List как доп. слой после/вместе с Authelia; логин/пароль задаёт владелец скрытым вводом.
- [ ] **restic: полный переход на своё OAuth-приложение владельца («backups»).** ClientID/Client secret уже на сервере (`/root/yandex-client-id`, `/root/yandex-client-secret`, 600) и прописаны в `/etc/ioainet/rclone.conf`; нужен токен с refresh-токеном, полученный через OAuth-поток своего приложения (rclone authorize/браузер). Сейчас бэкапы работают на токене от MCP-приложения (проверяется перед каждым бэкапом; при 401/403 бэкап останавливается). Владелец 20.12.2026: «это можно сделать позже».
- [ ] **Яндекс Диск: решить, переносить ли рабочий restic-репозиторий ioainet.** Сейчас в `ioainet-backups/restic` (работает); подпапка `stratum-restic/ioainet_io` создана по просьбе владельца и пуста; перенос — после решения владельца.
- [x] **1MCP: автообновление токена (20.12.2026).** На VPS включён systemd `ioainet-mcp-token-rotate.timer` (Mon,Thu 04:10 Europe/Moscow, Persistent=true): скрипт `/usr/local/sbin/ioainet-mcp-token-rotate.sh` (репо `scripts/ioainet-mcp-token-rotate-host.sh`) на ~10–25с останавливает `mcp-proxy` (1MCP 0.41.0: file-store epoch), создаёт две сессии (DSH all-scope 7 сут + VS Code `tag:docs`,`tag:thinking` 7 сут), обновляет env `MCP_PROXY_TOKEN` стека dsh, пересоздаёт DSH, проверяет MCP initialize и preset'ы (vscode-ro=200, dsh=403), сохраняет узкий токен `/opt/stacks/mcp-proxy/secrets/vscode-ro-token` (600), удаляет старые cli-сессии; откат env+сессий при ошибке. Установка/прогон — `scripts/ioainet-43-host-setup.sh`; проверено: Result=success, dsh_mcp_initialize=ok 200, vscode_preset_status=200, dsh_preset_with_narrow_token_status=403, old_cli_sessions_removed=9. Ручной `ioainet-mcp-token-refresh.sh` оставлен. Детали/риски — `docs/ioainet-mcp.md` §9. Проверка 20.12.2026 13:25 MSK: таймер active/waiting, следующий запуск Mon 2026-12-21 04:10 MSK (Persistent=yes); первый плановый запуск ещё впереди, тестовый статус `ok` (`20261220T033410Z`); DSH MCP initialize 200.
- [ ] **1MCP: бэкенды Yandex 360/Playwright/Serena — в долгах (после второго мнения 20.12.2026).** Сейчас только Context7 + sequential-thinking (read-only). Для Yandex нужны OAuth-токены владельца (перенос из offlinenet/выдача), Playwright/Serena — отдельные контейнеры по плану; изменяющие инструменты — только после политики HITL. Решение T3: не подключать сейчас; зафиксировано в долгах.
- [ ] **1MCP: allowlist egress по доменам.** Сейчас egress-сеть отдельная (только mcp-proxy), но без доменного фильтра; при подключении изменяющих/внешних MCP — прокси с allowlist или DOCKER-USER-правила.
- [ ] **4.3 / Kuma: мониторы и алерты — владелец.** На 20.12.2026 ~06:45 MSK админ Kuma создан (БД `kuma.db` есть, `user=1`), но мониторов и уведомлений 0/0. Владельцу: открыть `https://status.ioainet.io` через тоннель+Authelia 2FA, добавить мониторы (portal/auth/dsh/npm/kuma/dozzle/beszel; для code/mcp-gateway — push/внутренний маршрут) и уведомления Telegram `@ioainet_tg_bot` + почта `ioainet_alert@stratum.is` (токены/пароли вводит владелец в UI). Проверка 20.12.2026 13:25 MSK: без изменений — `user=1`, `monitor=0`, `notification=0` (integrity ok); остаётся владельцу.
- [ ] **4.3 / Beszel: beszel-agent развёрнут, ждёт Add System владельцем (20.12.2026).** Админ Hub создан (`users=1`, `_superusers=1`), `systems=0`. Агент `henrygd/beszel-agent:0.21.2` pinned digest уже развёрнут в стеке `beszel` (id=26): `network_mode: host`, user 1000, read_only, cap_drop ALL, без `docker.sock`; `LISTEN=/beszel_socket/beszel.sock` (Unix-сокет, TCP 45876/8090 не слушаются), `KEY_FILE` — публичный ключ Hub; SSH-подключение через сокет возвращает метрики. Бэкап `/opt/backups/43-beszel-agent-20261220T034617Z`; скрипт `scripts/ioainet-43-beszel-agent.sh`. Владельцу: `https://beszel.ioainet.io` → Add System → Host/IP `/beszel_socket/beszel.sock` (SSH-режим; KEY/TOKEN/HUB_URL не нужны), проверить статус `up`. Проверка 20.12.2026 13:25 MSK: без изменений — `users=1`, `_superusers=1`, `systems=0` (`beszel-agent` running, `autoheal=true`); остаётся владельцу.
- [ ] **4.3 / VS Code: расширения; MCP-токен готов.** Узкий токен 1MCP уже выдаётся/ротируется автоматически (scopes `tag:docs`,`tag:thinking`, пресет `vscode-ro`; проверено: vscode-ro=200, dsh preset=403; файл `/opt/stacks/mcp-proxy/secrets/vscode-ro-token` 600). Kilo Code/Continue — только из `docs/registries/vscode-plugins.md` после аудита (сейчас не устанавливались); после установки прописать MCP URL `http://mcp-gateway:3050/mcp?preset=vscode-ro` + Bearer из файла; all-scope CLI-токен не давать.
- [x] **4.3 / autoheal-метки существующих стеков (20.12.2026).** `autoheal=true` добавлены npm, authelia, portal, dsh, mcp-proxy, mcp-gateway и portainer (host compose); все пересозданы+healthy, метки проверены; e2e-тест: временный unhealthy-контейнер перезапущен autoheal, удалён. Скрипты `ioainet-43-autoheal-apply.sh`, `ioainet-43-autoheal-test.sh`; бэкап `/opt/backups/43-autoheal-20261220T033518Z`. Остаточный риск прежний: allowlist autoheal разрешает POST restart любому контейнеру — отдельный socket-proxy/watchdog позже.
- [x] **4.3 / Бэкап SQLite Kuma/Beszel (20.12.2026).** `ioainet-backup-restic.sh`: online backup API + integrity_check для `kuma.db` (если есть) и Beszel `data.db`/`auxiliary.db`, staging `journal_mode=DELETE` и удаление `-wal/-shm`, из tar эти DB исключены; restore-drill проверяет `beszel-db.sqlite3` (обязательно) и `kuma-db.sqlite3` (если есть). Проверено: backup OK snapshot 78db877e (64с), restore-drill из offsite OK snapshot 9da0d785 (26с), в последнем снапшоте только `.sqlite3` без `-wal/-shm`.
- [x] **4.3 / HSTS для новых хостов (20.12.2026).** code/status/logs/beszel: `hsts_enabled=true`, `hsts_subdomains=false`; проверено через тоннель: `Strict-Transport-Security: max-age=63072000; preload` (preload-токен не активен без отправки в preload-list; includeSubDomains выключен); снаружи 403. Скрипт `ioainet-43-web-hsts.sh`, бэкап `/opt/backups/43-hsts-20261220T033739Z`, роль агента NPM возвращена `[]`.
