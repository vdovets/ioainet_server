# Сессия 2026-12-20-ioainet-stack-rules-6 — Authelia (SSO 2FA) и NPM forward-auth

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-6.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md` и продолжай».

## Состояние на входе (20.12.2026 ~03:05 MSK)
- Authelia 4.39.28 (pinned digest) развёрнута: стек `auth` id=4, `authelia` healthy; конфиг/`users_database.yml` ro, секреты 600 в `/opt/stacks/auth/secrets`; `validate-config` OK; пользователь создан владельцем (`scripts/ioainet-auth-user.sh`, скрытый ввод).
- NPM: стек `nginx` id=1 с томом `/snippets:ro` (forward-auth-сниппеты + зеркало ACL tunnel-only) и сетью `portainer_default` (npm → portainer:9443); LE-cert `auth.ioainet.io` id=3; proxy host `auth.ioainet.io` id=3 (ACL «Tunnel only»); proxy host `core.ioainet.io` id=1 — владелец вставил Advanced-конфиг (forward-auth Authelia) в NPM UI; LE-cert `infra.ioainet.io` id=4 и proxy host `infra.ioainet.io` id=4 → https://portainer:9443 (WebSockets, ACL) — Advanced-конфиг `infra/nginx/advanced/infra.conf` применён агентом 20.12.2026 03:15 MSK по прямому разрешению владельца («полные права в сессии»): временно выдана роль admin агентской учётке в БД NPM (бэкап `/opt/backups/npm-tempadmin-20261220T001320Z`), роль возвращена `[]` (GET /api/users → 403).
- Проверено `ioainet-verify-core.sh`: снаружи core/auth HTTPS 403 / HTTP 301; через тоннель: auth 200 (Authelia), core 302 → `auth.ioainet.io`; TLS валиден; ACL-зеркало совпадает со сниппетом; внешний скан — только 2222/80/443.
- Владелец зарегистрировал TOTP и вошёл (20.12.2026 03:35 MSK): `core` через тоннель 200 (портал, NPM access log `200 200`), `infra` Portainer API 200 — тест 2FA пройден. Уведомления Authelia пишутся в файл `/opt/stacks/auth/data/notification.txt` (SMTP-нотификатор не настроен) — одноразовый код подтверждения личности из него выдаёт агент.
- NPM Advanced config доступен только роли admin (агент `roles=[]` → 403); владелец применяет Advanced сам в UI или `scripts/ioainet-npm-owner-apply-advanced.sh` (скрытый ввод пароля/2FA).
- NPM агент-сессия: `secrets/npm_session_token` (срок `2026-12-20T23:06:25Z`; истекла — `bash scripts/ioainet-npm-agent-login.sh`); Portainer токен `secrets/portainer_api_token`.
- Бэкапы: `/opt/backups/auth-deploy-20261219T234519Z/`, `/opt/backups/npm-20261219T234809Z/`; коммиты до `e52614d` (+ фикс verify-core).

## Главное правило
Полный контроль владельца: агент НЕ создаёт администраторов/пользователей SSO, НЕ выбирает пароли/почту, НЕ трогает 2FA владельца. Секреты — только файлы 600, не в чат/не в git/не в логи.

## Следующие шаги
1. [сделано 20.12.2026 03:35 MSK] Владелец зарегистрировал TOTP (код подтверждения — из `/opt/stacks/auth/data/notification.txt`) и вошёл: портал `core` и Portainer `infra` доступны через тоннель после 2FA.
2. Portainer за NPM `infra.ioainet.io` — готово (`verify-infra` OK: снаружи 403, через тоннель 302 → auth.ioainet.io; Authelia правило two_factor для infra). Дальше: DSH `dsh.ioainet.io` и админки (п. 3.1.2).
3. 3.1.3: бэкап/restore Authelia SQLite + storage key (скрипт + restore-drill).
4. 3.2 socket-proxy + autoheal через ограниченный proxy; 3.3 restic-бэкапы NPM/Portainer/portal/Authelia.

## Ограничения
- Сеть/порты/секреты/изменение core — T3: подтверждение владельца, бэкап → проверка → откат.
- Терминал — только break-glass; изменения стеков — Portainer API (скрипты), не консоль.
- Секреты не печатать; токены только в `secrets/` (600); журнал `var/ops-journal.log`.

## Долги (владелец + агент; см. `docs/ioainet-plan-tree.md` §9)
- [ ] `core.ioainet.io` — дополнительно закрыть NPM Access List (логин/пароль) позже; текущая защита — ACL «Tunnel only» + Authelia 2FA.
- [ ] NPM Advanced config — только admin: для новых хостов владелец вставляет блок в UI или даёт прямое разрешение на временное повышение роли агентской учётки в БД NPM (бэкап → возврат роли, как 20.12.2026: `/opt/backups/npm-tempadmin-20261220T001320Z`).
- [ ] Учётные записи SSO/2FA — создаёт владелец; агент не создаёт пользователей/пароли.
