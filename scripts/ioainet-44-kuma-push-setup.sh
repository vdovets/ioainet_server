#!/usr/bin/env bash
# Setup Uptime Kuma push monitor "mcp-gateway (push)" + systemd timer heartbeat.
# Backup Kuma DB -> stop Kuma -> insert push monitor & notification link -> start Kuma ->
# test push endpoint -> install host script + secret URL (600) + timer -> verify heartbeat.
# Rollback restores DB and removes units on failure. Token never printed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
SSH_RUN() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO="sudo"; SSH_RUN "sudo -n true" </dev/null >/dev/null 2>&1 || SUDO=""
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/44-kuma-push-$TS"
NAME="mcp-gateway (push)"
TOKEN="$(openssl rand -hex 16)"
MON_ID=""
BACKUP=0; INSERTED=0
TMP="$(mktemp -d)"; chmod 700 "$TMP"
journal() { mkdir -p "$ROOT/var"; printf '%s kuma-push-mcp-gateway: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
start_kuma() { SSH_RUN "$SUDO docker start kuma" >/dev/null 2>&1 || true; for i in $(seq 1 40); do h="$(SSH_RUN "$SUDO docker inspect -f '{{.State.Health.Status}}' kuma" 2>/dev/null || echo x)"; [ "$h" = healthy ] && return 0; sleep 1; done; return 1; }
cleanup() {
  rc=$?; set +e
  rm -rf "$TMP"
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: откат (rc=$rc)" >&2
    SSH_RUN "$SUDO systemctl disable --now ioainet-mcp-gateway-push.timer" >/dev/null 2>&1 || true
    SSH_RUN "$SUDO sh -c 'rm -f /etc/systemd/system/ioainet-mcp-gateway-push.service /etc/systemd/system/ioainet-mcp-gateway-push.timer /usr/local/sbin/ioainet-mcp-gateway-push.sh /etc/ioainet/kuma-mcp-gateway-push-url'" >/dev/null 2>&1 || true
    SSH_RUN "$SUDO systemctl daemon-reload" >/dev/null 2>&1 || true
    if [ "$INSERTED" = 1 ]; then
      SSH_RUN "$SUDO docker stop kuma" >/dev/null 2>&1 || true
      [ "$BACKUP" = 1 ] && SSH_RUN "$SUDO sh -c 'cp -a $BK/kuma.db /opt/stacks/monitor/kuma-data/kuma.db'" >/dev/null 2>&1 || true
      start_kuma >/dev/null 2>&1 || true
      journal "rollback DB restored from $BK"
    fi
  fi
  exit "$rc"
}
trap cleanup EXIT

echo "[1/7] preflight"
SSH_RUN "command -v python3 >/dev/null && python3 -V"
SSH_RUN "$SUDO docker inspect -f '{{.State.Health.Status}}' mcp-gateway"
SSH_RUN "$SUDO docker inspect -f '{{.State.Health.Status}}' mcp-proxy"

echo "[2/7] backup DB -> $BK, stop kuma"
SSH_RUN "$SUDO sh -c 'umask 077; mkdir -p $BK && chmod 700 $BK'"
SSH_RUN "$SUDO docker stop kuma >/dev/null"
sleep 1
SSH_RUN "$SUDO sh -c 'cp -a /opt/stacks/monitor/kuma-data/kuma.db* $BK/ && chmod 600 $BK/kuma.db'"
BACKUP=1

echo "[3/7] insert push monitor"
cat > "$TMP/insert.py" <<PY
import sqlite3, sys
con=sqlite3.connect('/opt/stacks/monitor/kuma-data/kuma.db')
cur=con.cursor()
r=cur.execute("select id from monitor where name=?", ("$NAME",)).fetchone()
if r:
    print("EXISTS", r[0]); sys.exit(2)
cur.execute("insert into monitor (name,active,user_id,interval,type,push_token,method,maxretries,retry_interval,accepted_statuscodes_json,weight) values (?,?,?,?,?,?,?,?,?,?,?)", ("$NAME",1,1,60,'push',"$TOKEN",'GET',0,0,'["200-299"]',2000))
mid=cur.lastrowid
cur.execute("insert into monitor_notification (monitor_id,notification_id) select ?,id from notification where active=1 and is_default=1", (mid,))
if cur.rowcount==0:
    cur.execute("insert into monitor_notification (monitor_id,notification_id) values (?,1)", (mid,))
con.commit(); con.close(); print("INSERTED", mid)
PY
OUT="$(SSH_RUN "$SUDO python3 -" < "$TMP/insert.py")" || { echo "$OUT" >&2; exit 1; }
echo "$OUT"
MON_ID="${OUT#INSERTED }"; INSERTED=1

echo "[4/7] start kuma & test push endpoint"
start_kuma || { echo "kuma not healthy" >&2; exit 1; }
URL="http://127.0.0.1:3001/api/push/${TOKEN}?status=up&msg=OK&ping="
printf '%s' "$URL" | SSH_RUN "$SUDO docker exec -i kuma node -e 'let s=\"\";process.stdin.on(\"data\",c=>s+=c).on(\"end\",()=>{fetch(s.trim(),{signal:AbortSignal.timeout(5000)}).then(async r=>{const t=await r.text();console.error(\"push HTTP \"+r.status+\" \"+t.slice(0,160));process.exit(r.ok?0:1)}).catch(e=>{console.error(\"push err \"+e.message);process.exit(1)})});'"
# The above pipeline cannot both feed URL and script; send script via file copy into container stdin is not possible directly.
# Use node -e with URL via stdin (script is constant).
printf '%s' "$URL" | SSH_RUN "$SUDO docker exec -i kuma node -e 'let s=\"\";process.stdin.on(\"data\",c=>s+=c).on(\"end\",()=>{fetch(s.trim(),{signal:AbortSignal.timeout(5000)}).then(async r=>{const t=await r.text();console.error(\"push HTTP \"+r.status+\" \"+t.slice(0,160));process.exit(r.ok?0:1)}).catch(e=>{console.error(\"push err \"+e.message);process.exit(1)})});'"
sleep 2
cat > "$TMP/hb.py" <<PY
import sqlite3
con=sqlite3.connect('/opt/stacks/monitor/kuma-data/kuma.db')
r=con.execute("select status,msg from heartbeat where monitor_id=? order by id desc limit 1", ($MON_ID,)).fetchone()
print("HB", r[0] if r else 'none', (r[1] if r else '')[:80])
PY
HB="$(SSH_RUN "$SUDO python3 -" < "$TMP/hb.py")"
echo "$HB"
case "$HB" in "HB 1"*) :;; *) echo "push test heartbeat not UP" >&2; exit 1;; esac

echo "[5/7] install host script, secret URL, units"
SSH_RUN "$SUDO sh -c 'umask 077; cat > /usr/local/sbin/ioainet-mcp-gateway-push.sh && chmod 755 /usr/local/sbin/ioainet-mcp-gateway-push.sh'" < "$ROOT/scripts/ioainet-44-mcp-gateway-push-host.sh"
printf '%s' "http://127.0.0.1:3001/api/push/${TOKEN}" | SSH_RUN "$SUDO sh -c 'umask 077; cat > /etc/ioainet/kuma-mcp-gateway-push-url && chmod 600 /etc/ioainet/kuma-mcp-gateway-push-url'"
SSH_RUN "$SUDO test -x /usr/local/sbin/ioainet-mcp-gateway-push.sh"
SSH_RUN "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-mcp-gateway-push.service'" <<'EOF'
[Unit]
Description=Push heartbeat mcp-gateway to Uptime Kuma
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ioainet-mcp-gateway-push.sh
EOF
SSH_RUN "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-mcp-gateway-push.timer'" <<'EOF'
[Unit]
Description=Push heartbeat mcp-gateway every 30s

[Timer]
OnBootSec=30s
OnUnitActiveSec=30s
AccuracySec=5s
Persistent=false

[Install]
WantedBy=timers.target
EOF
SSH_RUN "$SUDO systemctl daemon-reload && $SUDO systemctl enable --now ioainet-mcp-gateway-push.timer && $SUDO systemctl start ioainet-mcp-gateway-push.service"

echo "[6/7] verify heartbeat & timer"
sleep 2
HB2="$(SSH_RUN "$SUDO python3 -" < "$TMP/hb.py")"
echo "$HB2"
SSH_RUN "systemctl is-active ioainet-mcp-gateway-push.timer; systemctl is-active ioainet-mcp-gateway-push.service || true"
case "$HB2" in "HB 1"*) :;; *) echo "heartbeat after install not UP" >&2; exit 1;; esac

echo "[7/7] OK: monitor id=$MON_ID name='$NAME', backup=$BK, token stored 600 (not printed)"
journal "monitor '$NAME' id=$MON_ID installed; backup=$BK; timer ioainet-mcp-gateway-push.timer active; token stored 600"
trap - EXIT
exit 0
