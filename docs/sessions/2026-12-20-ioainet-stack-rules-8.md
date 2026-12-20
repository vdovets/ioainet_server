# Сессия 2026-12-20-ioainet-stack-rules-8 — Authelia-бэкап и socket-proxy готовы; далее restic и DSH

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-8.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md` и продолжай».

## Состояние на входе (20.12.2026 ~03:50 MSK)
- Сервер 212.108.82.12 (SSH 2222, `ioainet`, ключ `/root/ioainet_server_key`); Portainer 2.45.6 (endpoint id=3, токен `secrets/portainer_api_token`); стеки: `nginx` id=1, `portal` id=2, `auth` id=4, `socket-proxy` id=5. Portainer — bootstrap-compose (`/opt/stacks/portainer`).
- **3.1.3 сделано:** `scripts/ioainet-authelia-backup-drill.sh`; бэкап `/opt/backups/authelia-20261220T004259Z` (SQLite online-backup + storage key + session secret + config/users + notification + stack-file, manifest sha256, 700/600); restore-drill в отдельный каталог: integrity ok, totp=1, validate-config OK, storage encryption SUCCESS, временный контейнер `--network none`: health OK, `/api/firstfactor` 401 на неверный пароль; production не тронут. Полный вход пароль+TOTP владелец проверяет при реальном восстановлении.
- **3.2 сделано:** стек `socket-proxy` id=5, healthy: `socket-proxy` — UNIX-сокет `/var/lib/ioainet/socket-proxy/docker.sock` (allowlist для Portainer: containers/images/networks/volumes/events/info/version/exec/build; swarm/plugins/secrets/configs/nodes запрещены), `socket-proxy-clients` — TCP 2375 только во внутренней сети `ioainet_proxy_net` (per-container allowlists метками `socket-proxy.allow.*` для Dozzle/Kuma/autoheal; наружу не публикуется). Образ `wollomatic/socket-proxy:1.14.0` (pinned digest), `user 65534:987`, `read_only`, `cap_drop ALL`, лимиты. Portainer пересоздан с mount `/var/lib/ioainet/socket-proxy -> /var/run:ro` (прямого `docker.sock` нет), healthy, API containers/version/info/stacks 200; тест прокси: `_ping`/version OK, `/swarm` и `POST /swarm/init` → 403, `POST /exec/.../start` → 200; бэкап `/opt/backups/portainer-pre-socketproxy-20261220T004742Z`. autoheal пока не запущен (при развёртывании наблюдения 4.3).
- Проверки OK: `scripts/ioainet-verify-core.sh`, `scripts/ioainet-verify-infra.sh` (снаружи 403, через тоннель core/infra 302→auth, auth 200, TLS валиден, порты 2222/80/443). Коммиты: `2399838` (3.1.3), `2679495` (3.2).
- NPM-агент-сессия `secrets/npm_session_token` (срок `2026-12-20T23:06:25Z`); NPM Advanced config — только admin (владелец/скрипт временной роли).

## Главное правило
Полный контроль владельца: агент НЕ создаёт пользователей SSO/админов, НЕ выбирает пароли/почту/токены владельца, НЕ трогает 2FA владельца. Секреты — файлы 600, не в чат/не в git/не в логи. T3 (сеть/порты/секреты/данные/архитектура) — подтверждение владельца, бэкап → проверка → откат.

## Следующие шаги
1. **3.3 restic (ждёт секреты владельца):** владелец получает OAuth-токен по готовой ссылке со страницы https://yandex.ru/dev/yandex-360/mcp/ru/disk (client_id `da1cbaa895264f08a7f883ba39427032`): `https://oauth.yandex.ru/authorize?client_id=da1cbaa895264f08a7f883ba39427032&response_type=token&force_confirm=1` и запускает `bash scripts/ioainet-restic-owner-secrets.sh` (режим oauth; скрытый ввод; проверка `/v1/disk/resources?path=disk:/` read + создание `ioainet-backups` write; пишет `/root/.restic-pass` и `/root/yandex-token` 600). Альтернатива без OAuth: `bash scripts/ioainet-restic-owner-secrets.sh webdav` (логин Яндекса + пароль приложения «Файлы WebDAV»; PROPFIND/MKCOL; `/root/.restic-webdav-login`, `/root/.restic-webdav-pass` 600; WebDAV по докам — только при тарифе Яндекс 360; новый app-пароль иногда активен не сразу, до 2–3 ч). История: WebDAV-пароль → 401 для REST API; OAuth-токен → 401; ClientID → «Неизвестно приложение» (неверный/несохранённый). Файлы на сервере пока не записаны. Затем агент: установить restic+rclone; rclone remote (webdav `https://webdav.yandex.ru` или yandex disk backend по токену); локальный репозиторий `/opt/backups/restic` и off-site `ioainet-backups/restic`; 3-2-1; бэкапить NPM, Portainer, portal, Authelia; `restic check` + пробный restore в отдельную папку; RTO/RPO; алерт; таймер 03:30; freshness.
2. **3.3.3:** проверить восстановление NPM/Portainer/portal в изолированной папке; только после этого — DSH.
3. **4.1 DSH (`dsh.ioainet.io`):** официальный `@deepseek-ai/dsh@0.3.0-rc.4` (проверить актуальный стабильный релиз/диджест) в тонком контейнере из официального Node 24; workspace `/srv/ioainet/volume`; профиль/данные в томе; секреты 600/Env (ключи моделей — владелец); NPM-хост `dsh.ioainet.io` → dsh:3080 (ACL «Tunnel only»; Advanced-конфиг WebSocket — владелец/скрипт временной роли), правило Authelia `two_factor`, verify через тоннель; safe restart/backup/откат.
4. **4.2 1MCP** (только `ioainet_proxy_net`/внутри, наружу не публиковать), **4.3** code-server + Dozzle/Kuma/Beszel (клиенты socket-proxy-clients: метки `socket-proxy.allow.get=...`; autoheal сюда же).
5. После шагов: verify-core/verify-infra, `scripts/ioainet-sync-portal-html.sh`, журнал `var/ops-journal.log`, коммит+push (deploy-ключ `/root/ioainet_deploy_key`).

## Ограничения
- Терминал — только break-glass; изменения стеков — Portainer API (скрипты); для Portainer bootstrap-compose (`/opt/stacks/portainer`) — скрипт с бэкапом и авто-откатом (`scripts/ioainet-socket-proxy-deploy.sh` как образец).
- Portainer без прямого docker.sock: при обновлении его compose сохранять mount `/var/lib/ioainet/socket-proxy:/var/run:ro`.
- Секреты не печатать; токены только в `secrets/` (600); журнал `var/ops-journal.log`; промты сессий ≤40 строк; портал — витрина.

## Долги (владелец + агент; `docs/ioainet-plan-tree.md` §9)
- [ ] `core.ioainet.io` — доп. NPM Access List (Basic Auth) позже; сейчас ACL + Authelia 2FA.
- [ ] NPM Advanced config — только admin: UI-вставка владельцем или разрешённый скрипт с возвратом роли.
- [ ] Почтовый нотификатор Authelia (SMTP) — на будущее; пока файл + выдача кодов агентом.
- [ ] autoheal — при развёртывании наблюдения (4.3); метки `autoheal=true` на выбранных контейнерах.
- [ ] untracked `docs/snapshots/ioainet-inventory-2026-12-19.md` — решить: закоммитить или удалить.
