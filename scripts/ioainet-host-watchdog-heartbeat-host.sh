#!/usr/bin/env bash
# Kuma push heartbeat for host-watchdog.
# DOWN if: watchdog timer inactive, last watchdog service failed, or a cap ALERT is younger than ALERT_TTL.
# Exit non-zero if the push itself fails (Kuma will also mark push monitor DOWN if no heartbeat arrives).
set -uo pipefail
URL_FILE=${WATCHDOG_HEARTBEAT_URL_FILE:-/etc/ioainet/host-watchdog-heartbeat-url}
STATE_DIR=${WATCHDOG_STATE_DIR:-/var/lib/ioainet-host-watchdog}
ALERT_TTL=${WATCHDOG_ALERT_TTL:-3600}
now=$(date +%s)
fail=""
systemctl is-active --quiet ioainet-host-watchdog.timer || fail="$fail timer-inactive"
systemctl is-failed --quiet ioainet-host-watchdog.service && fail="$fail service-failed"
af="$STATE_DIR/last-alert"
if [ -r "$af" ]; then
  read -r ts name < "$af" || true
  if [[ "${ts:-}" =~ ^[0-9]+$ ]] && [ $((now - ts)) -lt "$ALERT_TTL" ]; then
    fail="$fail cap:${name:-unknown}"
  fi
fi
if [ -z "$fail" ]; then st=up; msg=OK; else st=down; msg="$(printf '%s' "$fail" | sed 's/[^A-Za-z0-9._:-]/_/g')"; fi
[ -r "$URL_FILE" ] || { echo "host-watchdog-heartbeat: no URL file $URL_FILE"; exit 1; }
BASE="$(tr -d '\r\n' < "$URL_FILE")"
printf '%s' "${BASE}?status=${st}&msg=${msg}&ping=" | docker exec -i kuma node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{
  fetch(s.trim(),{signal:AbortSignal.timeout(5000)}).then(async r=>{
    if(!r.ok){console.error(await r.text());process.exit(1)} process.exit(0);
  }).catch(e=>{console.error(e.message);process.exit(1)});
});'
rc=$?
echo "host-watchdog-heartbeat: status=$st msg=$msg rc=$rc"
exit $rc
