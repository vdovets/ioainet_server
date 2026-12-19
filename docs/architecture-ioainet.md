# Блок-схема ioainet (целевой контур, обновлено 19.12.2026, раунд 3)

- Нарисованная схема: [architecture-ioainet.svg](architecture-ioainet.svg)
  (генератор — `scripts/render-ioainet-architecture.mjs`).
- Старая схема offlinenet (снимок): [architecture.svg](architecture.svg),
  [architecture.md](architecture.md).
- Стеки, входы/выходы, правила: [ioainet-stacks.md](ioainet-stacks.md); MCP-прокси —
  [ioainet-mcp.md](ioainet-mcp.md); доступ/безопасность —
  [ioainet-security-access.md](ioainet-security-access.md); решения —
  [ioainet-decisions.md](ioainet-decisions.md); задумка —
  [ioainet-idea-session.md](ioainet-idea-session.md); ведение портала —
  [portal-rules.md](portal-rules.md).

## Mermaid

```mermaid
flowchart TB
  subgraph EXT["Внешний мир"]
    OWN["Владелец: ноутбук/телефон<br/>тоннель; SSH ioainet:2222 пока публично (ключ)<br/>файл-комбайн нового устройства"]
    VIS["Посетители: spiral.stratum.is (открыт)<br/>school.ioainet.io (NPM Access List)"]
    TG["Telegram @ioainet_tg_bot<br/>(tgbridge — этап 2–3)"]
    Y360["Яндекс 360 SaaS: 5 MCP<br/>Календарь, Почта, Диск, Телемост, Админ"]
    GH["GitHub vdovets/ioainet_server + CI"]
    DNS["DNS reg.ru: зоны ioainet.*; spiral.stratum.is A→212.108.82.12"]
    REG["Хостинг reg.ru: сайты/лендинги<br/>ioainet.tech — финал (после бота)"]
    PERP["Perplexity (второе мнение)<br/>через ноутбук / MCP"]
  end

  subgraph EDGE["Периметр"]
    TUN["SSH-reverse тоннель «как offlinenet»<br/>bridge.bat + автозагрузка + файл-комбайн"]
    NPM["NPM :80/:443 (публично)<br/>Tunnel only + SSO 2FA для админ-хостов"]
    SSO["sso (Authelia): 2FA TOTP/WebAuthn<br/>forward-auth для закрытых веб-точек"]
    SSHP["SSH ioainet:2222 — пока публично, только ключ"]
  end

  subgraph HOST["Хост ioainet · 212.108.82.12 · 8 vCPU / 32 GB / 240 GB NVMe"]
    subgraph PN["proxy_net 172.21.0.0/24"]
      PRT["portainer (ПЕРВЫЙ СТЕК) 127.0.0.1:9443/тоннель"]
      NPMI["infra: npm (NPM), TLS LE, ACL"]
      PORTAL["portal — core.ioainet.io (тоннель+2FA)<br/>меню-дерево; версии/хеши; антидубли"]
      DSH["dsh — официальный DSH из коробки<br/>agents.ioainet.io :3080 (тоннель)"]
      MCP["mcp-proxy — 1MCP Agent :3050/mcp (с точки 0)<br/>tool_list/tool_schema/tool_invoke; пресеты"]
      MCPUP["upstream MCP: 5×Яндекс 360, yandex-wiki, context7,<br/>serena, playwright, sequential-thinking, docker-mcp,<br/>search-mcp, ioainet-mcp, perplexity (ноутбук)"]
      CODE["code — code-server:4.146.0 (VS Code)<br/>только тоннель"]
      MON["monitor: kuma + dozzle + beszel"]
      TGB["tgbridge — этап 2–3 (@ioainet_tg_bot)<br/>+ tgbridge-test"]
      SCHOOL["school — school.ioainet.io (аналог ai-school)<br/>NPM Access List (как сейчас)"]
      SPIRAL["spiral-site — spiral.stratum.is<br/>DNS A → 212.108.82.12"]
      OLL["ollama — локальные модели, :11434 внутрь"]
      SOCK["socket-proxy (docker.sock только через него)"]
      DISP["dispatcher (60с) + ingress (HMAC/ключи)"]
      APP["stt · searxng · new-api · forgejo/gitea<br/>SOPS+age · counter (под stratum.today)"]
    end
    SEC["secrets: файлы 600 / Portainer Env / 1MCP ${VAR}"]
    BK["backup: restic /opt/backups/restic"]
    HOSTSVC["systemd-таймеры: backup, freshness, restore-drill, trivy, patches, audit"]
  end

  subgraph OUT["Внешние сервисы/данные"]
    YD["Яндекс Диск: своя папка ioainet-backups, свой пароль restic"]
    MAIL["Почта: @ioainet.io на reg.ru + @stratum.is;<br/>ioainet_alert@stratum.is (свои папки/правила)"]
    ALERTS["Алерты: @ioainet_tg_bot + ioainet_alert@stratum.is"]
    DEAD["Внешний dead-man: ОТЛОЖЕНО до 2-й независимой машины"]
    AI["API моделей (DeepSeek и др.) — свои ключи"]
    MORE["yandex-wiki / Context7 (HTTPS)<br/>Perplexity (через ноутбук)"]
  end

  subgraph NO["НЕ БЕРЁМ"]
    NOP["Plane (13) + plane-hook + plane_default · BTC (3) + btc_btc_internal"]
    NOX["x-ui (тоннель) · stub · stratum/dsh · stratum/btc-* · Cursor IDE<br/>DesktopCommanderMCP · Infisical · Obsidian · SQLite-сервер"]
  end

  OWN -->|тоннель / SSH-ключ| TUN
  OWN -->|SSH пока публично| SSHP
  VIS -->|HTTPS| NPM
  DNS -.-> NPM
  DNS -.-> REG
  REG -->|сайты зон ioainet.*| VIS
  TUN -->|Tunnel only| NPM
  NPM --> SSO
  SSO --> PORTAL
  SSO --> DSH
  SSO --> CODE
  SSO --> PRT
  SSO --> MON
  TUN --> PORTAL
  TUN --> DSH
  TUN --> PRT
  NPM -->|spiral.stratum.is| SPIRAL
  NPM -->|school.ioainet.io + ACL| SCHOOL
  NPM -->|core→portal:80| PORTAL
  NPM -->|agents→dsh:3080| DSH
  NPM -->|status→kuma:3001| MON
  NPM -->|nginx→npm:81| NPMI
  NPMI --> PORTAL
  NPMI --> DSH
  NPMI --> MON
  TG -->|Bot API, исходящий| TGB
  TGB -->|HTTP /api + WS /api/remote.mux| DSH
  DSH -->|MCP, один эндпоинт| MCP
  CODE -->|MCP| MCP
  MCP --> MCPUP
  MCPUP -->|HTTPS, OAuth| Y360
  MCPUP -->|HTTPS| MORE
  MCPUP -->|через тоннель| PERP
  MCPUP -->|внутренние upstream| APP
  DSH -->|API моделей, свои ключи| AI
  DSH -->|внутренний порт| OLL
  CODE -->|общий /srv/ioainet/volume| DSH
  DSH --> SEC
  TGB --> SEC
  HOSTSVC --> BK
  BK -->|офсайт| YD
  HOSTSVC -->|push/alerts| MON
  MON -->|алерты| ALERTS
  DISP --> PORTAL
  PORTAL -->|/tags, /inventory, /scripts — если нужны| TGB
  SOCK -.-> MON
  SOCK -.-> DISP
  SOCK -.-> MCPUP
  GH -->|PR/CI/деплой| HOSTSVC
  HOSTSVC -->|SMTP| MAIL
  HOSTSVC -->|отчёты| ALERTS
  DEAD -.->|когда будет 2-я машина| ALERTS
```

## Потоки (текстом)

1. **Публично.** 80/443 → NPM: `spiral.stratum.is` (витрина, остаётся на своём
   домене, DNS A → `212.108.82.12` при переключении) — открыт; `school.ioainet.io`
   (аналог ai-school, та же задумка/функционал) — **за NPM Access List, как сейчас**;
   сайты зон `ioainet.com/.io/.ru/.space/.store/.tech/.today` — на хостинге reg.ru
   (DNS reg.ru). `ioainet.tech` — финальный шаг после бота. Всё остальное NPM
   отдаёт 404/закрыто.
2. **Доступ и 2FA (максимально закрыто).** Уровни: A публично (`spiral.stratum.is`,
   сайты reg.ru, позже `stratum.today`); B NPM Access List (`school.ioainet.io`);
   C только тоннель + SSO 2FA (Authelia/аналог: `core`, `agents`, `status`, `logs`,
   `nginx`, `auth`, `code`, `portainer`, `dozzle`, `beszel`, `forgejo`, `new-api`);
   D только `proxy_net` (1MCP, search-mcp, ioainet-mcp, searxng, stt, ollama,
   socket-proxy, MCP-контейнеры); E API по ключу/HMAC (`ingress`); F SSH/тоннель.
   NPM-админка — своя 2FA; внешние аккаунты (reg.ru, GitHub, Яндекс 360, Telegram,
   Forgejo) — 2FA; recovery-коды — у владельца. NPM Access List сам 2FA не даёт —
   поэтому SSO-слой. Карты — `access.html`, `security.html`, `devices.html`.
3. **Тоннель «как offlinenet» и новое устройство.** Устройство → SSH
   `ioainet@212.108.82.12:2222` (пока публично, только ключ) → SSH-reverse
   (`bridge.bat` + `bridge.ps1`: режимы `-All/-Sensor/-Tunnel/-Status/-InstallTask/`
   `-Stop/-RemoveTask`, задача Планировщика с автозапуском, `RestartCount 3`,
   reconnect loop; обратные форварды 8410/8411 на `172.21.0.1`, SOCKS 1080, RDP
   13389, `ServerAliveInterval=30`; `GatewayPorts clientspecified`; ufw 8410/8411
   только с `172.21.0.0/16`). **Файл-комбайн нового устройства:** одноразовый SSH-ключ с
   forced-command (TTL, single-use; без публичного endpoint): генерация постоянного
   ключа на устройстве → регистрация pub-ключа через helper → `~/.ssh/config` (`Host ioainet`,
   2222, `ioainet`) → `bridge.bat`/`bridge.sh` (автозагрузка, `-Status`) → проверка → удаление
   временных файлов; macOS `.command`+launchd, Linux `.sh`+systemd user; страница
   `devices.html` (список/отзыв). Ключ — на устройство; отзыв — удалить строку в
   `authorized_keys`. Позже SSH закрываем (IP-allowlist/WireGuard/тоннель).
4. **MCP-слой (с точки 0).** `mcp-proxy` = **1MCP Agent**
   (`ghcr.io/1mcp-app/agent:<пин>`) только в `proxy_net`, `http://mcp-proxy:3050/mcp`,
   наружу не публикуется, телеметрия off. DSH (и code) подключаются к одному
   эндпоинту. 1MCP агрегирует stdio/HTTP/SSE/Streamable HTTP, даёт ленивые
   `tool_list`/`tool_schema`/`tool_invoke`, пресеты/теги/`disabledTools`, OAuth 2.1
   для клиентов (при необходимости). **Своё отбрасываем:** `spiral-gateway`,
   `yandex-mcp`, сенсор-обёртку ноутбука. **Оставляем доменные:** `ioainet-mcp`
   (быв. `stratum-mcp`), `search-mcp`; сторонний `perplexity-web-mcp` на ноутбуке
   через тоннель. **Заводим сразу:** 5 официальных MCP Яндекс 360 (Календарь, Почта,
   Диск, Телемост, Админ — Streamable HTTP, `Authorization: OAuth <токен>`, токен на
   сервис в secrets), `yandex-wiki`, `context7`, `serena`, `playwright`,
   `sequential-thinking`, `docker-mcp`/`portainer`, `search`, `ioainet-mcp`,
   `perplexity`. Новый MCP — запись в `mcp.json` + секрет в env + рестарт + проверка
   + страница портала. Подробно — [ioainet-mcp.md](ioainet-mcp.md).
5. **Агент, IDE, память, LLM.** `dsh` — официальный DSH «из коробки» (не
   `stratum/dsh`); `code` — code-server:4.146.0 (VS Code в браузере, по задумке
   Kilo Code/Continue); общий `/srv/ioainet/volume` (`projects/`, `memory/` Memory
   Bank, `.skills/`); доступ только через тоннель + SSO 2FA. `ollama` — своя
   локальная LLM (32 ГБ хватает), порт `:11434` только внутрь, модели — отдельный том
   вне restic; следить за диском 240 ГБ. `new-api` — шлюз ключей/моделей (только
   тоннель); `forgejo/gitea` — локальный Git (только тоннель, 2FA); `SOPS+age` — CLI
   на хосте; `stt` — ASR внутрь; `searxng` — метапоиск внутрь; `counter` — счётчик +
   GeoIP под будущий журнал `stratum.today`; `beszel` — ресурсы хоста; `ingress` —
   дверь внешних событий (HMAC, ключ источника, Idempotency-Key, лимиты, карантин).
6. **Telegram-бот (этап 2–3, после скелета и обживания).** `@ioainet_tg_bot`;
   `tgbridge` — адаптация кода `projects/tgbridge` под ioainet; `tgbridge-test` —
   полигон. Telegram ↔ tgbridge (HTTP `/api` + WS `/api/remote.mux`, `:8098` не
   публикуется) ↔ dsh; тема = сессия; голос → `stt:9000/asr`. Свой токен/том, образ —
   при адаптации (не `stratum/dsh`). Алерты Kuma — в TG + `ioainet_alert@stratum.is`.
7. **Бэкапы, почта, алерты.** Хост-таймеры: restic 03:30 → `/opt/backups/restic` →
   офсайт на Яндекс Диск в **свою** папку `ioainet-backups` (свой токен, свой пароль
   restic; `stratum-backups` не используем); freshness ежечасно; restore-drill
   ежемесячно; восстановление — до открытия порта. Вне restic: Ollama-модели, GeoIP
   counter, Playwright-браузеры, STT-модель, кэши. Почта домена `@ioainet.io` — на
   хостинге reg.ru; основа проекта — `@stratum.is`; сборщик писем `@ioainet.io` —
   свой процесс. Внешний dead-man — **отложен** до второй независимой машины.
8. **Периметр/Docker.** Снаружи: 80/443 NPM + 2222 SSH (пока, только ключ);
   Docker-publish на `0.0.0.0` запрещён (обходит ufw); `ss -ltn` показывает только
   разрешённое; security group провайдера + ufw + `DOCKER-USER`. `docker.sock` — только
   через ограниченный `docker-socket-proxy`; лимиты/healthcheck/no-new-privileges/
   cap_drop; логи 10m×3; live-restore.
9. **Портал-первым.** Первый стек — **Portainer**; сразу за ним `portal` +
   `core.ioainet.io` (тоннель + SSO 2FA) и SSO; каждый следующий стек получает
   страницу на портале (что, вход/выход, данные, секреты-имена, проверка, откат,
   история) и строку в `ingress`. Меню-дерево как проводник (папки, раскрытие без
   JS); версии/коммит/хеш (page-hash, `/versions.html`, теги, claims-снимок); деплой
   с чистого дерева; антидубли/антираздувание (`portal-dedup`, `portal-meaning`,
   канонические страницы, бюджеты). Карты `access.html`/`security.html`/`devices.html`.
   Правила — [portal-rules.md](portal-rules.md).
10. **Финал и поздние работы.** Самый последний шаг общего плана — сайт
    `ioainet.tech` + юр. страница (после бота); затем владелец даёт ТЗ на второе
    мнение (Perplexity, sanitized, один узкий вопрос) — результат в `inbox/`.
    После всего — перенос журнала `stratum.today` + `counter` (уже развёрнут) +
    Яндекс Метрика; старый `offlinenet.tech` идёт до переноса.
11. **Чего нет.** Plane (13) + `plane-hook` + `plane_default`; BTC (`btc-dashboard`,
    `btc-collector`, `btc-db`, `btc_btc_internal`); `x-ui`/`x-ui_xui_net` (тоннель);
    `stub`; `stratum/dsh`, `stratum/btc-*`; Cursor IDE, DesktopCommanderMCP,
    Infisical, Obsidian, SQLite-сервер. `counter` теперь **есть** (под `stratum.today`).
