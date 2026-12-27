#!/usr/bin/env bash
# Ollama на ioinet.io: контейнер с лимитами (по умолчанию 20 GiB RAM / 6 CPU), том ioainet_ollama_models, сеть ioainet_net.
# Защита: проверки до старта -> создание -> ожидание API -> pull моделей -> проверки; при ошибке откат (rm контейнера/тома).
# Запуск: SSH_KEY=/tmp/ioainet_server_key KNOWN_HOSTS=/tmp/ioainet_known_hosts bash scripts/ioainet-ollama-deploy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
MEM=${OLLAMA_MEM:-20g}
MEMSWAP=${OLLAMA_MEMSWAP:-24g}
CPUS=${OLLAMA_CPUS:-6}
TS="$(date -u +%Y%m%dT%H%M%SZ)"

journal() { mkdir -p "$ROOT/var"; printf '%s ollama-deploy: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }

TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT

cat > "$TMPD/remote.sh" <<'REMOTE'
set -euo pipefail
TS="$1"; MEM="$2"; MEMSWAP="$3"; CPUS="$4"
BK="/root/ollama-deploy-$TS"; mkdir -p "$BK"
chmod 700 "$BK"
docker ps -a > "$BK/before-ps.txt" 2>&1 || true
docker volume ls > "$BK/before-volumes.txt" 2>&1 || true

fail() { echo "FAIL: $1" >&2; exit 1; }
if docker ps -a --format '{{.Names}}' | grep -qx ollama; then fail 'контейнер ollama уже существует'; fi
MEM_KB=$(awk '/MemTotal/{print $2}' /proc/meminfo)
[ "$MEM_KB" -ge 25000000 ] || fail "мало RAM: $MEM_KB kB"
DF_KB=$(df -Pk /var/lib/docker | awk 'NR==2{print $4}')
[ "$DF_KB" -ge 15000000 ] || fail "мало места: $DF_KB kB"
if ss -ltn | grep -q ':11434 '; then fail 'порт 11434 занят'; fi
docker network inspect ioainet_net >/dev/null 2>&1 || fail 'нет сети ioainet_net'
echo "OK checks: RAM $((MEM_KB/1024/1024)) GiB, disk $((DF_KB/1024/1024)) GiB, port 11434 free"

trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "!! ROLLBACK (rc=$rc): удаляю контейнер/том"; docker rm -f ollama >/dev/null 2>&1 || true; docker volume rm ioainet_ollama_models >/dev/null 2>&1 || true; fi' EXIT

IMAGE='ollama/ollama@sha256:d7edb5650ebf7affccf385e66c64dd65c73bb4d49b8d56f9d1250f5873ffcc06'
docker pull "$IMAGE"
docker volume create ioainet_ollama_models >/dev/null
docker run -d --name ollama --restart unless-stopped \
  --memory "$MEM" --memory-swap "$MEMSWAP" --cpus "$CPUS" \
  -e OLLAMA_KEEP_ALIVE=30m -e OLLAMA_MAX_LOADED_MODELS=1 -e OLLAMA_NUM_PARALLEL=1 -e OLLAMA_NUM_THREADS="$CPUS" \
  -p 127.0.0.1:11434:11434 -v ioainet_ollama_models:/root/.ollama --network ioainet_net \
  "$IMAGE" >/dev/null
for i in $(seq 1 90); do curl -fsS -m 2 http://127.0.0.1:11434/api/tags >/dev/null 2>&1 && break; sleep 1; done
curl -fsS -m 5 http://127.0.0.1:11434/api/tags >/dev/null || fail 'API не поднялся'
echo "OK container up: $(docker inspect ollama --format 'image={{.Config.Image}} mem={{.HostConfig.Memory}} swap={{.HostConfig.MemorySwap}} ncpu={{.HostConfig.NanoCpus}}')"
docker exec ollama ollama pull bge-m3
docker exec ollama ollama pull qwen2.5:1.5b-instruct
docker exec ollama ollama list
echo "---STATS"; docker stats --no-stream ollama --format '{{.Name}} mem={{.MemUsage}} cpu={{.CPUPerc}}'
echo "OK deployed"
REMOTE

set +e
ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "sudo -n bash -s -- '$TS' '$MEM' '$MEMSWAP' '$CPUS'" < "$TMPD/remote.sh" 2>&1 | tee "$TMPD/out.log"
rc=${PIPESTATUS[0]}
set -e
cp "$TMPD/out.log" "$ROOT/var/ollama-deploy-$TS.log" 2>/dev/null || true
if [ "$rc" -eq 0 ]; then journal "ollama deployed OK ($MEM/$CPUS cpus)"; else journal "ollama deploy FAIL rc=$rc"; fi
exit "$rc"
