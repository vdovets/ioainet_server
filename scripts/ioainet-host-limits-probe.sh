#!/usr/bin/env bash
# Разведка нового сервера ioinet.io (read-only): CPU/RAM/swap/docker/limits.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${HOST:-212.108.82.12}"
KEYS=("$ROOT/secrets/ioainet_server_key_rsa" "/workspace/ops/ssh/id_ed25519_node21258" "/workspace/ops/ssh/id_ed25519_stratum")
ok=0
for KEY in "${KEYS[@]}"; do
  [ -r "$KEY" ] || continue
  for PORT in 2222 22; do
    for USER in ioinet root; do
      OPTS=(-p "$PORT" -i "$KEY" -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -o ConnectTimeout=6 -o BatchMode=yes)
      if ssh "${OPTS[@]}" "$USER@$HOST" 'echo SSH_OK' 2>/dev/null | grep -q SSH_OK; then
        echo "SSH OK: $USER@$HOST:$PORT key=$(basename "$KEY")"
        ssh "${OPTS[@]}" "$USER@$HOST" 'hostname; echo ---CPU; nproc; lscpu | grep -E "^CPU\(s\)|Core|Socket|Model name"; echo ---RAM; free -h; echo ---DISK; df -h / /srv 2>/dev/null | tail -3; echo ---DOCKER; docker ps --format "{{.Names}}\t{{.Status}}" 2>&1 | sort | head -60; echo ---STATS; docker stats --no-stream --format "{{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}" 2>&1 | sort | head -60; echo ---SUDO; sudo -n true 2>/dev/null && echo SUDO_OK || echo NO_SUDO'
        ok=1
        break 3
      fi
    done
  done
done
if [ "$ok" = 0 ]; then echo "SSH не удался ни по одной комбинации" >&2; exit 1; fi
