# Сессия 2027-01-01-authelia-session — 2FA/разлогин DSH каждые 5 минут

## Причина (подтверждена)
- Authelia 4.39.28, `infra/auth/configuration.yml`: `session.inactivity: 5m`, `expiration: 1h`.
- Лог Authelia 01.01.2027 17:31 и 17:48 MSK: `Session for user not marked as remembered has
  exceeded configured session inactivity` → 401/редирект на `auth.ioainet.io`, затем повторный 2FA
  (пользователь не отмечал «Remember me»).
- Это не DSH и не тоннель: DSH получает 401 от forward-auth Authelia после 5 минут без запросов.

## Что сделано
- `infra/auth/configuration.yml`: `inactivity: 1h`, `expiration: 12h`, `remember_me: 1M` (без изменений).
  2FA остаётся обязательной; активная сессия продлевается запросами, после 1 ч простоя — вход заново.
- Новый host-local скрипт `scripts/ioainet-authelia-apply-config-host.sh`: бэкап конфига →
  in-place запись (inode bind-mount) → `validate-config` → restart `authelia` → healthy/health →
  проверки `dsh`/`core` 302 → auth, `auth` 200; при провале — автооткат.
- Применено на сервере в 17:52 MSK: validate OK, authelia healthy, dsh/core 302 → auth, auth 200.
- Бэкап: `/opt/backups/authelia-config-20270101T145247Z` (600).
- Второе мнение Perplexity MCP недоступно (gateway transport failure); сверено с официальной
  документацией Authelia (Context7): remember me отключает inactivity-таймаут и даёт `remember_me`.

## Проверка
- В контейнере: `inactivity: '1h'`, `expiration: '12h'`, `remember_me: '1M'`; `/api/health` OK.
- Маршруты через NPM с 127.0.0.1: dsh/core 302 → `auth.ioainet.io`, auth 200.
- Владельцу: обновить страницу DSH/войти один раз (2FA); далее в течение рабочего дня без
  повторного 2FA, при простое >1 ч — снова 2FA. При желании — галочка «Remember me» (1 месяц).

## Откат
- `sudo cp /opt/backups/authelia-config-20270101T145247Z/configuration.yml /opt/stacks/auth/configuration.yml`
  (in-place) и `sudo docker restart authelia`; либо вернуть коммит конфига и применить скриптом.
