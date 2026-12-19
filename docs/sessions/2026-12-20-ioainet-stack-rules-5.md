# Сессия 2026-12-20-ioainet-stack-rules-5 — NPM 2FA и доступ агента

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-5.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-security-access.md`, `docs/ioainet-plan-tree.md` и продолжай».

## Состояние на входе (20.12.2026 ~02:00 MSK)
- После полного сброса (без бэкапа) пройдена точка 0; hardening, SSH 2222 и тоннель сохранены.
- Portainer 2.45.6 поднят чисто через bootstrap; владелец САМ создал администратора и API-токен.
- Токен владельца: `secrets/portainer_api_token` (600), проверен: `admin`, Role 1; endpoint `local` id=3.
- NPM 2.17.1 развёрнут через Portainer API стеком `nginx` (stack id=1, endpoint 3), healthy; 80/443 наружу, 81 loopback.
- Владелец сам создал администратора NPM и включил 2FA на своей учётке.
- Агентская учётка NPM проверена: в БД `Agent_ioainet_io@stratum.is` (id=2), активна, roles=[], права `manage`: proxy_hosts, redirection_hosts, dead_hosts, streams, access_lists, certificates; auth `password` есть; пароль из `secrets/npm_agent_password` ПОДХОДИТ к bcrypt-хешу (проверено без вывода). Вход всё равно 400: NPM в `internal/token.js` делает `identity.toLowerCase()` и ищет `WHERE email = ?`, а в БД email с заглавной `A` (`Agent_...`) → не находит. Владельцу: сменить email агентской учётки в NPM Users на полностью строчный `agent_ioainet_io@stratum.is`, затем скриптом сохранить строчный email (пароль тот же).
- ACL «Tunnel only», сертификат, хост `core.ioainet.io` и portal после сброса НЕ созданы.
- SSH оставлен на 2222; порт 54122 — обсудить позже (сейчас не менять).

## Главное правило
Полный контроль владельца: агент НЕ создаёт администраторов, НЕ выбирает почту/пароли, НЕ трогает 2FA владельца.
Агент работает только через API/Portainer со своей отдельной учёткой/токеном; секреты не в чат/не в git/не в логи.
Если просьба или шаг противоречит правилам — остановиться и позвать владельца.

## Доступ к NPM (согласовано с правилами)
- Агентская учётка — отдельная (не владельца); права минимально необходимые; пароль владельца и его 2FA не передаются.
- Логин/пароль агентской учётки владелец вводит скрыто: `bash scripts/ioainet-npm-agent-credentials.sh`
  → `secrets/npm_agent_email`, `secrets/npm_agent_password` (600). В поле email — полный адрес с доменом.
- Вход через API NPM на loopback сервера: POST `/api/tokens` {identity, secret};
  при `requires_2fa: true` — POST `/api/tokens/2fa` {challenge_token, code} → `{token, expires}`.
- Сессионный токен NPM сохранять в `secrets/npm_session_token` (600) + срок; не печатать и не коммитить.
- 2FA-код владельца — только в терминале (скрыто) или TOTP-секрет в 600-файле; в чат не отправлять.
- NPM ограничивает попытки входа (10/мин на IP+учётку, 30/мин на IP) — не перебирать пароли; между попытками пауза.
- Любой override порядка — только явно от владельца, с фиксацией рисков и отката.

## Следующие шаги (только после «да» владельца)
1. Владелец меняет email агентской учётки в NPM Users на `agent_ioainet_io@stratum.is` (полностью строчный) и повторно сохраняет его (пароль тот же) через скрипт.
2. Агент проверяет вход (после паузы >1 мин), при 2FA — challenge + код в терминале; сохраняет токен.
3. NPM ACL «Tunnel only» (127.0.0.1/32, 172.16.0.0/12, 212.108.82.12/32), LE для core.ioainet.io, proxy host core → portal:80.
4. Portal — стеком через Portainer API (не консольно); дождаться healthy.
5. Проверки: снаружи 403, через тоннель 200, TLS валиден, внешний скан — только 2222/80/443.
6. Обновить план/журнал, коммит+push deploy-ключом; секреты не печатать.
