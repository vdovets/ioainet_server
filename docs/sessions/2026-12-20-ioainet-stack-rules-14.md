# Сессия 2026-12-20-ioainet-stack-rules-14 — 4.3 развёрнут (агентская часть); владельцу — Kuma/Beszel/VS Code

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-14.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md`, `docs/ioainet-dsh.md`, `docs/ioainet-mcp.md`, `docs/ioainet-monitoring.md` и продолжай».

## Состояние на входе (20.12.2026 ~06:15 MSK)
- Сервер 212.108.82.12 (SSH 2222, `ioainet`, ключ `/root/ioainet_server_key`); Portainer 2.45.6 (endpoint 3); стеки: `nginx` id=1, `portal` id=2, `auth` id=4, `socket-proxy` id=5, `dsh` id=6, `mcp-proxy` id=14 (искать по имени), `code` id=24, `monitor` id=25, `beszel` id=26. Порты наружу: только 2222/80/443.
- **4.1 DSH, 4.2 1MCP — закрыты** (см. `docs/ioainet-dsh.md`, `docs/ioainet-mcp.md`; коммит 6124817). Напоминание: CLI-токен 1MCP живёт 7 суток — `bash scripts/ioainet-mcp-token-refresh.sh`.
- **4.3 — развёрнута агентская часть:**
  - `code` id=24: `codercom/code-server:4.146.0` pinned digest; user 1000:1000, cap_drop ALL, read_only+tmpfs, no-new-privileges, лимиты, без docker.sock; сети `portainer_default`+`ioainet_proxy_net` (в `ioainet_net` НЕ входит); workspace `/srv/ioainet/volume`→`/home/coder/workspace`; `--auth none` (единственный вход — NPM+Authelia); home `/opt/stacks/code/home`.
  - `monitor` id=25: `kuma` 2.5.12 pinned (user 1000, `ioainet_net`), `dozzle` v8.14.12 pinned (user 65532, read_only, `DOZZLE_REMOTE_HOST=tcp://socket-proxy-clients:2375`, actions/shell off, per-container allowlist только GET/HEAD), `autoheal` pinned digest `willfarrell/autoheal@sha256:32c8af3a…` (тег 1.2.0 НЕ умеет TCP DOCKER_SOCK; GET `/containers/json` + POST `/containers/*/restart`; лечит `autoheal=true`; read_only, user 1000).
  - `beszel` id=26: Hub `henrygd/beszel:0.21.2` pinned (user 1000, read_only, healthcheck `/beszel health --url http://127.0.0.1:8090`); **agent пока НЕ развёрнут** — нужны админ Hub и Add System (KEY/TOKEN/HUB_URL) от владельца.
  - NPM хосты: `code.ioainet.io` id=11/cert 6, `status.ioainet.io` id=12/cert 10, `logs.ioainet.io` id=13/cert 11, `beszel.ioainet.io` id=14/cert 12; ACL «Tunnel only» id=1; WebSocket; advanced `infra/nginx/advanced/web-sso.conf` (Authelia forward-auth; не дублировать `proxy_http_version`/`proxy_read_timeout`/`proxy_send_timeout` — они в `snippets/proxy.conf`). Authelia: rules `two_factor` для 4 доменов. Скрипты: 43-deploy.sh, 43-web-setup.sh, 43-web-cleanup.sh (удаляет хосты 4.3, сертификаты оставляет).
  - Проверено: все 5 контейнеров healthy; портов наружу нет; снаружи 4 домена → 403; через тоннель → 302→auth.ioainet.io; verify-core/infra/dsh OK; Dozzle/autoheal allowlist'ы активны (403/denied нет), Dozzle «Connected to Docker», Beszel `/api/health` 200; лог-скан секретов 0 совпадений. Бэкапы: `/opt/backups/43-deploy-20261220T030417Z`, `/opt/backups/43-web-20261220T030859Z`.

## Главное правило
Полный контроль владельца: агент НЕ создаёт пользователей SSO/админов (включая Kuma/Beszel), НЕ выбирает пароли/почту/ключи моделей, НЕ трогает 2FA владельца. Секреты — только 600-файлы/Portainer Env; в git/чат/логи не попадают. T3 — факты → Интернет → второе мнение → решение с рисками/откатом.

## Следующие шаги
1. **Владельцу (Kuma):** открыть `https://status.ioainet.io` через тоннель+Authelia 2FA → создать админ-учётку Kuma → добавить мониторы (portal/auth/dsh/npm/kuma/dozzle/beszel; для code/mcp-gateway — push/внутренний маршрут) → уведомления Telegram `@ioainet_tg_bot` и почта `ioainet_alert@stratum.is`. Написать «готово» — агент проверит статусы/алерты.
2. **Владельцу (Beszel):** открыть `https://beszel.ioainet.io` через тоннель+Authelia 2FA → создать админ Hub → Add System → передать агенту KEY/TOKEN/HUB_URL **не в чат** (через Portainer Env/600-файл) → агент развернёт `henrygd/beszel-agent:0.21.2` pinned digest без docker.sock, LISTEN не наружу, проверит скан портов.
3. **Владельцу (VS Code):** открыть `https://code.ioainet.io` через тоннель+Authelia 2FA; проверить UI/терминал/workspace; решить Kilo Code/Continue (только после аудита по реестру; сейчас не устанавливались); MCP в VS Code — только узкий tag-scoped токен 1MCP `vscode-ro` (all-scope CLI-токен не давать; admin-консоль 1MCP выкл. — нужен механизм выдачи).
4. **Агент/долги:** метки `autoheal=true` существующим стекам (dsh, mcp-proxy, mcp-gateway, authelia, npm, portal, portainer) отдельным обновлением с бэкапом/откатом; online-backup SQLite Kuma/Beszel; HSTS для новых хостов (сейчас как у dsh — off); повторный NPM-логин после истечения сессии (до 2026-12-20T23:06Z) — `scripts/ioainet-npm-agent-login.sh` (нужен 2FA владельца).
5. После действий владельца: verify Kuma/Beszel/code/dozzle, `ioainet-verify-core.sh`, `ioainet-verify-infra.sh`, `ioainet-verify-dsh.sh`, `bash scripts/ioainet-sync-portal-html.sh`, журнал/chronos, коммит+push.

## Долги (см. §9 плана)
- [ ] Kuma admin+мониторы+алерты (владелец).
- [ ] Beszel admin + Add System → beszel-agent (KEY/TOKEN/HUB_URL; без docker.sock; LISTEN не публиковать).
- [ ] Kilo Code/Continue — после аудита; MCP в VS Code — только узкий tag-scoped токен.
- [ ] autoheal-метки существующим стекам; остаточный риск POST restart на любой контейнер (отдельный socket-proxy/watchdog позже).
- [ ] HSTS для code/status/logs/beszel; online-backup SQLite Kuma/Beszel.
- [ ] 1MCP-токен DSH (7 суток) — автообновление/таймер; 1MCP-бэкенды Yandex/Playwright/Serena; allowlist egress.
- [ ] untracked `docs/snapshots/ioainet-inventory-2026-12-19.md` — закоммитить/удалить (решение).
