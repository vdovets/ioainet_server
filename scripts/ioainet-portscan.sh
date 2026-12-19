#!/usr/bin/env bash
# Внешняя проверка экспозиции 212.108.82.12 (IPv4) с текущей машины (исходящий IP агента в ACL Hostkey).
#   bash scripts/ioainet-portscan.sh
# Переменные: HOST (212.108.82.12), ALLOWED (разрешенные публичные порты, по умолчанию "22 80 443"),
#             PORTS (проверяемый список). Секреты не нужны.
set -euo pipefail

HOST=${HOST:-212.108.82.12}
ALLOWED=${ALLOWED:-"22 80 443"}
PORTS=${PORTS:-"22 2222 80 443 81 9443 3389 3000 3001 3080 8080 9000 8000 2375"}

open=()
for p in $PORTS; do
  if timeout 4 bash -c "</dev/tcp/$HOST/$p" >/dev/null 2>&1; then
    open+=("$p")
  fi
done

echo "Хост: $HOST"
echo "Открыты снаружи: ${open[*]:-нет}"
bad=()
for p in "${open[@]:-}"; do
  ok=0
  for a in $ALLOWED; do [ "$p" = "$a" ] && ok=1; done
  [ "$ok" = 1 ] || bad+=("$p")
done
if [ "${#bad[@]}" -gt 0 ]; then
  echo "НАРУШЕНИЕ: открыты неразрешённые порты: ${bad[*]}"
  exit 1
fi
echo "OK: открыты только разрешённые порты ($ALLOWED)."
