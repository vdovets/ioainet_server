#!/usr/bin/env bash
# 4.3+: добавить beszel-agent в стек beszel (id=26) в режиме SSH-over-Unix-socket.
# Безопасно: без docker.sock, без TCP-порта, KEY_FILE = публичный ключ Hub (не секрет),
# network_mode host для метрик хоста, user 1000, read_only, cap_drop ALL, лимиты.
# Защита: бэкап stack-файла/env, откат при ошибке (PUT старого compose + удаление beszel-agent).
# Запуск: bash scripts/ioainet-43-beszel-agent.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/43-beszel-agent-$TS"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-beszel-agent: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; AGENT_TOUCHED=0
api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sk -m 120 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  else
    out="$(ssh_run "curl -sk -m 60 -X '$method' -H @'$RDIR/hdr' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api_put_file() {
  ssh_run "umask 077; cat > '$RDIR/body'" < "$2"
  local out; out="$(ssh_run "curl -sk -m 120 -X PUT -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$1'" </dev/null)" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }
rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0; ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат стека beszel..." >&2
  api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/old-payload.json"
  echo "rollback PUT beszel: HTTP ${API_CODE:-нет}" >&2
  if [ "$AGENT_TOUCHED" = "1" ]; then
    ssh_run "$SUDO docker rm -f beszel-agent >/dev/null 2>&1 || true"
  fi
  sleep 3
  journal "rollback: beszel stack restored; beszel-agent removed=$AGENT_TOUCHED"
}
cleanup() {
  local rc=$?
  [ "$rc" != "0" ] && rollback
  [ -n "$RDIR" ] && ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD" || true
  journal "finish rc=$rc"
}
trap cleanup EXIT

echo "[1/7] Preflight: Portainer, стек beszel, Hub healthy, нет старого beszel-agent"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-beszel.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACKS_JSON="$API_BODY"
STACK_ID="$(STACK=beszel node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.env.STACK);if(!x)process.exit(1);console.log(x.Id)})' <<<"$STACKS_JSON")"
EXIST_AGENT_STACK="$(STACK=beszel-agent node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.env.STACK);console.log(x?x.Id:0)})' <<<"$STACKS_JSON")"
[ "$EXIST_AGENT_STACK" = "0" ] || { echo "FAIL: уже есть стек beszel-agent id=$EXIST_AGENT_STACK" >&2; exit 1; }
[ "$(health_of beszel)" = "healthy" ] || { echo "FAIL: beszel Hub не healthy" >&2; exit 1; }
[ "$(ssh_run "$SUDO docker ps -a --filter 'name=^/beszel-agent$' -q" || true)" = "" ] || { echo "FAIL: контейнер beszel-agent уже существует" >&2; exit 1; }

echo "[2/7] Бэкап stack-файла/env → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET file HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/old.yml"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/old-env.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/beszel-stack-before.yml\"'" < "$TMPD/old.yml"
node -e 'const fs=require("fs");const e=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).map(x=>({name:x.name,value:/TOKEN|SECRET|KEY|PASSWORD/i.test(x.name)?"***":x.value}));fs.writeFileSync(process.argv[2],JSON.stringify(e))' "$TMPD/old-env.json" "$TMPD/env-masked.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/beszel-env-before.masked.json\"'" < "$TMPD/env-masked.json"
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true'"

echo "[3/7] Подготовка хоста: каталоги, публичный ключ Hub (KEY_FILE)"
ssh_run "$SUDO sh -c 'set -e; mkdir -p /opt/stacks/beszel/socket /opt/stacks/beszel/agent-data; chown 1000:1000 /opt/stacks/beszel/socket /opt/stacks/beszel/agent-data; chmod 700 /opt/stacks/beszel/socket /opt/stacks/beszel/agent-data'" 
ssh_run "$SUDO sh -c 'set -e; umask 077; ssh-keygen -y -f /opt/stacks/beszel/data/id_ed25519 > /opt/stacks/beszel/agent-key.pub.tmp; test -s /opt/stacks/beszel/agent-key.pub.tmp; grep -q \"^ssh-ed25519 \" /opt/stacks/beszel/agent-key.pub.tmp; mv /opt/stacks/beszel/agent-key.pub.tmp /opt/stacks/beszel/agent-key.pub; chown 1000:1000 /opt/stacks/beszel/agent-key.pub; chmod 600 /opt/stacks/beszel/agent-key.pub'"
echo "Каталоги/ключ готовы (значение ключа не печатается)"

echo "[4/7] PUT обновлённого compose (Hub + beszel-agent) и ожидание"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/old.yml" "$TMPD/old-env.json" "$TMPD/old-payload.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$ROOT/infra/beszel/docker-compose.yml" "$TMPD/old-env.json" "$TMPD/new-payload.json"
OLD_STARTED="$(ssh_run "$SUDO docker inspect -f '{{.State.StartedAt}}' beszel")"
ROLLBACK_ARMED=1; AGENT_TOUCHED=1
api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/new-payload.json"
case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT beszel: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 200)" >&2; exit 1;; esac
for i in $(seq 1 90); do
  st="$(health_of beszel)"; started="$(ssh_run "$SUDO docker inspect -f '{{.State.StartedAt}}' beszel 2>/dev/null || true")"
  [ "$st" = "healthy" ] && [ -n "$started" ] && [ "$started" != "$OLD_STARTED" ] && break
  sleep 2
done
[ "$st" = "healthy" ] && [ "$started" != "$OLD_STARTED" ] || { echo "FAIL: beszel Hub не пересоздан/healthy ($st)" >&2; exit 1; }
echo "beszel Hub: пересоздан и healthy"
for i in $(seq 1 60); do
  ast="$(ssh_run "$SUDO docker inspect -f '{{.State.Status}}' beszel-agent 2>/dev/null" || echo missing)"
  [ "$ast" = "running" ] && break; sleep 1
done
if [ "$ast" != "running" ]; then
  echo "FAIL: beszel-agent не running ($ast)" >&2
  ssh_run "$SUDO docker logs --tail 30 beszel-agent 2>&1 || true" >&2 || true
  exit 1
fi
echo "beszel-agent: running"

echo "[5/7] Проверка сокета/логов/безопасности"
sockok=0
for i in $(seq 1 30); do
  if ssh_run "$SUDO sh -c 'test -S /opt/stacks/beszel/socket/beszel.sock'" 2>/dev/null; then sockok=1; break; fi
  sleep 1
done
[ "$sockok" = "1" ] || { echo "FAIL: Unix-сокет не создан" >&2; ssh_run "$SUDO docker logs --tail 30 beszel-agent 2>&1 || true" >&2 || true; exit 1; }
ssh_run "$SUDO docker logs --tail 20 beszel-agent 2>&1 | grep -E 'Starting SSH server|Detected network interface|Detected disk' | tail -5" || true
ssh_run "$SUDO sh -c 'test -S /opt/stacks/beszel/socket/beszel.sock'" || { echo "FAIL: сокет отсутствует" >&2; exit 1; }
ssh_run "$SUDO docker inspect -f '{{range .Mounts}}{{.Destination}} {{end}}' beszel" | grep -q '/beszel_socket' || { echo "FAIL: /beszel_socket не смонтирован в Hub" >&2; exit 1; }
# без docker.sock
if ssh_run "$SUDO docker inspect -f '{{range .Mounts}}{{.Source}} {{end}}' beszel-agent" | grep -q 'docker.sock'; then
  echo "FAIL: beszel-agent получил docker.sock" >&2; exit 1
fi
[ -z "$(ssh_run "$SUDO docker port beszel-agent 2>/dev/null" || true)" ] || { echo "FAIL: beszel-agent публикует TCP-порт" >&2; exit 1; }
if ssh_run "ss -ltnH 'sport = :45876' 2>/dev/null" | grep -q .; then echo "FAIL: на хосте открыт TCP 45876" >&2; exit 1; fi
echo "Безопасность: сокет есть (виден Hub и хосту), docker.sock/TCP-порт 45876 отсутствуют"
echo "agent mounts: $(ssh_run "$SUDO docker inspect -f '{{range .Mounts}}{{.Source}}:{{.Destination}} {{end}}' beszel-agent")"
AGENT_USER="$(ssh_run "$SUDO docker inspect -f '{{.Config.User}}' beszel-agent")"
AGENT_NET="$(ssh_run "$SUDO docker inspect -f '{{.HostConfig.NetworkMode}}' beszel-agent")"
AGENT_AUTO="$(ssh_run "$SUDO docker inspect -f '{{index .Config.Labels \"autoheal\"}}' beszel-agent")"
echo "agent user=$AGENT_USER network=$AGENT_NET autoheal=$AGENT_AUTO"
[ "$(ssh_run "$SUDO docker inspect -f '{{.HostConfig.NetworkMode}}' beszel-agent")" = "host" ] || { echo "FAIL: network_mode не host" >&2; exit 1; }
[ "$(ssh_run "$SUDO docker inspect -f '{{.Config.User}}' beszel-agent")" = "1000:1000" ] || { echo "FAIL: user не 1000:1000" >&2; exit 1; }

echo "[6/7] Проверка, что Hub не сломан и стек beszel снова healthy"
[ "$(health_of beszel)" = "healthy" ] || { echo "FAIL: beszel Hub не healthy после проверок" >&2; exit 1; }
[ "$(health_of beszel-agent)" != "unhealthy" ] || { echo "FAIL: beszel-agent unhealthy" >&2; exit 1; }

echo "[7/7] Готово: beszel-agent развёрнут (SSH через /beszel_socket/beszel.sock)"
ROLLBACK_ARMED=0
journal "beszel-agent deployed: host network, user 1000, no docker.sock, Unix socket only, KEY_FILE=hub public key; owner Add System Host/IP=/beszel_socket/beszel.sock; backup=$BK"
echo "ГОТОВО: beszel-agent запущен; владельцу — Add System в UI с Host/IP=/beszel_socket/beszel.sock; бэкап $BK"
