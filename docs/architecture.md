# Блок-схема offlinenet.io

- Нарисованная схема (подписанные блоки и связи): [architecture.svg](architecture.svg)
  (генерируется `node scripts/render-architecture.mjs` из `scripts/render-architecture.mjs`).
- Ниже — та же схема в Mermaid и текстовые потоки (для правок и чтения в diff).

## Mermaid

```mermaid
flowchart TB
  subgraph EXT["Внешний мир"]
    U["Браузер владельца"]
    VIS["Браузеры посетителей"]
    TG["Telegram (чаты/темы/голос)"]
    SRC["Внешние отправители:<br/>hooks (HMAC) · MCP (токен) · API"]
    DNS["DNS reg.ru + icedns<br/>*.offlinenet.io → 82.23.177.216"]
  end

  subgraph EDGE["Вход / edge"]
    NPM["NPM (nginx-proxy-manager:2.17.1)<br/>:80/:443 · TLS · ACL Stratum_admin"]
    SSH["SSH :2222<br/>agent · только ключ"]
    XUI["x-ui :8443 (REALITY)<br/>панель 127.0.0.1:2053"]
  end

  subgraph HOST["Хост stratum · Ubuntu 26.04.1 · 6 vCPU / 12 GB / 151 GB"]
    subgraph PN["proxy_net 172.20.0.0/24"]
      DSH["dsh — DSH web :3080<br/>stratum/dsh:…pwm3"]
      TGB["tgbridge — Telegram-мост<br/>HTTP /api + WS /api/remote.mux<br/>:8098 /health /tags /inventory"]
      TGT["tgbridge-test — полигон"]
      PORTAL["portal — nginx:1.27<br/>core.offlinenet.io (ACL)"]
      KUMA["kuma — uptime-kuma:2.5.12<br/>status.offlinenet.io"]
      DOZZLE["dozzle — logs.offlinenet.io (ACL)"]
      BESZEL["beszel + agent"]
      SEARX["search (searxng)"]
      SMCP["search-mcp node:22"]
      MCP["stratum-mcp node:24<br/>mcp.offlinenet.io / api.stratum.is"]
      STT["stt — whisper small :9000/asr"]
      INGRESS["ingress node:22<br/>hooks.offlinenet.io/v1/events"]
      HOOK["plane-hook node:22"]
      COUNTER["counter — counter.offlinenet.io"]
      BTCD["btc-dashboard :8099 — btc.offlinenet.io (ACL)"]
      CODE["code — code-server (маршрут ВЫКЛ)"]
      SCHOOL["school — ai-school.offlinenet.io (ACL)"]
      SPIRAL["spiral-site — spiral.stratum.is"]
      STUB["stub — stratum.is и др."]
      OLLAMA["ollama — 172.20.0.1:11434"]
      AUTOHEAL["autoheal"]
      LAPTOP["dsh-laptop-proxy — 172.20.0.1:8410/8411"]
      MEMIDX["memory-index"]
      SGW["spiral-gateway"]
      NPMP["npm (контейнер) — NPM"]
      PRT["portainer :9443 (API, live compose)"]
    end
    subgraph PD["plane_default (13 контейнеров Plane CE)"]
      PPROXY["plane-proxy-1 :80"]
      PFRONT["plane-web / admin / space / live"]
      PBACK["plane-api / worker / beat / migrator"]
      PDB["plane-db (postgres:15.7) · redis (valkey) · mq (rabbitmq)"]
      PMINIO["plane-minio (pgsty/silo) · тома plane_*"]
    end
    subgraph BTCN["btc_btc_internal"]
      BTCDB["btc-db — timescaledb:2.31.2-pg17"]
      BTCC["btc-collector"]
    end
    subgraph XN["x-ui_xui_net"]
      XUI2["x-ui — ghcr.io/mhsanaei/3x-ui:v3.12.0"]
    end
    subgraph ON["ollama_default"]
      OLL["ollama — ollama:latest"]
    end
    TIMERS["systemd: 52 таймера<br/>бэкапы · патчи · trivy · audit · dispatcher"]
    BACKUP["restic /opt/backups/restic"]
    COLL["stratum_dispatcher_collect.py (60 с)<br/>→ portal/html/{admin,dispatcher}/status.json"]
  end

  subgraph CTRL["Управление и контроль"]
    GH["GitHub vdovets/Stratum<br/>infra/ · scripts/ · docs/ · PR/CI"]
    PA["Portainer CE :9443<br/>API-токен /run/secrets/portainer-token"]
  end

  subgraph OFF["Внешние сервисы"]
    YD["Яндекс Диск — offsite<br/>stratum-backups/ · 7 комплектов"]
    LE["Let's Encrypt"]
    TGAPI["Telegram Bot API"]
    MAIL["Яндекс 360 / SMTP (отчёты)"]
  end

  U -->|HTTPS| NPM
  VIS -->|HTTPS| NPM
  SRC -->|HTTPS: hooks / MCP / API| NPM
  DNS -.-> NPM
  NPM -->|core→portal:80| PORTAL
  NPM -->|agents→dsh:3080| DSH
  NPM -->|status→kuma:3001| KUMA
  NPM -->|logs→dozzle:8080| DOZZLE
  NPM -->|searxng→search:8080| SEARX
  NPM -->|btc→btc-dashboard:8099| BTCD
  NPM -->|plane→plane-proxy:80| PPROXY
  NPM -->|mcp→stratum-mcp:8090| MCP
  NPM -->|hooks→ingress:8099| INGRESS
  NPM -->|ai-school→school:80| SCHOOL
  NPM -->|counter→counter:8080| COUNTER
  NPM -->|nginx→npm:81| NPMP
  TG -->|Bot API, исходящий| TGB
  TGB -->|HTTP /api + WS /api/remote.mux| DSH
  TGB -->|голос → /asr| STT
  DSH -->|MCP /mcp| SMCP
  SMCP -->|JSON| SEARX
  PORTAL -->|/tags/export, /inventory/*, /scripts/*| TGB
  INGRESS -->|карантин inbox/events| DSH
  HOOK -->|события Plane| DSH
  BTCD -->|SQL| BTCDB
  BTCC -->|SQL| BTCDB
  PPROXY --> PFRONT
  PFRONT --> PBACK
  PBACK --> PDB
  PBACK --> PMINIO
  NPMP -->|upstream по имени сервиса| DSH
  NPMP -->|upstream| PORTAL
  SSH -.-> HOST
  XUI --> XUI2
  OLLAMA --> OLL
  GH -->|PR/CI → скрипты| PA
  GH -->|IaC: infra/, scripts/| HOST
  PA -->|API → docker.sock| HOST
  TIMERS --> BACKUP
  BACKUP -->|stratum-offsite.py, части 250 МБ| YD
  COLL --> PORTAL
  TIMERS -->|push бэкапа/свежести| KUMA
  KUMA -->|алерты| TGAPI
  TIMERS -->|отчёты SMTP| MAIL
```

## Потоки (текстом)

1. **Публикация HTTP.** `DNS (*.offlinenet.io → 82.23.177.216) → NPM :443 (TLS, HSTS,
   block-exploits, ACL Stratum_admin где нужно) → proxy_net → контейнер:порт`:
   `core→portal:80`, `agents→dsh:3080`, `status→kuma:3001`, `logs→dozzle:8080`,
   `searxng→search:8080`, `btc→btc-dashboard:8099`, `plane→plane-proxy:80`,
   `mcp→stratum-mcp:8090`, `hooks→ingress:8099`, `ai-school→school:80`,
   `counter→counter:8080`, `nginx→npm:81`. Наружу опубликованы только NPM 80/443,
   SSH 2222 и x-ui 8443; остальное — внутри Docker-сетей.
2. **Агент.** Браузер → `agents.offlinenet.io` → `dsh:3080` (вход по токену).
   Telegram → `tgbridge` (тонкий клиент) → HTTP `/api` + WS `/api/remote.mux` → `dsh`;
   тема Telegram = сессия DSH. Голос: `tgbridge → stt:9000/asr (whisper small)`.
   `tgbridge-test` — второй экземпляр для полигона.
3. **Поиск и события.** `dsh → search-mcp:8080/mcp → searxng:8080` (JSON).
   Внешние события: `hooks.offlinenet.io/v1/events → ingress:8099` (HMAC по сырому
   телу, `X-Source`, `X-Key-Id`, `X-Signature`, `Idempotency-Key`, тело ≤ 256 КБ,
   rate limit) → файл в `inbox/events/` → карточка в Telegram; ход агента — по
   человеку или белому списку пассивных типов. MCP наружу: `mcp.offlinenet.io` /
   `api.stratum.is → stratum-mcp:8090` (токены).
4. **Plane.** `plane.offlinenet.io → plane-proxy:80 → plane_default`: `plane-web/admin/
   space/live → plane-api/worker/beat/migrator → postgres + redis + rabbitmq + minio`.
   `plane-hook` (отдельный compose) связывает Plane с агентом.
5. **BTC.** `btc-dashboard` (и `btc-collector`) → `btc_btc_internal` (`btc-db`
   TimescaleDB + `btc-collector`); БД наружу не смотрит; дамп 03:10.
6. **Хост и админ-петля.** 52 systemd-таймера: restic → `/opt/backups/restic` →
   офсайт на Яндекс Диск; `backup-freshness`/`backup-drift` → push в Kuma;
   `restore-drill` 15-го 04:30; `plane-db-dump` 03:00, `plane-minio-mirror` 03:05,
   `btc-db-dump` 03:10; `trivy-scan` вс 05:00; `host-patches` 1-е вс 04:30;
   `audit`/`auditd`; `stratum_dispatcher_collect.py` раз в 60 с → JSON →
   `/admin.html`, `/dispatcher.html`. Portainer хранит live compose и отдаёт API;
   изменения — через PR/скрипты с бэкапом и откатом.
7. **Периметр.** `ufw`: 2222/80/443; на `172.20.0.1` из `172.20.0.0/16` — 8099,
   8410/8411, 11434; `127.0.0.1:2053` (панель x-ui), `127.0.0.1:3389` (xrdp).
   Docker-publish (8443 у x-ui) обходит ufw — помнить при переносе.
