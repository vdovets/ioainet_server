# Блок-схема ioainet (целевой контур, обновлено 19.12.2026)

- Нарисованная схема: [architecture-ioainet.svg](architecture-ioainet.svg)
  (генератор — `scripts/render-ioainet-architecture.mjs`).
- Старая схема offlinenet (снимок): [architecture.svg](architecture.svg),
  [architecture.md](architecture.md).
- Стеки, входы/выходы, правила: [ioainet-stacks.md](ioainet-stacks.md); решения —
  [ioainet-decisions.md](ioainet-decisions.md); задумка —
  [ioainet-idea-session.md](ioainet-idea-session.md); ведение портала —
  [portal-rules.md](portal-rules.md).

## Mermaid

```mermaid
flowchart TB
  subgraph EXT["Внешний мир"]
    OWN["Владелец: ноутбук/телефон<br/>тоннель; SSH пока публично (ключ)"]
    VIS["Посетители: school.ioainet.io, spiral.*"]
    TG["Telegram @ioainet_tg_bot<br/>(tgbridge — позже)"]
    Y360["Яндекс 360 SaaS:<br/>Календарь, Почта, Диск, Телемост, Админ"]
    GH["GitHub vdovets/ioainet_server + CI"]
    DNS["DNS reg.ru: зоны ioainet.*"]
    REG["Хостинг reg.ru: сайты/лендинги<br/>ioainet.tech пока не нужен"]
  end

  subgraph EDGE["Периметр"]
    TUN["SSH-reverse тоннель как offlinenet:<br/>bridge.bat + автозагрузка"]
    NPM["NPM :80/:443 (публично)<br/>ACL Tunnel only для админ-хостов"]
    SSHP["SSH 22/2222 — пока публично,<br/>только ключ"]
  end

  subgraph HOST["Хост ioainet · 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe"]
    subgraph PN["proxy_net 172.21.0.0/24"]
      PRT["portainer (ПЕРВЫЙ СТЕК) 127.0.0.1:9443/тоннель"]
      NPMI["infra: npm (NPM), TLS LE, ACL Tunnel only"]
      PORTAL["portal — core.ioainet.io (только тоннель)<br/>портал/журнал проекта"]
      DSH["dsh — официальный DSH из коробки<br/>agents.ioainet.io :3080 (тоннель)"]
      YMCP["yandex-mcp — MCP-шлюз (замена Plane)<br/>mcp_servers/mcp_tools/mcp_call"]
      CODE["code — code-server:4.146.0 (VS Code)<br/>только тоннель"]
      KUMA["monitor: kuma (+dozzle через socket-proxy)"]
      TGB["tgbridge — ПОЗЖЕ (@ioainet_tg_bot)"]
      SCHOOL["school — school.ioainet.io (аналог ai-school)"]
      SPIRAL["spiral-site — ведём с нового сервера"]
      OLL["ollama — локальные модели, порт только внутрь"]
      SOCK["socket-proxy (docker.sock только через него)"]
      DISP["dispatcher collector (60с) → JSON портала"]
      OPT["кандидаты позже: serena, context7, playwright,<br/>docker/portainer MCP, sequential-thinking, yandex-wiki"]
      SITE["site ioainet.tech — пока не нужен"]
    end
    SEC["secrets: файлы 600 → /run/secrets:ro"]
    BK["backup: restic /opt/backups/restic"]
    HOSTSVC["systemd-таймеры: backup, freshness, restore-drill, trivy, patches, audit"]
  end

  subgraph OUT["Внешние сервисы/данные"]
    YD["Яндекс Диск: своя папка ioainet-backups, свой пароль restic"]
    MAIL["Почта: @ioainet.io на хостинге reg.ru + @stratum.is;<br/>ioainet_alert@stratum.is (свои папки/правила)"]
    ALERTS["Алерты: @ioainet_tg_bot + ioainet_alert@stratum.is"]
    DEAD["Внешний dead-man: ОТЛОЖЕНО до 2-й независимой машины"]
    AI["API моделей (DeepSeek и др.) — свои ключи"]
  end

  subgraph NO["НЕ ПЕРЕНОСИМ"]
    NOP["Plane (13 контейнеров) + plane-hook + plane_default"]
    NOB["BTC: btc-dashboard, btc-collector, btc-db + btc_btc_internal"]
    NOX["x-ui (заменён тоннелем) · counter (журнал offlinenet) · stratum/dsh · stratum/btc-* · ioainet.tech (пока)"]
  end

  OWN -->|тоннель / SSH-ключ| TUN
  OWN -->|SSH пока публично| SSHP
  VIS -->|HTTPS| NPM
  DNS -.-> NPM
  DNS -.-> REG
  REG -->|сайты зон ioainet.*| VIS
  TUN -->|Tunnel only| NPM
  TUN --> PORTAL
  TUN --> DSH
  TUN --> KUMA
  TUN --> PRT
  NPM -->|school.ioainet.io| SCHOOL
  NPM -->|spiral.*| SPIRAL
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
  DSH -->|внутренний порт| OLL
  CODE -->|общий /srv/ioainet/volume| DSH
  DSH --> SEC
  TGB --> SEC
  HOSTSVC --> BK
  BK -->|офсайт| YD
  HOSTSVC -->|push/alerts| KUMA
  KUMA -->|алерты| ALERTS
  KUMA --> ALERTS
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

1. **Публично.** 80/443 → NPM: `school.ioainet.io` (аналог ai-school, та же задумка
   и функционал; доступ — как в offlinenet, ACL/решение) и `spiral.*` (витрина,
   ведём с нового сервера; домен уточнить, напр. `spiral.ioainet.io`).
   `ioainet.tech` пока не нужен; сайты зон `ioainet.com/.io/.ru/.space/.store/.tech/.today`
   — на хостинге reg.ru (DNS reg.ru). Всё остальное NPM отдаёт 404/закрыто.
2. **Тоннель «как offlinenet».** SSH-reverse тоннель поднимает устройство (ноутбук)
   на сервер; готовый «комбайн» из offlinenet — `infra/laptop-bridge/laptop/bridge.bat`
   + `bridge.ps1`: режимы `-All`, `-Sensor`, `-Tunnel`, `-Status`, `-InstallTask`,
   `-Stop`, `-RemoveTask`; задача Планировщика `dsh-laptop-bridge` с автозапуском
   при входе; обратные форварды `-R 8410/-R 8411`, локальные SOCKS `-D 1080` и RDP
   `-L 13389`, `ServerAliveInterval=30`, переподключение. Для ioainet — свой
   `bridge.bat` с новым IP/ключом (`BridgeIp 172.21.0.1`, ufw разрешает 8410/8411
   только из `172.21.0.0/16`; `GatewayPorts clientspecified`). **SSH 22/2222 пока
   публично, только ключ** (решение владельца; позже закрываем IP-allowlist/
   WireGuard/тоннелем). Ключ — файл, не привязан к железу: на другой машине —
   тот же ключ или лучше отдельный ключ на устройство в `authorized_keys`.
3. **Админ-плоскость.** `core.ioainet.io` → `portal:80`, `agents.ioainet.io` →
   `dsh:3080`, `status.ioainet.io` → `kuma:3001`, `logs.ioainet.io` → `dozzle:8080`,
   `nginx.ioainet.io` → `npm:81`, Portainer 9443 — только через тоннель / `127.0.0.1`;
   NPM Access List «Tunnel only»; из интернета админки недоступны (даже форма логина).
4. **Яндекс 360 MCP (замена Plane).** `yandex-mcp` — локальный MCP-шлюз в `proxy_net`
   (порт наружу не публикуется): `dsh`/скрипты → шлюз → официальные MCP-эндпоинты
   Яндекс 360 (Streamable HTTP, `Authorization: OAuth <токен>`): **Календарь, Почта,
   Диск, Телемост, Админ** — полная аналогия с offlinenet; оптимизированные правила/
   протоколы оттуда же (не жечь токены). Мета-инструменты `mcp_servers` /
   `mcp_tools` / `mcp_call` — как у `spiral-gateway`. Токены — по одному на сервис,
   только в secrets (600). Своей БД нет. Данные — в Яндексе.
5. **Агент, IDE, память.** `dsh` — официальный DSH «из коробки» (не `stratum/dsh`);
   `code` — code-server:4.146.0 (VS Code в браузере, по задумке с Kilo Code/Continue);
   общий `/srv/ioainet/volume` (`projects/`, `memory/` Memory Bank, `.skills/`);
   доступ только через тоннель. `ollama` — своя локальная LLM (памяти 32 ГБ хватает),
   порт только внутренний, модели — отдельный том и вне restic; следить за диском 240 ГБ.
6. **Telegram-бот (позже).** `@ioainet_tg_bot`; `tgbridge` — адаптация кода из
   `projects/tgbridge` под ioainet; на старте не ставим. Схема: Telegram ↔ tgbridge
   (HTTP `/api` + WS `/api/remote.mux`, :8098 не публикуется) ↔ dsh; тема = сессия;
   голос → `stt:9000/asr` (если включён позже).
7. **Бэкапы и алерты.** Хост-таймеры: restic 03:30 → `/opt/backups/restic` → офсайт
   на Яндекс Диск в **свою** папку `ioainet-backups` (свой токен, свой пароль restic;
   `stratum-backups` не используем); freshness ежечасно; restore-drill ежемесячно;
   проверка восстановления — до открытия порта. Ollama-модели и тяжёлое — вне restic.
   Алерты: Kuma/скрипты → `@ioainet_tg_bot` + `ioainet_alert@stratum.is` (свои папки
   и правила сортировки). Почта домена `@ioainet.io` — на хостинге reg.ru; основа
   проекта — `@stratum.is`; сборщик писем из ящиков `@ioainet.io` — свой процесс.
   Внешний dead-man — **отложен** до появления второй независимой машины.
8. **Периметр/Docker.** Снаружи: 80/443 NPM + 2222 SSH (пока, только ключ) + порты
   тоннеля (если появятся). Docker-publish на `0.0.0.0` запрещён (обходит ufw);
   `ss -ltn` показывает только разрешённое; security group провайдера + ufw +
   `DOCKER-USER`. `docker.sock` — только через ограниченный `docker-socket-proxy` или
   без него; лимиты/healthcheck/no-new-privileges/cap_drop контейнерам; логи 10m×3.
9. **Портал-первым.** Первый стек — **Portainer**; сразу за ним `portal` +
   `core.ioainet.io` (только тоннель); каждый следующий стек получает страницу на
   портале (что, вход/выход, данные, секреты-имена, проверка, откат, история) и
   строку в `ingress`. Правила — [portal-rules.md](portal-rules.md).
10. **Чего нет.** Plane (13 контейнеров) + `plane-hook` + `plane_default`; BTC
    (`btc-dashboard`, `btc-collector`, `btc-db`, `btc_btc_internal`); `x-ui` и
    `x-ui_xui_net` (заменён тоннелем — технически грамотнее: нет публичного 8443 и
    панели 3x-ui); `counter` (счётчик журнала offlinenet.tech + GeoIP — не нужен);
    `stratum/dsh`, `stratum/btc-*`; `ioainet.tech` пока не нужен.
