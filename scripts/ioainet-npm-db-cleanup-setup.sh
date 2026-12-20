#!/usr/bin/env bash
# NPM DB cleanup: remove soft-deleted junk rows id 2,6,7,8,9,10 (probe-403.invalid + *.conf.err duplicates)
# and stray *.conf.err files. Backup -> verify -> delete -> verify -> rollback on failure.
# Usage: bash scripts/ioainet-npm-db-cleanup-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
SSH_RUN() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO="sudo"; SSH_RUN "sudo -n true" </dev/null >/dev/null 2>&1 || SUDO=""
RUN="$SUDO sh -c"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/npm-db-cleanup-$TS"
DB="/var/lib/docker/volumes/npm_data/_data/database.sqlite"
CONF_DIR="/var/lib/docker/volumes/npm_data/_data/nginx/proxy_host"
TARGET_IDS="2,6,7,8,9,10"
BACKUP=0; CHANGED=0
cleanup() {
  rc=$?; set +e
  if [ "$rc" -ne 0 ] && [ "$CHANGED" = 1 ] && [ "$BACKUP" = 1 ]; then
    echo "FAIL: rollback (rc=$rc)" >&2
    SSH_RUN "$SUDO sh -c 'cp -a $BK/database.sqlite $DB && chmod 644 $DB'" >/dev/null 2>&1 || true
    SSH_RUN "$SUDO sh -c 'rm -f $CONF_DIR/*.conf.err'" >/dev/null 2>&1 || true
    SSH_RUN "$SUDO docker restart npm" >/dev/null 2>&1 || true
  fi
  exit "$rc"
}
trap cleanup EXIT

echo "[1/5] preflight"
SSH_RUN "$SUDO docker inspect -f '{{.State.Status}}' npm"
SSH_RUN "$SUDO python3 - <<'PY'
import sqlite3
db="${DB}"
PY" >/dev/null 2>&1 || true

echo "[2/5] backup DB + conf dir -> $BK"
SSH_RUN "$SUDO sh -c 'umask 077; mkdir -p $BK && chmod 700 $BK'"
cat > /tmp/npm-cleanup-backup.py <<PY
import sqlite3
s=sqlite3.connect("$DB"); d=sqlite3.connect("$BK/database.sqlite"); s.backup(d); d.close(); s.close()
PY
SSH_RUN "$SUDO python3 -" < /tmp/npm-cleanup-backup.py
SSH_RUN "$SUDO chmod 600 $BK/database.sqlite"
SSH_RUN "$SUDO sh -c 'cp -a $CONF_DIR $BK/proxy_host_conf'"
BACKUP=1

echo "[3/5] verify targets (soft-deleted junk) and active hosts"
cat > /tmp/npm-cleanup-verify.py <<PY
import sqlite3, json, sys
con=sqlite3.connect("$DB"); cur=con.cursor()
targets=[2,6,7,8,9,10]
rows={r[0]:(r[1],r[2],r[3]) for r in cur.execute("select id,domain_names,forward_host,is_deleted from proxy_host")}
for i in targets:
    if i not in rows:
        print("MISSING", i); sys.exit(1)
    dom,host,deleted=rows[i]
    if deleted != 1:
        print("NOT_DELETED", i, dom, deleted); sys.exit(1)
expected={11:"code.ioainet.io",12:"status.ioainet.io",13:"logs.ioainet.io",14:"beszel.ioainet.io"}
for i,dom in expected.items():
    r=rows.get(i)
    if not r or r[2]!=0 or dom not in r[0]:
        print("ACTIVE_MISSING", i, dom, r); sys.exit(1)
print("VERIFY_OK targets:", {i:rows[i][0] for i in targets}, "active:", {i:rows[i][0] for i in expected})
PY
SSH_RUN "$SUDO python3 -" < /tmp/npm-cleanup-verify.py

echo "[4/5] delete rows + *.conf.err; check integrity"
CHANGED=1
cat > /tmp/npm-cleanup-delete.py <<PY
import sqlite3
con=sqlite3.connect("$DB"); cur=con.cursor()
cur.execute("delete from proxy_host where id in ($TARGET_IDS) and is_deleted=1")
print("DELETED_ROWS", cur.rowcount)
con.commit()
print("INTEGRITY", cur.execute("pragma integrity_check").fetchone()[0])
print("LEFT_TOTAL", cur.execute("select count(*) from proxy_host").fetchone()[0], "ACTIVE", cur.execute("select count(*) from proxy_host where is_deleted=0").fetchone()[0])
con.close()
PY
SSH_RUN "$SUDO python3 -" < /tmp/npm-cleanup-delete.py
SSH_RUN "$SUDO sh -c 'rm -f $CONF_DIR/*.conf.err && ls $CONF_DIR'"

echo "[5/5] nginx test + container health"
SSH_RUN "$SUDO docker exec npm nginx -t 2>&1 | tail -2"
SSH_RUN "$SUDO docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' npm"
SSH_RUN "$SUDO python3 - <<PY
import sqlite3
con=sqlite3.connect('$DB'); cur=con.cursor()
print('FINAL', cur.execute('select id,domain_names,forward_host,is_deleted from proxy_host order by id').fetchall())
con.close()
PY"
trap - EXIT
echo "OK backup=$BK"
