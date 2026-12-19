#!/usr/bin/env bash
# Проверка API-токена Portainer владельца без вывода самого токена.
# Токен читается из secrets/portainer_api_token (600) и передаётся curl на сервере через stdin (-H @-).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TOKEN_FILE="${TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }

[[ -s "$TOKEN_FILE" ]] || { echo "нет файла токена: $TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$TOKEN_FILE")"

api_get() { # api_get <path>
  printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 20 -H @- -w '\n%{http_code}' 'https://127.0.0.1:9443/api$1'"
}

out="$(api_get /users/me)"
code="$(printf '%s' "$out" | tail -n1)"
body="$(printf '%s\n' "$out" | sed '$d')"
if [ "$code" != "200" ]; then
  echo "Portainer token check: HTTP $code" >&2
  echo "$body" | head -c 300 >&2; echo >&2
  exit 1
fi
node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s); console.log(JSON.stringify({Id:d.Id,Username:d.Username,Role:d.Role}));})' <<<"$body"
echo "Portainer token OK (HTTP 200)"

out="$(api_get /endpoints)"
code="$(printf '%s' "$out" | tail -n1)"
body="$(printf '%s\n' "$out" | sed '$d')"
if [ "$code" != "200" ]; then
  echo "Portainer endpoints: HTTP $code" >&2
  exit 1
fi
node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s); for (const e of l) console.log(JSON.stringify({Id:e.Id,Name:e.Name,Type:e.Type,Status:e.Status,URL:e.URL}));})' <<<"$body"
