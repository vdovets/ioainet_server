#!/usr/bin/env bash
# Разведка хоста (read-only): CPU/RAM/контейнеры/лимиты. Ключ берётся из ops-каталога.
set -euo pipefail
SSH_KEY="${SSH_KEY:-/workspace/ops/ssh/id_ed25519_stratum}"
SSH_HOST="${SSH_HOST:-172.20.0.1}"
SSH_PORT="${SSH_PORT:-2222}"
SSH_USER="${SSH_USER:-agent}"
opts=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -o ConnectTimeout=8 -o BatchMode=yes)
ssh "${opts[@]}" "$SSH_USER@$SSH_HOST" 'hostname; echo ---CPU; nproc; lscpu | grep -E "^CPU\(s\)|Core|Socket|Model name"; echo ---RAM; free -h; echo ---DOCKER; docker ps --format "{{.Names}}" 2>&1 | sort | head -60; echo ---SUDO; sudo -n true 2>/dev/null && echo SUDO_OK || echo NO_SUDO'