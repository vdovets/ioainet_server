# Сессия 2026-12-20-ioainet-stack-rules-6 — Authelia (SSO 2FA) и NPM forward-auth

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-6.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md` и продолжай».

## Состояние на входе (20.12.2026 ~02:15 MSK)
- Portainer 2.45.6 (endpoint local id=3; токен владельца `secrets/portainer_api_token`), стек `nginx` id=1 (NPM 2.17.1), стек `portal` id=2 (nginx 1.27-alpine) — healthy.
- NPM: агентская сессия в `secrets/npm_session_token` (срок `2026-12-20T23:06:25Z`; истекла — `bash scripts/ioainet-npm-agent-login.sh`).
- NPM ACL «Tunnel only» id=1: allow 127.0.0.1/32, 172.16.0.0/12, 212.108.82.12/32; LE cert id=1 для core.ioainet.io (до 2027-03-19); proxy host id=1 core→http://portal:80 (ssl_forced, HTTP/2, ACL).
- Portal: статика в `/opt/stacks/portal/html` (рабочая копия `infra/portal/html`, стек-файл `infra/portal/docker-compose.yml`), развёрнут скриптом `ioainet-deploy-portal-via-portainer.sh`.
- Проверки (`ioainet-verify-core.sh`): снаружи HTTPS 403 / HTTP 301, через тоннель 200 (forward+SOCKS), TLS валиден, внешний скан — только 2222/80/443; IPv6 AAAA у core нет.
- Бэкапы: `/opt/backups/npm-20261219T231150Z/` (database.sqlite VACUUM INTO, тома, снимок конфига), `/opt/backups/portal-<ts>/stacks-before.json`.

## Главное правило
Полный контроль владельца: агент НЕ создаёт администраторов/пользователей SSO, НЕ выбирает пароли/почту, НЕ трогает 2FA владельца. Секреты — только файлы 600, не в чат/не в git/не в логи.

## Следующие шаги (шаг 3.1 Authelia — только после явного «да» владельца)
1. Authelia (версию 4.39.28 проверить в реестре, pinned digest): SQLite `/data/db.sqlite3`, `users_database.yml`, storage encryption key, конфиг ro из git; секреты 600/Env; бэкап → проверка → откат.
2. Владелец сам вводит данные пользователя/пароль и настраивает TOTP (скрипт скрытого ввода); агент учётку не задаёт.
3. NPM forward-auth для core (authz endpoint NPM, trusted proxies, без Custom Locations); проверить: тоннель + 2FA → 200, снаружи 403; вход через тоннель.
4. Бэкап SQLite Authelia + storage key; restore-drill; обновить план/журнал, коммит+push deploy-ключом (`/root/ioainet_deploy_key`).

## Ограничения
- Сеть/порты/секреты/изменение core — T3: подтверждение владельца, бэкап → проверка → откат.
- Терминал — только break-glass; изменения стеков — Portainer API (скрипты), не консоль.
- Секреты не печатать; токены только в `secrets/` (600); chronos-тома пока нет — журнал `var/ops-journal.log`.

## Долги (владелец + агент; записано 20.12.2026 02:17 MSK)
- [ ] `core.ioainet.io` — дополнительно закрыть NPM Access List (логин/пароль, доп. слой) позже; текущая защита — ACL «Tunnel only» (IP-allowlist); делать после/вместе с Authelia, см. `docs/ioainet-plan-tree.md` §9.
