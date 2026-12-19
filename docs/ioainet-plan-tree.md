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
- [~] 1.1.2 Проверить `ssh -p 2222 ioainet@212.108.82.12` (только ключ), `hostname`, ОС, RAM/диск, TZ `Europe/Moscow`. (20.12.2026 00:33 MSK: `root@22` по ключу работает, Ubuntu 26.04.1 LTS, hostname `ioainet-io`, TZ `Europe/Amsterdam`, `ioainet`/2222 ещё нет — делает `ioainet-hardening.sh`; Docker CE 29.10.2 + Compose 5.8.1 уже установлены.)
- [ ] 1.1.3 Снапшот «clean-01» у провайдера; зафиксировать консоль/снимок для отката.
- [ ] 1.1.4 Read-only инвентаризация: порты, UFW, Docker, `sshd -T`, свободные порты 80/443/2222/3389.

### 1.2 Hardening хоста
- [ ] 1.2.1 Обновления ОС; `unattended-upgrades` только безопасность; `fail2ban`/`chrony`.
- [ ] 1.2.2 SSH: только ключ, `PermitRootLogin no`, `PasswordAuthentication no`, `AllowUsers ioainet`; вторая сессия до закрытия.
- [ ] 1.2.3 UFW/провайдер: снаружи 2222/80/443; `DOCKER-USER` (IPv4/IPv6); проверить внешним сканом.
- [ ] 1.2.4 Пользователь `ioainet` с sudo по необходимости; агент — не root; 2FA на Hostkey; recovery-коды офлайн.
- [ ] 1.2.5 Уведомление о каждом SSH-входе по ключу (sshrc/PAM → email/Telegram) — после доступа; Hostkey сам при SSH-входе письмо не шлёт.

### 1.3 Тоннель / мост
- [ ] 1.3.1 Отдельный shell-less пользователь тоннеля, `GatewayPorts no`, `permitlisten`; проверить `sshd -T`.
- [ ] 1.3.2 `bridge.sh`/`.ps1`/`.bat` с `-L 13389`, при необходимости `-D 1080`; тест входа в будущий XRDP.
- [ ] 1.3.3 Файл-комбайн нового устройства (одноразовый ключ) — по потребности; запись в `chronos`.

## 2. Первые контейнеры

### 2.1 Portainer
- [~] 2.1.1 Проверить актуальный тег+digest `portainer/portainer-ce`; compose с комментариями, pinned digest, healthcheck, лимиты; 9443 только `127.0.0.1`/тоннель. (19.12.2026: тег 2.45.6 + digest проверены по Docker Hub; рабочая копия `infra/portainer/docker-compose.yml` готова; запуск ждёт SSH-доступа.)
- [ ] 2.1.2 Бэкап/откат; поднять через bootstrap; 2FA; свой admin; отдельный API-токен для агента (600).
- [ ] 2.1.3 Проверить: UI через тоннель, порт снаружи закрыт, контейнер healthy, запись в `chronos`.

### 2.2 Nginx Proxy Manager (NPM)
- [~] 2.2.1 Compose: 80/443 наружу; админка 81 только loopback/тоннель; pinned digest; комментарии; `DOCKER-USER`; бэкап/откат. (19.12.2026: тег 2.17.1 + digest проверены; `infra/nginx/docker-compose.yml` готов; ждёт SSH.)
- [ ] 2.2.2 Поднять; свой admin/2FA; Let's Encrypt; проверить 80→443, сертификаты, внешний скан.
- [ ] 2.2.3 **NPM-хост `core.ioainet.io`** (тоннель/SSO/ACL) и базовый proxy на будущий portal — сразу после NPM.

### 2.3 core.ioainet.io (сразу после NPM)
- [~] 2.3.1 Поднять лёгкий `portal` (страницы `core`, `stacks`, `control`, `chronos`); только внутри; NPM-хост `core`. (19.12.2026: каркас страниц и compose `infra/portal/` готовы; ждёт SSH.)
- [ ] 2.3.2 Доступ: тоннель + SSO 2FA (Authelia — шаг 3.1); до этого NPM ACL «Tunnel only».
- [ ] 2.3.3 Проверить: `core` открывается через тоннель, снаружи 401/403, TLS валиден; запись в `chronos`.
- [ ] 2.3.4 Страница прогресса: ссылка на это дерево/статусы; обновлять после каждого шага.

## 3. Каркас админки и данных

### 3.1 Authelia
- [ ] 3.1.1 Compose с pinned digest; SQLite+storage key в бэкапе; конфиг ro из Git; секреты 600/Env.
- [ ] 3.1.2 NPM forward-auth для `core`/`dsh`/админок; trusted proxies/authz endpoint; без Custom Locations; тест 2FA.
- [ ] 3.1.3 Backup/restore Authelia+SQLite; проверить вход после восстановления.

### 3.2 socket-proxy
- [ ] 3.2.1 Read-only для Dozzle/Kuma; отдельный узкий write для Portainer; `2375` не публиковать.
- [ ] 3.2.2 Проверить, что прямой `docker.sock` не используется; Portainer — через прокси/API.

### 3.3 Бэкап и восстановление
- [ ] 3.3.1 restic: пароль/ключ офлайн, внешний диск/Яндекс Диск, 3-2-1; расписание.
- [ ] 3.3.2 `restic check` + пробный restore в отдельную папку; записать RTO/RPO; алерт при сбое.
- [ ] 3.3.3 Проверить восстановление NPM/Portainer/portal; только после этого — DSH.

## 4. Агенты и код

### 4.1 DSH (`dsh.ioainet.io`)
- [ ] 4.1.1 Тонкий образ официального DSH (pin версии/digest); workspace `/srv/ioainet/volume`; секреты 600/Env.
- [ ] 4.1.2 NPM-хост `dsh.ioainet.io` → dsh:3080; только тоннель+SSO; проверить вход/сессии через тоннель.
- [ ] 4.1.3 Safe restart/backup; обновление — копия профиля → проверка → откат; запись в `chronos`.

### 4.2 1MCP
- [ ] 4.2.1 1MCP Agent внутри `proxy_net`; конфиг без секретов; профили/пресеты; наружу не публиковать.
- [ ] 4.2.2 Проверить MCP-инструменты, права, egress; без docker.sock у агента; HITL на изменяющее.

### 4.3 code-server / наблюдение
- [ ] 4.3.1 code-server: только тоннель+SSO; non-root/cap_drop/лимиты; Kilo Code/Continue по реестру.
- [ ] 4.3.2 Dozzle/Kuma/Beszel: тоннель+SSO; health/алерты; проверить, что секреты не текут в логи.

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
