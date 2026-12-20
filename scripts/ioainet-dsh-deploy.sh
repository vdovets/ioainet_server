#!/usr/bin/env bash
# 4.1: DSH Web (dsh.ioainet.io) — локальная сборка образа ioainet/dsh:0.3.0-rc.4 на сервере,
# каталоги /opt/stacks/dsh/home и /srv/ioainet/volume (1000:1000, 700), деплой стека `dsh` через Portainer API
# (сеть ioainet_net, статический IP 172.19.0.50, порт наружу не публикуется), проверки: healthy,
# DSH --version, HTTP от bind-IP с Host dsh.ioainet.io, launch URL из логов (сохраняется 600, не печатается).
# Защита: бэкап stacks/endpoints, откат — удаление стека dsh при ошибке (если создан в этом запуске).
# NPM-хост/сертификат — scripts/ioainet-npm-dsh-setup.sh; правило Authelia — infra/auth/configuration.yml.
# Запуск: bash scripts/ioainet-dsh-deploy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME=${STACK_NAME:-dsh}
CONTAINER=${CONTAINER:-dsh}
IMAGE=${IMAGE:-ioainet/dsh:0.3.0-rc.4}
DSH_IP=${DSH_IP:-172.19.0.50}
EP_NAME=${EP_NAME:-local}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/dsh-deploy-$TS"
TMPD="$(mktemp -d)"
umask 077

EP_ID=""; STACK_ID=""; CREATED=0; ROLLBACK_ARMED=0; ROLLED_BACK=0; API_CODE=""; API_BODY=""
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s dsh-deploy: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true

api_raw() { # api_raw <method> <path> [payload] -> API_CODE, API_BODY
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-dsh-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 120 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"
  API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}

container_health() { ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$CONTAINER' 2>/dev/null" || echo none; }
wait_healthy() {
  local i st="none"
  for i in $(seq 1 60); do
    st="$(container_health)"
    [ "$st" = "healthy" ] && { echo "$CONTAINER: healthy"; return 0; }
    sleep 2
  done
  echo "$CONTAINER: $st (не healthy)" >&2; return 1
}
masked_logs() { # не печатать launch token/длинные секреты
  ssh_run "$SUDO docker logs --tail 60 '$CONTAINER' 2>&1" | sed -E 's/(token=)[^&"[:space:]]+/\1***/g; s/([?&][A-Za-z0-9_]+=)[^&"[:space:]]+/\1***/g' | tail -25 || true
}

rollback() {
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1
  set +e
  echo "Ошибка — откат: удаляю стек $STACK_NAME (если создан в этом запуске)" >&2
  if [ "$CREATED" = "1" ] && [ -n "$STACK_ID" ]; then api_raw DELETE "/stacks/$STACK_ID?endpointId=$EP_ID"; fi
  ssh_run "$SUDO docker rm -f '$CONTAINER' >/dev/null 2>&1" || true
  journal "rollback: stack=$STACK_ID delete_http=${API_CODE:-нет} container_removed"
  set -e
}
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$ROLLBACK_ARMED" = "1" ]; then rollback; fi
  unset TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap on_exit EXIT

[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
[[ -s "$ROOT/infra/dsh/Dockerfile" && -s "$ROOT/infra/dsh/docker-compose.yml" ]] || { echo "нет infra/dsh/Dockerfile или docker-compose.yml" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"

echo "[1/7] Preflight: Portainer API, endpoint $EP_NAME, стек $STACK_NAME ещё не создан, IP $DSH_IP свободен"
api_raw GET /endpoints
[ "$API_CODE" = "200" ] || { echo "GET /endpoints: HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);const e=l.find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
echo "endpoint $EP_NAME id=$EP_ID"
api_raw GET /stacks
[ "$API_CODE" = "200" ] || { echo "GET /stacks: HTTP ${API_CODE:-нет}" >&2; exit 1; }
if printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const l=JSON.parse(s);process.exit(l.some(x=>x.Name===process.argv[1])?0:1)})' "$STACK_NAME"; then
  echo "стек $STACK_NAME уже существует — стоп (не перезаписываю)." >&2; exit 3
fi
if ssh_run "$SUDO docker ps -a --format '{{.Names}}'" | grep -qx "$CONTAINER"; then
  echo "контейнер $CONTAINER уже существует — стоп." >&2; exit 3
fi
if ssh_run "$SUDO docker network inspect ioainet_net --format '{{range .Containers}}{{.IPv4Address}} {{end}}'" | grep -q "$DSH_IP/"; then
  echo "IP $DSH_IP уже занят в ioainet_net — стоп." >&2; exit 3
fi

echo "[2/7] Бэкап списков Portainer → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
api_raw GET /stacks
printf '%s' "$API_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stacks-before.json\"'"
api_raw GET /endpoints
printf '%s' "$API_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/endpoints-before.json\"'"

echo "[3/7] Каталоги DSH (home 700, workspace 700; owner 1000:1000)"
ssh_run "$SUDO install -d -m 755 /opt/stacks/dsh"
ssh_run "$SUDO install -d -o 1000 -g 1000 -m 700 /opt/stacks/dsh/home"
ssh_run "$SUDO install -d -m 755 /srv/ioainet"
ssh_run "$SUDO install -d -o 1000 -g 1000 -m 700 /srv/ioainet/volume"

echo "[4/7] Сборка образа $IMAGE на сервере (node:24.22.3-bookworm-slim + @deepseek-ai/dsh@0.3.0-rc.4)"
RBDIR="/tmp/ioainet-dsh-build-$$"
ssh_run "umask 077; mkdir -p '$RBDIR'"
ssh_run "cat > '$RBDIR/Dockerfile'" < "$ROOT/infra/dsh/Dockerfile"
if ! ssh_run "$SUDO docker build --network host -t '$IMAGE' -f '$RBDIR/Dockerfile' '$RBDIR'" > "$TMPD/build.log" 2>&1; then
  tail -20 "$TMPD/build.log" >&2
  echo "docker build FAIL — стоп." >&2; exit 1
fi
tail -3 "$TMPD/build.log"
ssh_run "rm -rf '$RBDIR'" || true
VER="$(ssh_run "$SUDO docker run --rm --entrypoint dsh '$IMAGE' --version 2>&1" | tr -d '\r' | head -1)"
[ "$VER" = "0.3.0-rc.4" ] || { echo "dsh --version: [$VER], ожидалось 0.3.0-rc.4 — стоп." >&2; exit 1; }
echo "Образ собран: $IMAGE (dsh --version: $VER)"

echo "[5/7] Деплой стека $STACK_NAME через Portainer API (ioainet_net, IP $DSH_IP, без публикации портов)"
PAYLOAD="$(COMPOSE="$ROOT/infra/dsh/docker-compose.yml" node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:process.argv[1],stackFileContent:fs.readFileSync(process.env.COMPOSE,"utf8"),env:[]}))' "$STACK_NAME")"
api_raw POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PAYLOAD"
case "$API_CODE" in 200|201) ;; *) echo "POST stack $STACK_NAME: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(!d.Id)process.exit(1);process.stdout.write(String(d.Id))})')"
CREATED=1; ROLLBACK_ARMED=1
echo "Стек $STACK_NAME создан: id=$STACK_ID"
if ! wait_healthy; then masked_logs >&2; exit 1; fi

echo "[6/7] Проверки DSH: версия, HTTP с Host dsh.ioainet.io, launch URL в логах"
LAUNCH_URL="$(ssh_run "$SUDO docker logs '$CONTAINER' 2>&1" | sed -E 's/\x1B\[[0-9;]*[mK]//g' | grep -oE 'https?://[^[:space:]"]+' | grep -i 'token=' | tail -1 || true)"
if [ -n "$LAUNCH_URL" ]; then
  printf '%s\n' "$LAUNCH_URL" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/dsh-launch-url.txt; chmod 600 /root/dsh-launch-url.txt'"
  echo "launch URL найден и сохранён в /root/dsh-launch-url.txt (600, значение не печатается)"
else
  echo "WARN: launch URL с token= в логах не найден — проверьте логи (маскировано):" >&2
  masked_logs >&2
fi
CODE="$(ssh_run "$SUDO curl -sS -m 15 -o /dev/null -w '%{http_code}' -H 'Host: dsh.ioainet.io' 'http://$DSH_IP:3080/'" 2>/dev/null || echo ERR)"
case "$CODE" in 2??|3??|4??) echo "DSH по $DSH_IP:3080 (Host: dsh.ioainet.io): HTTP $CODE — отвечает" ;; *) echo "DSH HTTP: $CODE — FAIL" >&2; exit 1;; esac
PORTS="$(ssh_run "$SUDO docker inspect -f '{{json .NetworkSettings.Ports}}' '$CONTAINER' 2>/dev/null" || true)"
[ -z "$PORTS" ] || [ "$PORTS" = "null" ] || [ "$PORTS" = "{}" ] || { echo "WARN: у dsh есть опубликованные порты: $PORTS" >&2; }
ROLLBACK_ARMED=0

echo "[7/7] Итог"
journal "stack $STACK_NAME id=$STACK_ID deployed via Portainer API; image=$IMAGE (dsh 0.3.0-rc.4), healthy; HTTP $CODE on $DSH_IP:3080; launch URL saved=/root/dsh-launch-url.txt; backup=$BK; no published ports"
echo "Готово: DSH-контейнер healthy, стек id=$STACK_ID; дальше — NPM-хост (scripts/ioainet-npm-dsh-setup.sh), правило Authelia dsh.ioainet.io, Advanced-конфиг (владелец)."
