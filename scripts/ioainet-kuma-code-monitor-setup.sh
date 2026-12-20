#!/usr/bin/env bash
# Add Uptime Kuma HTTP monitor "code (NPM)": https://code.ioainet.io -> 302 (NPM Access/SSO redirect), accepted 200-399,403.
# Backup Kuma DB -> stop kuma -> insert monitor + notification link -> start kuma -> verify heartbeat UP; rollback on failure.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
SSH_RUN() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO="sudo"; SSH_RUN "sudo -n true" </dev/null >/dev/null 2>&1 || SUDO=""
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/46-kuma-code-$TS"
DB="/opt/stacks/monitor/kuma-data/kuma.db"
NAME="code (NPM)"
ROLLED=0; BACKUP=0; STOPPED=0
rollback() {
  rc=$?; set +e
  if [ "$rc" -ne 0 ] && [ "$BACKUP" = 1 ] && [ "$ROLLED" = 0 ]; then
    ROLLED=1; echo "FAIL: rollback (rc=$rc)" >&2
    SSH_RUN "$SUDO docker stop kuma" >/dev/null 2>&1 || true
    SSH_RUN "$SUDO sh -c 'cp -a $BK/kuma.db $DB && chown 1000:1000 $DB 2>/dev/null || true'" >/dev/null 2>&1 || true
    SSH_RUN "$SUDO docker start kuma" >/dev/null 2>&1 || true
  fi
  exit "$rc"
}
trap rollback EXIT
SSH_RUN "$SUDO sh -c 'umask 077; mkdir -p $BK && chmod 700 $BK'"
cat > /tmp/kuma-code-backup.py <<PY
import sqlite3
s=sqlite3.connect("$DB"); d=sqlite3.connect("$BK/kuma.db"); s.backup(d); d.close(); s.close()
PY
SSH_RUN "$SUDO python3 -" < /tmp/kuma-code-backup.py
SSH_RUN "$SUDO chmod 600 $BK/kuma.db"
BACKUP=1
cat > /tmp/kuma-code-insert.py <<PY
import sqlite3, sys
con=sqlite3.connect("$DB"); cur=con.cursor()
r=cur.execute("select id from monitor where name=?", ("$NAME",)).fetchone()
if r:
    print("EXISTS", r[0]); sys.exit(0)
cur.execute("insert into monitor (name,active,user_id,interval,url,type,method,maxretries,retry_interval,accepted_statuscodes_json,ignore_tls,upside_down) values (?,?,?,?,?,?,?,?,?,?,?,?)",
  ("$NAME",1,1,60,"https://code.ioainet.io","http","GET",0,60,'["200-399","403"]',0,0))
mid=cur.lastrowid
cur.execute("insert into monitor_notification (monitor_id,notification_id) select ?,id from notification where active=1 and is_default=1", (mid,))
if cur.rowcount==0: cur.execute("insert into monitor_notification (monitor_id,notification_id) values (?,1)",(mid,))
con.commit(); con.close(); print("INSERTED", mid)
PY
SSH_RUN "$SUDO docker stop kuma" >/dev/null; STOPPED=1
OUT="$(SSH_RUN "$SUDO python3 -" < /tmp/kuma-code-insert.py)"
echo "$OUT"
SSH_RUN "$SUDO docker start kuma" >/dev/null
for i in $(seq 1 40); do
  h="$(SSH_RUN "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' kuma" 2>/dev/null || echo x)"
  [ "$h" = "healthy" ] && break
  sleep 2
done
echo "kuma health=$h"
if echo "$OUT" | grep -q "^EXISTS"; then
  echo "monitor already exists ($OUT)"; trap - EXIT; exit 0
fi
MID="$(echo "$OUT" | awk '/^INSERTED/{print $2}')"
[ -n "$MID" ] || { echo "no monitor id" >&2; exit 1; }
HB="none"
for i in $(seq 1 40); do
  cat > /tmp/kuma-code-hb.py <<PY
import sqlite3
con=sqlite3.connect("$DB")
r=con.execute("select status,msg from heartbeat where monitor_id=? order by id desc limit 1", ($MID,)).fetchone()
print("HB", r[0] if r else 'none', (r[1] if r else '')[:80])
PY
  HB="$(SSH_RUN "$SUDO python3 -" < /tmp/kuma-code-hb.py)"
  case "$HB" in "HB 1"*) break;; esac
  sleep 2
done
echo "$HB"
case "$HB" in "HB 1"*) :;; *) echo "monitor not UP" >&2; exit 1;; esac
SSH_RUN "$SUDO python3 - <<PY
import sqlite3
con=sqlite3.connect('$DB')
print('MONITORS', con.execute('select id,name,type,url,active,accepted_statuscodes_json from monitor order by id').fetchall())
PY"
trap - EXIT
echo "OK monitor id=$MID backup=$BK"
