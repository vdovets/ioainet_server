# План: новый сервер ioainet.io на 212.108.82.12

> Рабочее дерево шагов (блок → подблок → шаги, прогресс) — [ioainet-plan-tree.md](ioainet-plan-tree.md); этот файл — подробная «простыня».

Цель: поднять самостоятельный контур `ioainet.io` на отдельном сервере
(8 vCPU / 32 GB RAM / 240 GB NVMe, IP `212.108.82.12`) по рецептам `offlinenet.io`,
без переноса старых секретов, истории сессий и чужих доменов.

Актуализировано 19.12.2026 (раунд 3) по решениям владельца:
[ioainet-decisions.md](ioainet-decisions.md). Стеки и входы/выходы —
[ioainet-stacks.md](ioainet-stacks.md), MCP-прокси — [ioainet-mcp.md](ioainet-mcp.md),
доступ/безопасность — [ioainet-security-access.md](ioainet-security-access.md),
схема — [architecture-ioainet.svg](architecture-ioainet.svg), ведение портала —
[portal-rules.md](portal-rules.md), старая карта — [offlinenet-map.md](offlinenet-map.md).
**Это план, а не выполненные действия:** на новом сервере пока ничего не ставилось.

## 0. Коротко: что решено (детали — в decisions)

- **Берём всё сразу** (единая целевая карта, этапы — только по зависимостям):
  Portainer, NPM, portal, tunnel, sso (**Authelia 4.39.28**), socket-proxy, backup,
  **dsh** (официальный `@deepseek-ai/dsh@0.3.0-rc.4`, Node 24.22.3+, тонкий контейнер
  из официального Node-образа), **mcp-proxy (1MCP) с точки 0**, code, monitor,
  dispatcher, ingress, searxng+search-mcp, ioainet-mcp, 5 MCP Яндекс 360 +
  yandex-wiki/context7/serena/playwright/sequential-thinking/docker-mcp/perplexity,
  ollama, school, spiral-site, beszel, stt, new-api, forgejo/gitea, SOPS+age, counter,
  tgbridge-test, tgbridge.
- **Реестры и аудит:** 3 реестра — [registries/vscode-plugins.md](registries/vscode-plugins.md),
  [registries/dsh-plugins.md](registries/dsh-plugins.md), [registries/our-dsh.md](registries/our-dsh.md)
  (+ `README.md` с 12 правилами аудита; `our-scripts-full.md` 384, `our-rules-full.md` 30);
  **без аудита по ним VS Code-расширения и DSH-плагины не ставим**.
- **Второе мнение 19.12: 01/09/10 утверждены владельцем.** До Portainer — hardening/SSH-ключ/тоннель/офлайн age+restic; Portainer — только `127.0.0.1`/тоннель; NPM+Authelia остаются (проверить authz endpoint/trusted proxies, без Custom Locations); backup+restore-drill; внешний порт-скан. VS Code-контур: **консольный DSH — основной**, визуальный — **Kilo Code в code-server (VS Code-расширение)**; Continue — автодополнение по потребности; Cline/OpenCode/Roo/Copilot — не в старте; «оба контура по мере потребности». Память/workspace — `ioainet-ops`, структура `memory/`, `memory/tasks/`, worktree, FTS-кэш вне Git; **02–08 утверждены владельцем 19.12.2026** (полностью; разбор — [second-opinion/analysis.md](second-opinion/analysis.md), решения 49–52).
- **Яндекс Вики** — утверждена как вторичный внешний глоссарий/«где что лежит» (не канон; Git→Вики; без секретов); **Хронос/календари** (`chronos` + 3 приватных календаря) — **утверждён** 19.12 («пишем код»); календари видны в мобильном приложении Яндекс Календаря и в iOS через CalDAV; см. [ioainet-wiki.md](ioainet-wiki.md), [ioainet-chronos.md](ioainet-chronos.md).
- **reg.ru/DNS/почта (19.12):** 7 сайтов `ioainet.*` на server297 остаются на reg.ru; корень/почта (MX/SPF) не меняются; новые A-записи сервисов → `212.108.82.12` (TTL 300), DMARC `p=none` + DKIM, `billing-ping` **оставить** (решение владельца; не влияет на почту); `info@ioainet.io` открыт, `security@ioainet.io` — псевдоним, вебмастер сменён на `info@`; DNS-записи/DMARC/DKIM — инструкция в [ioainet-regru.md](ioainet-regru.md), CSV — [regru-dns-target.csv](regru-dns-target.csv), проверка — `node scripts/regru-dns-check.mjs`. Старые заглушки из NPM-выгрузки (23 хоста, #16 отсутствует) остаются на старом сервере; см. [ioainet-regru.md](ioainet-regru.md).
- **Desktop/VPN:** Amnezia Premium — основной; VPN-стеки (WireGuard/AmneziaWG и Xray/3x-ui) — **в долг, в конец работ по стекам**; имена не `vpn`/`vpn-*`, порты/SNI позже; 443/NPM/Authelia не трогать; XRDP+XFCE сейчас (loopback 3389, тоннель -L 13389), Guacamole позже; 2-е мнение 11; исследование 443/REALITY — [ioainet-desktop-vpn.md](ioainet-desktop-vpn.md).
- **GitHub:** deploy key добавлен, push выполнен; нужен fine-grained PAT (ссылка/права — [github-ioainet.md](github-ioainet.md)) для `scripts/github-repo-setup.mjs` (описание, топики, labels, защита main).
- **Правила визуального управления (утверждено 19.12):** владелец — Portainer/UI, агент — API/UI, терминал только break-glass; комментарии в compose, pinned digest, бэкап→проверка→откат, HITL, защита от «завалить» — [ioainet-operations-rules.md](ioainet-operations-rules.md).
- **Hostkey/первый деплой:** публичный SSH-ключ — [ioainet-hostkey.md](ioainet-hostkey.md); ждём добавления в панель/доступ; сначала `portainer`+`nginx` (NPM), затем этапы.
- **Исключено:** Plane, BTC, `stratum/dsh`, `stratum/btc-*`, stub; свой VPN/x-ui — на согласовании (см. desktop/VPN);
  Cursor IDE, DesktopCommanderMCP, Infisical, Obsidian, SQLite-сервер — не берём.
- **MCP:** готовый прокси-контейнер **1MCP Agent** (`ghcr.io/1mcp-app/agent`, pin);
  выбираем упаковку по [ioainet-software-choices.md](ioainet-software-choices.md):
  Serena — HTTP-контейнер, Playwright — официальный образ HTTP/SSE, Sequential
  Thinking — stdio в 1MCP; свои шлюзы `spiral-gateway`/`yandex-mcp`/сенсор-обёртку не пишем;
  оставляем доменные `ioainet-mcp` (быв. `stratum-mcp`) и `search-mcp`; все MCP — через 1MCP.
- **Доступ:** максимально закрыто + 2FA: `school.ioainet.io` — за NPM Access List (как
  сейчас); `spiral.stratum.is` — остаётся на своём домене, сайт переезжает на новый
  сервер (DNS A → `212.108.82.12`); админ/служебные поддомены — только тоннель + SSO
  2FA; NPM-админка и внешние аккаунты — 2FA; карты `access.html`/`security.html` на
  портале.
- **Тоннель:** SSH-reverse «как offlinenet» + свой `bridge.bat`/`bridge.ps1`/`bridge.sh` с
  автозагрузкой; SSH **пока публично, только ключ** (`ioainet`:2222, TZ Europe/Moscow);
  ключ на устройство; новое устройство — **файл-комбайн** (одноразовый SSH-ключ с
  forced-command → свой постоянный ключ → ssh config → bridge → проверка → удалить;
  Windows `.bat`+Планировщик, macOS `.command`+launchd, Linux `.sh`+systemd user;
  страница `devices.html`; генератор `device-kit.mjs`).
- **Портал-первым:** первый стек — **Portainer**, сразу за ним `core.ioainet.io`
  (только тоннель) + SSO 2FA; меню-дерево как проводник Windows; версии/коммит/хеши,
  `/versions.html`, теги, claims-снимок, деплой с чистого дерева, антидубли/антираздувание.
- **`tgbridge`** — этап 2–3 после скелета и обживания; бот `@ioainet_tg_bot`, код
  `projects/tgbridge`, переработка.
- **`counter`** — нужен (позже журнал `stratum.today` + счётчик + Яндекс Метрика);
  разворачиваем заранее; старый журнал `offlinenet.tech` идёт до переноса.
- **Финал:** сайт `ioainet.tech` + юр. страница — **самый последний шаг общего плана
  после бота**; второе мнение Perplexity идёт сейчас по [second-opinion/map.md](second-opinion/map.md)
  (9 запросов, разные интервалы, файлы в `requests/`/`responses/`, `verified:false`).
- **Позже всего:** перенос журнала на `stratum.today` + Метрика.
- **Свои значения:** `172.21.0.0/16`/`172.21.0.0/24`/`172.21.0.1`,
  `/srv/ioainet/volume`, `/opt/stacks/<стек>`, `/opt/backups/restic` → Яндекс Диск
  `ioainet-backups`, ACL `Ioainet_admin`, все секреты новые; `ioainet.tech` — в конце;
  почта `@ioainet.io` на reg.ru, алерты `ioainet_alert@stratum.is`; GitHub-ключ ждём.

---

## 1. Фаза 0 — провайдер и DNS

1. Проверить сервер: IP `212.108.82.12`, 8 vCPU / 32 GB / 240 GB, свежий Ubuntu LTS;
   записать провайдера/тариф/срок оплаты, IPv6 (если есть — решить AAAA).
2. 2FA у провайдера, recovery-коды; KVM/VNC — break-glass.
3. Снапшот «clean-01» до изменений.
4. Firewall провайдера (если есть): снаружи только 80, 443, 2222 (SSH пока публично);
   тоннель 8410/8411 — только на `172.21.0.1`; остальное закрыто; UFW — вторая линия.
5. **DNS (reg.ru, зона `ioainet.io`):** сайты/корень/почта — на reg.ru (`31.31.197.48`, MX/SPF не трогаем). A-записи на `212.108.82.12` (TTL 300) **добавлены владельцем 14 шт.:** `agents`, `auth`, `beszel`, `code`, `core`, `git`, `hooks`, `infra`, `logs`, `new-api`, `nginx`, `status`, `school`, `dsh`; **DSH — `dsh.ioainet.io`** (фактическое имя); **`agents` — резерв под идею, НЕ DSH**; резерв `counter` (без маршрута), `desktop` A пока не добавлять; **VPN/имена поддоменов — в долг, не `vpn`**, DNS не заводить; `billing-ping` **оставить** (на почту не влияет). `_dmarc.ioainet.io` TXT уже есть (`v=DMARC1; p=none; aspf=r; sp=none`); DKIM уже есть (`dkim._domainkey.ioainet.io`); DMARC rua — владелец добавляет `rua=mailto:info@ioainet.io` в существующую TXT. Полная таблица — [regru-dns-target.csv](regru-dns-target.csv), пошагово — [ioainet-regru.md](ioainet-regru.md). `spiral.stratum.is` — отдельная зона (icedns/Orangewebsite), A сменить при переключении; `ioainet.tech` — не заводить/оставить на reg.ru до финала.
6. **Почта/вебмастер:** создать `info@ioainet.io` и `security@ioainet.io` в панели reg.ru (почта); `info@` — e-mail администратора сайтов/аккаунта/WHOIS admin/tech, `security@` — контакты безопасности/abuse; проверить приём/отправку; `ioainet_alert@stratum.is` остаётся для алертов. Не менять MX/SPF; DMARC наблюдение; DKIM из панели.
7. **Проверка:** `node scripts/regru-dns-check.mjs` (A/MX/SPF/DMARC; `billing-ping` и DKIM — не ошибки/пояснение); внешний скан — только разрешённые порты; старые заглушки/сайты reg.ru (`ioainet.com/.ru/.space/.store/.today`, `ioainet.tech`) не переносить сейчас; `ai.stratum.is`, `one.stratum.is`, `stratum.is/www`, `stratumuniverse.com/www`, `stratumworld.com/www` — остаются на старом сервере.

Откат: DNS ещё не переключён; TTL 300; изменения только в `ioainet.io` (кроме почты/вебмастера — там без DNS-отката, проверить письмами).

---

## 2. Фаза 1 — базовый хост

Выполнять через консоль провайдера/root; после смены SSH-порта — **не закрывая текущую
сессию**, проверить вход во втором окне.

### 2.1 Пользователь и SSH (решено: `ioainet`:2222, TZ Europe/Moscow)

```bash
adduser --disabled-password --gecos "" ioainet
usermod -aG sudo ioainet
install -d -m 700 -o ioainet -g ioainet /home/ioainet/.ssh
# новые ключи (локально, НЕ ключи offlinenet):
#   ssh-keygen -t ed25519 -a 100 -C "ioainet@<устройство>" -f ~/.ssh/id_ed25519_ioainet_<устройство>
#   (по одному ключу на устройство; публичную часть в authorized_keys; ключ — файл)
cat > /etc/ssh/sshd_config.d/20-ioainet.conf <<'EOF'
Port 2222
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
AllowUsers ioainet
EOF
sshd -t && systemctl reload ssh
# во втором окне: ssh -p 2222 -i ~/.ssh/id_ed25519_ioainet_<устройство> ioainet@212.108.82.12 'id; sudo -n true'
```

Проверка: `sudo sshd -T | grep -E 'port |permitrootlogin|passwordauthentication|allowusers'`.
SSH пока публично, только ключ (решение владельца; позже — IP-allowlist/WireGuard/тоннель).

### 2.2 ОС, обновления, время, swap, sysctl

```bash
apt update && apt full-upgrade -y
apt install -y ufw fail2ban unattended-upgrades chrony restic rsync jq curl ca-certificates
timedatectl set-timezone Europe/Moscow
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
ufw allow from 172.21.0.0/16 to 172.21.0.1 port 8410,8411 proto tcp   # тоннель
ufw enable
ufw status numbered
fail2ban-client status
```

**Правило ioainet:** Docker-publish на `0.0.0.0` запрещён (обходит ufw). Только NPM
публикует 80/443; панели — `127.0.0.1`/тоннель/SSO; наружу — 80, 443, 2222 (пока);
`DOCKER-USER`/security group провайдера — дополнительно.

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

Подсеть своя (не `172.20.*`), проверить `ip route` на конфликт до создания.

### 2.5 Каталоги

```bash
mkdir -p /opt/stacks /opt/backups/restic /srv/ioainet/volume/{projects,memory,.skills} /var/lib/ioainet
```

### 2.6 Тоннель и файл-комбайн

- Перенести/адаптировать `infra/laptop-bridge`: сервер — `GatewayPorts clientspecified`
  (drop-in sshd), ufw 8410/8411 только с `172.21.0.0/16`; устройство — свой `bridge.bat`
  (режимы `-All`/`-Sensor`/`-Tunnel`/`-Status`/`-InstallTask`/`-Stop`/`-RemoveTask`,
  задача Планировщика с автозапуском, `RestartCount 3`, reconnect loop) + `bridge.ps1`
  (обратные форварды 8410/8411 на `172.21.0.1`, SOCKS 1080, RDP 13389,
  `ServerAliveInterval=30`). Параметры ioainet: IP `212.108.82.12`, пользователь
  `ioainet`, порт 2222, ключ устройства, `BridgeIp 172.21.0.1`.
- **Файл-комбайн нового устройства** (одноразовый вход, без публичного enroll-endpoint): пакет с одноразовым SSH-ключом (TTL 15–30 мин, single-use, `restrict,command="/usr/local/sbin/ioainet-enroll <id>"`): запуск → генерация постоянного ключа на устройстве → передача pub-ключа в forced command → helper добавляет ключ и удаляет временный → `~/.ssh/config` → `bridge.bat`/`bridge.sh` (автозагрузка) → проверка → удаление временных файлов; файл пользователь удаляет. На сервере — `devices.html` (список/отзыв). Форматы: Windows `.bat`+PowerShell, macOS `.command`+launchd, Linux `.sh`+systemd user.
- Админки: NPM Access List «Tunnel only» + SSO 2FA; порты `127.0.0.1`. Из интернета —
  даже форма логина недоступна.
- `x-ui`/свой VPN — на согласовании (не этап 1; см. [ioainet-desktop-vpn.md](ioainet-desktop-vpn.md)); старые ключи/UUID/конфиги не переносим. По умолчанию тоннель технически проще (нет публичного VPN-порта/панели).

Итог фазы: SSH только по ключу, ufw/fail2ban/chrony/unattended-upgrades, Docker с
`proxy_net`, каталоги; тоннель/файл-комбайн — на этапе 1; снапшот «base-01».

---

## 3. Фаза 2 — репозиторий и секреты

`ioainet_server` — единственное место для IaC нового контура:

```
infra/<стек>/docker-compose.yml   # каждая строка объяснена
infra/mcp-proxy/mcp.json          # 1MCP: серверы/тэги/пресеты; только ${VAR}
scripts/                          # операции (адаптированные из рецептов Stratum)
docs/                             # карта, схема, runbook, портал, история, access/security
docs/portal/registry.json         # единственный реестр страниц
ops/ssh/*.pub                     # только публичные ключи
secrets/                          # ПУСТО в git (.gitignore), на хосте 600
```

Защита main: PR, обязательные проверки (линки, секреты, compose, тесты, portal-sync,
portal-dedup, сборка портала), без прямых пушей; релиз — тег `<проект>-v<версия>`.
Новые секреты (создать заново, не копировать старые значения):

| Секрет | Где живёт (хост, 600) | Кто создаёт |
|---|---|---|
| SSH-ключи устройств | pub — `authorized_keys` пользователя `ioainet` (строка на устройство); приватные — только на устройстве | владелец/файл-комбайн |
| Ключ записи в GitHub (deploy key write / токен) | `…/secrets/ssh/…` или токен | владелец (даст) |
| пароль restic | `/root/.restic-pass` + менеджер паролей | новый случайный |
| пароль Access List / SSO | NPM/SSO + менеджер паролей | владелец (`Ioainet_admin` / Authelia) |
| API-токен Portainer | `…/secrets/portainer-token` | Portainer |
| токен DSH web | журнал/профиль DSH | DSH при первом запуске |
| Telegram bot token | `…/secrets/bridge.env` | `@BotFather` — `@ioainet_tg_bot` (этап 2–3) |
| AI-ключи (DeepSeek и др.) | `…/secrets/…` или Portainer Env | личные кабинеты (новые) |
| Яндекс 360 OAuth (5 шт.) | `…/mcp-proxy/secrets` (по одному на сервис: Calendar, Mail, Disk, Telemost, Admin) | Яндекс ID → «Доступы к данным» |
| Яндекс Вики, Context7 и др. MCP-токены | `…/mcp-proxy/secrets` | соответствующие кабинеты |
| Perplexity (ноутбук) | сессия на ноутбуке; через тоннель | владелец |
| Kuma API key / push-токен | `secrets/kuma-api-key`, `/root/.kuma-push-token` | Kuma |
| Яндекс Диск токен/папка | `/root/yandex-token`, `…/secrets` | владелец: своя папка `ioainet-backups` |
| SMTP `@stratum.is` | `secrets/yandex-smtp` | новый пароль приложения |
| сборщик почты `@ioainet.io` | `secrets/…` | учётки хостинга reg.ru (свои) |
| age-ключ SOPS | менеджер паролей/хост 600 | новый |

Правило: значения не печатать в чат/логи; `check-secrets.sh` перед PR.

---

## 4. Фаза 3 — порядок разворачивания (этапы)

Подробная карта и состав — [ioainet-stacks.md](ioainet-stacks.md) §3. После каждого
этапа — проверка, снапшот, страница на портале.

| Этап | Что ставим | Проверка | Примечание |
|---|---|---|---|
| **0** | Хост (§2), DNS, снапшоты | `ssh` по ключу, ufw, `proxy_net`, TZ | — |
| **1. Скелет** | **0)** хост/hardening, SSH только ключ, тоннель+файл-комбайн, офлайн ключ age и пароль restic (без стеков; до Portainer) → 1) **Portainer** (первый стек; только `127.0.0.1`/тоннель) → 2) **portal** (`core.ioainet.io`) + скелет+меню-дерево → 3) **infra** NPM + **sso** (Authelia 4.39.28, SQLite `auth_data`) → 4) **socket-proxy** → 5) **backup** (restic/офсайт/**restore-drill**) → 6) **dsh** (`0.3.0-rc.4`, консольный основной) → 7) **mcp-proxy (1MCP)** → 8) **code** (Kilo Code — единственный визуальный; Continue — по потребности; расширения после аудита) → 9) **monitor** (Kuma+Dozzle) → 10) **dispatcher** → 11) **ingress** → 12) **counter** | Portainer только через тоннель; `core` только тоннель+2FA; NPM+Authelia `deny`/2FA, authz endpoint/trusted proxies проверены; тоннель/автозагрузка; восстановление restic в отдельную папку прошло; DSH/1MCP отвечают; Kuma живая; `/admin`/`/dispatcher` обновляются | портал-первым; `core` 0.1.0+; аудит реестров; Kilo/Continue и DSH-плагины — только после аудита; «Approve Always» для изменяющих MCP не включать |
| **2. Единая система** | 14) `searxng` + `search-mcp`; 15) `ioainet-mcp`; 16) MCP-серверы: 5 Яндекс 360, yandex-wiki, context7, serena (HTTP-контейнер), playwright (официальный образ HTTP/SSE), sequential-thinking (stdio в 1MCP), docker-mcp, perplexity (ноутбук через тоннель) — в 1MCP; 17) `ollama`; 18) `school`; 19) `spiral-site` (DNS A → новый IP); 20) `beszel`; 21) `stt`; 22) `new-api`; 23) `forgejo`/`gitea`; 24) `SOPS+age`; 25) `tgbridge-test` | каждый MCP виден в 1MCP (`tool_list`/`tool_schema`), тестовый вызов; `school` за ACL; `spiral.stratum.is` открывается с нового IP; ollama отвечает; счётчик готов | VS Code-расширения и DSH-плагины — только после аудита (12 правил README, статус в реестре); страницы `stacks/*`, `mcp.html`, `registries` обновлены; Kuma/алерты |
| **3. Бот** | **`tgbridge`** (`@ioainet_tg_bot`) — **этап 2–3** (после скелета и обживания); код `projects/tgbridge`; вместе с `tgbridge-test` | `/health`, сообщение → сессия DSH; алерты Kuma в TG + `ioainet_alert@stratum.is` | свой токен/том; образ/упаковка — при адаптации (не `stratum/dsh`) |
| **4. Финал** | **Сайт `ioainet.tech` + юр. страница** — последний шаг после бота; второе мнение: 12 ответов (01–11); 01–10 утверждены владельцем (02–08 — 19.12), 11 (VPN/desktop) — разбор и решение в `analysis.md` | сайт/юр. страница открываются; ответы — файлы в `docs/second-opinion/responses/` (`verified:false`); свод/решения — в `analysis.md` и `decisions.md` | хостинг reg.ru; состав юр. страницы и 152-ФЗ уточнить у юриста |
| **5. После всего** | Перенос журнала на **`stratum.today`** (новый сервис) + `counter` + Яндекс Метрика; старый `offlinenet.tech` идёт до переноса (редакционная очередь) | журнал на новом сервисе, счётчик считает, Метрика работает | отдельный поздний этап |

Замечания: **yandex-mcp — не контейнер**: 5 upstream-записей в 1MCP; **1MCP** — только
`proxy_net`; **портал** — только админ-серверные страницы (см. `portal-pages.md`);
`stratum/dsh`, `stratum/btc-*` — не используем; свои образы (если появятся) — теги
`ioainet/*` или GHCR, точный тег/digest.

---

## 5. Замена имён/путей (свои значения ioainet)

```bash
grep -RIn --exclude-dir=.git -E \
  'offlinenet\.io|82\.23\.177\.216|172\.20\.|/srv/stratum|Stratum_admin|stratum-backups|/opt/stacks/dsh' .
```
(упоминания `stratum.is`/`stratum.today` допустимы как домены почты/журнала.)

| Старое | Новое (ioainet) |
|---|---|
| `offlinenet.io` | `ioainet.io` |
| `82.23.177.216` | `212.108.82.12` |
| `172.20.0.0/16`, `172.20.0.0/24`, `172.20.0.1` | `172.21.0.0/16`, `172.21.0.0/24`, `172.21.0.1` |
| `/srv/stratum/volume` | `/srv/ioainet/volume` (`projects/`, `memory/`, `.skills/`) |
| hostname `stratum` | `ioainet` |
| ACL `Stratum_admin` | `Ioainet_admin` + «Tunnel only» + SSO 2FA |
| `stratum-backups` | своя папка `ioainet-backups` |
| `@stratumagent_bot` | `@ioainet_tg_bot` |
| `alert@stratum.is` и старые алиасы | свои: `ioainet_alert@stratum.is` и др. |
| ключи `id_ed25519_stratum`, `id_ed25519_github` | новые ключи ioainet (по ключу на устройство) |
| `stratum/*` образы | официальные/свои теги ioainet |
| `plane.*`, `btc.*`, `counter.*` (старый) | Plane/BTC отсутствуют; `counter` — свой стек под `stratum.today` |
| `ai-school.offlinenet.io` | `school.ioainet.io` (за NPM Access List) |
| `spiral.stratum.is` | остаётся `spiral.stratum.is`, DNS A → `212.108.82.12` |
| `ioainet.tech` | финальный шаг (сайт+юр. страница) |
| `x-ui` 8443 | на согласовании: WireGuard/AmneziaWG или Xray/3x-ui (новый порт — отдельное решение, новое исключение из 22/80/443); старые ключи/UUID не переносим |
| `spiral-gateway` / `yandex-mcp` / сенсор-обёртка | 1MCP Agent (`mcp-proxy`, `:3050/mcp`) |

NPM-маршруты, сертификаты, Access List, SSO, env-файлы, таймеры, мониторы Kuma, пути в
скриптах, тексты портала и шаблоны писем — пройти по списку.

---

## 6. Приёмка нового сервера

- [ ] `ssh` по ключу (с любого устройства с ключом), пароль/root-пароль запрещены
      (`sshd -T`); SSH публично, только ключ — осознанное временное решение.
- [ ] Файл-комбайн нового устройства работает: одноразовый SSH-ключ с forced-command → свой ключ → `~/.ssh/config` → `bridge.bat`/`bridge.sh` (автозагрузка) → `-Status`; временные файлы удалены; ключ виден на `devices.html`; отзыв работает.
- [ ] `ufw status`: 2222 (пока), 80, 443, 8410/8411 только с `172.21.0.0/16` на
      `172.21.0.1`; `ss -ltn` без лишних `0.0.0.0`.
- [ ] Docker: стеки `Up`/healthy; `restart: unless-stopped`, лимиты, healthcheck,
      `no-new-privileges`; сырой `docker.sock` нигде в прикладных (только socket-proxy).
- [ ] Из интернета недоступны: NPM-админка (81), `core`, `dsh`, `status`, `logs`,
      `nginx`, `auth`, `code`, Portainer (9443), Dozzle, Beszel, Forgejo, new-api,
      MCP/hooks — 404/403/отказ; только тоннель + SSO 2FA; NPM-админка 2FA.
- [ ] Тоннель: `bridge.bat` поднимает обратные форварды; `-Status` показывает
      слушатели; автозагрузка; с другой машины вход своим ключом.
- [ ] **Portainer — первый стек** через тоннель; страница на портале.
- [ ] **Портал `core.ioainet.io`**: только тоннель + 2FA; меню-дерево (папки/раскрытие
      без JS) = реестр = карта; сборка/тесты зелёные; версия/коммит/хеш в подвале;
      `/versions.html`; тег `portal-v…`; `html.bak-*` (3); claims-снимок из коммита;
      `portal-dedup` без дублей; секретов нет; страницы только админ-серверные;
      `access.html`/`security.html`/`devices.html`/`mcp.html` заполнены; страницы `registries*`, `second-opinion`, `sessions` есть.
- [ ] `school.ioainet.io` — аналог ai-school, за NPM Access List (как сейчас);
      `spiral.stratum.is` — открывается с нового IP (DNS A сменён); сайты зон
      `ioainet.*` — на reg.ru; `ioainet.tech` — до финала не поднимается.
- [ ] **MCP-прокси (1MCP)**: контейнер только в `proxy_net`, `:3050/mcp`, телеметрия
      off; `tool_list`/`tool_schema` работают; в списке: 5 Яндекс 360, yandex-wiki,
      context7, serena, playwright, sequential-thinking, docker-mcp, search,
      ioainet-mcp, perplexity (ноутбук); DSH подключён к одному эндпоинту.
- [ ] `dsh` — официальный `0.3.0-rc.4` (Node 24.22.3+), вход через тоннель+2FA; `code` — только тоннель;
- [ ] **Реестры:** `docs/registries/README.md` (12 правил), `vscode-plugins.md`, `dsh-plugins.md`, `our-dsh.md`; без аудита ни один плагин/расширение не установлен; версии/статусы проставлены;
- [ ] **Второе мнение:** все **12** ответов в `docs/second-opinion/responses/` (01–11, включая 04a/04b); `verified:false`; анализ — `analysis.md`; 01–10 утверждены (02–08 — 19.12), 11 — разбор/решение; карточка сессии — `docs/sessions/2026-12-19-ioainet-second-opinion.md` + `2026-12-19-ioainet-stack-rules.md`;
- [ ] **До Portainer (утв. 01):** SSH-ключ-only, тоннель, офлайн ключ age+пароль restic, `DOCKER-USER`/UFW; внешний скан IPv4/IPv6 (только 2222/80/443); NPM+Authelia: default deny/two_factor, authz endpoint/trusted proxies, без Custom Locations, бэкап SQLite Authelia; restore-drill restic в отдельную папку;
- [ ] **VS Code/память (утв. 09/10):** Kilo Code + Continue (по потребности) после аудита, Cline/OpenCode/Roo не ставим; code-server без docker.sock/privileged/полного `/srv`, non-root, cap_drop, no-new-privileges, лимиты, отдельный LLM-ключ; пресет 1MCP `vscode-ro`; `ioainet-ops` + `memory/` (projectbrief/activeContext/TASKS/progress/lessons/sessions/archive) + `memory/tasks/` + worktree-скрипт; FTS-кэш вне Git;
- [ ] **P0 из 2 мнения:** проверенный restore/вторая копия, аварийный доступ/2FA-recovery, MCP-профили/подтверждения/egress, ротация секретов и сканирование истории, журнал аудита; egress/Playwright-изоляция; дневные лимиты ИИ/kill switch; 152-ФЗ — проверить у юриста;
- [ ] **Хронос/Вики:** `chronos` (локальный журнал + `chronos.html`) и 3 приватных календаря — после согласования; Вики — вторичный глоссарий Git→Вики без секретов;
- [ ] SSO: Authelia 4.39.28 (SQLite `auth_data`, конфиг ro из git), TOTP/WebAuthn, forward-auth NPM; `auth.ioainet.io` только тоннель;
- [ ] Устройства: файл-комбайн (одноразовый SSH-ключ + forced command) Windows/macOS/Linux; генератор `device-kit.mjs`; `devices.html`; отзыв работает;
- [ ] **MCP-упаковка:** Serena — HTTP-контейнер; Playwright — официальный образ HTTP/SSE; Sequential Thinking — stdio в 1MCP; 1MCP pin; `code`-расширения и DSH-плагины только после аудита.
      `ollama` — :11434 внутрь, модель отвечает; `stt`, `beszel`, `new-api`, `forgejo`,
      `searxng`, `counter`, `ingress` — работают; SOPS+age настроен.
- [ ] `tgbridge-test`, затем `@ioainet_tg_bot`/`tgbridge` — этап 2–3 (не на старте);
      когда ставим — сообщение доходит до DSH; алерты Kuma — в TG + почту.
- [ ] Бэкап: свежий снимок restic; офсайт в свою папку читаем; восстановление файла в
      `/tmp` прошло; restore-drill по таймеру; push в Kuma; модели ollama/GeoIP/браузеры
      не в restic.
- [ ] Секреты: в git нет (`git grep` + `check-secrets.sh`), файлы 600; все ключи свои;
      2FA на внешних аккаунтах; recovery-коды у владельца.
- [ ] `grep` по старым именам/путям/доменам — только исторические документы.
- [ ] Plane/BTC/`stratum/dsh`/`stub` отсутствуют; x-ui/новый VPN — только по отдельному решению (порт проверен); нет контейнеров, сетей, таймеров,
      маршрутов, дампов); Cursor IDE/DesktopCommander/Infisical/Obsidian/SQLite — нет.
- [ ] Снапшот «prod-ready-01» у провайдера; recovery-коды 2FA сохранены; runbook записан.
- [ ] Внешний dead-man — помечен «отложено до 2-й независимой машины».
- [ ] **Финал:** сайт `ioainet.tech` + юр. страница (после бота).
- [ ] **После всего:** журнал `stratum.today` (новый сервис) + `counter` + Яндекс Метрика.

---

## 7. Переключение / откат / эксплуатация

- Переключение DNS на `212.108.82.12` — когда приёмка пройдена и TTL низкий. Старый
  `offlinenet.io` не трогать; данные не переносить; проекты разведены.
- Откат: вернуть A-записи на старые значения (записать текущие!); новый сервер оставить
  для разбора; данные не потеряны (новый контур изначально чистый).
- Эксплуатация: еженедельно `/admin.html` (патчи, Trivy, ufw/fail2ban, таймеры),
  `/dispatcher.html` (RAM/swap/PSI/контейнеры/бэкап), `/backup.html`; ежемесячно
  restore-drill; обновления — по одному, с бэкапом/откатом; новые сервисы, MCP, DNS —
  через PR/решение (R-28/T3); каждый стек/изменение — страница на портале; версии/хеши/
  теги — по `portal-rules.md`.
- Никаких ручных правок в проде: всё через репозиторий + скрипты, с бэкапом и откатом.

---

## 8. Ориентиры по ресурсам

| Параметр | Оценка |
|---|---|
| 8 vCPU / 32 GB RAM | с запасом для всего целевого набора (NPM, portal, SSO, 1MCP, DSH, code, Kuma, Dozzle, Beszel, Forgejo, new-api, search/STT, MCP-серверы, counter, бэкапы) и своей Ollama (модели в RAM — по выбору); Playwright/браузеры — по лимитам |
| 240 GB NVMe | ОС 15–25 GB + образы/логи 20–40 GB + данные ~5–10 GB + restic 20–60 GB + модели Ollama (десятки GB) + Playwright-браузеры + GeoIP (~0.85 GB); офсайт обязателен; следить за 80% |
| Бэкапы | локально на том же диске — быстрый откат; офсайт на Яндекс Диск (своя папка); модели Ollama/GeoIP/браузеры исключить; 7д/4нед/6мес — пересчитать под объём |
| Тяжёлое | модели Ollama, Playwright-браузер, STT-модель — отдельные тома/вне restic; диск контролировать |

---

## 9. Следующий шаг

Второе мнение: получены 12 ответов (01–11, 04a/04b); 02–08 отправлены вручную 19.12 18:35–18:41 (расписание удалено) и **утверждены владельцем 19.12**; 01/09/10 утверждены ранее; 11 (VPN/desktop) — ответ получен, разбор/решение в [second-opinion/analysis.md](second-opinion/analysis.md). Следующие шаги: PAT GitHub → `scripts/github-repo-setup.mjs`; Hostkey/SSH → первые `portainer`/`nginx`; проверить спорные версии (`Authelia 4.39.28`, `dsh 0.3.0-rc.4`, `code-server 4.146.0`) в реестрах; затем этап 1 (hardening → тоннель → Portainer → …).

Дополнительно: Яндекс Вики — вторичный глоссарий ([ioainet-wiki.md](ioainet-wiki.md)); Хронос/календари — концепция и сценарии в [ioainet-chronos.md](ioainet-chronos.md) (ждёт подтверждения названия/цветов/автоматизации).
