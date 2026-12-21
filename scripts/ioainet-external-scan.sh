#!/usr/bin/env bash
# Внешний TCP-скан нового VPS с другого хоста (old host), план 8.1.1 / 7.1.3 (stop/go).
# Проверяет только заранее оговорённые порты; ничего не открывает и не меняет.
# Запуск: bash scripts/ioainet-external-scan.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OLD_KEY=${OLD_KEY:-/workspace/ops/ssh/id_ed25519_stratum}; OLD_HOST=${OLD_HOST:-172.20.0.1}; OLD_USER=${OLD_USER:-agent}
TARGET=${TARGET:-212.108.82.12}
PORTS=${PORTS:-"2222 80 443 81 9443 3389 8443 51821 25 465 587 2525"}
SSH_OLD=(-p 2222 -i "$OLD_KEY" -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
echo "external TCP scan from old host → $TARGET (ports: $PORTS)"
ssh "${SSH_OLD[@]}" "$OLD_USER@$OLD_HOST" "for p in $PORTS; do if timeout 3 bash -c \"</dev/tcp/$TARGET/\$p\" >/dev/null 2>&1; then echo \"\$p open\"; else echo \"\$p closed\"; fi; done" | while read -r p st; do
  case "$st" in
    open) echo "  $p OPEN" ;;
    *) echo "  $p closed/timeout" ;;
  esac
done
echo "--- TLS 443 (SNI spiral.stratum.is? используем IP/без SNI только для проверки порта)"
ssh "${SSH_OLD[@]}" "$OLD_USER@$OLD_HOST" "curl -sS -m 8 -o /dev/null -w 'https://$TARGET/ (no SNI verify off): %{http_code} tls=%{ssl_verify_result}\\n' -k https://$TARGET/ || true; curl -sS -m 8 -o /dev/null -w 'http://$TARGET/ : %{http_code} redirect=%{redirect_url}\\n' http://$TARGET/ || true"
echo "--- IPv6/AAAA"
getent ahosts "$TARGET" | head -3 || true
