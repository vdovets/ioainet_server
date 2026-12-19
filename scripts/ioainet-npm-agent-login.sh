#!/usr/bin/env bash
# Логин агентской учётной записи NPM через API на loopback сервера.
# Сохраняет сессионный токен и срок в secrets/npm_session_token и secrets/npm_session_token_expires (600).
# 2FA-код (если требуется) вводится скрыто в терминале; не печатается и в аргументы не попадает.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TOKEN_OUT="${TOKEN_OUT:-$ROOT/secrets/npm_session_token}"
EXP_OUT="${EXP_OUT:-$ROOT/secrets/npm_session_token_expires}"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }

[[ -s "$ROOT/secrets/npm_agent_email" && -s "$ROOT/secrets/npm_agent_password" ]] || {
  echo "Нет secrets/npm_agent_email или secrets/npm_agent_password" >&2; exit 1;
}
EMAIL="$(tr -d '\r\n' < "$ROOT/secrets/npm_agent_email")"
PASSWORD="$(tr -d '\r\n' < "$ROOT/secrets/npm_agent_password")"

post_json() { # post_json <path> ; payload via stdin
  local path="$1"
  ssh_run "umask 077; curl -sS -m 30 -X POST 'http://127.0.0.1:81/api$path' -H 'Content-Type: application/json' --data-binary @-"
}

PAYLOAD="$(EMAIL="$EMAIL" PASSWORD="$PASSWORD" node -e 'console.log(JSON.stringify({identity:process.env.EMAIL, secret:process.env.PASSWORD}))')"
unset PASSWORD
RESP="$(printf '%s' "$PAYLOAD" | post_json /tokens)"
unset PAYLOAD

needs2fa="$(printf '%s' "$RESP" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.log("err");process.exit(0)} console.log(d.requires_2fa?"yes":"no")})')"
if [ "$needs2fa" = "yes" ]; then
  CHALLENGE="$(printf '%s' "$RESP" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);process.stdout.write(d.challenge_token||"")})')"
  printf 'Код 2FA NPM (ввод скрыт): ' >&2
  IFS= read -rs CODE
  printf '\n' >&2
  CODE="$(printf '%s' "$CODE" | tr -d ' \r\n')"
  PAYLOAD="$(CHALLENGE="$CHALLENGE" CODE="$CODE" node -e 'console.log(JSON.stringify({challenge_token:process.env.CHALLENGE, code:process.env.CODE}))')"
  unset CHALLENGE CODE
  RESP="$(printf '%s' "$PAYLOAD" | post_json /tokens/2fa)"
  unset PAYLOAD
fi

printf '%s' "$RESP" | node -e '
const fs = require("fs");
let s = "";
process.stdin.on("data", c => s += c).on("end", () => {
  let d;
  try { d = JSON.parse(s); } catch (e) { console.error("NPM login: не JSON"); process.exit(1); }
  if (!d.token) {
    const m = d.error ? (d.error.message || JSON.stringify(d.error)) : (d.message || "token отсутствует");
    console.error("NPM login failed: " + m);
    process.exit(1);
  }
  const tokenFile = process.argv[1], expFile = process.argv[2];
  fs.writeFileSync(tokenFile, d.token, {mode: 0o600});
  fs.writeFileSync(expFile, d.expires || "", {mode: 0o600});
  fs.chmodSync(tokenFile, 0o600);
  fs.chmodSync(expFile, 0o600);
  console.log("NPM login OK; expires=" + (d.expires || ""));
});
' "$TOKEN_OUT" "$EXP_OUT"
