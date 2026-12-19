# План: новый сервер ioainet.io на 212.108.82.12

Цель: поднять самостоятельный контур `ioainet.io` на отдельном сервере
(8 vCPU / 32 GB RAM / 240 GB NVMe, IP `212.108.82.12`) по рецептам `offlinenet.io`,
без переноса старых секретов, истории сессий и чужих доменов.

Актуализировано 19.12.2026 по решениям владельца: [ioainet-decisions.md](ioainet-decisions.md).
Целевые стеки и входы/выходы — [ioainet-stacks.md](ioainet-stacks.md), схема —
[architecture-ioainet.svg](architecture-ioainet.svg), старая карта —
[offlinenet-map.md](offlinenet-map.md), ведение портала — [portal-rules.md](portal-rules.md).
Это план, а не выполненные действия: на новом сервере пока ничего не ставилось.

## 0. Что уже решено (19.12.2026)

- **Plane — нет.** Вместо него **Яндекс Календарь 360 + MCP** — полная аналогия с
  offlinenet: Календарь, Почта, Диск, Телемост, Админ; оптимизированные правила
  экономии токенов — из offlinenet. Локальный шлюз `yandex-mcp` (по образцу
  `spiral-gateway`). Всё связанное с Plane не переносится.
- **BTC — нет** (подтверждено). Стек `btc`, сеть `btc_btc_internal`, таймеры/дампы/
  маршруты/образы — не переносятся.
- **DSH — «из коробки»** (подтверждено): кастомный `stratum/dsh` не используем;
  `stratum/btc-*` не будет. `tgbridge` — позже: адаптация кода из offlinenet под
  ioainet; **на старте не ставим**.
- **Админ-плоскость — только через тоннель** («как offlinenet»: SSH-reverse
  `laptop-bridge` + свой `bridge.bat` «комбайн» с автозагрузкой). **SSH 22/2222 пока
  публично, только ключ** (решение владельца; позже решим про закрытие); ключи — по
  одному на устройство.
- **`docker.sock` — правильно:** не монтировать в прикладные контейнеры; только
  ограниченный `docker-socket-proxy` или без него.
- **Внешний dead-man** — отложен: сделать, когда появится вторая независимая машина.
- **Бэкапы:** свой restic-пароль/токен и своя папка на Яндекс Диске (`ioainet-backups`),
  не смешивать с `stratum-backups`; все пароли независимые.
- **DNS/сайты:** регистратор reg.ru; зоны `ioainet.com/.io/.ru/.space/.store/.tech/.today`
  (+ `www`), сайты — на хостинге reg.ru; сервисные поддомены — A → `212.108.82.12`.
  **`ioainet.tech` пока не нужен** (сайт/юр. страница — позже, когда понадобится).
- **Публичные сайты на нашем сервере:** `school.ioainet.io` — аналог ai-school (та же
  задумка/функционал; доступ — как в offlinenet/решение); `spiral-site` — ведём с
  нового сервера (домен уточнить, напр. `spiral.ioainet.io`).
- **Ollama — ставим**: памяти 32 ГБ хватает; порт только внутренний, модели — отдельный
  том и вне restic; следить за диском 240 ГБ.
- **code-server** (`code`) — в целевом наборе (по задумке: VS Code + DSH в разных
  контейнерах, общий `/srv/ioainet/volume`, доступ только тоннель).
- **Почта/алерты:** почта домена `@ioainet.io` — на хостинге reg.ru; основная почта
  проекта — `@stratum.is` (свои адреса/папки/правила), пример `ioainet_alert@stratum.is`;
  сборщик писем зоны `@ioainet.io` — свой.
- **Telegram-бот:** новый `@ioainet_tg_bot` (код — из offlinenet, переработка; позже).
- **Ключи:** свои AI-ключи, новые SSH/restic/ACL/Portainer/OAuth/Telegram-токены;
  проекты offlinenet и ioainet полностью разведены, данные не переносятся.
- **GitHub:** ключи для записи в `vdovets/ioainet_server` будут даны; защита main,
  PR/CI, `check-secrets`, `compose-drift`, теги релизов.
- **Портал-первым:** первый стек — **Portainer**; сразу за ним портал `core.ioainet.io`
  (только тоннель), всё ведём там с первого дня; берём только админ-серверную часть
  страниц. Правила — [portal-rules.md](portal-rules.md).
- **`counter`** (счётчик посещений журнала offlinenet.tech + GeoIP) — не нужен;
  **`x-ui`** — заменён тоннелем (технически грамотнее: нет публичного 8443/панели).
- **Открыто:** SSH-пользователь/порт и TZ; способ «DSH из коробки»; когда ставим
  `tgbridge`; домен `spiral-site` и доступ `school.ioainet.io`; MVP и новые стеки из
  задумки (serena, context7, playwright, docker MCP и др.); ключ записи в GitHub.

---

## 1. Фаза 0 — подготовка провайдера и DNS (день 0)

1. Проверить сервер в панели провайдера: IP `212.108.82.12`, 8 vCPU / 32 GB / 240 GB,
   свежий Ubuntu LTS. Зафиксировать IPv6 (если есть — решить про AAAA).
2. 2FA у провайдера, recovery-коды; консольный доступ (KVM/VNC) — break-glass.
3. Первый снапшот «clean-01» до изменений; записать провайдера/тариф/срок оплаты.
4. Firewall провайдера (если есть): снаружи только 80, 443, 2222 (SSH пока публично)
   и порты тоннеля (8410/8411 не публичные — только на 172.21.0.1; при необходимости
   WireGuard позже); остальное закрыто. UFW — вторая линия.
5. DNS (reg.ru): сайты/зоны — на хостинге reg.ru; сервисные A-записи на
   `212.108.82.12` заводить по мере готовности (стартовый набор: `nginx`, `core`,
   `agents`, `status`, `logs`; публичные `school`, `spiral` — по мере запуска).
   TTL 300 на время стройки. Не заводить `*` и лишние имена заранее.
   `ioainet.tech` пока не трогаем/не поднимаем.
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
# новые ключи (локально, НЕ ключи offlinenet):
#   ssh-keygen -t ed25519 -a 100 -C "agent@ioainet" -f ~/.ssh/id_ed25519_ioainet
#   (по одному ключу на устройство; публичную часть в /home/agent/.ssh/authorized_keys)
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
Порт/пользователь — уточнить; SSH пока публично, только ключ (решение владельца).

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
ufw allow 2222/tcp      # SSH пока публично (только ключ); позже — закрыть/allowlist
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow from 172.21.0.0/16 to 172.21.0.1 port 8410,8411 proto tcp   # тоннель (как offlinenet)
ufw enable
ufw status numbered
fail2ban-client status
```

**Правило ioainet:** Docker-publish на `0.0.0.0` запрещён (обходит ufw — пример
offlinenet: x-ui 8443). Сервисы — только в `proxy_net`; панели — на `127.0.0.1`/
через тоннель; наружу — только NPM 80/443 и SSH 2222 (пока); `DOCKER-USER`/security
group провайдера — дополнительно.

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

### 2.5 Каталоги, портал-первым

```bash
mkdir -p /opt/stacks /opt/backups/restic /srv/ioainet/volume/{projects,memory,.skills} /var/lib/ioainet
```

Сразу после Docker — **Portainer** (первый стек) и **portal**, чтобы с первого дня
вести проект на `core.ioainet.io` ([portal-rules.md](portal-rules.md)).

### 2.6 Тоннель «как offlinenet»

- Перенести/адаптировать `infra/laptop-bridge`: на сервере — `GatewayPorts clientspecified`
  (drop-in sshd, как в old `host/install-sshd.sh`), ufw-правило на 8410/8411 с
  `172.21.0.0/16`; на устройстве — свой `bridge.bat` (режимы `-All`/`-Sensor`/`-Tunnel`/
  `-Status`/`-InstallTask`/`-Stop`/`-RemoveTask`, задача Планировщика с автозапуском при
  входе, цикл переподключения) + `bridge.ps1` (обратные форварды 8410/8411 на
  `172.21.0.1`, SOCKS 1080, RDP 13389, `ServerAliveInterval=30`).
- В параметрах: IP `212.108.82.12`, новый пользователь/порт/ключ (позже),
  `BridgeIp 172.21.0.1`. Публичных портов у тоннеля нет.
- **С других машин:** ключ — файл; положить тот же ключ или (лучше) отдельный ключ на
  каждое устройство в `authorized_keys` одного пользователя и запустить тот же
  `bridge.bat`. Пока SSH публично (ключ), вход с любой машины не зависит от тоннеля.
- Админ-сервисы: NPM Access List «Tunnel only» + порты на `127.0.0.1` (NPM 81,
  Portainer 9443). Из интернета — даже форма логина недоступна.
- `x-ui` не переносим: для админ-доступа тоннель технически грамотнее (нет публичного
  VPN-порта и панели 3x-ui); WireGuard — только если позже решим.

Итог фазы: SSH только по ключу, ufw/fail2ban/chrony/unattended-upgrades, Docker с
`proxy_net`, Portainer+portal, тоннель; снапшот «base-01».

---

## 3. Фаза 2 — репозиторий и секреты

`ioainet_server` — единственное место для IaC нового контура:

```
infra/<стек>/docker-compose.yml   # compose с комментариями «каждая строка объяснена»
scripts/                          # операции (адаптированные из рецептов Stratum)
docs/                             # карта, схема, runbook, портал, история
ops/ssh/*.pub                     # только публичные ключи; приватные — вне git
secrets/                          # ПУСТО в git (.gitignore), файлы на хосте 600
```

- `.gitignore`: `secrets/`, `ops/ssh/id_*`, `*.env`, `inbox/`, `var/`, `tmp/`, `*.bak*`, `*.log`.
- Защита main: PR, обязательные проверки (линки, секреты, compose-валидность, тесты,
  portal-sync, сборка портала), без прямых пушей; релиз — тег `<проект>-v<версия>`.
- Новые секреты (создать заново, не копировать старые значения):

| Секрет | Где живёт (хост, 600) | Кто создаёт |
|---|---|---|
| SSH-ключ агента к серверу | `/opt/stacks/dsh/secrets/ssh/id_ed25519_ioainet` | владелец/агент, pub — в `authorized_keys` |
| Ключи устройств (ноутбук и др.) | `authorized_keys` пользователя `agent` (по строке на устройство) | владелец |
| Ключ записи в GitHub (deploy key write / token) | `…/secrets/ssh/…` или токен | владелец (даст позже) |
| пароль restic | `/root/.restic-pass` + менеджер паролей | новый случайный |
| пароль Access List / SSO | NPM/SSO + менеджер паролей | владелец (`Ioainet_admin` или SSO) |
| API-токен Portainer | `…/secrets/portainer-token` | Portainer |
| токен DSH web | журнал/профиль DSH | DSH при первом запуске |
| Telegram bot token | `/opt/stacks/tgbridge/secrets/bridge.env` | `@BotFather` — бот `@ioainet_tg_bot` (позже) |
| DeepSeek/др. AI-ключи | `/opt/stacks/dsh/secrets/…` или Portainer Env | личные кабинеты (новые) |
| Яндекс 360 OAuth-токены | `/opt/stacks/yandex-mcp/secrets/…` (по одному на сервис: Calendar, Mail, Disk, Telemost, Admin) | Яндекс ID → «Доступы к данным» |
| Kuma API key / push-токен | `secrets/kuma-api-key`, `/root/.kuma-push-token` | Kuma |
| Яндекс Диск токен/папка | `/root/yandex-token`, `…/secrets` | владелец: своя папка `ioainet-backups` |
| SMTP `@stratum.is` | `secrets/yandex-smtp` | новый пароль приложения |
| сборщик почты `@ioainet.io` | `secrets/…` | учётки хостинга reg.ru (свои) |

Правило: значения не печатать в чат/логи; `check-secrets.sh` (адаптированный) перед PR.

---

## 4. Фаза 3 — минимальный контур (порядок важен)

Ставить по одному стеку, после каждого — проверка и точка восстановления (снапшот).
Живые compose старого контура — источник «как есть»; для нового берите из репозитория
Stratum там, где есть (`portal`, `tgbridge`, `ingress`, `search`, `search-mcp`,
`stratum-mcp`, `stt`, `school`, `spiral-site`, `ollama`, `auth`; `infra`/NPM и `monitor`
— с хоста старого сервера, `/opt/stacks/infra/docker-compose.yml`, `monitor`) и
сверяйте с живым Portainer; Plane/BTC compose не нужны.

| # | Стек | Что поднять | Проверка | Примечание для ioainet |
|---|---|---|---|---|
| 1 | **`portainer`** | `portainer/portainer-ce:2.45.5`, `127.0.0.1:9443` (через тоннель/SSH-форвард), API-токен | вход через тоннель/туннель; видит контейнеры/стеки; страница на портале | **первый стек**; live compose; наружу не публиковать; с него начинаем вести портал |
| 2 | `infra` | `npm` (jc21/nginx-proxy-manager:2.17.1); `autoheal` — только через socket-proxy или без него | NPM через тоннель (81 на 127.0.0.1), вход, 2FA, ACL `Ioainet_admin`/«Tunnel only» | порты 80/443; LE; админка не публикуется |
| 3 | `portal` | `portal` (nginx:1.27) + nginx.conf | `curl -I` из тоннеля → 401/200; версия в подвале | **сразу после Portainer**; скелет: index/sitemap/documents/decisions + страница Portainer; правила [portal-rules.md](portal-rules.md); только админ-страницы |
| 4 | `tunnel` | SSH-reverse `laptop-bridge` (серверная часть + `bridge.bat`/`bridge.ps1` на устройстве) | тоннель поднят; админки доступны только через него; из интернета 404/закрыто; автозагрузка `-InstallTask` | «как offlinenet», свои IP/ключи/порты; замена x-ui; SSH 2222 пока публично (ключ) |
| 5 | `monitor` | `kuma` (2.5.12), `dozzle` (через socket-proxy) | Kuma UI, мониторы, алерты в `@ioainet_tg_bot` + `ioainet_alert@stratum.is` | доступ только через тоннель |
| 6 | `dsh` | официальный DSH «из коробки» (не `stratum/dsh`; способ уточнить) | вход через `agents.ioainet.io` (тоннель), агент отвечает | новый профиль, workspace `/srv/ioainet/volume` (`projects/`, `memory/`, `.skills/`), свои ключи AI |
| 7 | `yandex-mcp` | Node-шлюз (по образцу `spiral-gateway`): `mcp_servers/mcp_tools/mcp_call` → все MCP Яндекс 360 (Calendar, Mail, Disk, Telemost, Admin) | из `proxy_net`: `mcp_tools` показывает инструменты; тестовые вызовы (событие/письмо/диск) | **замена Plane**; вход внутренний; выход HTTPS OAuth; токены по сервисам в secrets; своей БД нет; правила экономии токенов — из offlinenet |
| 8 | `code` | код `code-server` (4.146.0) | из тоннеля открывается VS Code; общий workspace виден | по задумке: Kilo Code/Continue; только тоннель |
| 9 | `school` | `school` (nginx:1.27, статика) | `school.ioainet.io` отвечает; контент — аналог ai-school | та же задумка и функционал; доступ — как в offlinenet/решение |
| 10 | `spiral-site` | `spiral-site` (nginx:1.27, статика) | `spiral.*` отвечает | витрина Spiral — ведём с нового сервера; домен уточнить |
| 11 | `ollama` | `ollama/ollama` | внутренний `:11434` отвечает; модель загружена | своя LLM; памяти 32 ГБ хватает; порт только внутренний; модели — отдельный том, вне restic |
| 12 | `backup` | restic + таймеры backup/freshness/restore-drill; офсайт на Яндекс Диск | первый снимок, restore в `/tmp`, push в Kuma; восстановление ДО открытия порта | своя папка `ioainet-backups`, свой пароль/токен; Plane/BTC дампов нет; модели ollama исключены |
| 13 | `dispatcher` | host-сборщик (адаптировать `stratum_dispatcher_collect.py`: пути/имена/пороги) → JSON в `portal/html/{admin,dispatcher}` | `/admin.html`, `/dispatcher.html` получают свежий JSON (через тоннель) | docker-метрики — через socket-proxy, не сырой сокет |
| 14 | `tgbridge` (позже) | новый бот `@ioainet_tg_bot`, новый `bridge.env`; код бота — адаптация `projects/tgbridge` | `/health`, сообщение в чате → сессия DSH | **на старте не ставим**; свой деплой/том; порт 8098 не публикуется |
| 15 | опционально/позже | `socket-proxy` (обязательно при использовании docker API), `searxng`+`search-mcp`, `stt`, `ingress`, `beszel`, `tgbridge-test`, свой MCP-мост к данным; кандидаты из задумки: `serena`, `context7`, `playwright`, `docker/portainer MCP`, `sequential-thinking`, `yandex-wiki`, `new-api`, `forgejo/gitea`, `SOPS+age` | по каждому — свой чек-лист и монитор | решается после MVP; `x-ui`, `counter`, `stub` — не переносим |

Замечания:
- **yandex-mcp**: официальные MCP-эндпоинты Яндекс 360 (Streamable HTTP,
  `Authorization: OAuth <токен>`): Календарь `/v1/calendar/mcp` (календари, события,
  участники), Почта, Диск, Телемост, Админ — полная аналогия с offlinenet; токен на
  сервис; данные — в Яндексе; локальной БД нет; наружу порт не публикуется.
- **dsh/tgbridge**: `tgbridge` — из `projects/tgbridge`, позже; DSH — официальный
  «из коробки»; раньше мост и агент делили кастомный образ — на ioainet не так.
- **portal**: nginx-конфиг старого портала проксирует `/tags/export`, `/inventory/*`,
  `/scripts/*` в `tgbridge:8098` — оставить только если эти функции будут.
- **кастомные образы**: `stratum/dsh` — не используем; `stratum/btc-*` — не будет;
  свои образы (если появятся) — свои теги (`ioainet/*`) или GHCR, в compose точный
  тег/digest.
- **Портал-первым:** каждый стек из таблицы получает страницу на портале и строку в
  `ingress` в том же PR; без страницы стек не считается принятым.

---

## 5. Замена имён/путей (свои значения ioainet)

Проверка, что в новом контуре нет старого (кроме исторических документов offlinenet):

```bash
grep -RIn --exclude-dir=.git -E \
  'offlinenet\.io|82\.23\.177\.216|172\.20\.|/srv/stratum|Stratum_admin|stratum-backups|/opt/stacks/dsh' .
```
(упоминания `stratum.is` допустимы только как почтовый домен проекта — адреса
`ioainet_*@stratum.is`; проверить по контексту.)

| Старое | Новое (ioainet) |
|---|---|
| `offlinenet.io` | `ioainet.io` |
| `82.23.177.216` | `212.108.82.12` |
| `172.20.0.0/16`, `172.20.0.0/24`, `172.20.0.1` | `172.21.0.0/16`, `172.21.0.0/24`, `172.21.0.1` |
| `/srv/stratum/volume` | `/srv/ioainet/volume` (подпапки `projects/`, `memory/`, `.skills/`) |
| hostname `stratum` | `ioainet` |
| ACL `Stratum_admin` | `Ioainet_admin` (или SSO) + «Tunnel only» |
| `stratum-backups` | своя папка `ioainet-backups` |
| `@stratumagent_bot` | `@ioainet_tg_bot` |
| `alert@stratum.is` и др. старые алиасы | свои: `ioainet_alert@stratum.is` и др. |
| ключи `id_ed25519_stratum`, `id_ed25519_github` | новые ключи ioainet (по ключу на устройство) |
| `stratum/*` образы | официальные/свои теги ioainet |
| `plane.*`, `btc.*`, `counter.*` | отсутствуют (Plane/BTC/журнал не переносим) |
| `ai-school.offlinenet.io` | `school.ioainet.io` |
| `ioainet.tech` (портал проекта) | пока не нужен (хостинг reg.ru; сайт/юр. страница — позже) |
| `spiral.stratum.is` | `spiral.*` (домен уточнить) |
| `x-ui` 8443 | нет; тоннель «как offlinenet» (SSH-reverse + `bridge.bat`) |

NPM-маршруты, сертификаты, Access List, env-файлы, таймеры, мониторы Kuma, пути в
скриптах (IP/порты/каталоги), тексты портала и шаблоны писем — пройти по списку.

---

## 6. Приёмка нового сервера

- [ ] `ssh` по ключу работает (с любого устройства с ключом); пароль и root-пароль
      запрещены (`sshd -T`); SSH пока публично, только ключ — осознанное временное решение.
- [ ] `ufw status`: 22/2222 (пока), 80, 443, 8410/8411 только с `172.21.0.0/16` на
      `172.21.0.1`; `ss -ltn` не показывает лишних `0.0.0.0` (Docker-publish запрещён).
- [ ] Docker: нужные стеки `Up`/`healthy`; `restart: unless-stopped`, лимиты,
      healthcheck, no-new-privileges; сырой `docker.sock` не смонтирован в прикладные
      контейнеры (только ограниченный socket-proxy).
- [ ] Из интернета недоступны: NPM-админка (81), `core`, `agents`, `status`, `logs`,
      Portainer (9443), Dozzle — 404/403/отказ; доступ только из тоннеля; NPM Access List
      «Tunnel only» работает; даже форма логина снаружи не открывается.
- [ ] Тоннель «как offlinenet»: `bridge.bat` на устройстве поднимает обратные форварды;
      `-Status` показывает фактические слушатели; автозагрузка (`-InstallTask`) включена;
      с другой машины вход работает (свой ключ в `authorized_keys`).
- [ ] **Portainer — первый стек**, работает через тоннель; страница Portainer на портале.
- [ ] **Портал `core.ioainet.io`** развёрнут, только тоннель; реестр/меню/карта сходятся,
      сборка/тест зелёные, версия и тег `portal-v…`, `html.bak-*`; секретов в HTML нет;
      страницы только админ-серверные (не 69).
- [ ] Публично работают только `school.ioainet.io` (аналог ai-school) и `spiral.*`
      (витрина с нового сервера) — по мере запуска; сайты зон `ioainet.*` — на reg.ru;
      `ioainet.tech` пока не поднимается.
- [ ] `yandex-mcp` видит инструменты всех Яндекс 360 (Календарь, Почта, Диск, Телемост,
      Админ) — тестовые вызовы; токены в secrets.
- [ ] `dsh` — официальный «из коробки», вход через тоннель; `code` — VS Code через тоннель;
      `ollama` — внутренний :11434, модель отвечает; `school`/`spiral-site` — статика.
- [ ] `@ioainet_tg_bot`/`tgbridge` — позже (не на старте); когда ставим — сообщение
      доходит до DSH; алерты Kuma — в TG + на `ioainet_alert@stratum.is` (настроить
      получателей заранее; бот появится позже).
- [ ] Бэкап: свежий снимок restic; офсайт в свою папку читаем; восстановление файла в
      `/tmp` прошло; `restore-drill` по таймеру; push в Kuma работает; модели ollama не в restic.
- [ ] Секреты: в git нет (`git grep` + `check-secrets.sh`), файлы 600; все ключи свои.
- [ ] `grep` по старым именам/путям/доменам — только исторические документы.
- [ ] Plane/BTC/x-ui/counter/`stratum/dsh` отсутствуют (нет контейнеров, сетей, таймеров,
      маршрутов, дампов).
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
  и DNS — через PR/решение (R-28 для T3); каждый стек/изменение — страница на портале.
- Никаких ручных правок в проде: всё через репозиторий + скрипты, с бэкапом и откатом.

---

## 8. Ориентиры по ресурсам

| Параметр | Оценка |
|---|---|
| 8 vCPU / 32 GB RAM | с запасом для MVP (NPM+portal+Kuma+Dozzle+dsh+tgbridge+yandex-mcp+code+socket-proxy+бэкапы ≈ 3–5 GB RAM) и для своей Ollama (модели в RAM — по выбору); Plane/BTC не входят |
| 240 GB NVMe | ОС 15–25 GB + образы/логи 20–40 GB + данные ~5–10 GB + restic 20–60 GB + **модели Ollama** (десятки GB — по выбору модели); офсайт обязателен; следить за 80% |
| Бэкапы | локально на том же диске — быстрый откат; офсайт на Яндекс Диск (своя папка); 7д/4нед/6мес — пересчитать под объём; модели Ollama исключить |
| Тяжёлое | Ollama-модели, Playwright-браузер и т.п. — отдельные тома/вне restic; диск контролировать |
