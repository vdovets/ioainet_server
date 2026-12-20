# ioainet: restic-бэкапы и восстановление (шаг 3.3)

Статус: работает с 20.12.2026 (~04:22 MSK). Скрипты: `scripts/ioainet-backup-restic.sh` (на сервере `/usr/local/sbin/ioainet-backup-restic.sh`), `scripts/ioainet-restic-restore-drill.sh` (`/usr/local/sbin/ioainet-restic-restore-drill.sh`), установка/настройка — `scripts/ioainet-restic-setup.sh`.

## Репозитории и секреты
- Локальный: `/opt/backups/restic` (700).
- Offsite: `rclone:yd:ioainet-backups/restic` — Яндекс Диск, папка `ioainet-backups` (свои папки `stratum-backups`/`stratum-restic` не тронуты, кроме созданной по просьбе владельца пустой подпапки `stratum-restic/ioainet_io`); rclone remote `yd` в `/etc/ioainet/rclone.conf` (600).
- Своё OAuth-приложение владельца («backups», полный доступ Диска): ClientID + Client secret сохранены скрытым вводом `bash scripts/ioainet-restic-owner-secrets.sh oauth-app` → `/root/yandex-client-id`, `/root/yandex-client-secret` (600); `scripts/ioainet-restic-setup.sh` включает их в `/etc/ioainet/rclone.conf` как `client_id`/`client_secret` (600). Текущий токен `/root/yandex-token` пока от MCP-приложения (access_token + placeholder refresh + expiry 2099); для полного перехода на своё приложение нужен токен, полученный через его OAuth-поток (rclone authorize/браузер) с refresh-токеном. Секреты в чат/логи/git не попадают.
- Пароль restic: `/root/.restic-pass` (600), дубликат — офлайн у владельца (менеджер паролей). Без пароля бэкапы не восстановить.
- OAuth-токен Яндекс Диска: `/root/yandex-token` (600); получен владельцем по ссылке со страницы https://yandex.ru/dev/yandex-360/mcp/ru/disk (client_id `da1cbaa895264f08a7f883ba39427032`, приложение «Внешний ИИ-агент для Диска»). В rclone передаётся как JSON `access_token` + `token_type: OAuth` + заглушка `refresh_token: unused` + `expiry: 2099-01-01` — rclone сам токен не обновляет.
- Отзыв доступа: https://id.yandex.ru/personal/data-access → «Внешний ИИ-агент для Диска» → «Отозвать доступы». Своё именованное OAuth-приложение (свои права/имя, отзыв там же): https://oauth.yandex.ru/client/new. При истечении/отзыве токена бэкап остановится на шаге `token-check` (HTTP 401/403) с записью в лог; перевыпустить: `bash scripts/ioainet-restic-owner-secrets.sh` (или `webdav`-режим), затем `bash scripts/ioainet-restic-setup.sh`.

## Расписание (systemd, Europe/Moscow)
- `ioainet-restic-backup.timer` → `ioainet-restic-backup.service`: ежедневно 03:30 (`Persistent=true`).
- `ioainet-restic-restore-drill.timer` → `ioainet-restic-restore-drill.service`: 1-го числа 04:30.

## Что попадает в бэкап
Staging `/var/backups/ioainet-restic-stage/current` (удаляется после запуска): `opt-stacks.tar.gz` (compose/конфиги/portal html/snippets/auth secrets и users, БЕЗ живой SQLite), `auth-db.sqlite3` (SQLite online-backup), `npm-database.sqlite3` (online-backup), `npm-data-files.tar.gz` (keys.json и данные NPM без БД), `npm-letsencrypt.tar.gz`, `portainer-data.tar.gz` (BoltDB: Portainer на время копии тома коротко останавливается и запускается обратно), `etc-ioainet.tar.gz` (если есть), `srv-ioainet-volume.tar.gz` (если есть `/srv/ioainet/volume`), `MANIFEST.sha256`. После локального снимка выполняется `restic copy` на Яндекс Диск, `restic check` обоих репозиториев, retention `--keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune` на обоих. 3-2-1: живая система + локальный репозиторий + offsite Яндекс Диск.

## RPO / RTO и проверка
- **RPO:** ≤ 24 ч при ежедневном таймере; ручной запуск — в любой момент (`systemctl start ioainet-restic-backup.service`).
- **RTO:** наблюдённый restore-drill из offsite (20.12.2026, объём ~0.6 МБ): **25 с**; целевой ≤ 30 мин; ежемесячный restore-drill проверяет восстановление в отдельную папку `/opt/backups/restore-drill/<TS>` (удаляется после проверки).
- Проверяется в drill: `MANIFEST.sha256`; `pragma integrity_check=ok` для SQLite Authelia и NPM; наличие `portainer.db`, `portal/html/index.html`, `auth/configuration.yml`, `npm-letsencrypt/live/`.

## Статусы и ошибки
- `/var/lib/ioainet/backup-status.json` (последний запуск: `status`, `rc`, `step`, `snapshot`), `/var/lib/ioainet/restore-drill-status.json`.
- Лог `/var/log/ioainet-restic.log` и journald (`journalctl -t ioainet-restic`).
- Внешний алерт (Kuma/Telegram/почта) пока не подключён — на этапе наблюдения/бота; сейчас сбой виден в systemd, статусе и журнале.

## Ручное восстановление (пример)
```bash
export RESTIC_PASSWORD_FILE=/root/.restic-pass RCLONE_CONFIG=/etc/ioainet/rclone.conf
restic -r rclone:yd:ioainet-backups/restic snapshots
restic -r rclone:yd:ioainet-backups/restic restore latest --target /opt/backups/restore-drill/manual
# внутри: var/backups/ioainet-restic-stage/current/{auth-db.sqlite3,npm-database.sqlite3,*.tar.gz,MANIFEST.sha256}
```
