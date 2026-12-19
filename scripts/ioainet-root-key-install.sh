#!/usr/bin/env bash
# Первичная установка нашего SSH-ключа на root сервера ioainet (212.108.82.12)
# по паролю root из файла secrets/root_password (600). sshpass не нужен:
# используется SSH_ASKPASS (OpenSSH >= 8.4) + setsid.
# Запуск:  bash scripts/ioainet-root-key-install.sh
# Переменные: SSH_HOST (212.108.82.12), SSH_PORT (22), SSH_KEY (/root/ioainet_server_key),
#   ROOT_PASSWORD_FILE (secrets/root_password), KNOWN_HOSTS (var/known_hosts в репозитории —
#   чтобы не зависеть от прав на ~/.ssh/known_hosts).
# Скрипт НЕ меняет sshd_config и НЕ печатает пароль; после добавления ключа проверяет
# вход по ключу (root@22). Дальше hardening делает scripts/ioainet-hardening.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-22}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
PUBKEY_FILE=${PUBKEY_FILE:-${SSH_KEY}.pub}
PASSWORD_FILE=${ROOT_PASSWORD_FILE:-$ROOT/secrets/root_password}
KNOWN_HOSTS=${KNOWN_HOSTS:-$ROOT/var/known_hosts}

[[ -r "$SSH_KEY" ]] || { echo "нет приватного ключа: $SSH_KEY" >&2; exit 1; }
[[ -r "$PUBKEY_FILE" ]] || { echo "нет публичного ключа: $PUBKEY_FILE" >&2; exit 1; }
[[ -r "$PASSWORD_FILE" ]] || { echo "нет файла пароля root: $PASSWORD_FILE (положить пароль в secrets/root_password, chmod 600)" >&2; exit 1; }
[[ -s "$PASSWORD_FILE" ]] || { echo "файл пароля пуст: $PASSWORD_FILE" >&2; exit 1; }
chmod 600 "$PASSWORD_FILE" 2>/dev/null || true

PUBKEY="$(tr -d '\n\r' < "$PUBKEY_FILE")"
mkdir -p "$(dirname "$KNOWN_HOSTS")"
touch "$KNOWN_HOSTS"
chmod 600 "$KNOWN_HOSTS" 2>/dev/null || true

TMPD="$(mktemp -d)"
chmod 700 "$TMPD"
trap 'rm -rf "$TMPD"' EXIT

# askpass-помощник: ssh вызывает его вместо запроса пароля в терминале.
ASKPASS="$TMPD/askpass.sh"
cat > "$ASKPASS" <<'EOF'
#!/bin/sh
cat "$IOAINET_ROOT_PW_FILE"
EOF
chmod 700 "$ASKPASS"

# Удалённая команда: идемпотентно добавляет ключ в authorized_keys (без правки sshd_config,
# чтобы не потерять парольный доступ, пока ключ не проверен).
REMOTE_CMD="set -e
mkdir -p /root/.ssh
chmod 700 /root /root/.ssh
touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys
KEY='$PUBKEY'
grep -qxF \"\$KEY\" /root/.ssh/authorized_keys || echo \"\$KEY\" >> /root/.ssh/authorized_keys
echo KEY_INSTALLED
uname -n"

echo "[1/2] Вход root@$SSH_HOST:$SSH_PORT по паролю из secrets (пароль не выводится)…"
set +e
OUT="$(setsid -w env IOAINET_ROOT_PW_FILE="$PASSWORD_FILE" SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 \
  ssh -p "$SSH_PORT" -i "$SSH_KEY" \
      -o PreferredAuthentications=password -o PubkeyAuthentication=no \
      -o NumberOfPasswordPrompts=1 -o ConnectTimeout=10 -o BatchMode=no \
      -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=accept-new \
      root@"$SSH_HOST" "$REMOTE_CMD" < /dev/null 2>&1)"
RC=$?
set -e
if [ "$RC" -ne 0 ] || ! printf '%s' "$OUT" | grep -q 'KEY_INSTALLED'; then
  echo "Не удалось войти по паролю или добавить ключ (код $RC)." >&2
  # Вывод ssh без секретов (пароль в нём не печатается).
  printf '%s\n' "$OUT" | tail -8 >&2
  echo "Проверьте: 1) пароль в secrets/root_password актуален (не требует смены при первом входе);" >&2
  echo "           2) sshd на сервере слушает :$SSH_PORT и разрешает PasswordAuthentication;" >&2
  echo "           3) при необходимости выполните команды добавления ключа вручную в консоли Hostkey." >&2
  exit 1
fi
echo "Ключ добавлен в /root/.ssh/authorized_keys."

echo "[2/2] Проверка входа по ключу root@$SSH_HOST:$SSH_PORT…"
set +e
OUT2="$(ssh -p "$SSH_PORT" -i "$SSH_KEY" \
  -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=accept-new \
  -o BatchMode=yes -o ConnectTimeout=10 \
  root@"$SSH_HOST" 'echo KEY_LOGIN_OK; hostname; head -2 /etc/os-release' 2>&1)"
RC2=$?
set -e
if [ "$RC2" -ne 0 ] || ! printf '%s' "$OUT2" | grep -q 'KEY_LOGIN_OK'; then
  echo "Ключ добавлен, но вход по ключу не сработал (код $RC2):" >&2
  printf '%s\n' "$OUT2" | tail -6 >&2
  exit 1
fi
printf '%s\n' "$OUT2"
echo "Готово: вход по ключу работает. Следующий шаг: снапшот clean-01 → инвентаризация → hardening."
