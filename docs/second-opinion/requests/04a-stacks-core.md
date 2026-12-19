---
id: 04a
block: Код стеков/контейнеров — скелет и MCP-слой
status: отправлен 2026-12-19 18:37 MSK (вручную); ответ получен (verified:false)
mode: standard
response: responses/04a-stacks-core.md
sanitized: true
---

# Запрос 2 мнения 04a — скелет и MCP-слой (код/упаковка)

Контекст (sanitized): новый сервер (Ubuntu LTS, Docker, 8 vCPU/32GB/240GB, один
владелец). Единая приватная Docker-сеть (свой диапазон); наружу — только NPM 80/443 и
SSH (пока). Админ-сервисы за тоннелем + Authelia 2FA. Секреты — env/файлы 600; в git
только `${VAR}`.

Ядро (состав планируемых контейнеров):
- `portainer` (первый стек; 127.0.0.1:9443/тоннель);
- `infra` — Nginx Proxy Manager (80/443, TLS LE, Access List);
- `sso` — Authelia 4.39.28 (SQLite-том, конфиг ro из git, forward-auth, TOTP);
- `tunnel` — SSH-reverse с ноутбука (bridge.ps1/.sh, автозагрузка; форварды на
  внутренний шлюз, SOCKS, RDP);
- `portal` — nginx статики, только тоннель+SSO;
- `socket-proxy` — ограниченный Docker API;
- `backup` — restic (хост-таймеры, офсайт на внешний диск);
- `dsh` — официальный `@deepseek-ai/dsh@0.3.0-rc.4` в тонком контейнере из официального
  Node 24.22.3 (без своей сборки DSH), промпт/сессии в томе, workspace общий;
- `mcp-proxy` — 1MCP Agent (`ghcr.io/1mcp-app/agent:<пин>`, телеметрия off, ленивые
  `tool_list/tool_schema/tool_invoke`, пресеты/`disabledTools`); config `mcp.json`/
  `config.toml` в git без секретов; порт только в сети;
- `code` — code-server 4.146.0 с VS Code-расширениями (после аудита);
- `monitor` — Kuma + Dozzle (через socket-proxy), `dispatcher` — JSON-метрики.
MCP-серверы за 1MCP: 5 официальных remote HTTP MCP Яндекс 360 (OAuth-заголовки),
Яндекс Вики MCP, Context7; Serena — отдельный контейнер в HTTP-режиме; Playwright MCP —
официальный образ `mcr.microsoft.com/playwright/mcp` (headless, isolated, HTTP/SSE);
Sequential Thinking — stdio внутри 1MCP (пакет предустановлен в тонком образе, pin);
Docker/Portainer MCP — через API/ограниченный socket-proxy; наш поисковый MCP и мост к
данным; Perplexity MCP — с ноутбука через тоннель. Версии/диджесты фиксируются.

Вопрос: **проверьте архитектуру и compose-паттерны этого ядра/MCP-слоя**. Что не так с
сетями, портами, образами/pin, healthcheck, лимитами, томами, секретами, зависимостями
запуска и обновлениями? Правильна ли упаковка MCP (Serena/Playwright HTTP-контейнеры,
Sequential Thinking stdio в 1MCP, remote Яндекс/Вики/Context7)? Что бы вы изменили в
структуре compose/конфигов до реализации? Ответ по-русски: 1) замечания по каждому
блоку, 2) рекомендуемые паттерны/фрагменты (без реальных секретов), 3) ошибки/риски,
4) что упростить.
