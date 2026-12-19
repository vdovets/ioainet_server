#!/usr/bin/env bash
# Первичная установка нашего SSH-ключа на root сервера ioainet (212.108.82.12)
# по паролю root из файла secrets/root_password (600). sshpass/expect не нужны:
# SSH-аутентификация — через SSH_ASKPASS (OpenSSH >= 8.4); если сервер Hostkey
# принудительно требует смену пароля root при первом входе (PTY-диалог passwd),
# его ведёт небольшой node-помощник: ждёт «New password:»/«Retype new password:»
# и отвечает новым сгенерированным паролем (сохраняется в secrets/root_password).
# Запуск:  bash scripts/ioainet-root-key-install.sh
# Переменные: SSH_HOST (212.108.82.12), SSH_PORT (22), SSH_KEY (/root/ioainet_server_key),
#   ROOT_PASSWORD_FILE (secrets/root_password), KNOWN_HOSTS (var/known_hosts в репозитории).
# Пароль не печатается; sshd_config скрипт не меняет.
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
NEWPW_FILE="$TMPD/newpw"
: > "$NEWPW_FILE"; chmod 600 "$NEWPW_FILE"

ASKPASS="$TMPD/askpass.sh"
cat > "$ASKPASS" <<'EOF'
#!/bin/sh
cat "$IOAINET_ROOT_PW_FILE"
EOF
chmod 700 "$ASKPASS"

# node-помощник для принудительной смены пароля через PTY (ssh -tt).
cat > "$TMPD/pwchange.js" <<'EOF'
const { spawn } = require("child_process");
const [cmd, ...args] = process.argv.slice(2);
const newPw = process.env.IOAINET_NEW_PW || "";
const oldPw = process.env.IOAINET_OLD_PW || "";
const child = spawn(cmd, args, { env: process.env, stdio: ["pipe", "pipe", "pipe"] });
let out = "", sentOld = false, sentNew = false, sentRetype = false;
const send = (s) => { try { child.stdin.write(s + "\n"); } catch {} };
const timer = setTimeout(() => { try { child.kill("SIGTERM"); } catch {} }, 35000);
function onData(chunk) {
  const s = chunk.toString();
  out += s;
  process.stdout.write(s);
  if (!sentOld && /Current password:/i.test(out)) { sentOld = true; send(oldPw); }
  if (!sentRetype && /Retype new password:/i.test(out)) { sentRetype = true; send(newPw); }
  else if (!sentNew && /New password:/i.test(out)) { sentNew = true; send(newPw); }
}
child.stdout.on("data", onData);
child.stderr.on("data", onData);
child.on("close", (code) => { clearTimeout(timer); process.exit(code || 0); });
EOF

genpw() { node -e 'process.stdout.write(require("crypto").randomBytes(16).toString("hex"))'; }
scrub() {
  local s="$1"
  s="${s//$OLD_PW/<hidden>}"
  [ -n "${NEW_PW:-}" ] && s="${s//$NEW_PW/<hidden>}"
  printf '%s' "$s"
}
OLD_PW="$(tr -d '\r' < "$PASSWORD_FILE")"
OLD_PW="${OLD_PW%$'\n'}"
NEW_PW=""

REMOTE_CMD="set -e
mkdir -p /root/.ssh
chmod 700 /root /root/.ssh
touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys
KEY='$PUBKEY'
grep -qxF \"\$KEY\" /root/.ssh/authorized_keys || echo \"\$KEY\" >> /root/.ssh/authorized_keys
echo KEY_INSTALLED
uname -n"

SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY"
  -o PreferredAuthentications=password -o PubkeyAuthentication=no
  -o NumberOfPasswordPrompts=1 -o ConnectTimeout=10
  -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=accept-new)

# ssh_pw <tty|-tt> <remote_cmd> — вход по паролю из ASKPASS_PW_FILE (по умолчанию PASSWORD_FILE).
ssh_pw() {
  local tty="$1"; shift
  local cmd="$1"; local targs=()
  [ "$tty" = "-tt" ] && targs+=(-tt)
  local pwf="${ASKPASS_PW_FILE:-$PASSWORD_FILE}"
  timeout 35 setsid -w env IOAINET_ROOT_PW_FILE="$pwf" SSH_ASKPASS="$ASKPASS" \
    SSH_ASKPASS_REQUIRE=force DISPLAY=:0 \
    ssh "${targs[@]}" "${SSH_OPTS[@]}" -o BatchMode=no root@"$SSH_HOST" "$cmd"
}

echo "[1/3] Вход root@$SSH_HOST:$SSH_PORT по паролю из secrets (пароль не выводится)…"
set +e
OUT="$(ssh_pw - "$REMOTE_CMD" < /dev/null 2>&1)"
RC=$?
set -e
if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'KEY_INSTALLED'; then
  echo "Ключ добавлен в /root/.ssh/authorized_keys."
else
  if printf '%s' "$OUT" | grep -qiE 'password has expired|change your password|Password change required|you are required to change|password change'; then
    echo "[2/3] Сервер требует смену пароля root при первом входе — меняем на новый (сохраним в secrets/root_password)…"
    NEW_PW="$(genpw)"
    umask 077; printf '%s' "$NEW_PW" > "$NEWPW_FILE"; chmod 600 "$NEWPW_FILE"
    OUT="$(IOAINET_NEW_PW="$NEW_PW" IOAINET_OLD_PW="$OLD_PW" IOAINET_ROOT_PW_FILE="$PASSWORD_FILE" \
      SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 \
      timeout 45 node "$TMPD/pwchange.js" ssh -tt "${SSH_OPTS[@]}" -o BatchMode=no \
      root@"$SSH_HOST" "$REMOTE_CMD" < /dev/null 2>&1)" || true

    # Проверяем, что пароль действительно сменился: вход с новым паролем.
    set +e
    NEW_OK="$(ASKPASS_PW_FILE="$NEWPW_FILE" ssh_pw - 'echo NEWPW_OK' < /dev/null 2>&1)"
    RCN=$?
    set -e
    if [ "$RCN" -eq 0 ] && printf '%s' "$NEW_OK" | grep -q 'NEWPW_OK'; then
      umask 077; printf '%s' "$NEW_PW" > "$PASSWORD_FILE"; chmod 600 "$PASSWORD_FILE"
      OLD_PW="$NEW_PW"
      echo "Пароль root обновлён (новый — в secrets/root_password)."
      set +e
      OUT="$(ssh_pw - "$REMOTE_CMD" < /dev/null 2>&1)"
      RC=$?
      set -e
      if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'KEY_INSTALLED'; then
        echo "Ключ добавлен в /root/.ssh/authorized_keys."
      else
        echo "Пароль сменён, но добавить ключ не удалось (код $RC):" >&2
        scrub "$OUT" | tail -8 >&2; echo >&2
        exit 1
      fi
    else
      echo "Не удалось сменить пароль автоматически (вход с новым паролем не прошёл, код $RCN)." >&2
      scrub "$OUT" | tail -10 >&2; echo >&2
      echo "Зайдите в консоль Hostkey под root, смените пароль вручную, положите новый в secrets/root_password и повторите скрипт." >&2
      exit 1
    fi
  else
    echo "Не удалось войти по паролю или добавить ключ (код $RC)." >&2
    scrub "$OUT" | tail -8 >&2; echo >&2
    echo "Проверьте: 1) пароль в secrets/root_password актуален; 2) sshd слушает :$SSH_PORT и разрешает PasswordAuthentication." >&2
    exit 1
  fi
fi

echo "[3/3] Проверка входа по ключу root@$SSH_HOST:$SSH_PORT…"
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
