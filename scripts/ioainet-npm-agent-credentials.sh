#!/usr/bin/env bash
# Ввод логина и пароля ОТДЕЛЬНОЙ учётки агента NPM (не владельца) без эха.
# Сохраняет в secrets/npm_agent_email и secrets/npm_agent_password (600); не печатает.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEC="$ROOT/secrets"
mkdir -p "$SEC"; chmod 700 "$SEC" 2>/dev/null || true

printf 'NPM email/логин учётки АГЕНТА (видно): ' >&2
IFS= read -r LOGIN
printf 'Пароль учётки АГЕНТА (ввод скрыт): ' >&2
IFS= read -rs PASSWORD
printf '\n' >&2
LOGIN="$(printf '%s' "$LOGIN" | tr -d '\r\n')"
PASSWORD="$(printf '%s' "$PASSWORD" | tr -d '\r\n')"
if [ -z "$LOGIN" ] || [ -z "$PASSWORD" ]; then
  echo "Пусто — отменено." >&2
  exit 1
fi
umask 077
printf '%s' "$LOGIN" > "$SEC/npm_agent_email"
printf '%s' "$PASSWORD" > "$SEC/npm_agent_password"
chmod 600 "$SEC/npm_agent_email" "$SEC/npm_agent_password"
unset PASSWORD LOGIN
echo "Сохранено: secrets/npm_agent_email, secrets/npm_agent_password (600)."
