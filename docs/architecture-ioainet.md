# Блок-схема ioainet (целевой контур, решения 19.12.2026)

- Нарисованная схема: [architecture-ioainet.svg](architecture-ioainet.svg)
  (генератор — `scripts/render-ioainet-architecture.mjs`).
- Старая схема offlinenet (снимок) остаётся: [architecture.svg](architecture.svg),
  [architecture.md](architecture.md).
- Стеки и правила: [ioainet-stacks.md](ioainet-stacks.md); решения —
  [ioainet-decisions.md](ioainet-decisions.md).

## Mermaid

```mermaid
flowchart TB
  subgraph EXT["Внешний мир"]
    OWN["Владелец: ноутбук/телефон"]
    VIS["Посетители ioainet.tech / www"]
    TG["Telegram @ioainet_tg_bot"]
    Y360["Яндекс 360 (SaaS): Календарь 360 (+Почта/Диск по решению)"]
    GH["GitHub vdovets/ioainet_server + CI"]
    DNS["DNS reg.ru: зоны ioainet.*"]
    REG["Хостинг reg.ru: сайты и лендинги"]
  end

  subgraph EDGE["Периметр"]
    TUN["Тоннель WireGuard / Tailscale / SSH (тип уточнить)"]
    NPM["NPM :80/:443 (публично)"]
    SSHP["SSH 22/2222 (решение: только тоннель / IP-allowlist)"]
  end

  subgraph HOST["Хост ioainet · 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe"]
    subgraph PN["proxy_net 172.21.0.0/24"]
      NPMI["infra: npm (NPM), TLS LE, ACL Tunnel only"]
      PORTAL["portal — core.ioainet.io (только тоннель)"]
      KUMA["monitor: kuma (+dozzle опц., через socket-proxy)"]
      DSH["dsh — официальный DSH из коробки, agents.ioainet.io (тоннель)"]
      TGB["tgbridge — новый бот @ioainet_tg_bot"]
      YMCP["yandex-mcp — MCP-шлюз, замена Plane"]
      OPT["опционально: searxng+search-mcp, stt, ingress, beszel, code, stratum-mcp-аналог"]
      SOCK["socket-proxy (docker.sock только через него)"]
      DISP["dispatcher collector (60с) → JSON портала"]
      SITE["site ioainet.tech (если хостинг наш)"]
    end
    SEC["secrets: файлы 600 → /run/secrets:ro"]
    BK["backup: restic /opt/backups/restic"]
    HOSTSVC["systemd-таймеры: backup, freshness, restore-drill, trivy, patches, audit"]
  end

  subgraph OUT["Внешние сервисы/данные"]
    YD["Яндекс Диск: своя папка ioainet-backups, свой пароль restic"]
    MAIL["Почта: @ioainet.io на хостинге reg.ru + @stratum.is; ioainet_alert@stratum.is"]
    ALERTS["Алерты: @ioainet_tg_bot + ioainet_alert@stratum.is (свои папки/правила)"]
    DEAD["Внешний dead-man: ОТЛОЖЕНО до 2-й независимой машины"]
    AI["API моделей (DeepSeek и др.) — свои ключи"]
  end

  subgraph NO["НЕ ПЕРЕНОСИМ"]
    NOP["Plane (13 контейнеров) + plane-hook + plane_default"]
    NOB["BTC: btc-dashboard, btc-collector, btc-db + btc_btc_internal"]
    NOX["x-ui + x-ui_xui_net; ollama (не MVP); counter, school, spiral-site, stub; stratum/dsh; stratum/btc-*"]
  end

  OWN -->|тоннель| TUN
  VIS -->|HTTPS| NPM
  DNS -.-> NPM
  DNS -.-> REG
  REG -->|сайты зон ioainet.*| VIS
  TUN -->|Tunnel only| NPM
  TUN --> PORTAL
  TUN --> DSH
  TUN --> KUMA
  TUN --> SSHP
  NPM -->|ioainet.tech| SITE
  NPM -->|core→portal:80| PORTAL
  NPM -->|agents→dsh:3080| DSH
  NPM -->|status→kuma:3001| KUMA
  NPM -->|nginx→npm:81| NPMI
  NPMI --> PORTAL
  NPMI --> DSH
  NPMI --> KUMA
  TG -->|Bot API, исходящий| TGB
  TGB -->|HTTP /api + WS /api/remote.mux| DSH
  DSH -->|MCP| YMCP
  YMCP -->|HTTPS, OAuth| Y360
  DSH -->|API моделей, свои ключи| AI
  DSH --> SEC
  TGB --> SEC
  HOSTSVC --> BK
  BK -->|офсайт| YD
  HOSTSVC -->|push/alerts| KUMA
  KUMA -->|алерты| ALERTS
  DISP --> PORTAL
  PORTAL -->|/tags, /inventory, /scripts — если нужны| TGB
  OPT -.-> TGB
  SOCK -.-> OPT
  SOCK -.-> DISP
  GH -->|PR/CI/деплой| HOSTSVC
  HOSTSVC -->|SMTP| MAIL
  HOSTSVC -->|отчёты| ALERTS
  DEAD -.->|когда будет 2-я машина| ALERTS
```

## Потоки (текстом)

1. **Публично.** Только 80/443 NPM и только явно публичные сайты: `ioainet.tech`
   (+`www`) — портал проекта и юр. страница (если хостинг наш; иначе сайт на reg.ru).
   Сайты зон `ioainet.com/.io/.ru/.space/.store/.tech/.today` — на хостинге reg.ru
   (DNS reg.ru); сервисные поддомены — A → `212.108.82.12`. Всё остальное NPM
   отдаёт 404/закрыто.
2. **Тоннель (админ-плоскость).** Владелец/агент → WireGuard/Tailscale/SSH (тип
   уточнить) → админ-сервисы: `core.ioainet.io` (`portal:80`), `agents.ioainet.io`
   (`dsh:3080`), `status.ioainet.io` (`kuma:3001`), `logs.ioainet.io` (`dozzle:8080`),
   `nginx.ioainet.io` (`npm:81`), Portainer (если будет, 9443), SSH. Хосты закрыты
   NPM Access List «Tunnel only» (разрешён только адрес тоннеля); порты админок
   публикуются только на `127.0.0.1`. Из интернета — даже форма логина недоступна.
3. **Telegram.** `@ioainet_tg_bot` (новый бот) ↔ `tgbridge` (HTTP `/api` + WS
   `/api/remote.mux`, :8098 `/health` `/notify` `/inventory`) ↔ `dsh`. Тема Telegram =
   сессия DSH. Голос → `stt:9000/asr` (если включён). Код бота — из offlinenet как основа,
   деплой свой.
4. **Яндекс Календарь 360 + MCP (замена Plane).** `yandex-mcp` — локальный MCP-шлюз
   в `proxy_net` (порт наружу не публикуется): `dsh`/скрипты → шлюз → официальные
   MCP-эндпоинты Яндекс 360 (Streamable HTTP, `Authorization: OAuth <токен>`), в первую
   очередь Календарь (`/v1/calendar/mcp`: календари, события, участники). Почта/Диск/
   Телемост/Админ — по решению. Токены — по одному на сервис, только в secrets (600).
   Своей БД нет. События/напоминания читают агент и таймеры; алерты — в TG и на почту.
5. **Бэкапы и алерты.** Хост-таймеры: restic 03:30 → `/opt/backups/restic` → офсайт
   на Яндекс Диск в **свою** папку `ioainet-backups` (свой токен, свой пароль restic,
   старые `stratum-backups` не используются); freshness ежечасно; restore-drill
   ежемесячно; проверка восстановления — до открытия порта. Алерты: Kuma/скрипты →
   `@ioainet_tg_bot` + `ioainet_alert@stratum.is` (свои папки и правила сортировки).
   Почта домена `@ioainet.io` — на хостинге reg.ru; основа проекта — `@stratum.is`;
   сборщик писем из ящиков `@ioainet.io` — свой процесс с своими учётками.
   Внешний dead-man — **отложен**: сделать, когда появится вторая независимая машина.
6. **Исходящие с сервера.** Telegram API, Яндекс 360 MCP/API, Яндекс Диск (REST),
   GitHub, Let's Encrypt, SMTP `@stratum.is`, реестры образов/apt/Trivy, API моделей
   (свои ключи). Внутри: `dsh → yandex-mcp`; `dsh/tgbridge → /run/secrets:ro`;
   `portal → tgbridge:8098` (если нужны `/tags`, `/inventory`, `/scripts`);
   `docker.sock` — только через ограниченный socket-proxy.
7. **Периметр/Docker.** Снаружи: 80/443 NPM + порт тоннеля; SSH — по решению (только
   тоннель/IP-allowlist). Docker-publish на `0.0.0.0` запрещён (обходит ufw); `ss -ltn`
   показывает только разрешённое. `security group` провайдера + ufw + `DOCKER-USER`;
   лимиты/healthcheck/no-new-privileges/cap_drop контейнерам.
8. **Чего нет.** Plane (13 контейнеров) + `plane-hook` + `plane_default`; BTC
   (`btc-dashboard`, `btc-collector`, `btc-db`, `btc_btc_internal`); `x-ui` и
   `x-ui_xui_net` (заменено тоннелем); `ollama` (не MVP); `counter`, `school`,
   `spiral-site`, `stub`; кастомные образы `stratum/dsh` и `stratum/btc-*`.
   DSH — официальный, «из коробки» (способ уточнить).
