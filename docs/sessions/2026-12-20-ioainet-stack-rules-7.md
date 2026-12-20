# Сессия 2026-12-20-ioainet-stack-rules-7 — Authelia закрыта; далее: бэкап Authelia, socket-proxy, DSH, restic

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-7.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md` и продолжай».

## Состояние на входе (20.12.2026 ~03:40 MSK)
- Сервер 212.108.82.12 (SSH 2222, пользователь `ioainet`, ключ `/root/ioainet_server_key`); Portainer 2.45.6 (endpoint 3, токен `secrets/portainer_api_token`); стеки: `nginx` id=1 (NPM 2.17.1; сеть `portainer_default`; том `/opt/stacks/nginx/snippets:/snippets:ro`), `portal` id=2, `auth` id=4 (Authelia 4.39.28, healthy). Portainer — bootstrap-compose (`/opt/stacks/portainer`), предупреждение «ограниченный контроль» — норма.
- NPM: ACL «Tunnel only» id=1 + зеркало `infra/nginx/snippets/tunnel-only.conf`; LE: core id=1, auth id=3, infra id=4; хосты: core id=1 (Advanced=`core.conf`), auth id=3, infra id=4 (Advanced=`infra.conf`, WebSockets). Агент-сессия `secrets/npm_session_token` (срок `2026-12-20T23:06:25Z`; истекла — `bash scripts/ioainet-npm-agent-login.sh`).
- Authelia: пользователь `stratum_ioainet_io` (создан владельцем), TOTP зарегистрирован 20.12.2026 03:35 MSK; `access_control`: auth bypass, core/infra `two_factor`, default deny; нотификатор — файл `/opt/stacks/auth/data/notification.txt` (SMTP нет) — одноразовые коды подтверждения владельцу выдаёт агент; секреты `/opt/stacks/auth/secrets` (600).
- Проверки OK: `scripts/ioainet-verify-core.sh` (core/auth), `scripts/ioainet-verify-infra.sh` (Portainer через NPM); вход с 2FA: core 200 (портал), infra Portainer API 200; снаружи 403.
- Владелец: тоннель `infra/tunnel/ioainet-tunnel.bat` (+ ключ), ярлык «core» на рабочем столе (`infra/tunnel/core-shortcut.cmd`; Chrome+SOCKS 1080, профиль `C:\ioainet\chrome-core`).
- Бэкапы: `/opt/backups/*` (npm, auth-deploy, infra-portainer, npm-tempadmin); последний коммит `db6c031` в `origin/main`.

## Главное правило
Полный контроль владельца: агент НЕ создаёт пользователей SSO/админов, НЕ выбирает пароли/почту, НЕ трогает 2FA владельца. Секреты — файлы 600, не в чат/не в git/не в логи.
NPM Advanced config — только admin (`assertAdvancedConfigAllowed`): владелец вставляет сам в UI или даёт прямое разрешение на временное повышение роли агентской учётки в БД NPM (бэкап → возврат роли; образец `scripts/ioainet-npm-apply-infra-advanced-tempadmin.sh`).

## Следующие шаги
1. 3.1.3: бэкап/restore Authelia (SQLite + storage key) с restore-drill и проверкой входа после восстановления (скрипт: бэкап → проверка → откат).
2. 3.2: socket-proxy (read-only для Dozzle/Kuma, узкий write для Portainer) + autoheal; заменить прямой `/var/run/docker.sock` у Portainer.
3. 3.3: restic-бэкапы NPM/Portainer/portal/Authelia (3-2-1), `restic check` + пробный restore, RTO/RPO.
4. 4.1: DSH `dsh.ioainet.io` — стек + NPM-хост (ACL) + правило Authelia `two_factor` + Advanced (владелец); затем 4.2 1MCP, 4.3 code-server и Dozzle/Kuma/Beszel.
5. После шагов: verify-core/verify-infra, план/портал (`scripts/ioainet-sync-portal-html.sh`), журнал `var/ops-journal.log`, коммит+push (deploy-ключ `/root/ioainet_deploy_key`).

## Ограничения
- Сеть/порты/секреты/изменение core — T3: подтверждение владельца, бэкап → проверка → откат.
- Терминал — только break-glass; изменения стеков — Portainer API (скрипты), NPM — API; Advanced — владелец.
- Секреты не печатать; токены только в `secrets/` (600); журнал `var/ops-journal.log`; промты сессий ≤40 строк.

## Долги (владелец + агент; `docs/ioainet-plan-tree.md` §9)
- [ ] `core.ioainet.io` — доп. NPM Access List (Basic Auth) позже; сейчас ACL + Authelia 2FA.
- [ ] NPM Advanced config — только admin: на будущее UI-вставка владельцем или разрешённый скрипт с возвратом роли.
- [ ] Почтовый нотификатор Authelia (SMTP) — на будущее; пока файл + выдача кодов агентом.
- [ ] План: 1.2.4 (2FA Hostkey), 1.2.5 (уведомления SSH), 1.3.x (тоннель/bridge) — по плану; untracked `docs/snapshots/ioainet-inventory-2026-12-19.md` — решить: закоммитить или удалить.
