# План: новый сервер ioainet.io на 212.108.82.12

Цель: поднять самостоятельный контур `ioainet.io` на отдельном сервере
(8 vCPU / 32 GB RAM / 240 GB NVMe, IP `212.108.82.12`) по рецептам `offlinenet.io`,
без переноса старых секретов, истории сессий и чужих доменов.

Актуализировано 19.12.2026 по решениям владельца: [ioainet-decisions.md](ioainet-decisions.md).
Целевые стеки и входы/выходы — [ioainet-stacks.md](ioainet-stacks.md), схема —
[architecture-ioainet.svg](architecture-ioainet.svg), старая карта —
[offlinenet-map.md](offlinenet-map.md). Это план, а не выполненные действия: на новом
сервере пока ничего не ставилось.

## 0. Что уже решено (19.12.2026)

- **Plane — нет.** Вместо него **Яндекс Календарь 360 + MCP** (локальный шлюз
  `yandex-mcp`; при необходимости Почта/Диск/Телемост). Всё связанное с Plane
  (`plane`, `plane-hook`, `plane_default`, таймеры, дампы, маршруты) не переносится.
- **BTC — нет.** Стек `btc` (`btc-dashboard`, `btc-collector`, `btc-db`), сеть
  `btc_btc_internal`, таймеры/дампы/маршруты не переносятся.
- **DSH — «из коробки»**: кастомный образ `stratum/dsh` не используем; `stratum/btc-*`
  не будет. Точный способ запуска (официальный пакет/образ DSH и как в этой схеме
  работает `tgbridge`) — уточнить.
- **Админ-плоскость — только через тоннель** (WireGuard/Tailscale/SSH — выбрать):
  NPM-админка, портал `core`, `agents`, `status`, `logs`, Portainer, SSH, Dozzle.
  Из интернета — ничего, кроме явно публичных сайтов; «даже постучаться нельзя».
- **`docker.sock` — правильно:** не монтировать в прикладные контейнеры; только
  ограниченный `docker-socket-proxy` или без него.
- **Внешний dead-man** — отложен: сделать, когда появится вторая независимая машина.
- **Бэкапы:** свой restic-пароль/токен и своя папка на Яндекс Диске (`ioainet-backups`),
  не смешивать с `stratum-backups`; все пароли независимые.
- **DNS/сайты:** регистратор reg.ru; зоны `ioainet.com/.io/.ru/.space/.store/.tech/.today`
  (+ `www`), сайты — на хостинге reg.ru; сервисные поддомены — A → `212.108.82.12`.
  `ioainet.tech` — портал проекта (уточнить: хостинг reg.ru или наш сервер).
- **Почта/алерты:** почта домена `@ioainet.io` — на хостинге reg.ru; основная почта
  проекта — `@stratum.is` (свои адреса/папки/правила), пример
  `ioainet_alert@stratum.is`; сборщик писем зоны `@ioainet.io` — свой.
- **Telegram-бот:** новый `@ioainet_tg_bot` (код бота — из offlinenet как основа).
- **Ключи:** свои AI-ключи, новые SSH/restic/ACL/Portainer/OAuth/Telegram-токены;
  проекты offlinenet и ioainet полностью разведены, данные не переносятся.
- **GitHub:** ключи для записи в `vdovets/ioainet_server` будут даны; репозиторий
  ведём с защитой main, PR/CI, `check-secrets`, `compose-drift`, тегами релизов.
- **Юр. страница:** сделать на портале проекта (политика ПДн/cookies/реквизиты — состав
  уточнить).
- **Открыто:** SSH user/port и TZ; тоннель (тип); MVP-набор; состав MCP Яндекс 360;
  хостинг `ioainet.tech`; трактовка «DSH из коробки»; ключ записи в GitHub.

---

## 1. Фаза 0 — подготовка провайдера и DNS (день 0)

1. Проверить сервер в панели провайдера: IP `212.108.82.12`, 8 vCPU / 32 GB / 240 GB,
   свежий Ubuntu LTS. Зафиксировать IPv6 (если есть — решить про AAAA).
2. 2FA у провайдера, recovery-коды; консольный доступ (KVM/VNC) — break-glass.
3. Первый снапшот «clean-01» до изменений; записать провайдера/тариф/срок оплаты.
4. Firewall провайдера (если есть): снаружи только 22/2222 (по решению), 80, 443 и
   порт тоннеля; остальное закрыто. UFW — вторая линия.
5. DNS (reg.ru): сайты/зоны — на хостинге reg.ru; сервисные A-записи на
   `212.108.82.12` заводить по мере готовности (стартовый набор: `nginx`,
   `core`, `agents`, `status`, `logs`; `ioainet.tech` — по решению о хостинге).
   TTL 300 на время стройки. Не заводить `*` и лишние имена заранее.
6. CAA на letsencrypt (если LE); MX/SPF/DKIM/DMARC `@ioainet.io` — по настройкам
   хостинга reg.ru; почта проекта — на `@stratum.is`.
7. Проверить распространение: `dig +short agents.ioainet.io` → `212.108.82.12`.

Откат: DNS ещё не переключён; TTL 300.

---

## 2. Фаза 1 — базовый хост (день 1)

Выполнять через консоль провайдера/root; после смены SSH-порта — **не закрывая текущую
сессию**, проверить вход во втором окне.

### 2.1 Пользователь и SSH

```bash
adduser --disabled-password --gecos "" agent
usermod -aG sudo agent
install -d -m 700 -o agent -g agent /home/agent/.ssh
# новый ключ (сгенерирован локально, НЕ ключ offlinenet):
#   ssh-keygen -t ed25519 -a 100 -C "agent@ioainet" -f ~/.ssh/id_ed25519_ioainet
# публичную часть — в /home/agent/.ssh/authorized_keys (chmod 600, chown agent)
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
Порт/пользователь — по решению владельца; стремимся пускать SSH только из тоннеля/
IP-allowlist (после поднятия тоннеля).

### 2.2 ОС, обновления, время, swap, sysctl

```bash
apt update && apt full-upgrade -y
apt install -y ufw fail2ban unattended-upgrades chrony restic rsync jq curl ca-certificates
timedatectl set-timezone Europe/Moscow          # TZ уточнить
systemctl enable --now chrony fail2ban
# swap 4–8 GB при необходимости; vm.swappiness=10
cat > /etc/sysctl.d/99-ioainet.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
vm.swappiness = 10
EOF
sysctl --system
```

### 2.3 Файрвол

```bash
ufw default deny incoming
ufw default allow outgoing
ufw allow 2222/tcp      # или только из тоннеля/IP-allowlist
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow 51820/udp     # порт тоннеля (если WireGuard; уточнить)
ufw enable
ufw status numbered
fail2ban-client status
```

**Правило ioainet:** Docker-publish на `0.0.0.0` запрещён (обходит ufw — пример из
offlinenet: x-ui 8443). Сервисы — только в `proxy_net`; панели — на `127.0.0.1`/через
тоннель; при необходимости наружу — только NPM 80/443 и порт тоннеля; `DOCKER-USER`/
security group провайдера — дополнительно.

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
```

Подсеть `172.21.0.0/24` — своя (не `172.20.*` старого контура). Проверить `ip route`
на конфликт до создания.

### 2.5 Каталоги и доступ

```bash
mkdir -p /opt/stacks /opt/backups/restic /srv/ioainet/volume /var/lib/ioainet
```

### 2.6 Тоннель (админ-плоскость)

Тип выбрать: **WireGuard на хосте** (рекомендуется: минимум зависимостей, UDP-порт,
ключи на владельца/агента) или Tailscale/SSH-туннель. После поднятия тоннеля:
- админ-сервисы доступны только через тоннель (NPM Access List «Tunnel only» по
  адресу тоннеля; порты админок — `127.0.0.1` или внутренняя сеть);
- SSH — только из тоннеля/IP-allowlist (если решим);
- наружу — только 80/443 (публичные сайты) и порт тоннеля.

Итог фазы: SSH только по ключу, ufw/fail2ban/chrony/unattended-upgrades, Docker с
`proxy_net`, тоннель; снапшот «base-01».

---

## 3. Фаза 2 — репозиторий и секреты

`ioainet_server` — единственное место для IaC нового контура:

```
infra/<стек>/docker-compose.yml   # compose с комментариями «каждая строка объяснена»
scripts/                          # операции (адаптированные из рецептов Stratum)
docs/                             # карта, схема, runbook, история изменений
ops/ssh/*.pub                     # только публичные ключи; приватные — вне git
secrets/                          # ПУСТО в git (.gitignore), файлы на хосте 600
```

- `.gitignore`: `secrets/`, `ops/ssh/id_*`, `*.env`, `inbox/`, `var/`, `*.bak-*`, `*.log`.
- Защита main: PR, обязательные проверки (линки, секреты, compose-валидность, тесты),
  без прямых пушей; релиз — тег `<проект>-v<версия>`.
- Новые секреты (создать заново, не копировать старые значения):

| Секрет | Где живёт (хост, 600) | Кто создаёт |
|---|---|---|
| SSH-ключ агента к серверу | `/opt/stacks/dsh/secrets/ssh/id_ed25519_ioainet` | владелец/агент, pub — в `authorized_keys` |
| Ключ записи в GitHub (deploy key write / token) | `…/secrets/ssh/…` или токен | владелец (даст ключи позже) |
| пароль restic | `/root/.restic-pass` + менеджер паролей | новый случайный |
| пароль Access List / SSO | NPM/SSO + менеджер паролей | владелец (`Ioainet_admin` или SSO) |
| API-токен Portainer (если будет) | `…/secrets/portainer-token` | Portainer |
| токен DSH web | журнал/профиль DSH | DSH при первом запуске |
| Telegram bot token | `/opt/stacks/tgbridge/secrets/bridge.env` | `@BotFather` — бот `@ioainet_tg_bot` |
| DeepSeek/др. AI-ключи | `/opt/stacks/dsh/secrets/…` или Portainer Env | личные кабинеты (новые) |
| Яндекс 360 OAuth-токены | `/opt/stacks/yandex-mcp/secrets/…` (по одному на сервис) | Яндекс ID → «Доступы к данным» |
| Kuma API key / push-токен | `secrets/kuma-api-key`, `/root/.kuma-push-token` | Kuma |
| Яндекс Диск токен/папка | `/root/yandex-token`, `/opt/stacks/…/secrets` | владелец: своя папка `ioainet-backups` |
| SMTP `@stratum.is` | `secrets/yandex-smtp` | новый пароль приложения |
| сборщик почты `@ioainet.io` | `secrets/…` | учётки хостинга reg.ru (свои) |

Правило: значения не печатать в чат/логи; `check-secrets.sh` (адаптированный) перед PR.

---

## 4. Фаза 3 — минимальный контур (порядок важен)

Ставить по одному стеку, после каждого — проверка и точка восстановления (снапшот).
Живые compose старого контура — источник «как есть»; для нового берите из репозитория
Stratum где есть (`portal`, `tgbridge`, `ingress`, `search`, `search-mcp`, `stratum-mcp`,
`stt`, `school`, `spiral-site`, `counter`, `ollama`, `auth`; `infra`/NPM и `monitor` —
с хоста старого сервера — `/opt/stacks/infra/docker-compose.yml`, `monitor`) и сверяйте
с живым Portainer; Plane/BTC compose не нужны.

| # | Стек | Что поднять | Проверка | Примечание для ioainet |
|---|---|---|---|---|
| 1 | `infra` | `npm` (jc21/nginx-proxy-manager:2.17.1); `autoheal` — только через socket-proxy или без него | NPM через тоннель (порт 81 на 127.0.0.1), вход, 2FA, ACL `Ioainet_admin`/Tunnel only | порты 80/443; LE; админка не публикуется |
| 2 | `portal` | `portal` (nginx:1.27) + nginx.conf | `curl -I` из тоннеля → 401/200 | внутренний портал; состав страниц — по [portal-pages.md](portal-pages.md) (переносить выборочно) |
| 3 | `monitor` | `kuma`, `dozzle` (опц., через socket-proxy) | Kuma UI, мониторы, алерты в `@ioainet_tg_bot` + `ioainet_alert@stratum.is` | доступ только через тоннель |
| 4 | `tunnel` | WireGuard/Tailscale (выбрать) | подключение, доступ к админ-страницам только из тоннеля; из интернета — 404/закрыто | замена x-ui; ключи владелец/агент |
| 5 | `dsh` | официальный DSH «из коробки» (не `stratum/dsh`; способ уточнить) | вход через `agents.ioainet.io` (тоннель), агент отвечает | новый профиль, свой workspace `/srv/ioainet/volume`, свои ключи AI |
| 6 | `tgbridge` | новый бот `@ioainet_tg_bot`, новый `bridge.env`; код бота из offlinenet | `/health`, сообщение в чате → сессия DSH | свой деплой/том; порт 8098 не публикуется |
| 7 | `yandex-mcp` | Node-шлюз (по образцу `spiral-gateway`): `mcp_servers/mcp_tools/mcp_call` → MCP Яндекс 360 | из `proxy_net`: `mcp_tools` показывает инструменты Календаря; тестовое событие создаётся/читается | **замена Plane**; вход только внутренний; выход HTTPS OAuth; токены в secrets; своей БД нет |
| 8 | `backup` | restic + таймеры backup/freshness/restore-drill; офсайт на Яндекс Диск | первый снимок, restore в `/tmp`, push в Kuma; восстановление ДО открытия порта | своя папка `ioainet-backups`, свой пароль/токен; Plane/BTC дампов нет |
| 9 | `dispatcher` | `stratum_dispatcher_collect.py` (адаптировать пути/имена) → JSON в `portal/html/{admin,dispatcher}` | `/admin.html`, `/dispatcher.html` получают свежий JSON (через тоннель) | docker-метрики — через socket-proxy, не сырой сокет |
| 10 | публичный сайт | `ioainet.tech` (портал проекта) + юр. страница — хостинг reg.ru или наш NPM (уточнить) | `curl -I https://ioainet.tech` | если наш — `site`-статика в NPM; если reg.ru — вне сервера |
| 11 | опционально/позже | `beszel` (socket-proxy), `searxng`+`search-mcp`, `stt`, `ingress`, `code` (тоннель), `tgbridge-test`, свой `stratum-mcp`-аналог | по каждому — свой чек-лист и монитор | решается после MVP; `ollama` — не в MVP; `x-ui`, `counter`, `school`, `spiral-site`, `stub` — не переносим |

Замечания:
- **yandex-mcp**: официальные MCP-эндпоинты Яндекс 360 (Streamable HTTP,
  `Authorization: OAuth <токен>`): Календарь `/v1/calendar/mcp` (календари, события,
  участники); при необходимости Почта/Диск/Телемост/Админ — отдельными токенами.
  Данные — в Яндексе; локальной БД нет; наружу порт не публикуется.
- **dsh/tgbridge**: код `tgbridge` — из `projects/tgbridge`; раньше мост и агент
  делили образ `stratum/dsh`; на ioainet образ/способ запуска — по решению владельца
  (уточнить «DSH из коробки»).
- **portal**: nginx-конфиг старого портала проксирует `/tags/export`, `/inventory/*`,
  `/scripts/*` в `tgbridge:8098` — оставить только если эти функции будут.
- **кастомные образы**: `stratum/dsh` — не используем; `stratum/btc-*` — не будет;
  свои образы (если появятся) — свои теги (`ioainet/*`) или GHCR, в compose точный
  тег/digest.

---

## 5. Замена имён/путей (свои значения ioainet)

Проверка, что в новом контуре нет старого (кроме исторических документов offlinenet):

```bash
grep -RIn --exclude-dir=.git -E \
  'offlinenet\.io|82\.23\.177\.216|172\.20\.|/srv/stratum|Stratum_admin|stratum-backups|stratum\.is|/opt/stacks/dsh' .
```
(упоминания `stratum.is` допустимы только как почтовый домен проекта — адреса
`ioainet_*@stratum.is`; проверить по контексту.)

| Старое | Новое (ioainet) |
|---|---|
| `offlinenet.io` | `ioainet.io` |
| `82.23.177.216` | `212.108.82.12` |
| `172.20.0.0/16`, `172.20.0.0/24`, `172.20.0.1` | `172.21.0.0/16`, `172.21.0.0/24`, `172.21.0.1` |
| `/srv/stratum/volume` | `/srv/ioainet/volume` |
| hostname `stratum` | `ioainet` |
| ACL `Stratum_admin` | `Ioainet_admin` (или SSO) |
| `stratum-backups` | своя папка `ioainet-backups` |
| `@stratumagent_bot` | `@ioainet_tg_bot` |
| `alert@stratum.is` и др. старые алиасы | свои: `ioainet_alert@stratum.is` и др. |
| ключи `id_ed25519_stratum`, `id_ed25519_github` | новые ключи ioainet |
| `stratum/*` образы | официальные/свои теги ioainet |
| `plane.*`, `btc.*`, `counter.*`, `ai-school.*` | отсутствуют (Plane/BTC/журнал не переносим) |
| `ioainet.tech` (портал проекта) | по решению: reg.ru или наш NPM |

NPM-маршруты, сертификаты, Access List, env-файлы, таймеры, мониторы Kuma, пути в
скриптах (IP/порты/каталоги), тексты портала и шаблоны писем — пройти по списку.

---

## 6. Приёмка нового сервера

- [ ] `ssh` по ключу работает; пароль и root-пароль запрещены (`sshd -T`).
- [ ] `ufw status`: только 22/2222 (по решению), 80, 443, порт тоннеля; `ss -ltn`
      не показывает лишних `0.0.0.0` (Docker-publish запрещён).
- [ ] Docker: нужные стеки `Up`/`healthy`; `restart: unless-stopped`, лимиты,
      healthcheck, no-new-privileges; сырой `docker.sock` не смонтирован в прикладные
      контейнеры (только ограниченный socket-proxy).
- [ ] Из интернета недоступны: NPM-админка (81), `core`, `agents`, `status`, `logs`,
      Portainer, SSH-админка — 404/403/отказ; доступ только из тоннеля; NPM Access List
      «Tunnel only» работает; даже форма логина снаружи не открывается.
- [ ] Публично работает только `ioainet.tech` (портал проекта + юр. страница) —
      если хостинг наш; сайты зон `ioainet.*` — на reg.ru.
- [ ] `@ioainet_tg_bot` отвечает; тестовое сообщение доходит до DSH; `yandex-mcp`
      видит Календарь (создать/прочитать тестовое событие); алерты Kuma доходят в
      Telegram и на `ioainet_alert@stratum.is`.
- [ ] Бэкап: свежий снимок restic; офсайт в свою папку читаем; восстановление файла в
      `/tmp` прошло; `restore-drill` по таймеру; push в Kuma работает.
- [ ] Секреты: в git нет (`git grep` + `check-secrets.sh`), файлы 600; все ключи свои.
- [ ] `grep` по старым именам/путям/доменам — только исторические документы.
- [ ] Plane/BTC отсутствуют (нет контейнеров, сетей, таймеров, маршрутов, дампов).
- [ ] Снапшот «prod-ready-01» у провайдера; recovery-коды 2FA сохранены; runbook записан.
- [ ] Внешний dead-man — помечен «отложено до 2-й независимой машины» (не забыт).

---

## 7. Переключение / откат / эксплуатация

- Переключение DNS на `212.108.82.12` — когда приёмка пройдена и TTL низкий.
  Старый `offlinenet.io` не трогать; данные не переносить; проекты разведены.
- Откат: вернуть A-записи на старые значения (записать текущие!); новый сервер
  оставить для разбора; данные не потеряны (новый контур изначально чистый).
- Эксплуатация: еженедельно `/admin.html` (патчи, Trivy, ufw/fail2ban, таймеры),
  `/dispatcher.html` (RAM/swap/PSI/контейнеры/бэкап), `/backup.html`; ежемесячно
  restore-drill; обновления образов — по одному, с бэкапом/откатом; новые сервисы
  и DNS — через PR/решение (R-28 для T3).
- Никаких ручных правок в проде: всё через репозиторий + скрипты, с бэкапом и откатом.

---

## 8. Ориентиры по ресурсам

| Параметр | Оценка |
|---|---|
| 8 vCPU / 32 GB RAM | с запасом для MVP (NPM+portal+Kuma+Dozzle+dsh+tgbridge+yandex-mcp+бэкапы ≈ 2–4 GB RAM); Plane/BTC/Ollama в MVP не входят |
| 240 GB NVMe | ОС 15–25 GB + образы/логи 20–40 GB + данные ~5–10 GB + restic 20–60 GB; офсайт обязателен; следить за 80% |
| Бэкапы | локально на том же диске — быстрый откат; офсайт на Яндекс Диск (своя папка); 7д/4нед/6мес — пересчитать под объём |
| Модели/тяжёлое | Ollama — вне MVP и вне основного диска (отдельное решение) |
