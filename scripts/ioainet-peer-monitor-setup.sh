#!/usr/bin/env bash
# Решение владельца 21.12: два сервера мониторят друг друга (Kuma push на каждом).
# new VPS (212.108.82.12) → проверяет old host (82.23.177.216): tcp 443/2222 + https://offlinenet.io (2xx-4xx).
# old host → проверяет new VPS: tcp 443/2222 + https://core.ioainet.io (2xx-4xx).
# Каждый пишет heartbeat в СВОЮ Kuma (push-монитор с уведомлением по умолчанию).
# Бэкап БД → stop Kuma → insert push monitor → start Kuma → push-тест → host script+URL(600)+timer → heartbeat UP.
# Запуск: bash scripts/ioainet-peer-monitor-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NEW_SSH=(ssh -p 2222 -i /root/ioainet_server_key -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no ioainet@212.108.82.12)
OLD_SSH=(ssh -p 2222 -i /workspace/ops/ssh/id_ed25519_stratum -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no agent@172.20.0.1)
TS="$(date -u +%Y%m%dT%H%M%SZ)"
TOK_OLDHOST="$(openssl rand -hex 16)"   # monitor on NEW VPS for OLD host
TOK_NEWVPS="$(openssl rand -hex 16)"    # monitor on OLD host for NEW VPS
TMPD="$(mktemp -d)"; umask 077
new() { "${NEW_SSH[@]}" "$@"; }
old() { "${OLD_SSH[@]}" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s peer-monitor: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
NEW_CHANGED=0; OLD_CHANGED=0; DONE=0
rollback() {
  local rc=$?; set +e
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат peer-monitor (rc=$rc)" >&2
  if [ "$NEW_CHANGED" = 1 ]; then
    new "sudo -n sh -c 'systemctl disable --now ioainet-peer-check.timer 2>/dev/null; rm -f /etc/systemd/system/ioainet-peer-check.service /etc/systemd/system/ioainet-peer-check.timer /usr/local/sbin/ioainet-peer-check.sh /etc/ioainet/kuma-old-host-push-url; systemctl daemon-reload'" || true
    new "sudo -n sh -c 'docker stop kuma >/dev/null 2>&1; cp -p /opt/backups/peer-monitor-$TS/kuma-new.db /opt/stacks/monitor/kuma-data/kuma.db; rm -f /opt/stacks/monitor/kuma-data/kuma.db-wal /opt/stacks/monitor/kuma-data/kuma.db-shm; docker start kuma >/dev/null 2>&1'" || true
  fi
  if [ "$OLD_CHANGED" = 1 ]; then
    old "sudo -n sh -c 'systemctl disable --now ioainet-peer-check.timer 2>/dev/null; rm -f /etc/systemd/system/ioainet-peer-check.service /etc/systemd/system/ioainet-peer-check.timer /usr/local/sbin/ioainet-peer-check.sh /root/.ioainet-peer-push-url; systemctl daemon-reload'" || true
    old "sudo -n sh -c 'docker stop kuma >/dev/null 2>&1; cp -p /opt/backups/peer-monitor-$TS/kuma-old.db /opt/stacks/monitor/kuma/kuma.db; rm -f /opt/stacks/monitor/kuma/kuma.db-wal /opt/stacks/monitor/kuma/kuma.db-shm; docker start kuma >/dev/null 2>&1'" || true
  fi
  journal "rollback (backup /opt/backups/peer-monitor-$TS)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight"
new "sudo -n true" >/dev/null && old "sudo -n true" >/dev/null || die "нет sudo на одном из серверов"
new "sudo -n test -s /opt/stacks/monitor/kuma-data/kuma.db" || die "нет Kuma DB на new VPS"
old "sudo -n test -s /opt/stacks/monitor/kuma/kuma.db" || die "нет Kuma DB на old host"

echo "[2/8] Бэкап Kuma DB обоих хостов → /opt/backups/peer-monitor-$TS"
new "sudo -n sh -c 'umask 077; mkdir -p /opt/backups/peer-monitor-$TS; docker stop kuma >/dev/null; cp -p /opt/stacks/monitor/kuma-data/kuma.db /opt/backups/peer-monitor-$TS/kuma-new.db; chmod 600 /opt/backups/peer-monitor-$TS/kuma-new.db'"
NEW_CHANGED=1
old "sudo -n sh -c 'umask 077; mkdir -p /opt/backups/peer-monitor-$TS; docker stop kuma >/dev/null; cp -p /opt/stacks/monitor/kuma/kuma.db /opt/backups/peer-monitor-$TS/kuma-old.db; chmod 600 /opt/backups/peer-monitor-$TS/kuma-old.db'"
OLD_CHANGED=1

echo "[3/8] Push-мониторы в Kuma (вставка в SQLite при остановленной Kuma)"
cat > "$TMPD/ins.py" <<'PY'
import sqlite3, sys
db, name, token = sys.argv[1], sys.argv[2], sys.argv[3]
con = sqlite3.connect(db)
cur = con.cursor()
if cur.execute("select id from monitor where name=?", (name,)).fetchone():
    print("EXISTS"); con.close(); sys.exit(0)
cur.execute("insert into monitor (name,active,user_id,interval,type,push_token,method,maxretries,retry_interval,accepted_statuscodes_json,weight) values (?,?,?,?,?,?,?,?,?,?,?)", (name,1,1,60,'push',token,'GET',0,0,'["200-299"]',2000))
mid = cur.lastrowid
cur.execute("insert into monitor_notification (monitor_id,notification_id) select ?,id from notification where active=1 and is_default=1", (mid,))
if cur.rowcount == 0:
    cur.execute("insert into monitor_notification (monitor_id,notification_id) values (?,1)", (mid,))
con.commit(); con.close(); print("INSERTED", mid)
PY
new "sudo -n python3 - /opt/stacks/monitor/kuma-data/kuma.db 'old-host (peer)' '$TOK_OLDHOST'" < "$TMPD/ins.py"
old "sudo -n python3 - /opt/stacks/monitor/kuma/kuma.db 'ioainet-vps (peer)' '$TOK_NEWVPS'" < "$TMPD/ins.py"

echo "[4/8] Старт Kuma и push-тест"
new "sudo -n docker start kuma >/dev/null"
old "sudo -n docker start kuma >/dev/null"
wait_kuma() { local fn="$1" i; for i in $(seq 1 40); do $fn "sudo -n docker exec kuma node -e \"fetch('http://127.0.0.1:3001/').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\"" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }
wait_kuma new || die "Kuma new не поднялась"
wait_kuma old || die "Kuma old не поднялась"
push_url() { local fn="$1" url="$2"; printf '%s' "$url" | $fn "sudo -n docker exec -i kuma node -e '
let s=\"\";process.stdin.on(\"data\",c=>s+=c).on(\"end\",()=>{fetch(s.trim(),{signal:AbortSignal.timeout(5000)}).then(async r=>{if(!r.ok){console.error(await r.text());process.exit(1)}process.exit(0)}).catch(e=>{console.error(e.message);process.exit(1)})});'"; }
push_url new "http://127.0.0.1:3001/api/push/$TOK_OLDHOST?status=up&msg=OK&ping=" || die "push new Kuma"
push_url old "http://127.0.0.1:3001/api/push/$TOK_NEWVPS?status=up&msg=OK&ping=" || die "push old Kuma"

echo "[5/8] Host-скрипты проверки peer + URL(600)"
new "sudo -n sh -c 'cat > /usr/local/sbin/ioainet-peer-check.sh; chmod 755 /usr/local/sbin/ioainet-peer-check.sh'" <<'EOS'
#!/usr/bin/env bash
# new VPS проверяет old host (82.23.177.216): tcp 443/2222 + https://offlinenet.io (2xx-4xx)
set -uo pipefail
BASE="$(tr -d '\r\n' < /etc/ioainet/kuma-old-host-push-url)"
fail=""
timeout 5 bash -c '</dev/tcp/82.23.177.216/443' >/dev/null 2>&1 || fail="${fail} tcp443"
timeout 5 bash -c '</dev/tcp/82.23.177.216/2222' >/dev/null 2>&1 || fail="${fail} tcp2222"
code="$(curl -sk -m 10 -o /dev/null -w '%{http_code}' https://offlinenet.io || echo 000)"
case "$code" in 2??|3??|4??) ;; *) fail="${fail} https=${code}";; esac
if [ -z "$fail" ]; then st=up; msg=OK; else st=down; msg="$(printf '%s' "$fail" | sed 's/ /%20/g')"; fi
printf '%s' "${BASE}?status=${st}&msg=${msg}&ping=" | docker exec -i kuma node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{fetch(s.trim(),{signal:AbortSignal.timeout(5000)}).then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))});'
EOS
printf '%s' "http://127.0.0.1:3001/api/push/$TOK_OLDHOST" | new "sudo -n sh -c 'umask 077; cat > /etc/ioainet/kuma-old-host-push-url; chmod 600 /etc/ioainet/kuma-old-host-push-url'"
old "sudo -n sh -c 'cat > /usr/local/sbin/ioainet-peer-check.sh; chmod 755 /usr/local/sbin/ioainet-peer-check.sh'" <<'EOS'
#!/usr/bin/env bash
# old host проверяет new VPS (212.108.82.12): tcp 443/2222 + https://core.ioainet.io (2xx-4xx)
set -uo pipefail
BASE="$(tr -d '\r\n' < /root/.ioainet-peer-push-url)"
fail=""
timeout 5 bash -c '</dev/tcp/212.108.82.12/443' >/dev/null 2>&1 || fail="${fail} tcp443"
timeout 5 bash -c '</dev/tcp/212.108.82.12/2222' >/dev/null 2>&1 || fail="${fail} tcp2222"
code="$(curl -sk -m 10 -o /dev/null -w '%{http_code}' https://core.ioainet.io || echo 000)"
case "$code" in 2??|3??|4??) ;; *) fail="${fail} https=${code}";; esac
if [ -z "$fail" ]; then st=up; msg=OK; else st=down; msg="$(printf '%s' "$fail" | sed 's/ /%20/g')"; fi
printf '%s' "${BASE}?status=${st}&msg=${msg}&ping=" | docker exec -i kuma node -e '
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{fetch(s.trim(),{signal:AbortSignal.timeout(5000)}).then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))});'
EOS
printf '%s' "http://127.0.0.1:3001/api/push/$TOK_NEWVPS" | old "sudo -n sh -c 'umask 077; cat > /root/.ioainet-peer-push-url; chmod 600 /root/.ioainet-peer-push-url'"

echo "[6/8] systemd units (timer 60s) на обоих серверах"
unit_files() {
  cat <<'EOS'
[Unit]
Description=ioainet peer monitor (two servers check each other)
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ioainet-peer-check.sh
EOS
}
timer_files() {
  cat <<'EOS'
[Unit]
Description=ioainet peer monitor every 60s

[Timer]
OnBootSec=30s
OnUnitActiveSec=60s
AccuracySec=5s
Persistent=false

[Install]
WantedBy=timers.target
EOS
}
new "sudo -n sh -c 'cat > /etc/systemd/system/ioainet-peer-check.service'" < <(unit_files)
new "sudo -n sh -c 'cat > /etc/systemd/system/ioainet-peer-check.timer'" < <(timer_files)
old "sudo -n sh -c 'cat > /etc/systemd/system/ioainet-peer-check.service'" < <(unit_files)
old "sudo -n sh -c 'cat > /etc/systemd/system/ioainet-peer-check.timer'" < <(timer_files)
new "sudo -n systemctl daemon-reload && sudo -n systemctl enable --now ioainet-peer-check.timer && sudo -n systemctl start ioainet-peer-check.service"
old "sudo -n systemctl daemon-reload && sudo -n systemctl enable --now ioainet-peer-check.timer && sudo -n systemctl start ioainet-peer-check.service"

echo "[7/8] Проверка heartbeat UP в обеих Kuma"
sleep 2
hb_script='import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);r=c.execute("select h.status,h.msg from heartbeat h join monitor m on m.id=h.monitor_id where m.name=? order by h.id desc limit 1",(sys.argv[2],)).fetchone();print(r[0] if r else "none",(r[1] or "")[:80]);sys.exit(0 if r and r[0]==1 else 1)'
new "sudo -n python3 - /opt/stacks/monitor/kuma-data/kuma.db 'old-host (peer)'" <<< "$hb_script" | tee "$TMPD/hb-new" || die "heartbeat new не UP"
old "sudo -n python3 - /opt/stacks/monitor/kuma/kuma.db 'ioainet-vps (peer)'" <<< "$hb_script" | tee "$TMPD/hb-old" || die "heartbeat old не UP"
new "sudo -n systemctl is-active ioainet-peer-check.timer" | grep -q active || die "timer new не active"
old "sudo -n systemctl is-active ioainet-peer-check.timer" | grep -q active || die "timer old не active"

echo "[8/8] OK"
DONE=1
journal "peer monitors installed: new VPS->old host (Kuma new), old host->new VPS (Kuma old); timers active; backup=/opt/backups/peer-monitor-$TS"
echo "ГОТОВО: перекрёстный мониторинг установлен; бэкап /opt/backups/peer-monitor-$TS"
