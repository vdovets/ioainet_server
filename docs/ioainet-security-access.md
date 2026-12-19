# ioainet: карта доступа и карта безопасности сервера

Решение владельца: структура доступа к порталам и поддоменам **максимально закрытая и
максимально на 2FA**; `school.ioainet.io` — как сейчас, за Access List NPM; карта
доступа и карта безопасности — **на портале `core.ioainet.io`** (`access.html` и
`security.html`). Это целевой документ-источник для этих страниц (пока план, не
выполненные действия).

---

## 1. Уровни доступа

| Уровень | Что входит | Кто/как может зайти |
|---|---|---|
| **A. Публично (без входа)** | `spiral.stratum.is` (витрина, как сейчас); сайты зон `ioainet.*` на хостинге reg.ru; позже журнал `stratum.today` (после всего); `ioainet.tech` + юр. страница — финальный шаг | любой из интернета |
| **B. Access List NPM (как сейчас)** | `school.ioainet.io` (аналог ai-school) | логин/пароль Access List; максимум — +SSO 2FA |
| **C. Только тоннель + SSO 2FA** | `core.ioainet.io`, `agents.ioainet.io`, `status.ioainet.io`, `logs.ioainet.io`, `nginx.ioainet.io`, `auth.ioainet.io`, `code.ioainet.io`, `portainer` (9443), `dozzle`, `beszel`, `forgejo`, `new-api`, `kuma`, `hooks`, служебные админки | только из тоннеля (NPM ACL «Tunnel only») + TOTP/WebAuthn |
| **D. Только внутри `proxy_net`** | `mcp-proxy` (1MCP :3050), `search-mcp`, `ioainet-mcp`, `searxng`, `stt`, `ollama` (:11434), `socket-proxy`, `redis`/БД SSO (если появятся), серверные MCP-контейнеры | никаких NPM-маршрутов; доступ только от контейнеров/DSH |
| **E. API по ключу/HMAC** | `ingress` (внешние события: HMAC, ключ источника, Idempotency-Key, лимиты, карантин); MCP — через 1MCP изнутри (при необходимости OAuth 2.1) | ключ/HMAC; не «по паролю» |
| **F. SSH/тоннель** | SSH 2222 (пока публично), ключ на устройство; серверная часть тоннеля; обратные форварды 8410/8411 на `172.21.0.1` (ufw только из `172.21.0.0/16`) | ключи устройств; файл-комбайн нового устройства; позже — закрытие SSH |

Правило: всё, что не в A/B, из интернета **не открывается вообще** (даже форма логина).
NPM-маршруты админ-сервисов — «Tunnel only»/SSO 2FA; порты админок (81, 9443, 8080,
3001, 3080, 8098 и др.) не публикуются на хост/Docker (только `127.0.0.1`).

## 2. 2FA (максимально)

- **NPM-админка** — собственная 2FA администратора NPM (включить сразу).
- **SSO-слой `sso`:** **Authelia 4.39.28** (TOTP/WebAuthn, forward-auth) — закрывает веб-точки уровня C: `core`, `agents`, `status`, `logs`, `nginx`, `code`, `portainer` (через reverse-proxy-маршрут), `dozzle`, `beszel`, `forgejo`, `new-api`. NPM Access List сам по себе 2FA не даёт (Basic Auth) — поэтому для «максимально 2FA» нужен SSO-слой. **Хранилище — SQLite** `/data/db.sqlite3` (сессии/бан-лист/TOTP) + `users_database.yml` в томе `auth_data`; конфиг ro из git; без Postgres/Redis (один контейнер). Детали — [ioainet-software-choices.md](ioainet-software-choices.md) §2.
- **Внешние аккаунты — 2FA везде:** reg.ru, GitHub, Яндекс 360 (владелец/сервисные
  аккаунты), Telegram (облачный пароль + код; BotFather), Portainer (2FA, если
  доступна; иначе — только за SSO/тоннелем), Forgejo (2FA), new-api (если есть).
- **Recovery-коды** — в менеджере паролей владельца; не в git, не на портале.
- **SSH** — только ключ (без пароля), `AllowUsers ioainet`, `PermitRootLogin
  prohibit-password`, `PasswordAuthentication no`.
- **Файл-комбайн нового устройства** — **одноразовый SSH-ключ с forced-command** (`restrict,command="/usr/local/sbin/ioainet-enroll <id>"`, TTL ~15–30 мин, single-use); публичного enroll-endpoint нет. Сервер добавляет временную pub-часть в `authorized_keys` пользователя `ioainet`; скрипт на устройстве генерирует **свой постоянный** `ed25519`-ключ, через временный ssh-ключ передаёт pub-ключ в helper (helper проверяет токен/TTL, добавляет ключ с комментарием `ioainet-device:<имя>`, удаляет временную строку/токен, пишет журнал), настраивает `~/.ssh/config`, ставит/запускает тоннель с автозагрузкой, проверяет статус, удаляет временный ключ/временные файлы. Форматы: Windows `.bat`+PowerShell/Планировщик, macOS `.command`+launchd, Linux `.sh`+systemd user; общий `bridge.sh`; генератор `scripts/device-kit.mjs`; страница `devices.html` (список/отзыв). Приватные ключи — не в git/логах/портале; после закрытия публичного SSH enroll — через тоннель/доверенный канал.

## 3. Периметр и порты

- **Публично (провайдер + UFW):** 80/tcp, 443/tcp; 2222/tcp — **пока** (SSH, только
  ключ; осознанное временное решение); позже — закрыть/allowlist/WireGuard/тоннель.
- **Не публично:** 81 (NPM-админка), 9443 (Portainer), 3001 (Kuma), 8080 (Dozzle),
  3080 (DSH), 8098 (tgbridge), 9000 (STT), 11434 (Ollama), 3050 (1MCP), 5432/6379
  (если появятся БД/Redis), 8410/8411 (тоннель — только `172.21.0.1`, ufw
  `from 172.21.0.0/16`).
- **Docker-publish на 0.0.0.0 запрещён** (обходит ufw — пример offlinenet: x-ui 8443);
  политика: порты публикует только NPM (80/443); остальное — `proxy_net`/`127.0.0.1`;
  `DOCKER-USER`/security group провайдера — вторая линия.
- `x-ui`/публичный VPN-порт **не ставим** — заменён SSH-reverse тоннелем (позже
  WireGuard — только если решим).
- SSH-reverse: `GatewayPorts clientspecified`, обратные форварды только на
  `172.21.0.1` (не `0.0.0.0`), `ServerAliveInterval=30`, автозагрузка задачей
  Планировщика (Windows); на macOS/Linux — `bridge.sh` + launchd/systemd user; свои (новый IP, ключ, `BridgeIp 172.21.0.1`).

## 4. Секреты

- Все секреты — **свои, новые**; ничего не копируем из offlinenet.
- Хранение: файлы на хосте `600`/каталоги `700`; Portainer Env; в конфиге 1MCP —
  только `${VAR}`; в git — **ничего** (`.gitignore`: `secrets/`, `*.env`, `ops/ssh/id_*`).
- Имена/где лежат — на портале; значения — не на портале, не в чате, не в логах.
- Ротация «окном» (два ключа): новый → проверка → старый отозван; перед PR —
  `check-secrets.sh`.
- SOPS+age (этап 2): шифртекст в git, ключ age — в менеджере паролей/на хосте 600.
- 1MCP держит токены всех MCP — доступ к нему только из `proxy_net`, наружу порт не
  публикуется; опасные инструменты — через `disabledTools`/пресеты/R-28.

## 5. Docker и контейнеры

- `docker.sock` не монтируется в прикладные контейнеры; только ограниченный
  `docker-socket-proxy` (только нужные endpoint'ы: `/containers`, `/logs`, `/ping`,
  `/events` — по минимуму) для Dozzle/Portainer/autoheal/Docker MCP.
- `restart: unless-stopped`, healthcheck, `mem_limit`/`cpus`/`pids_limit`,
  `no-new-privileges`; по возможности `read_only` + tmpfs; сети — только нужные.
- Логи: json-file 10m × 3; время — Europe/Moscow; `live-restore: true`.
- Образы: точный тег/digest, без `latest` (кроме осознанных); Pin `ghcr.io/1mcp-app/agent:<пин>`,
  `portainer/portainer-ce`, `jc21/nginx-proxy-manager`, `louislam/uptime-kuma`,
  `codercom/code-server`; обновление — по одному, через PR + бэкап.

## 6. Бэкапы и восстановление

- restic: свой независимый пароль + свой токен; `/opt/backups/restic` → Яндекс Диск,
  своя папка `ioainet-backups`; таймер 03:30; freshness-проверка; restore-drill;
  push в Kuma.
- Вне restic: модели Ollama, GeoIP `counter` (~850 МБ), кэши/браузеры Playwright,
  временные файлы (пересоздаются).
- Портальные `html` — 3 последних копии (`html.bak-*`); бэкап `/opt/stacks/portal`
  входит в restic.
- Внешний dead-man — **отложен** до второй независимой машины (записано в план, не
  забыто); пока — внутренние пороги Kuma/push-таймеры.

## 7. Наблюдение, журналирование, обновления

- Kuma: мониторы HTTP/SSH/push, статус-страница (только тоннель), алерты в
  `@ioainet_tg_bot` (этап 2–3) + `ioainet_alert@stratum.is` (получатели настроить
  заранее).
- Dozzle: логи контейнеров (через socket-proxy, только тоннель); Beszel: ресурсы хоста.
- `dispatcher` раз в 60 с → JSON `/admin.html`, `/dispatcher.html`; freshness/снимки.
- fail2ban, auditd, unattended-upgrades, chrony; еженедельный `/admin.html` (патчи,
  Trivy, ufw/fail2ban, таймеры), ежемесячный restore-drill; `compose-drift`/`check-secrets`
  в CI.
- Обновления — только через PR/скрипт, с бэкапом и проверкой; R-28 (T3) для
  прод/сеть/порты/DNS/секреты/данные/удаление/миграция/бэкап/архитектура.

## 8. Что на странице портала `security.html` (карта безопасности)

1. Периметр: публичные порты/домены, закрытые, схема (ссылка на `architecture-ioainet.svg`).
2. Уровни доступа A–F (таблица выше) + ссылка на `access.html`.
3. Аккаунты и 2FA: где включено, где нет, что осталось; recovery-коды — «у владельца».
4. SSH/тоннель/устройства: ключи, кому выданы, дата, отзыв; `bridge.bat`/автозагрузка.
5. Секреты: имена/места хранения, ротация, SOPS+age; чего нет в git.
6. Docker/контейнеры: socket-proxy, привилегии, лимиты, образы/версии.
7. Бэкапы/DR: последний снимок, restore-drill, вне restic.
8. Наблюдение/журналирование: Kuma, Dozzle, Beszel, dispatcher, fail2ban/auditd.
9. Открытые вопросы/риски и план (SSH-закрытие, dead-man, 2FA-остатки).
10. История изменений безопасности (дата/что/кто).

Страница `access.html` — та же матрица доступа (поддомен → маршрут → уровень → ACL/SSO →
2FA → кто владелец), + `school.ioainet.io` и `spiral.stratum.is`; + страница `devices.html`
(устройства/ключи/файл-комбайн).

## 9. Дополнения из второго мнения (01/09/10; утверждено 19.12; 02–08 — в analysis.md)

**До выхода в интернет / до Portainer (утв. 01):**
- `DOCKER-USER`/ufw-docker для правил Docker (Docker обходит UFW); проверять не `ufw status`, а внешним сканом IPv4 **и IPv6**; снаружи только 2222 (пока) + 80/443 после NPM.
- Офлайн-ключ age и пароль restic — вне сервера; пароль/ключ не на одном сервере; провайдерский снапшот до изменений; резервные коды 2FA/регистратора — офлайн.
- `PasswordAuthentication no`, `PermitRootLogin no`, `AllowUsers`, ed25519; держать вторую сессию при изменении SSH; таймер отката (`at`/`sleep && ufw...`) при рискованных изменениях.
- Authelia: `default_policy: deny`, `two_factor` для админов, `trusted proxies` по подсети NPM; для NPM использовать актуальный `authz` endpoint и **не** Custom Locations; заголовки Remote-User не приниматься от недоверенных; бэкап SQLite Authelia + `storage encryption key`.
- Регистратор/почта: 2FA (не SMS), registrar lock, отдельная почта; SPF/DKIM/DMARC для алертов; DNS-01 wildcard по возможности (не светить внутренние имена в CT), CAA.

**Сервисы и агенты:**
- Сети Docker сегментированы: `edge`/`admin`/`mcp`/`mcp-egress`/`docker-api`/`data`/`mon` (не одна); внутренние сети `internal: true`; Playwright — отдельно, без доступа к внутренним адресам/метаданным (блок RFC1918/наших подсетей в egress), без секретов и с очисткой профиля.
- Тоннель: `GatewayPorts no`, форварды на `127.0.0.1`/отдельный внутренний адрес (не общий bridge), `permitlisten`/`PermitOpen`, отдельный shell-less пользователь с `restrict`, `ExitOnForwardFailure=yes`; не давать серверу/контейнерам доступ к ноутбуку/RDP шире необходимого.
- Файл-комбайн: TTL 15–30 мин (`valid-before` или SSH-сертификат с коротким сроком), одноразовость на сервере, новый ключ — «ожидает подтверждения» (например, Telegram) с показом отпечатка, удаление временного ключа/файла, аудит; файл-комбайн передавать только по защищённому каналу, не хранить в бэкапах.
- Socket-proxy: отдельный read-only (GET) для Dozzle/мониторинга и отдельный узкий write — для Portainer; `POST/EXEC/VOLUMES` минимизировать; Docker MCP — read-only/не ставить; в контейнерах `read_only`/`cap_drop: ALL`/`no-new-privileges`/лимиты, сокет `:ro`.
- code-server: **Kilo Code — единственный визуальный агент** (VS Code-расширение; ставить из Open VSX с фиксацией версии/после аудита); Continue — автодополнение по потребности; Cline/OpenCode/Roo/Copilot — не в старте; без docker.sock/privileged/полного `/srv`, non-root, лимиты, отдельный LLM-ключ с дневным лимитом; пресет 1MCP **`vscode-ro`** (Context7 + Serena read-only + при необходимости Sequential), опасные MCP — только DSH; «Approve Always» для изменяющихся вызовов не включать.
- 1MCP: авторизация/пресеты (read-only/dev/ops), агент по умолчанию только чтение; не публиковать порт; `init: true`, `restart`, лимиты; проверять `allow-unauthenticated`; токены Яндекса — минимальные scope/сервисные аккаунты, отдельные ключи.
- Агент: отдельный пользователь/учётка, без sudo/root/docker.sock/приватных ключей/доступа к бэкапам; подтверждение человеком (сырая операция) для отправки писем/TG, записи в Вики/Диск, merge/push, docker-мутаций, установки пакетов/плагинов, новых доменов, изменения конфигов; «смертельная тройка» (приватные данные + недоверенный контент + канал наружу) — разрывать профилями/сессиями; egress allowlist; kill switch; лимиты токенов/бюджет; журнал вызовов с маскированием секретов (логи недоступны агенту).
- Плагины/расширения: пин по версии/хешу, diff описаний tools при обновлении, повторное одобрение, SBOM/Trivy/Grype (в бэклог; аудит перед установкой), canary/red-team тесты; HITL для записи.
- Аудит: SSH/Authelia/NPM/1MCP/Docker events — в одно место вне сервера; алерты на новый ключ, новый контейнер/образ, подозрительные вызовы, падение тоннеля/бэкапа; внешний «сторож» (ping/dead-man) — хотя бы бесплатный внешний пинг, не откладывать до второй машины.

**Бэкапы/эксплуатация:**
- `restic check` + restore-drill в отдельную папку; проверка точки монтирования внешнего диска (`ConditionPathIsMountPoint`), иначе бэкап уйдёт в локальный каталог; дампить SQLite/БД (Authelia/NPM/Forgejo/new-api/счётчик/Kuma) или останавливать писателей; вторая off-site копия/снапшот (Яндекс Диск уже внешний, но проверить/добавить вторую копию и офлайн-пароль); 3-2-1; модели/кэши/браузеры/GeoIP/STT — вне restic.
- Обновления: пины по digest, `npm ci`/lockfile, ручные окна обновлений/Renovate-уведомления, без Watchtower-автообновления критичных; откат — предыдущий digest; `unattended-upgrades` для безопасности ОС; проверить точные версии `Authelia 4.39.28`, `dsh 0.3.0-rc.4`, `code-server 4.146.0` в реестрах.
- Key-person: runbook «что делать, если…», аварийный конверт (офлайн), доверенное лицо, Backup 2FA, провайдерская консоль/снапшоты; Telegram-бот — allowlist user id; 152-ФЗ/маскирование персональных данных — проверить у юриста.
- **P0 из 10-го блока:** проверенное восстановление/вторая копия, аварийный доступ/2FA-recovery, MCP least privilege/egress/подтверждения, ротация секретов и сканирование истории; **P1:** изоляция агентов, мониторинг/алерты/dead-man, бюджеты ИИ/kill switch, 152-ФЗ; **P2:** пины/откат/IaC, журнал аудита/реестр доступов/allowlist.
