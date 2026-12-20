#!/usr/bin/env bash
# 3.2: socket-proxy (UNIX-прокси для Portainer + внутренний TCP-прокси для будущих клиентов Dozzle/Kuma/autoheal)
# и перевод Portainer на проксированный сокет (вместо прямого /var/run/docker.sock).
# Защита: бэкап compose/данных/БД Portainer и списка стеков → деплой стека socket-proxy через Portainer API →
# проверка UNIX-прокси (allow/deny) → пересоздание Portainer через хост-compose (Portainer не может
# пересоздать сам себя через свой API) → healthy + Portainer API (containers/version/info/stacks) + проверка
# mount (нет прямого docker.sock) → при провале авто-откат compose Portainer на прямой сокет и удаление стека.
# Секреты не печатаются: токен Portainer уходит curl на сервере через stdin (-H @-).
# Запуск: bash scripts/ioainet-socket-proxy-deploy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}
SOCK_STACK_NAME=${SOCK_STACK_NAME:-socket-proxy}
PORTAINER_CONTAINER=${PORTAINER_CONTAINER:-portainer}
SOCK_DIR="/var/lib/ioainet/socket-proxy"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/portainer-pre-socketproxy-$TS"
TMPD="$(mktemp -d)"
umask 077

SOCK_STACK_ID=""; EP_ID=""; PORTAINER_UPDATED=0; ROLLED_BACK=0; ROLLBACK_ARMED=0
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s socket-proxy: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true

API_CODE=""; API_BODY=""
api_raw() { # api_raw <method> <path> [payload] → API_CODE, API_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-sp-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api_ok() { case "$API_CODE" in 200|201|204) return 0;; *) return 1;; esac; }

container_health() { ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$1' 2>/dev/null" || echo none; }
wait_healthy() { # wait_healthy <container> [tries]
  local name="$1" tries="${2:-40}" st="none" i
  for i in $(seq 1 "$tries"); do
    st="$(container_health "$name")"
    if [ "$st" = "healthy" ]; then echo "$name: healthy"; return 0; fi
    sleep 2
  done
  echo "$name: $st (не healthy)" >&2
  return 1
}

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат..." >&2
  if [ "$PORTAINER_UPDATED" = "1" ] && [ -s "$TMPD/portainer-compose-before.yml" ]; then
    echo "Откат Portainer на прямой docker.sock (исходный compose из бэкапа $BK)"
    ssh_run "$SUDO sh -c 'cat > /opt/stacks/portainer/docker-compose.yml'" < "$TMPD/portainer-compose-before.yml"
    ssh_run "$SUDO docker compose -f /opt/stacks/portainer/docker-compose.yml up -d"
    wait_healthy "$PORTAINER_CONTAINER" 30
    local ok=0 i
    for i in $(seq 1 25); do
      api_raw GET "/endpoints/$EP_ID/docker/containers/json"
      if [ "$API_CODE" = "200" ]; then ok=1; break; fi
      sleep 2
    done
    if [ "$ok" = "1" ]; then echo "Откат: Portainer снова с прямым сокетом, API 200"; else echo "WARN: откат выполнен, Portainer API не 200" >&2; fi
  fi
  if [ -n "$SOCK_STACK_ID" ]; then
    api_raw DELETE "/stacks/$SOCK_STACK_ID?endpointId=$EP_ID"
    case "$API_CODE" in 200|204) echo "Стек $SOCK_STACK_NAME удалён";; *) echo "WARN: удалить стек $SOCK_STACK_NAME: HTTP ${API_CODE:-нет}" >&2;; esac
  fi
  journal "rollback: portainer_updated=$PORTAINER_UPDATED stack_delete=${API_CODE:-нет}"
  set -e
}

cleanup() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi
  unset TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap cleanup EXIT

[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена: $PT_TOKEN_FILE" >&2; exit 1; }
[[ -s "$ROOT/infra/socket-proxy/docker-compose.yml" ]] || { echo "нет infra/socket-proxy/docker-compose.yml" >&2; exit 1; }
[[ -s "$ROOT/infra/portainer/docker-compose.yml" ]] || { echo "нет infra/portainer/docker-compose.yml" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"

echo "[1/7] Preflight: Portainer healthy, API, endpoint $EP_NAME, стек $SOCK_STACK_NAME ещё не создан"
st="$(container_health "$PORTAINER_CONTAINER")"
[ "$st" = "healthy" ] || { echo "$PORTAINER_CONTAINER: $st — стоп." >&2; exit 1; }
api_raw GET /endpoints
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name===process.argv[1]);if(!e){process.exit(1)}process.stdout.write(String(e.Id))})' "$EP_NAME")"
echo "endpoint $EP_NAME id=$EP_ID"
api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP ${API_CODE:-нет}" >&2; exit 1; }
if printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);process.exit(l.some(x=>x.Name===process.argv[1])?0:1)})' "$SOCK_STACK_NAME"; then
  echo "стек $SOCK_STACK_NAME уже существует — стоп (не перезаписываю)." >&2; exit 3
fi
ssh_run "$SUDO docker inspect '$PORTAINER_CONTAINER' --format '{{range .Mounts}}{{.Source}}|{{.Destination}};{{end}}'" | grep -q '/var/run/docker.sock|' || {
  echo "ОЖИДАНИЕ: Portainer сейчас должен использовать прямой /var/run/docker.sock — не найден, стоп." >&2; exit 1
}

echo "[2/7] Бэкап Portainer (compose, данные тома tar, stacks/endpoints) → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO cat /opt/stacks/portainer/docker-compose.yml" > "$TMPD/portainer-compose-before.yml"
[ -s "$TMPD/portainer-compose-before.yml" ] || { echo "пустой compose Portainer — стоп." >&2; exit 1; }
ssh_run "$SUDO docker inspect '$PORTAINER_CONTAINER'" > "$TMPD/portainer-inspect-before.json"
ssh_run "$SUDO tar -C /var/lib/docker/volumes/portainer_data/_data -czf '$BK/portainer-data.tar.gz' ."
ssh_run "$SUDO tar -tzf '$BK/portainer-data.tar.gz'" | grep -q 'portainer.db' || { echo "в бэкапе нет portainer.db — стоп." >&2; exit 1; }
api_raw GET /stacks
printf '%s' "$API_BODY" > "$TMPD/stacks-before.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stacks-before.json\"'" < "$TMPD/stacks-before.json"
api_raw GET /endpoints
printf '%s' "$API_BODY" > "$TMPD/endpoints-before.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/endpoints-before.json\"'" < "$TMPD/endpoints-before.json"
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true'"
echo "Бэкап готов: $BK"

echo "[3/7] Каталог сокета и деплой стека $SOCK_STACK_NAME через Portainer API"
ssh_run "$SUDO install -d -m 755 /var/lib/ioainet"
ssh_run "$SUDO install -d -o 65534 -g 65534 -m 700 '$SOCK_DIR'"
RCOMPOSE="/tmp/ioainet-sp-compose-$TS-$$.yml"
ssh_run "umask 077; cat > '$RCOMPOSE'" < "$ROOT/infra/socket-proxy/docker-compose.yml"
if ! ssh_run "$SUDO docker compose -f '$RCOMPOSE' config -q"; then
  ssh_run "rm -f '$RCOMPOSE'" || true
  echo "compose socket-proxy не валиден — стоп." >&2; exit 1
fi
ssh_run "rm -f '$RCOMPOSE'" || true
PAYLOAD="$(COMPOSE="$ROOT/infra/socket-proxy/docker-compose.yml" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:process.argv[1],stackFileContent:fs.readFileSync(process.env.COMPOSE,"utf8"),env:[]}))' "$SOCK_STACK_NAME")"
api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PAYLOAD"
api_ok || { echo "POST stack $SOCK_STACK_NAME: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1; }
SOCK_STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(!d.Id){process.exit(1)}process.stdout.write(String(d.Id))})')"
ROLLBACK_ARMED=1
echo "Стек $SOCK_STACK_NAME создан: id=$SOCK_STACK_ID"
wait_healthy socket-proxy 40 || exit 1
wait_healthy socket-proxy-clients 40 || exit 1

echo "[4/7] Проверка UNIX-прокси: allow _ping/version, deny swarm"
PING="$(ssh_run "$SUDO curl -sS -m 10 --unix-socket '$SOCK_DIR/docker.sock' http://localhost/_ping" 2>/dev/null || true)"
[ "$PING" = "OK" ] || { echo "proxy _ping: [$PING] — FAIL" >&2; exit 1; }
VER="$(ssh_run "$SUDO curl -sS -m 10 --unix-socket '$SOCK_DIR/docker.sock' http://localhost/v1.45/version" 2>/dev/null || true)"
printf '%s' "$VER" | grep -q 'ApiVersion' || { echo "proxy version: FAIL" >&2; exit 1; }
SW="$(ssh_run "$SUDO curl -sS -m 10 -o /dev/null -w '%{http_code}' --unix-socket '$SOCK_DIR/docker.sock' http://localhost/swarm" 2>/dev/null || true)"
case "$SW" in 403|405) ;; *) echo "ожидали запрет GET /swarm, получили HTTP ${SW:-нет}" >&2; exit 1;; esac
SWPOST="$(ssh_run "$SUDO curl -sS -m 10 -o /dev/null -w '%{http_code}' -X POST --unix-socket '$SOCK_DIR/docker.sock' http://localhost/swarm/init" 2>/dev/null || true)"
case "$SWPOST" in 403|405) ;; *) echo "ожидали запрет POST /swarm/init, получили HTTP ${SWPOST:-нет}" >&2; exit 1;; esac
echo "UNIX-прокси OK: _ping=OK, version OK, запреты HTTP $SW/$SWPOST"

echo "[5/7] Перевод Portainer на проксированный сокет (recreate через хост-compose)"
RCOMPOSE2="/tmp/ioainet-portainer-compose-$TS-$$.yml"
ssh_run "umask 077; cat > '$RCOMPOSE2'" < "$ROOT/infra/portainer/docker-compose.yml"
if ! ssh_run "$SUDO docker compose -f '$RCOMPOSE2' config -q"; then
  ssh_run "rm -f '$RCOMPOSE2'" || true
  echo "compose portainer не валиден — стоп." >&2; exit 1
fi
ssh_run "rm -f '$RCOMPOSE2'" || true
ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/portainer/docker-compose.yml.new'" < "$ROOT/infra/portainer/docker-compose.yml"
ssh_run "$SUDO mv /opt/stacks/portainer/docker-compose.yml.new /opt/stacks/portainer/docker-compose.yml"
PORTAINER_UPDATED=1
ssh_run "$SUDO docker compose -f /opt/stacks/portainer/docker-compose.yml up -d"
wait_healthy "$PORTAINER_CONTAINER" 40 || exit 1

ok=0
for i in $(seq 1 30); do
  api_raw GET "/endpoints/$EP_ID/docker/containers/json"
  if [ "$API_CODE" = "200" ]; then ok=1; break; fi
  sleep 2
done
[ "$ok" = "1" ] || { echo "Portainer API containers: HTTP ${API_CODE:-нет} — FAIL" >&2; exit 1; }
api_raw GET "/endpoints/$EP_ID/docker/version"
[ "$API_CODE" = "200" ] || { echo "Portainer API docker/version: HTTP ${API_CODE:-нет} — FAIL" >&2; exit 1; }
api_raw GET "/endpoints/$EP_ID/docker/info"
[ "$API_CODE" = "200" ] || { echo "Portainer API docker/info: HTTP ${API_CODE:-нет} — FAIL" >&2; exit 1; }
api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "Portainer API stacks: HTTP ${API_CODE:-нет} — FAIL" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const names=l.map(x=>x.Name);for(const n of ["nginx","portal","auth","socket-proxy"]){if(!names.includes(n)){console.error("нет стека "+n);process.exit(1)}}console.log("Стеки видны: "+names.join(", "))})'
MOUNTS="$(ssh_run "$SUDO docker inspect -f '{{range .Mounts}}{{.Source}}|{{.Destination}};{{end}}' '$PORTAINER_CONTAINER'")"
printf '%s' "$MOUNTS" | grep -q '/var/lib/ioainet/socket-proxy|' || { echo "нет mount socket-proxy у Portainer: $MOUNTS" >&2; exit 1; }
if printf '%s' "$MOUNTS" | grep -q '/var/run/docker.sock|'; then
  echo "Portainer всё ещё использует прямой docker.sock: $MOUNTS" >&2; exit 1
fi
echo "Portainer mount: $MOUNTS"
ROLLBACK_ARMED=0

echo "[6/7] Проверки production (verify-core, verify-infra)"
bash "$ROOT/scripts/ioainet-verify-core.sh"
bash "$ROOT/scripts/ioainet-verify-infra.sh"

echo "[7/7] Итог"
journal "stack $SOCK_STACK_NAME id=$SOCK_STACK_ID deployed via Portainer API; UNIX proxy OK (_ping/version allow, swarm deny); Portainer recreated with proxied socket (/var/lib/ioainet/socket-proxy -> /var/run:ro), healthy, API containers/version/info/stacks OK; direct docker.sock removed from Portainer; backup=$BK; verify-core+verify-infra OK"
echo "Готово: socket-proxy stack id=$SOCK_STACK_ID; Portainer через UNIX-прокси (без прямого docker.sock); бэкап $BK."
