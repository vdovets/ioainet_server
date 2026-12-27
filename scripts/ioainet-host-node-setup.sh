#!/usr/bin/env bash
# Установить Node.js на хост (нужен для автосборки портала systemd-таймером).
# Идемпотентно: если node уже есть — только печатает версию.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo -n"
if command -v node >/dev/null 2>&1; then
  echo "node: $(node -v) ($(command -v node))"
  exit 0
fi
if ! command -v nodejs >/dev/null 2>&1; then
  $SUDO apt-get update -qq || true
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y nodejs
fi
NODE_BIN="$(command -v node || command -v nodejs)"
echo "node: $($NODE_BIN -v) ($NODE_BIN)"
mkdir -p "$ROOT/var"
printf '%s host-node-setup: установлен node %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$($NODE_BIN -v)" >> "$ROOT/var/ops-journal.log" || true
