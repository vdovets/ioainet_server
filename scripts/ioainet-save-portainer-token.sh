#!/usr/bin/env bash
# Принимает API-токен Portainer без эха и сохраняет в secrets/portainer_api_token (600).
# Запуск на хосте DSH: bash scripts/ioainet-save-portainer-token.sh
# Токен не печатается и не попадает в историю shell (ввод скрыт, не аргумент).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/secrets/portainer_api_token}"
mkdir -p "$(dirname "$OUT")"
chmod 700 "$(dirname "$OUT")" 2>/dev/null || true

printf 'Вставь API-токен Portainer (ввод скрыт): ' >&2
IFS= read -rs TOKEN
printf '\n' >&2
TOKEN="$(printf '%s' "$TOKEN" | tr -d '\r\n')"
if [ -z "$TOKEN" ]; then
  echo "Пустой токен — отменено." >&2
  exit 1
fi

umask 077
printf '%s' "$TOKEN" > "$OUT"
chmod 600 "$OUT"
unset TOKEN
echo "Сохранено: $OUT (600). Токен не печатаю."
