# Сессия 2026-12-20-ioainet-stack-rules-9 — restic-бэкапы (3.3) готовы; далее DSH, 1MCP, наблюдение

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-9.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md`, `docs/ioainet-backup-restic.md` и продолжай».

## Состояние на входе (20.12.2026 ~04:25 MSK)
- Сервер 212.108.82.12 (SSH 2222, `ioainet`, ключ `/root/ioainet_server_key`); Portainer 2.45.6 (endpoint 3, токен `secrets/portainer_api_token`); стеки: `nginx` id=1, `portal` id=2, `auth` id=4, `socket-proxy` id=5. Portainer — bootstrap-compose (`/opt/stacks/portainer`, mount `/var/lib/ioainet/socket-proxy -> /var/run:ro`, прямого docker.sock нет); Dozzle/Kuma/autoheal ещё не развёрнуты.
- Authelia 4.39.28: SSO+2FA для `core` и `infra`; `scripts/ioainet-verify-core.sh` и `ioainet-verify-infra.sh` OK (снаружи 403, через тоннель core/infra 302→auth, auth 200, порты 2222/80/443). NPM Advanced config — только admin (владелец/скрипт временной роли, `secrets/npm_session_token` до `2026-12-20T23:06:25Z`).
- **3.1.3 Authelia backup/restore-drill** и **3.2 socket-proxy** — сделаны (`2399838`, `2679495`).
- **3.3 restic — сделано (20.12.2026 04:21–04:22 MSK):** владелец выдал OAuth-токен со страницы MCP Диска (client_id `da1cbaa895264f08a7f883ba39427032`, аккаунт stratum@stratum.is); токен проверен HTTP 200; секреты `/root/.restic-pass`, `/root/yandex-token` (600). Установлены `restic 0.18.1` + `rclone 1.60.1`; rclone remote `yd` (`/etc/ioainet/rclone.conf`, 600; токен JSON + `refresh_token: unused` + `expiry: 2099-01-01` — rclone не обновляет токен); репозитории `/opt/backups/restic` и offsite `rclone:yd:ioainet-backups/restic`. Детали — `docs/ioainet-backup-restic.md`.
- Бэкап: `ioainet-restic-backup.timer` 03:30 MSK (`Persistent=true`) → staging (SQLite online-backup Authelia/NPM, Portainer — короткий stop/start, tar стэков/NPM/letsencrypt/etc) → local backup → `restic copy` → `restic check` local+remote → retention 7d/4w/6m prune. Первый успешный: снимок `6589e337` (staging 576K, 49с); локально и на Диске есть снимки; старые папки Диска `stratum-*` не тронуты.
- Restore-drill: `ioainet-restic-restore-drill.timer` 1-го числа 04:30 → restore latest из offsite в отдельную папку и проверка; прогон 20.12 04:22: snapshot `72737b47`, **25с**, MANIFEST sha256 OK, SQLite integrity ok (Authelia, NPM), portainer.db, portal/html, auth config, letsencrypt live — OK. RPO ≤ 24ч; RTO ~25с на текущем объёме (цель ≤ 30 мин).
- Статусы: `/var/lib/ioainet/backup-status.json`, `/var/lib/ioainet/restore-drill-status.json`, лог `/var/log/ioainet-restic.log` (journald `ioainet-restic`). Внешний алерт пока не подключён (нет Kuma/Telegram/почты) — на этапе наблюдения/бота.
- Коммиты: `2399838` (3.1.3), `2679495` (3.2), `25e18ac` (webdav-режим секретов), `5ec5bf0` (MCP-ссылка OAuth) + коммит этой сессии (3.3 + промт).

## Главное правило
Полный контроль владельца: агент НЕ создаёт пользователей SSO/админов, НЕ выбирает пароли/почту/токены владельца, НЕ трогает 2FA владельца. Секреты — файлы 600, не в чат/не в git/не в логи. T3 (сеть/порты/секреты/данные/архитектура) — подтверждение владельца, бэкап → проверка → откат.

## Следующие шаги
1. **4.1 DSH (`dsh.ioainet.io`):** официальный `@deepseek-ai/dsh@0.3.0-rc.4` (проверить актуальный релиз/диджест) в тонком контейнере из официального Node 24; workspace `/srv/ioainet/volume` (создать; теперь попадает в restic при наличии), профиль/данные в томе; секреты 600/Env (ключи моделей — владелец); NPM-хост `dsh.ioainet.io` → dsh:3080 (ACL «Tunnel only»; Advanced-конфиг WebSocket — владелец/скрипт временной роли), правило Authelia `two_factor`, verify через тоннель; safe restart/backup/откат.
2. **4.2 1MCP** (только `ioainet_proxy_net`/внутри, наружу не публиковать; пресеты/read-only), **4.3** code-server + Dozzle/Kuma/Beszel + autoheal (клиенты `socket-proxy-clients` на `ioainet_proxy_net` с метками `socket-proxy.allow.*`; autoheal — с метками `autoheal=true` на выбранных контейнерах).
3. **Бэкап-долги:** внешний алерт при сбое бэкапа/токена (Kuma push/Telegram/почта) — привязать после появления канала; следить за сроком OAuth-токена (Yandex OAuth обычно ~год; скрипт проверяет токен перед каждым бэкапом и останавливается при 401/403 — при истечении перевыпустить и `scripts/ioainet-restic-setup.sh`); вторая offsite-копия/внешний диск — по решению.
4. После шагов: verify-core/verify-infra, `scripts/ioainet-sync-portal-html.sh`, журнал `var/ops-journal.log`, коммит+push (deploy-ключ `/root/ioainet_deploy_key`).

## Ограничения
- Терминал — только break-glass; изменения стеков — Portainer API (скрипты); для bootstrap Portainer (`/opt/stacks/portainer`) — скрипт с бэкапом и авто-откатом.
- NPM Advanced config — только admin; `3306`/админ-порты не публиковать; секреты не печатать; промты сессий ≤ 40 строк; портал — витрина.

## Долги (владелец + агент; `docs/ioainet-plan-tree.md` §9)
- [ ] `core.ioainet.io` — доп. NPM Access List (Basic Auth) позже; сейчас ACL + Authelia 2FA.
- [ ] Почтовый нотификатор Authelia (SMTP) — на будущее; пока файл + выдача кодов агентом.
- [ ] untracked `docs/snapshots/ioainet-inventory-2026-12-19.md` — решить: закоммитить или удалить.
- [ ] **restic: полный переход на своё OAuth-приложение «backups»** — ClientID/secret уже сохранены (600) и прописаны в rclone; нужен токен с refresh-токеном через OAuth-поток (rclone authorize/браузер); владелец: «это можно сделать позже» (20.12.2026); текущий токен от MCP-приложения проверяется перед каждым бэкапом.
- [ ] **Яндекс Диск: перенос рабочего restic-репозитория `ioainet-backups/restic` в `stratum-restic/ioainet_io`** — подпапка создана и пуста; ждёт решения владельца.
