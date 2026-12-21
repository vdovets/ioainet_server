#!/usr/bin/env bash
# host-watchdog debt: Kuma push monitor "host-watchdog (push)" (heartbeat every 60s);
# heartbeat script pushes UP/DOWN (timer inactive / service failed / cap alert younger than 1h);
# watchdog host script updated to write cap alert file; soak DRY_RUN timer 60s + auto-stop after 24h.
# Backup Kuma DB + old host script -> apply -> verify UP, simulated cap DOWN, recovery UP, soak active -> rollback on failure.
# Запуск: bash scripts/ioainet-host-watchdog-heartbeat-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true" </dev/null >/dev/null 2>&1 && SUDO="sudo -n" || true
[ -n "$SUDO" ] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/host-watchdog-heartbeat-$TS"
DB="/opt/stacks/monitor/kuma-data/kuma.db"
NAME="host-watchdog (push)"
TOK="$(openssl rand -hex 16)"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s host-watchdog-heartbeat: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0
rollback() {
  local rc=$?; set +e
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат host-watchdog-heartbeat (rc=$rc)" >&2
  ssh_run "$SUDO sh -c 'systemctl disable --now ioainet-host-watchdog-heartbeat.timer ioainet-host-watchdog-soak.timer ioainet-host-watchdog-soak-stop.timer 2>/dev/null || true; rm -f /etc/systemd/system/ioainet-host-watchdog-heartbeat.service /etc/systemd/system/ioainet-host-watchdog-heartbeat.timer /usr/local/sbin/ioainet-host-watchdog-heartbeat.sh /etc/ioainet/host-watchdog-heartbeat-url /etc/systemd/system/ioainet-host-watchdog-soak.service /etc/systemd/system/ioainet-host-watchdog-soak.timer /etc/systemd/system/ioainet-host-watchdog-soak-stop.service /etc/systemd/system/ioainet-host-watchdog-soak-stop.timer /usr/local/sbin/ioainet-host-watchdog-soak-stop.sh; systemctl daemon-reload'" >/dev/null 2>&1 || true
  ssh_run "$SUDO sh -c 'if [ -f \"$BK/ioainet-host-watchdog.sh.before\" ]; then cp -p \"$BK/ioainet-host-watchdog.sh.before\" /usr/local/sbin/ioainet-host-watchdog.sh; fi; rm -f /var/lib/ioainet-host-watchdog/last-alert'" >/dev/null 2>&1 || true
  ssh_run "$SUDO docker start kuma >/dev/null 2>&1 || true" || true
  ssh_run "$SUDO sh -c 'docker stop kuma >/dev/null 2>&1; cp -p $BK/kuma.db $DB && rm -f $DB-wal $DB-shm; docker start kuma >/dev/null 2>&1'" >/dev/null 2>&1 || true
  journal "rollback (backup=$BK)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/9] Preflight + backup $BK"
ssh_run "$SUDO test -s '$DB'" || die "нет Kuma DB"
ssh_run "$SUDO test -f /usr/local/sbin/ioainet-host-watchdog.sh" || die "нет watchdog script"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"; cp -p /usr/local/sbin/ioainet-host-watchdog.sh \"$BK/ioainet-host-watchdog.sh.before\"'"
ssh_run "$SUDO docker stop kuma >/dev/null" || true
ssh_run "$SUDO sh -c 'cp -p $DB $BK/kuma.db; chmod 600 $BK/kuma.db'" || { ssh_run "$SUDO docker start kuma >/dev/null 2>&1 || true"; die "бэкап Kuma DB не удался"; }
ARMED=1

echo "[2/9] Push-монитор '$NAME' в Kuma"
cat > "$TMPD/ins.py" <<'PY'
import sqlite3, sys
db, name, token = sys.argv[1], sys.argv[2], sys.argv[3]
con = sqlite3.connect(db); cur = con.cursor()
r = cur.execute("select id from monitor where name=?", (name,)).fetchone()
if r:
    print("EXISTS", r[0]); sys.exit(0)
cur.execute("insert into monitor (name,active,user_id,interval,type,push_token,method,maxretries,retry_interval,accepted_statuscodes_json,weight) values (?,?,?,?,?,?,?,?,?,?,?)", (name,1,1,180,'push',token,'GET',0,0,'["200-299"]',2000))
mid = cur.lastrowid
# Notification link intentionally omitted while SMTP Hostkey is blocked: a synchronous email
# notification attempt made /api/push?status=down hang and the push timed out. Monitor still
# turns DOWN in Kuma UI; link default email notification once SMTP/relay is working.
con.commit(); con.close(); print("INSERTED", mid)
PY
INS_OUT="$(ssh_run "$SUDO python3 - '$DB' '$NAME' '$TOK'" < "$TMPD/ins.py")"
echo "$INS_OUT"
MID="$(printf '%s\n' "$INS_OUT" | awk '/^INSERTED/{print $2}')"
if echo "$INS_OUT" | grep -q '^EXISTS'; then MID="$(printf '%s' "$INS_OUT" | awk '{print $2}')"; fi
[ -n "$MID" ] || die "не получен id монитора"
ssh_run "$SUDO docker start kuma >/dev/null"
for i in $(seq 1 40); do
  ssh_run "$SUDO docker exec kuma node -e \"fetch('http://127.0.0.1:3001/').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\"" >/dev/null 2>&1 && break
  sleep 1
done
# token: for EXISTING monitor read from DB
if echo "$INS_OUT" | grep -q '^EXISTS'; then
  TOK="$(ssh_run "$SUDO python3 -c \"import sqlite3;print(sqlite3.connect('$DB').execute('select push_token from monitor where id=?',($MID,)).fetchone()[0])\"" | tr -d '\r\n')"
fi

echo "[3/9] Host-скрипты + URL(600)"
ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-host-watchdog.sh; chmod 700 /usr/local/sbin/ioainet-host-watchdog.sh; chown root:root /usr/local/sbin/ioainet-host-watchdog.sh'" < "$ROOT/scripts/ioainet-host-watchdog-host.sh"
ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-host-watchdog-heartbeat.sh; chmod 755 /usr/local/sbin/ioainet-host-watchdog-heartbeat.sh'" < "$ROOT/scripts/ioainet-host-watchdog-heartbeat-host.sh"
ssh_run "$SUDO bash -n /usr/local/sbin/ioainet-host-watchdog.sh && $SUDO bash -n /usr/local/sbin/ioainet-host-watchdog-heartbeat.sh"
printf '%s' "http://127.0.0.1:3001/api/push/$TOK" | ssh_run "$SUDO sh -c 'umask 077; cat > /etc/ioainet/host-watchdog-heartbeat-url; chmod 600 /etc/ioainet/host-watchdog-heartbeat-url'"

echo "[4/9] systemd units: heartbeat 60s; soak DRY_RUN 60s; soak-stop через 24ч"
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-host-watchdog-heartbeat.service'" <<'EOS'
[Unit]
Description=ioainet host-watchdog heartbeat push to Kuma
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ioainet-host-watchdog-heartbeat.sh
TimeoutStartSec=20
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=strict
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_UNIX
EOS
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-host-watchdog-heartbeat.timer'" <<'EOS'
[Unit]
Description=Run ioainet host-watchdog heartbeat every 60s

[Timer]
OnBootSec=120s
OnUnitActiveSec=60s
AccuracySec=5s
Persistent=false
Unit=ioainet-host-watchdog-heartbeat.service

[Install]
WantedBy=timers.target
EOS
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-host-watchdog-soak.service'" <<'EOS'
[Unit]
Description=ioainet host-watchdog DRY_RUN soak (24h)
After=docker.service
Requires=docker.service

[Service]
Type=oneshot
User=root
Environment=WATCHDOG_DRY_RUN=1
Environment=WATCHDOG_STATE_DIR=/var/lib/ioainet-host-watchdog-soak
ExecStart=/usr/local/sbin/ioainet-host-watchdog.sh
TimeoutStartSec=25
StateDirectory=ioainet-host-watchdog-soak
StateDirectoryMode=0750
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=strict
ReadWritePaths=/var/lib/ioainet-host-watchdog-soak
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_UNIX
EOS
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-host-watchdog-soak.timer'" <<'EOS'
[Unit]
Description=Run ioainet host-watchdog DRY_RUN soak every 60s until 24h stop timer

[Timer]
OnBootSec=150s
OnUnitActiveSec=60s
AccuracySec=5s
Persistent=false
Unit=ioainet-host-watchdog-soak.service

[Install]
WantedBy=timers.target
EOS
ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-host-watchdog-soak-stop.sh; chmod 755 /usr/local/sbin/ioainet-host-watchdog-soak-stop.sh'" <<'EOS'
#!/usr/bin/env bash
set -uo pipefail
D=/var/lib/ioainet-host-watchdog-soak
mkdir -p "$D"
START="$(cat "$D/start" 2>/dev/null || echo 0)"
NOW="$(date +%s)"
LOG="$(journalctl -u ioainet-host-watchdog-soak.service --since "@$START" --no-pager -o cat 2>/dev/null || true)"
TOTAL="$(printf '%s\n' "$LOG" | grep -c 'host-watchdog:' || true)"
DRY="$(printf '%s\n' "$LOG" | grep -c 'DRY_RUN:' || true)"
ERR="$(printf '%s\n' "$LOG" | grep -c ' err ' || true)"
ALERT="$(printf '%s\n' "$LOG" | grep -c 'ALERT' || true)"
printf '{"finished_at":"%s","seconds":%s,"lines":%s,"dry_run":%s,"errors":%s,"alerts":%s}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$((NOW-START))" "$TOTAL" "$DRY" "$ERR" "$ALERT" > "$D/result.json"
systemctl disable --now ioainet-host-watchdog-soak.timer >/dev/null 2>&1 || true
EOS
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-host-watchdog-soak-stop.service'" <<'EOS'
[Unit]
Description=Stop ioainet host-watchdog DRY_RUN soak and record result
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ioainet-host-watchdog-soak-stop.sh
EOS
ssh_run "$SUDO sh -c 'cat > /etc/systemd/system/ioainet-host-watchdog-soak-stop.timer'" <<'EOS'
[Unit]
Description=Stop soak after 24h
[Timer]
OnActiveSec=24h
AccuracySec=1m
Unit=ioainet-host-watchdog-soak-stop.service
[Install]
WantedBy=timers.target
EOS
ssh_run "$SUDO systemctl daemon-reload"
ssh_run "$SUDO systemctl enable --now ioainet-host-watchdog-heartbeat.timer"
ssh_run "$SUDO sh -c 'install -d -m 750 -o root -g root /var/lib/ioainet-host-watchdog-soak; date +%s > /var/lib/ioainet-host-watchdog-soak/start'"
ssh_run "$SUDO systemctl enable --now ioainet-host-watchdog-soak.timer ioainet-host-watchdog-soak-stop.timer"

echo "[5/9] Heartbeat UP в Kuma"
ssh_run "$SUDO systemctl start ioainet-host-watchdog-heartbeat.service"
hb_get() {
  ssh_run "$SUDO python3 - '$DB' '$NAME'" <<'PY'
import sqlite3,sys
con=sqlite3.connect(sys.argv[1])
r=con.execute("select h.status,h.msg from heartbeat h join monitor m on m.id=h.monitor_id where m.name=? order by h.id desc limit 1",(sys.argv[2],)).fetchone()
print((r[0] if r else 'none'), ((r[1] or '')[:80] if r else ''))
PY
}
HB="none"
for i in $(seq 1 15); do HB="$(hb_get)"; case "$HB" in "1 "*) break;; esac; sleep 1; done
echo "HB: $HB"
case "$HB" in "1 "*) :;; *) die "heartbeat не UP: $HB";; esac

echo "[6/9] Тест cap-алерта: alert-файл → DOWN, удаление → UP"
ssh_run "$SUDO sh -c 'printf \"%s %s\\n\" \"$(date +%s)\" selftest > /var/lib/ioainet-host-watchdog/last-alert'"
ssh_run "$SUDO systemctl start ioainet-host-watchdog-heartbeat.service"
st=""; for i in $(seq 1 15); do st="$(hb_get | awk '{print $1}')"; [ "$st" = "0" ] && break; sleep 1; done
echo "HB after alert: $st"
[ "$st" = "0" ] || die "Kuma не получил DOWN при cap-алерте (status=$st)"
ssh_run "$SUDO rm -f /var/lib/ioainet-host-watchdog/last-alert"
ssh_run "$SUDO systemctl start ioainet-host-watchdog-heartbeat.service"
HB=""; for i in $(seq 1 15); do HB="$(hb_get)"; case "$HB" in "1 "*) break;; esac; sleep 1; done
echo "HB after clear: $HB"
case "$HB" in "1 "*) :;; *) die "heartbeat не вернулся в UP: $HB";; esac

echo "[7/9] Soak: первый запуск DRY_RUN + активные таймеры"
ssh_run "$SUDO systemctl start ioainet-host-watchdog-soak.service"
ssh_run "$SUDO systemctl is-active ioainet-host-watchdog-soak.timer ioainet-host-watchdog-soak-stop.timer ioainet-host-watchdog-heartbeat.timer" | tr '\n' ' '; echo
ssh_run "$SUDO systemctl is-active ioainet-host-watchdog.timer" | grep -q '^active$' || die "основной timer не active"
ssh_run "$SUDO journalctl -u ioainet-host-watchdog-soak.service -n 5 --no-pager -o cat" || true

echo "[8/9] Права/состояние"
ssh_run "$SUDO sh -c 'systemctl list-timers ioainet-host-watchdog-heartbeat.timer ioainet-host-watchdog-soak.timer ioainet-host-watchdog-soak-stop.timer --no-pager | tail -5; ls -la /etc/ioainet/host-watchdog-heartbeat-url'"

echo "[9/9] Готово; бэкап $BK"
DONE=1
journal "host-watchdog heartbeat Kuma monitor id=$MID active (60s), cap->DOWN tested, soak DRY_RUN timer 60s + auto-stop 24h enabled; backup=$BK"
echo "ГОТОВО: host-watchdog heartbeat+cap-алерт Kuma; soak DRY_RUN запущен (авто-стоп 24ч); бэкап $BK"
