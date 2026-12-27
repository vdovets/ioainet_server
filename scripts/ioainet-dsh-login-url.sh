#!/usr/bin/env bash
# Показать launch-ссылку DSH ioinet (её нужно вставить в поле «Enter a login token or link»).
# Ссылка содержит процессный токен — не публиковать, не логировать, не коммитить.
# Запуск на сервере ioinet из рабочего пространства:
#   bash scripts/ioainet-dsh-login-url.sh
set -euo pipefail
SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo -n"
URL="$($SUDO docker logs dsh 2>&1 | grep -o 'https://dsh\.ioainet\.io/?token=[^[:space:]]*' | tail -1 || true)"
[ -n "$URL" ] || { echo "launch-ссылка не найдена в логах dsh (контейнер перезапускался?)" >&2; exit 1; }
printf '%s\n' "$URL"
