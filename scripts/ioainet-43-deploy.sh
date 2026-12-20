#!/usr/bin/env bash
# 4.3: стеки code (code-server), monitor (Uptime Kuma + Dozzle + autoheal) и beszel (Hub) через Portainer API.
# Защита: бэкап списков Portainer → каталоги/данные → создание стеков → healthy → проверки
# (без публикации портов, non-root/cap_drop/read_only/без docker.sock, сети, HTTP от NPM к сервисам) →
# при ошибке удаление созданных в этом запуске стеков.
# Запуск: bash scripts/ioainet-43-deploy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/43-deploy-$TS"
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-deploy: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; API_CODE=""; API_BODY=""
CREATED_IDS=(); ROLLBACK_ARMED=0; ROLLED_BACK=0

api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-43-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
json_node() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }
rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат созданных стеков 4.3..." >&2
  local i id
  for ((i=${#CREATED_IDS[@]}-1; i>=0; i--)); do
    id="${CREATED_IDS[$i]}"
    api_raw DELETE "/stacks/$id?endpointId=$EP_ID"
    echo "rollback: DELETE stack $id → HTTP ${API_CODE:-нет}" >&2
    journal "rollback: DELETE stack $id http=${API_CODE:-нет}"
  done
}
cleanup() {
  local rc=$?
  if [ "$rc" != "0" ]; then rollback; fi
  journal "finish rc=$rc created_stacks=${CREATED_IDS[*]:-none}"
}
trap cleanup EXIT
wait_healthy() { # wait_healthy <container> <max_seconds>
  local c="$1" max="${2:-240}" i st="none"
  for i in $(seq 1 "$max"); do
    st="$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$c' 2>/dev/null" || echo none)"
    [ "$st" = "healthy" ] && { echo "$c: healthy"; return 0; }
    [ "$st" = "unhealthy" ] && break
    sleep 1
  done
  echo "FAIL: $c не healthy (статус: $st); логи (маскированы):" >&2
  ssh_run "$SUDO docker logs --tail 60 '$c' 2>&1" | sed -E 's/(token|authorization|api[_-]?key|password)([=: ]+)[^&"[:space:]]+/\1\2***/Ig' | tail -25 >&2 || true
  return 1
}
https_from_npm() { # https_from_npm <host:port> <path> -> http code (NPM container has curl)
  ssh_run "$SUDO docker exec npm curl -sS -m 15 -o /dev/null -w '%{http_code}' 'http://$1$2'" 2>/dev/null || echo ERR
}

echo "[1/7] Preflight: Portainer API, endpoint $EP_NAME, стеки ещё не созданы, сети на месте"
api_raw GET "/endpoints"
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const e=d.find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP ${API_CODE:-нет}" >&2; exit 1; }
for sn in code monitor beszel; do
  ex="$(STACK="$sn" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const x=d.find(v=>v.Name===process.env.STACK);console.log(x?x.Id:0)})' <<<"$API_BODY")"
  ex="$(STACK="$sn" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const x=d.find(v=>v.Name===process.env.STACK);console.log(x?x.Id:0)})' <<<"$API_BODY")"
  [ "$ex" = "0" ] || { echo "FAIL: стек $sn уже существует (id=$ex) — стоп." >&2; exit 1; }
done
for net in ioainet_net ioainet_proxy_net portainer_default; do
  ssh_run "$SUDO docker network inspect '$net' >/dev/null 2>&1" || { echo "FAIL: нет сети $net" >&2; exit 1; }
done
[ "$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' portainer 2>/dev/null" || echo none)" = "healthy" ] || { echo "FAIL: portainer не healthy" >&2; exit 1; }
echo "endpoint=$EP_ID; стеков code/monitor/beszel нет; сети есть; portainer healthy"

echo "[2/7] Бэкап списков Portainer → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
api_raw GET /stacks; printf '%s' "$API_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stacks-before.json\"'"
api_raw GET /endpoints; printf '%s' "$API_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/endpoints-before.json\"'"

echo "[3/7] Каталоги данных (1000:1000, 700): code/home, monitor/kuma-data, beszel/data"
ssh_run "$SUDO install -d -m 755 /opt/stacks/code /opt/stacks/monitor /opt/stacks/beszel"
ssh_run "$SUDO install -d -o 1000 -g 1000 -m 700 /opt/stacks/code/home /opt/stacks/monitor/kuma-data /opt/stacks/beszel/data"
[ -d /srv/ioainet/volume ] || ssh_run "$SUDO test -d /srv/ioainet/volume" || { echo "FAIL: нет /srv/ioainet/volume" >&2; exit 1; }

echo "[4/7] Создание стеков через Portainer API"
ROLLBACK_ARMED=1
create_stack() { # create_stack <name> <compose-file>
  local name="$1" file="$2" payload
  payload="$(COMPOSE="$file" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:process.argv[1],stackFileContent:fs.readFileSync(process.env.COMPOSE,"utf8"),env:[]}))' "$name")"
  api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$payload"
  case "$API_CODE" in 200|201) ;; *) echo "FAIL POST stack $name: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; return 1;; esac
  local id; id="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(!d.Id)process.exit(1);process.stdout.write(String(d.Id))})')"
  CREATED_IDS+=("$id")
  journal "stack $name created id=$id"
  echo "стек $name id=$id"
}
create_stack code "$ROOT/infra/code/docker-compose.yml"
create_stack monitor "$ROOT/infra/monitor/docker-compose.yml"
create_stack beszel "$ROOT/infra/beszel/docker-compose.yml"

echo "[5/7] Ожидание healthy: code, kuma, dozzle, autoheal, beszel"
wait_healthy code 180
wait_healthy kuma 360
wait_healthy dozzle 120
wait_healthy autoheal 120
wait_healthy beszel 150

echo "[6/7] Проверки безопасности и доступности"
ssh_run "$SUDO sh -s" <<'INNER'
set -eu
check() { desc="$1"; shift; "$@" >/dev/null 2>&1 || { echo "FAIL: $desc" >&2; exit 1; }; echo "OK: $desc"; }
# Нет опубликованных портов и нет docker.sock в mount'ах.
for c in code kuma dozzle autoheal beszel; do
  PB="$(docker inspect -f '{{json .HostConfig.PortBindings}}' "$c")"
  [ "$PB" = "null" ] || [ "$PB" = "{}" ] || { echo "FAIL $c: PortBindings=$PB" >&2; exit 1; }
  if docker inspect -f '{{json .Mounts}}' "$c" | grep -q 'var/run/docker.sock'; then echo "FAIL $c: docker.sock смонтирован" >&2; exit 1; fi
  CAPS="$(docker inspect -f '{{json .HostConfig.CapDrop}}' "$c")"
  printf '%s' "$CAPS" | grep -q '"ALL"' || { echo "FAIL $c: cap_drop=$CAPS" >&2; exit 1; }
  USERF="$(docker inspect -f '{{.Config.User}}' "$c")"
  case "$USERF" in ""|"0"|"root"|"0:0") echo "FAIL $c: user=$USERF (root)" >&2; exit 1;; esac
  echo "OK: $c user=$USERF cap_drop=ALL no-ports no-docker.sock"
done
# Сети по назначению
net_of() { docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$1"; }
net_of code | grep -q 'portainer_default' || { echo "FAIL code: нет portainer_default" >&2; exit 1; }
net_of code | grep -q 'ioainet_proxy_net' || { echo "FAIL code: нет ioainet_proxy_net" >&2; exit 1; }
if net_of code | tr ' ' '\n' | grep -qx 'ioainet_net'; then echo "FAIL code: не должен быть в ioainet_net" >&2; exit 1; fi
net_of kuma | tr ' ' '\n' | grep -qx 'ioainet_net' || { echo "FAIL kuma: нет ioainet_net" >&2; exit 1; }
net_of dozzle | tr ' ' '\n' | grep -qx 'ioainet_net' || { echo "FAIL dozzle: нет ioainet_net" >&2; exit 1; }
net_of dozzle | tr ' ' '\n' | grep -qx 'ioainet_proxy_net' || { echo "FAIL dozzle: нет ioainet_proxy_net" >&2; exit 1; }
net_of autoheal | tr ' ' '\n' | grep -qx 'ioainet_proxy_net' || { echo "FAIL autoheal: нет ioainet_proxy_net" >&2; exit 1; }
if net_of autoheal | tr ' ' '\n' | grep -qx 'ioainet_net'; then echo "FAIL autoheal: лишняя сеть ioainet_net" >&2; exit 1; fi
net_of beszel | tr ' ' '\n' | grep -qx 'ioainet_net' || { echo "FAIL beszel: нет ioainet_net" >&2; exit 1; }
echo "OK: сети code (portainer_default+ioainet_proxy_net), monitor/beszel — по назначению"
# read_only / tmpfs
for c in code dozzle autoheal beszel; do
  RO="$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "$c")"
  [ "$RO" = "true" ] || { echo "FAIL $c: read_only=$RO" >&2; exit 1; }
done
echo "OK: read_only=true (code, dozzle, autoheal, beszel)"
# Внутренние HTTP-проверки из контейнера NPM (он в ioainet_net и portainer_default).
for u in "http://code:8080/healthz" "http://kuma:3001/" "http://dozzle:8080/" "http://beszel:8090/"; do
  code="$(docker exec npm curl -sS -m 10 -o /dev/null -w '%{http_code}' "$u" 2>/dev/null || echo ERR)"
  case "$code" in 200|301|302|303|307|308) echo "OK: npm → $u HTTP $code";; *) echo "FAIL: npm → $u HTTP $code" >&2; exit 1;; esac
done
INNER

echo "[7/7] Итог"
journal "4.3 stacks deployed: code id=${CREATED_IDS[0]} monitor id=${CREATED_IDS[1]} beszel id=${CREATED_IDS[2]}; units healthy; no published ports; non-root+cap_drop+no-new-privileges+read_only (code/dozzle/autoheal/beszel); code isolated in portainer_default+proxy_net; dozzle/autoheal via socket-proxy per-container allowlists; backup=$BK"
ROLLBACK_ARMED=0
echo "ГОТОВО: code, monitor (kuma/dozzle/autoheal), beszel (hub) healthy; проверки пройдены; бэкап $BK"
