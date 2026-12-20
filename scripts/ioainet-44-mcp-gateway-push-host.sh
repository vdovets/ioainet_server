#!/usr/bin/env bash
# Host-side push heartbeat for Uptime Kuma monitor "mcp-gateway (push)".
# Checks docker health of mcp-gateway + mcp-proxy, then pushes status via Kuma container.
# Secret push URL (with token) lives in /etc/ioainet/kuma-mcp-gateway-push-url (600, root); never printed.
set -euo pipefail
URL_FILE=${URL_FILE:-/etc/ioainet/kuma-mcp-gateway-push-url}
[ -r "$URL_FILE" ] || { echo "missing $URL_FILE" >&2; exit 1; }
BASE="$(tr -d '\r\n' < "$URL_FILE")"
status="down"; msg="gateway unhealthy"
gh="$(docker inspect -f '{{.State.Health.Status}}' mcp-gateway 2>/dev/null || echo missing)"
mp="$(docker inspect -f '{{.State.Health.Status}}' mcp-proxy 2>/dev/null || echo missing)"
if [ "$gh" = "healthy" ] && [ "$mp" = "healthy" ]; then
  status="up"; msg="OK"
else
  msg="gateway=${gh};proxy=${mp}"
fi
url="${BASE}?status=${status}&msg=$(printf '%s' "$msg" | sed 's/ /%20/g')&ping="
printf '%s' "$url" | docker exec -i kuma node -e '
let s=""; process.stdin.on("data", c => s += c).on("end", () => {
  fetch(s.trim(), { signal: AbortSignal.timeout(5000) }).then(async r => {
    if (!r.ok) { console.error("push HTTP " + r.status + " " + (await r.text()).slice(0, 200)); process.exit(1); }
    process.exit(0);
  }).catch(e => { console.error("push err " + e.message); process.exit(1); });
});'
