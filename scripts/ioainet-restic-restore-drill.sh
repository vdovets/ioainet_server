#!/usr/bin/env bash
# 3.3.2: restore-drill из offsite-репозитория Яндекс Диска (rclone:yd:ioainet-backups/restic):
#   restic restore latest в отдельный каталог /opt/backups/restore-drill/<TS>;
#   проверка MANIFEST sha256, целостности SQLite (Authelia, NPM), наличия portainer.db,
#   portal/html и конфига Authelia в tar; каталог удаляется после проверки; итог — в статус/журнал.
# Запуск: systemd-таймер ежемесячно (1-е число 04:30 Europe/Moscow) или вручную root.
set -euo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

REMOTE_REPO=${REMOTE_REPO:-rclone:yd:ioainet-backups/restic}
RESTIC_PASS_FILE=${RESTIC_PASS_FILE:-/root/.restic-pass}
RCLONE_CONF=${RCLONE_CONF:-/etc/ioainet/rclone.conf}
DRILL_ROOT=${DRILL_ROOT:-/opt/backups/restore-drill}
STATUS_FILE=${STATUS_FILE:-/var/lib/ioainet/restore-drill-status.json}
LOG_FILE=${LOG_FILE:-/var/log/ioainet-restic.log}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
DEST="$DRILL_ROOT/$TS"
START_EPOCH=$(date +%s)
SNAPSHOT_ID=""
STEP="init"
export RESTIC_PASSWORD_FILE="$RESTIC_PASS_FILE"
export RCLONE_CONFIG="$RCLONE_CONF"

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG_FILE"; logger -t ioainet-restic -- "$*" 2>/dev/null || true; printf '%s\n' "$*"; }
write_status() { # write_status <ok|fail> <rc>
  printf '{"time":"%s","status":"%s","rc":%s,"step":"%s","snapshot":"%s","elapsed_s":%s}\n' "$TS" "$1" "$2" "$STEP" "$SNAPSHOT_ID" "$(( $(date +%s) - START_EPOCH ))" > "$STATUS_FILE.tmp" 2>/dev/null || true
  mv "$STATUS_FILE.tmp" "$STATUS_FILE" 2>/dev/null || true
  chmod 644 "$STATUS_FILE" 2>/dev/null || true
}
on_exit() {
  local rc=$?
  set +e
  rm -rf "$DEST" 2>/dev/null || true
  if [ "$rc" -eq 0 ]; then
    write_status ok 0
    log "restore-drill OK: snapshot=$SNAPSHOT_ID elapsed=$(( $(date +%s) - START_EPOCH ))s (RTO-наблюдение)"
  else
    write_status fail "$rc"
    log "restore-drill FAIL: step=$STEP rc=$rc ts=$TS"
  fi
  set -e
}
trap on_exit EXIT

STEP="preflight"
[ -s "$RESTIC_PASS_FILE" ] || { log "нет $RESTIC_PASS_FILE"; exit 10; }
[ -s "$RCLONE_CONF" ] || { log "нет $RCLONE_CONF"; exit 10; }
command -v restic >/dev/null || { log "нет restic"; exit 11; }
mkdir -p "$DRILL_ROOT"; chmod 700 "$DRILL_ROOT"

STEP="restore-remote"
log "restore-drill: восстановление последнего снимка с Яндекс Диска в $DEST"
restic -r "$REMOTE_REPO" restore latest --target "$DEST" --quiet
SNAPSHOT_ID="$(restic -r "$REMOTE_REPO" snapshots --json --latest 1 | python3 -c 'import json,sys; l=json.load(sys.stdin); print(l[-1]["short_id"] if l else "")')"
BASE="$(find "$DEST" -type d -name current | head -1)"
[ -n "$BASE" ] || { log "в восстановленном дереве нет каталога current"; exit 20; }
log "восстановлено: $BASE"

STEP="verify"
( cd "$BASE" && sha256sum -c MANIFEST.sha256 >/dev/null )
python3 - "$BASE" <<'PY'
import os, sqlite3, sys, tarfile
base = sys.argv[1]
for name in ("auth-db.sqlite3", "npm-database.sqlite3"):
    p = os.path.join(base, name)
    if not os.path.isfile(p) or os.path.getsize(p) == 0:
        raise SystemExit("нет/пуст " + name)
    c = sqlite3.connect("file:" + p + "?mode=ro", uri=True)
    r = c.execute("pragma integrity_check").fetchone()[0]
    try:
        fk = c.execute("pragma foreign_key_check").fetchall()
    except Exception:
        fk = []
    c.close()
    if r != "ok":
        raise SystemExit("integrity_check " + name + ": " + r)
    if fk:
        print("WARN " + name + " foreign_key_check rows=" + str(len(fk)))
    print(name + ": integrity=ok")
for name in ("beszel-db.sqlite3", "beszel-auxiliary-db.sqlite3", "kuma-db.sqlite3"):
    p = os.path.join(base, name)
    if not os.path.isfile(p) or os.path.getsize(p) == 0:
        if name == "beszel-db.sqlite3":
            raise SystemExit("нет/пуст " + name + " (Beszel развёрнут — online-backup обязателен)")
        print(name + ": отсутствует (пропуск)")
        continue
    c = sqlite3.connect("file:" + p + "?mode=ro", uri=True)
    r = c.execute("pragma integrity_check").fetchone()[0]
    try:
        fk = c.execute("pragma foreign_key_check").fetchall()
    except Exception:
        fk = []
    c.close()
    if r != "ok":
        raise SystemExit("integrity_check " + name + ": " + r)
    if fk:
        print("WARN " + name + " foreign_key_check rows=" + str(len(fk)))
    print(name + ": integrity=ok")
need = ["opt-stacks.tar.gz", "portainer-data.tar.gz", "npm-letsencrypt.tar.gz", "npm-data-files.tar.gz", "MANIFEST.sha256"]
for n in need:
    p = os.path.join(base, n)
    if not os.path.isfile(p) or os.path.getsize(p) == 0:
        raise SystemExit("нет/пуст " + n)
with tarfile.open(os.path.join(base, "opt-stacks.tar.gz")) as t:
    names = t.getnames()
    if not any("portal/html/index.html" in n for n in names):
        raise SystemExit("в opt-stacks.tar.gz нет portal/html/index.html")
    if not any("auth/configuration.yml" in n for n in names):
        raise SystemExit("в opt-stacks.tar.gz нет auth/configuration.yml")
    bad = [n for n in names if "monitor/kuma-data/kuma.db" in n or "beszel/data/data.db" in n or "beszel/data/auxiliary.db" in n]
    if bad:
        raise SystemExit("в opt-stacks.tar.gz попали SQLite-файлы Kuma/Beszel: " + str(bad[:3]))
with tarfile.open(os.path.join(base, "portainer-data.tar.gz")) as t:
    if not any(n.endswith("portainer.db") for n in t.getnames()):
        raise SystemExit("в portainer-data.tar.gz нет portainer.db")
with tarfile.open(os.path.join(base, "npm-letsencrypt.tar.gz")) as t:
    if not any("/live/" in ("/" + n) for n in t.getnames()):
        raise SystemExit("в npm-letsencrypt.tar.gz нет live/")
print("tar checks: opt-stacks (portal+auth), portainer.db, npm letsencrypt — OK")
PY

STEP="done"
exit 0
