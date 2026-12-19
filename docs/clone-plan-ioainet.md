# План: новый сервер ioainet.io на 212.108.82.12

Цель: поднять самостоятельный контур `ioainet.io` на отдельном физическом сервере
(8 vCPU / 32 GB RAM / 240 GB NVMe, IP `212.108.82.12`) по рецептам `offlinenet.io`,
без переноса старых секретов, истории сессий и чужих доменов.

Основано на карте [offlinenet-map.md](offlinenet-map.md) (снимок 19.12.2026).
Это план, а не выполненные действия: на новом сервере пока ничего не ставилось.

## 0. Сначала решения владельца (до входа на сервер)

| Вопрос | Предложение по умолчанию | Почему важно |
|---|---|---|
| Где DNS `ioainet.io` | регистратор, где куплен домен; NS — его или icedns; заранее TTL 300 | без A-записей NPM/LE не выпустят сертификаты |
| Что на корне `ioainet.io` | минимальная заглушка/лендинг; сервисы — на поддоменах | не смешивать витрину и API |
| Набор поддоменов на старте | `nginx.`, `core.`, `agents.`, `status.`, `logs.`; дальше `searxng.`, `mcp.`, `hooks.`, `plane.` | повторить вход без лишних дверей |
| Почта на `ioainet.io` | решить: MX/SPF/DKIM/DMARC нужны только если почта будет | иначе не заводить MX; отчёты — через SMTP-аккаунт |
| Что клонируем в MVP | NPM, portal, monitor (Kuma+Dozzle), dsh, tgbridge, бэкапы | остальное — отдельными решениями (Plane 13 контейнеров, BTC, x-ui, school, ingress, ollama, MCP, журнал — не всё нужно на старте) |
| Telegram-бот | новый бот под ioainet (не переиспользовать токен offlinenet) | старый контур продолжает жить; токен — граница отзыва |
| Бэкапы офсайт | новое хранилище/новая папка + новый пароль restic | старые архивы offlinenet не смешивать с новыми |
| Секреты | все новые: SSH, restic, ACL, Portainer, DSH, API-ключи | старые не копировать; при утечке отзыв раздельный |
| Доступ | новый пользователь `agent` (или `ioainet`), SSH-порт 2222, только ключ | проверенный рецепт; key per server |
| Часовой пояс | хост Europe/Moscow; контейнеры — UTC или MSK осознанно | в старом контуре хост Berlin, портал показывает МСК |
| Данные offlinenet | не переносить; чистый старт; перенос — отдельным решением | клонируется скелет, не история |
| Старый сервер | оставить работать до приёмки нового + 7 дней | откат — вернуть DNS |

Триггеры (DNS/прод/миграция/секреты) по правилам проекта — T3: факты → интернет →
второе мнение → решение с рисками/откатом/стоимостью (R-28).

---

## 1. Фаза 0 — подготовка провайдера и DNS (день 0)

1. Проверить сервер в панели провайдера: IP `212.108.82.12`, 8 vCPU / 32 GB / 240 GB,
   ОС (рекомендуется свежий Ubuntu LTS 24.04/26.04), IPv6 (если есть — решить, нужен ли AAAA).
2. Включить 2FA в панели провайдера, сохранить recovery-коды; зафиксировать способ
   консольного доступа (KVM/VNC) — «break-glass».
3. Сделать первый снапшот «clean-01» до изменений; записать провайдера/тариф/срок оплаты.
4. Проверить firewall провайдера (если есть security group): снаружи только 2222/tcp,
   80/tcp, 443/tcp; остальное закрыто. UFW — вторая линия, не единственная.
5. Зона `ioainet.io`: понизить TTL до 300; завести A-записи (после проверки сервера):
   - `agents`, `core`, `nginx`, `status`, `logs` → `212.108.82.12` (стартовый набор);
   - по мере включения: `searxng`, `mcp`, `hooks`, `plane`, `ai-school`.
   Не заводить `*` и «резервные» имена, пока за ними нет сервиса.
6. CAA (разрешить letsencrypt.org) — только если уверены в выпуске через LE.
7. Если нужна почта: MX, SPF, DKIM, DMARC — новыми значениями, не копировать offlinenet.
8. Проверить распространение снаружи: `dig +short agents.ioainet.io` → `212.108.82.12`.

Откат: DNS-записи ещё не влияют на прод; TTL 300 позволяет быстро вернуть.

---

## 2. Фаза 1 — базовый хост «из коробки» (день 1)

Выполнять под root/через консоль провайдера; после смены SSH-порта — **не закрывая
текущую сессию**, проверить вход во втором окне.

### 2.1 Пользователь и SSH

```bash
adduser --disabled-password --gecos "" agent
usermod -aG sudo agent
install -d -m 700 -o agent -g agent /home/agent/.ssh
# публичный ключ нового сервера (сгенерирован локально, НЕ ключ offlinenet):
#   ssh-keygen -t ed25519 -a 100 -C "agent@ioainet" -f ~/.ssh/id_ed25519_ioainet
# положить в /home/agent/.ssh/authorized_keys (chmod 600, chown agent)
cat > /etc/ssh/sshd_config.d/20-ioainet.conf <<'EOF'
Port 2222
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
AllowUsers agent
EOF
sshd -t && systemctl reload ssh
# во втором окне: ssh -p 2222 -i ~/.ssh/id_ed25519_ioainet agent@212.108.82.12 'id; sudo -n true'
```

Проверка: `sudo sshd -T | grep -E 'port |permitrootlogin|passwordauthentication|allowusers'`.

### 2.2 ОС, обновления, время, swap, sysctl

```bash
apt update && apt full-upgrade -y
apt install -y ufw fail2ban unattended-upgrades chrony restic rsync jq curl ca-certificates
timedatectl set-timezone Europe/Moscow
systemctl enable --now chrony fail2ban
# посмотреть, есть ли swap; при необходимости 4–8 GB swapfile + vm.swappiness=10
cat > /etc/sysctl.d/99-ioainet.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
vm.swappiness = 10
EOF
sysctl --system
```

### 2.3 Файрвол и fail2ban

```bash
ufw default deny incoming
ufw default allow outgoing
ufw allow 2222/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw enable
ufw status numbered
fail2ban-client status
```

Помнить: **Docker-публикация портов (`-p 0.0.0.0:…`) обходит ufw.** Правило для
нового контура: наружу публикуем только NPM 80/443 (и осознанно 2222 SSH); сервисы —
только в `proxy_net`, панели — через SSH-туннель/VPN; при необходимости публикации
на loopback `-p 127.0.0.1:PORT:PORT`. Для жёсткости — отдельная цепочка `DOCKER-USER`.

### 2.4 Docker

```bash
curl -fsSL https://get.docker.com | sh
cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true,
  "default-address-pools": [ { "base": "172.21.0.0/16", "size": 24 } ]
}
EOF
systemctl restart docker
docker network create --driver bridge --subnet 172.21.0.0/24 --gateway 172.21.0.1 proxy_net
docker network inspect proxy_net --format '{{.IPAM.Config}}'
```

Подсеть `172.21.0.0/24` выбрана, чтобы не пересекаться с `172.20.0.0/16` старого
контура и возможными туннелями. До создания проверить `ip route` и `docker network ls`
на конфликт.

### 2.5 Каталоги

```bash
mkdir -p /opt/stacks /opt/backups/restic /srv/ioainet/volume /var/lib/stratum
chown -R agent:agent /opt/stacks /srv/ioainet /opt/backups  # или root там, где пишут таймеры
```

Итог фазы: SSH только по ключу, ufw/fail2ban/chrony/unattended-upgrades, Docker с
`proxy_net`, пустой чистый сервер; снапшот «base-01».

---

## 3. Фаза 2 — репозиторий и секреты (день 1–2)

`ioainet_server` — единственное место для IaC нового контура:

```
infra/<стек>/docker-compose.yml      # compose стека с комментариями «каждая строка объяснена»
scripts/                             # операции (позже — из рецептов Stratum)
docs/                                # карта, схема, runbook, история изменений
ops/ssh/*.pub                        # только публичные ключи; приватные — вне git
secrets/                             # ПУСТО в git (.gitignore), файлы на хосте 600
```

- `.gitignore`: `secrets/`, `ops/ssh/id_*`, `*.env`, `inbox/`, `var/`, `*.bak-*`, `*.log`.
- Защитить `main`: PR, обязательные проверки (линки, секреты, compose-валидность), без
  прямых пушей; релиз — тег `<проект>-v<версия>`.
- Новые секреты (создать заново, не копировать старые значения):

| Секрет | Где живёт (хост, 600) | Кто создаёт |
|---|---|---|
| SSH-ключ агента к серверу | `/opt/stacks/dsh/secrets/ssh/id_ed25519_ioainet` | владелец/агент, pub — в `authorized_keys` |
| GitHub deploy key | `…/secrets/ssh/id_ed25519_github_ioainet` | GitHub → repo → Deploy keys (или отдельный App) |
| пароль restic | `/root/.restic-pass` + менеджер паролей | `openssl rand -hex 32` |
| пароль Access List | NPM (хеш) + менеджер паролей | владелец в NPM (`Ioainet_admin`) |
| API-токен Portainer | `/opt/stacks/dsh/secrets/portainer-token` | Portainer → My account → Access tokens |
| токен DSH web | лог/`dsh` профиль владельца | DSH при первом запуске |
| Telegram bot token | `/opt/stacks/tgbridge/secrets/bridge.env` | `@BotFather` (новый бот) |
| DeepSeek / Gemini ключи | `/opt/stacks/dsh/secrets/deepseek.env` / env Portainer | личный кабинет API |
| Kuma API key / push-токен | `secrets/kuma-api-key`, `/root/.kuma-push-token` | Kuma |
| MCP-токены | `infra/stratum-mcp/secrets/tokens.json` | `scripts/stratum-mcp-tokens`/вручную |
| ingress HMAC ключи | `inbox/ingress-keys/` | по одному на источник (`docs/ingress.md`) |
| SMTP/почта | `secrets/yandex-smtp` (или новый провайдер) | новый ящик/пароль приложения |

Правило: значения не печатать в чат/логи; проверять `bash scripts/check-secrets.sh`
перед каждым PR (позже перенести скрипт из Stratum).

---

## 4. Фаза 3 — минимальный контур (порядок важен)

Ставить по одному стеку, после каждого — проверка и бэкап-точка (снапшот/архив).
Живые compose-файлы старого контура — источник истины для «как есть»; для нового
берите из репозитория Stratum там, где есть `infra/<стек>/docker-compose.yml`
(`portal`, `dsh`, `tgbridge`, `ingress`, `search`, `search-mcp`, `stratum-mcp`, `stt`,
`btc`, `plane`, `x-ui`, `school`, `spiral-site`, `counter`, `ollama`, `auth`), но
**сверяйте с живым Portainer** — часть стеков (infra/NPM, monitor, beszel, stub, code)
в git лежит не полностью; живой compose выгружается
`scripts/portainer-stack.mjs export <стек> <dir>` и проверяется `compose-secrets-scan`.

| # | Стек | Что поднять | Проверка | Примечание для ioainet |
|---|---|---|---|---|
| 1 | `infra` | `npm` (`jc21/nginx-proxy-manager:2.17.1`), `autoheal` | NPM открывается (сначала через SSH-туннель к 81), вход, 2FA, создан ACL `Ioainet_admin` | порты 80/443; users — владелец; начать с http-доступа по IP/туннелю, затем LE |
| 2 | `portal` | `portal` (`nginx:1.27-alpine`) + nginx.conf | `curl -I https://core.ioainet.io` → 401/200 | контент пока минимальный (панель ссылок/статус); перенести сборку `docs/portal` позже, когда появятся страницы |
| 3 | `monitor` | `kuma`, `dozzle` | Kuma UI, первый монитор, публичная статус-страница, алерты в Telegram | Dozzle — через ACL; без `docker.sock`, если не нужен (или `:ro`) |
| 4 | `dsh` | образ `stratum/dsh` из `infra/dsh/Dockerfile` (тег закрепить, напр. `0.2.2-rc.5-ioainet`), `docker build -t stratum/dsh:<tag>` | `docker exec dsh dsh --version`; `/health`; вход через `agents.ioainet.io` по токену | НОВЫЙ профиль `dsh/home` (не копировать `.dsh` offlinenet); смонтировать `/srv/ioainet/volume→/workspace`, `secrets→/run/secrets:ro`; кастомный образ не в реестре — собрать на хосте |
| 5 | `tgbridge` | `tgbridge` (новый бот, новый `bridge.env`) | `http://tgbridge:8098/health`, сообщение в чате → сессия в DSH | сначала личный чат владельца; группа/канал — позже |
| 6 | бэкапы | restic + таймеры `stratum-backup`, `stratum-offsite`/аналог, `backup-freshness` | первый снимок, restore в `/tmp`, push в Kuma; ежемесячный `restore-drill` | новое офсайт-хранилище/папка, новый пароль; проверить восстановление ДО открытия портала |
| 7 | `dispatcher` | `stratum_dispatcher_collect.py`, копии JSON в `portal/html/{admin,dispatcher}` | `/admin.html`, `/dispatcher.html` получают свежий JSON | заменить домены/пути/пороги; ufw-правила — только рекомендации |
| 8 | по решениям | `searxng`+`search-mcp`, `stt`, `stratum-mcp`, `beszel`, `ingress`, `plane`+`plane-hook`, `btc`, `school`, `spiral-site`, `stub`, `code`, `x-ui`, `ollama`, журнал/counter | по каждому — свой чек-лист и монитор | не ставить «всё сразу»: каждый сервис = риск/бэкап/обновление |

Замечания по конкретным стекам:
- **dsh**: `infra/dsh/Dockerfile` ставит `@deepseek-ai/dsh@0.2.2-rc.5`, pnpm, uv,
  perplexity-web-mcp-cli, tesseract rus; сборка требует образа `node:24-slim` и сети.
  `tgbridge`/`tgbridge-test` используют локальный образ `stratum/dsh:…pwm` — собрать
  и его (Dockerfile/entrypoint в старом репо; `tgbridge/app` — код моста, монтируется
  с хоста).
- **portal**: nginx-конфиг проксирует `/tags/export`, `/inventory/*`, `/scripts/*` в
  `tgbridge:8098` — на новом контуре либо оставить (tgbridge есть), либо отключить
  эти location до переноса соответствующих функций.
- **plane**: 13 контейнеров, Postgres/Redis/RabbitMQ/MinIO; минимально поднимать
  только если нужен трекер. Данные — новые. `plane-hook` — отдельный compose.
- **x-ui / code / стуб**: не обязательны; если x-ui — помнить про публичный 8443
  в обход ufw и REALITY-инбаунд; лучше VPN (WireGuard) на новом сервере.
- **кастомные образы** (stratum/dsh, btc-dashboard, btc-collector): сначала решить,
  где хранить — собирать на сервере из Dockerfile (просто, но дольше деплой) или
  завести GHCR-реестр (чище, нужны credentials). В compose — точный тег, не `latest`.

---

## 5. Фаза 4 — замена имён/путей (перед запуском сервисов)

Проверить, что в новом репозитории/на сервере не осталось старого (кроме исторической
карты `docs/offlinenet-map.md` и явных пометок):

```bash
grep -RIn --exclude-dir=.git -E \
  'offlinenet\.io|82\.23\.177\.216|172\.20\.|/srv/stratum|Stratum_admin|stratum-backups|stratum\.is|/opt/stacks/dsh' .
```

| Старое | Новое |
|---|---|
| `offlinenet.io` | `ioainet.io` |
| `82.23.177.216` | `212.108.82.12` |
| `172.20.0.0/16`, `172.20.0.0/24`, `172.20.0.1` | `172.21.0.0/16`, `172.21.0.0/24`, `172.21.0.1` |
| `/srv/stratum/volume` | `/srv/ioainet/volume` |
| hostname `stratum` | `ioainet` |
| ACL `Stratum_admin` | `Ioainet_admin` |
| `stratum-backups` (Яндекс Диск) | новая папка/хранилище ioainet |
| ключи `id_ed25519_stratum`, `id_ed25519_github` | новые ключи ioainet |
| `stratum/*` образы | свои теги (напр. `ioainet/dsh:<tag>`) или GHCR |
| домены `stratum.is`, `offlinenet.tech` | решения по ioainet (не копировать) |

NPM-маршруты, сертификаты, Access List, env-файлы, cron/таймеры, мониторы Kuma,
пути в скриптах (`/srv/...`, IP, порты), тексты портала и шаблоны писем — пройти
по списку. Проверка: `rg`/`grep` выше должен давать только допустимые упоминания.

---

## 6. Фаза 5 — приёмка нового сервера

Чек-лист (ожидаемые результаты):

- [ ] `ssh -p 2222` по ключу работает; пароль и root-пароль запрещены (`sshd -T`).
- [ ] `ufw status` — 2222/80/443; других публичных портов нет (кроме осознанных);
      `ss -ltn` не показывает лишних `0.0.0.0`.
- [ ] `docker ps` — только нужные стеки, все `Up`/`healthy`; `restart: unless-stopped`.
- [ ] `https://nginx.ioainet.io` — логин NPM, 2FA; слабые/дефолтные пароли отсутствуют.
- [ ] `core.` закрыт ACL (`401` без пароля), `agents.` — `401`, `status.` отвечает,
      `logs.` — ACL.
- [ ] Публичные маршруты Portainer/code НЕ включены (доступ через туннель/VPN).
- [ ] Kuma: все мониторы зелёные; алерты доходят в Telegram; тестовый алерт проверен.
- [ ] Бэкап: свежий снимок restic; офсайт-копия читаема; восстановление файла в `/tmp`
      прошло; `restore-drill` запускается по таймеру; push в Kuma работает.
- [ ] Секреты: в git нет (`git grep` + `check-secrets.sh`), файлы 600, в чат не попали.
- [ ] `grep` по старым именам/путям/доменам — только исторические документы.
- [ ] Снапшот «prod-ready-01» у провайдера; recovery-коды 2FA сохранены.
- [ ] Записан runbook: где DNS, где бэкапы, как откатить, кто владелец сервисов.

---

## 7. Фаза 6 — переключение / откат / эксплуатация

- Переключение DNS на `212.108.82.12` — когда приёмка пройдена и TTL низкий.
  Старый `offlinenet.io` продолжает работать; его DNS/сервисы не трогать.
- Откат: вернуть A-записи на старые значения (до изменения записать текущие!),
  новый сервер оставить для разбора; данные не потеряны (новый контур изначально
  чистый).
- Данные со старого сервера (сессии, БД, файлы) — только отдельным решением, с
  ротацией секретов и проверкой восстановления; по умолчанию чистый старт.
- Эксплуатация после запуска: еженедельно смотреть `/admin.html` (патчи, Trivy,
  ufw/fail2ban, таймеры), `/dispatcher.html` (RAM/swap/PSI/контейнеры/бэкап),
  `/backup.html`; раз в месяц — restore-drill; обновления образов — по одному,
  с бэкапом/откатом; новые сервисы и DNS — через PR/решение.
- Никаких «ручных» правок в проде: всё через репозиторий + скрипты, с бэкапом и
  откатом (правило `docs/admin-scripts.md`/`stacks-policy.md` старого контура).

---

## 8. Ориентиры по ресурсам нового сервера

| Параметр | Оценка |
|---|---|
| 8 vCPU / 32 GB RAM | с запасом для MVP (NPM+portal+Kuma+Dozzle+dsh+tgbridge+бэкапы ≈ 2–4 GB RAM, остальное — кэш/Plane/LLM при желании) |
| 240 GB NVMe | ОС 15–25 GB + образы/логи 20–40 GB + данные стека ~5–10 GB (без Plane/BTC) + restic 20–60 GB; офсайт обязателен; следить за 80% |
| Если поднимать всё (Plane + BTC + Ollama) | Plane ~2–4 GB RAM, BTC/БД — по данным, Ollama — модели на десятки GB; 240 GB нужно планировать с запасом и внешним хранилищем |
| Бэкапы | локально на том же диске — быстрый откат; офсайт — обязателен; 7д/4нед/6мес — стартовая политика, пересмотреть под 240 GB |
