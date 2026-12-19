#!/usr/bin/env bash
# Владелец задаёт СВОЮ учётную запись Authelia (логин, email, пароль) — ввод скрыт, агент пароль не знает.
# Пароль хешируется argon2id (параметры как в infra/auth/configuration.yml) на этой машине;
# users_database.yml (600) пишется на сервер, затем контейнер authelia перезапускается через Portainer API.
# Запуск: bash scripts/ioainet-auth-user.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$TOKEN_FILE" ]] || { echo "нет токена Portainer: $TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"
umask 077

read -r -p "Логин Authelia (латиница/цифры/_/-, с буквы): " USERNAME
[[ "$USERNAME" =~ ^[a-z][a-z0-9_-]{1,31}$ ]] || { echo "некорректный логин" >&2; exit 1; }
read -r -p "Email владельца: " EMAIL
[[ "$EMAIL" =~ ^[^[:space:]]+@[^[:space:]]+\.[^[:space:]]+$ ]] || { echo "некорректный email" >&2; exit 1; }
read -r -p "Отображаемое имя: " DISPLAYNAME
[ -n "$DISPLAYNAME" ] || DISPLAYNAME="$USERNAME"
printf 'Пароль Authelia (ввод скрыт): ' >&2; IFS= read -rs PW1; printf '\n' >&2
printf 'Повторите пароль: ' >&2; IFS= read -rs PW2; printf '\n' >&2
[ "$PW1" = "$PW2" ] || { echo "Пароли не совпадают" >&2; exit 1; }
[ "${#PW1}" -ge 12 ] || { echo "Пароль короче 12 символов — не принимаю" >&2; exit 1; }
unset PW2

HASH="$(PW="$PW1" node -e '
const c = require("crypto");
const b64 = (b) => b.toString("base64").replace(/=+$/, "");
const salt = c.randomBytes(16);
const tag = c.argon2Sync("argon2id", { message: Buffer.from(process.env.PW, "utf8"), nonce: salt, parallelism: 4, tagLength: 32, memory: 65536, passes: 3 });
process.stdout.write("$argon2id$v=19$m=65536,t=3,p=4$" + b64(salt) + "$" + b64(tag));
')"
unset PW1
YAML="$(U="$USERNAME" E="$EMAIL" D="$DISPLAYNAME" H="$HASH" node -e '
const q = (s) => JSON.stringify(s);
process.stdout.write("users:\n  " + process.env.U + ":\n    disabled: false\n    displayname: " + q(process.env.D) + "\n    password: " + q(process.env.H) + "\n    email: " + q(process.env.E) + "\n    groups: []\n");
')"
unset HASH

printf '%s' "$YAML" | ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/auth/users_database.yml.new && chmod 600 /opt/stacks/auth/users_database.yml.new'" || { echo "не удалось записать users_database.yml.new" >&2; exit 1; }
ssh_run "$SUDO sh -c 'if [ -s /opt/stacks/auth/users_database.yml ]; then cp -a /opt/stacks/auth/users_database.yml /opt/stacks/auth/users_database.yml.bak-$(date -u +%Y%m%dT%H%M%SZ); fi; chmod 600 /opt/stacks/auth/users_database.yml.bak-* 2>/dev/null || true; mv /opt/stacks/auth/users_database.yml.new /opt/stacks/auth/users_database.yml && chmod 600 /opt/stacks/auth/users_database.yml'" || { echo "не удалось заменить users_database.yml" >&2; exit 1; }
unset YAML

# Перезапуск authelia через Portainer API и ожидание healthy (healthcheck раз в 30 с).
api() { # api <method> <path> -> API_CODE, API_BODY
  local method="$1" path="$2" out=""
  out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api GET /endpoints
[ "$API_CODE" = "200" ] || { echo "Portainer /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name==="local");if(!e){console.error("endpoint not found");process.exit(1)}process.stdout.write(String(e.Id))})')"
api GET "/endpoints/$EP_ID/docker/containers/authelia/json"
if [ "$API_CODE" = "404" ]; then
  mkdir -p "$ROOT/var"; printf '%s auth-user: users_database.yml записан (600); контейнер authelia ещё не развёрнут — restart не требуется\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/var/ops-journal.log" || true
  echo "Готово: пользователь записан в users_database.yml; контейнер authelia ещё не развёрнут — стек развернёт агент."
  exit 0
fi
api POST "/endpoints/$EP_ID/docker/containers/authelia/restart"
case "$API_CODE" in 204|200) echo "authelia перезапущен";; *) echo "restart authelia: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 200)" >&2; exit 1;; esac

ok=0
for i in $(seq 1 40); do
  api GET "/endpoints/$EP_ID/docker/containers/authelia/json"
  if [ "$API_CODE" = "200" ]; then
    st="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const h=d.State&&d.State.Health;console.log((d.State&&d.State.Running?"running":"stopped")+"/"+(h?h.Status:"none"))})')"
    echo "attempt $i: $st"
    if [ "$st" = "running/healthy" ]; then ok=1; break; fi
  else
    echo "attempt $i: container api HTTP ${API_CODE:-нет}"
  fi
  sleep 3
done
[ "$ok" = "1" ] || { echo "authelia не стал healthy за 120 с — проверьте логи в Portainer" >&2; exit 1; }

mkdir -p "$ROOT/var"; printf '%s auth-user: учётная запись владельца записана в users_database.yml (600), authelia перезапущен и healthy\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/var/ops-journal.log" || true
echo "Готово. Владелец: откройте через тоннель https://auth.ioainet.io, войдите под «$USERNAME» и зарегистрируйте TOTP (аутентификатор)."
