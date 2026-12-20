#!/usr/bin/env bash
# 3.3: ежедневный бэкап ioainet (NPM, Portainer, portal, Authelia, compose/конфиги) через restic:
#   staging (SQLite online-backup, Portainer — короткий stop/start) → локальный репозиторий /opt/backups/restic →
#   copy → offsite rclone:yd:ioainet-backups/restic (Яндекс Диск) → restic check обоих →
#   retention 7 daily / 4 weekly / 6 monthly (prune). Запуск: systemd-таймер 03:30 Europe/Moscow (root).
# Секреты не печатаются; staging удаляется после запуска (в т.ч. при ошибке).
set -euo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

LOCAL_REPO=${LOCAL_REPO:-/opt/backups/restic}
REMOTE_REPO=${REMOTE_REPO:-rclone:yd:ioainet-backups/restic}
RESTIC_PASS_FILE=${RESTIC_PASS_FILE:-/root/.restic-pass}
RCLONE_CONF=${RCLONE_CONF:-/etc/ioainet/rclone.conf}
TOKEN_FILE=${TOKEN_FILE:-/root/yandex-token}
STAGE_ROOT=${STAGE_ROOT:-/var/backups/ioainet-restic-stage}
STAGE="$STAGE_ROOT/current"
STATUS_FILE=${STATUS_FILE:-/var/lib/ioainet/backup-status.json}
LOG_FILE=${LOG_FILE:-/var/log/ioainet-restic.log}
HOST_TAG=${HOST_TAG:-ioainet-io}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
START_EPOCH=$(date +%s)
export RESTIC_PASSWORD_FILE="$RESTIC_PASS_FILE"
export RCLONE_CONFIG="$RCLONE_CONF"
export RESTIC_HOST="$HOST_TAG"

PORTAINER_STOPPED=0
SNAPSHOT_ID=""
STEP="init"

mkdir -p "$STAGE_ROOT" "$(dirname "$STATUS_FILE")" "$(dirname "$LOG_FILE")"
chmod 700 "$STAGE_ROOT"
rm -rf "$STAGE"; mkdir -p "$STAGE"; chmod 700 "$STAGE"

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG_FILE"; logger -t ioainet-restic -- "$*" 2>/dev/null || true; printf '%s\n' "$*"; }

write_status() { # write_status <ok|fail> <rc>
  printf '{"time":"%s","status":"%s","rc":%s,"step":"%s","snapshot":"%s"}\n' "$TS" "$1" "$2" "$STEP" "$SNAPSHOT_ID" > "$STATUS_FILE.tmp" 2>/dev/null || true
  mv "$STATUS_FILE.tmp" "$STATUS_FILE" 2>/dev/null || true
  chmod 644 "$STATUS_FILE" 2>/dev/null || true
}

on_exit() {
  local rc=$?
  set +e
  if [ "$PORTAINER_STOPPED" = "1" ]; then
    if [ "$(docker inspect -f '{{.State.Running}}' portainer 2>/dev/null || true)" != "true" ]; then
      docker start portainer >/dev/null 2>&1 || true
      log "portainer: start (cleanup)"
    fi
    local i h=""
    for i in $(seq 1 30); do
      h="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' portainer 2>/dev/null || true)"
      [ "$h" = "healthy" ] && break
      sleep 2
    done
    [ "$h" = "healthy" ] || log "WARN: portainer после бэкапа: ${h:-unknown}"
  fi
  rm -rf "$STAGE" 2>/dev/null || true
  if [ "$rc" -eq 0 ]; then
    write_status ok 0
    log "backup OK: $TS snapshot=${SNAPSHOT_ID} elapsed=$(( $(date +%s) - START_EPOCH ))s"
  else
    write_status fail "$rc"
    log "backup FAIL: step=$STEP rc=$rc ts=$TS"
  fi
  set -e
}
trap on_exit EXIT

sqlite_online_backup() { # sqlite_online_backup <src> <dst>: backup API + temp+rename + integrity_check копии
  python3 - "$1" "$2" <<'PY'
import os, sqlite3, sys
src, dst = sys.argv[1], sys.argv[2]
tmp = dst + ".tmp"
s = sqlite3.connect("file:" + src + "?mode=ro", uri=True, timeout=30)
s.execute("PRAGMA busy_timeout=30000")
d = sqlite3.connect(tmp)
with d:
    s.backup(d)
d.close(); s.close()
os.replace(tmp, dst); os.chmod(dst, 0o600)
c = sqlite3.connect(dst)
try:
    c.execute("PRAGMA journal_mode=DELETE")
    chk = c.execute("PRAGMA integrity_check").fetchone()[0]
    try:
        fk = c.execute("PRAGMA foreign_key_check").fetchall()
    except Exception:
        fk = []
finally:
    c.close()
for suf in ("-wal", "-shm", "-journal"):
    try:
        os.unlink(dst + suf)
    except FileNotFoundError:
        pass
if chk != "ok":
    raise SystemExit("integrity_check " + os.path.basename(dst) + ": " + str(chk))
if fk:
    print("WARN foreign_key_check " + os.path.basename(dst) + ": rows=" + str(len(fk)))
print("sqlite OK: " + os.path.basename(dst) + " size=" + str(os.path.getsize(dst)))
PY
}

STEP="preflight"
for f in "$RESTIC_PASS_FILE" "$TOKEN_FILE" "$RCLONE_CONF"; do
  [ -s "$f" ] || { log "нет секрета $f — стоп"; exit 10; }
done
for c in restic rclone docker python3 tar curl; do
  command -v "$c" >/dev/null || { log "нет команды $c — стоп"; exit 11; }
done

STEP="token-check"
TOKEN_CODE="$(tr -d '\r\n' < "$TOKEN_FILE" | sed 's/^/Authorization: OAuth /' | curl -sS -m 30 -H @- -H 'Accept: application/json' -o /dev/null -w '%{http_code}' 'https://cloud-api.yandex.net/v1/disk/resources?path=disk%3A%2F&fields=name' 2>/dev/null || echo ERR)"
if [ "$TOKEN_CODE" != "200" ]; then
  log "токен Яндекс Диска не принят: HTTP ${TOKEN_CODE} — бэкап остановлен; перевыпустите токен (scripts/ioainet-restic-owner-secrets.sh)"
  exit 20
fi

STEP="stage"
log "staging: stacks/auth/npm/portainer"
tar --exclude='opt/stacks/auth/data/db.sqlite3' \
    --exclude='opt/stacks/monitor/kuma-data/kuma.db*' \
    --exclude='opt/stacks/beszel/data/data.db*' \
    --exclude='opt/stacks/beszel/data/auxiliary.db*' \
    -C / -czf "$STAGE/opt-stacks.tar.gz" opt/stacks
sqlite_online_backup /opt/stacks/auth/data/db.sqlite3 "$STAGE/auth-db.sqlite3"
sqlite_online_backup /var/lib/docker/volumes/npm_data/_data/database.sqlite "$STAGE/npm-database.sqlite3"
# 4.3+: SQLite online-backup Kuma/Beszel (исключены из tar выше: *.db, -wal, -shm не попадают в архив)
if [ -f /opt/stacks/monitor/kuma-data/kuma.db ]; then
  sqlite_online_backup /opt/stacks/monitor/kuma-data/kuma.db "$STAGE/kuma-db.sqlite3"
else
  log "kuma.db отсутствует (Kuma ещё не инициализирована) — пропуск kuma-db"
fi
if [ -f /opt/stacks/beszel/data/data.db ]; then
  sqlite_online_backup /opt/stacks/beszel/data/data.db "$STAGE/beszel-db.sqlite3"
else
  log "WARN: data.db Beszel отсутствует — пропуск beszel-db"
fi
if [ -f /opt/stacks/beszel/data/auxiliary.db ]; then
  sqlite_online_backup /opt/stacks/beszel/data/auxiliary.db "$STAGE/beszel-auxiliary-db.sqlite3"
fi
tar --exclude='./database.sqlite' -C /var/lib/docker/volumes/npm_data/_data -czf "$STAGE/npm-data-files.tar.gz" .
tar -C /var/lib/docker/volumes/npm_letsencrypt/_data -czf "$STAGE/npm-letsencrypt.tar.gz" .
if [ -d /etc/ioainet ]; then tar -C / -czf "$STAGE/etc-ioainet.tar.gz" etc/ioainet; fi
if [ -d /srv/ioainet/volume ]; then tar -C / -czf "$STAGE/srv-ioainet-volume.tar.gz" srv/ioainet/volume; fi
if [ "$(docker inspect -f '{{.State.Running}}' portainer 2>/dev/null || echo false)" = "true" ]; then
  # Portainer использует BoltDB: короткий stop на время копии тома, затем start (гарантируется cleanup-trap).
  docker stop -t 15 portainer >/dev/null
  PORTAINER_STOPPED=1
  tar -C /var/lib/docker/volumes/portainer_data/_data -czf "$STAGE/portainer-data.tar.gz" .
  docker start portainer >/dev/null
else
  tar -C /var/lib/docker/volumes/portainer_data/_data -czf "$STAGE/portainer-data.tar.gz" .
fi
( cd "$STAGE" && find . -maxdepth 1 -type f ! -name MANIFEST.sha256 -printf '%f\n' | sort | xargs -r sha256sum > MANIFEST.sha256 )
( cd "$STAGE" && sha256sum -c MANIFEST.sha256 >/dev/null )
log "staging готов: $(du -sh "$STAGE" | cut -f1)"

STEP="backup-local"
restic -r "$LOCAL_REPO" backup "$STAGE" --tag ioainet --host "$HOST_TAG" --quiet
SNAPSHOT_ID="$(restic -r "$LOCAL_REPO" snapshots --json --latest 1 | python3 -c 'import json,sys; l=json.load(sys.stdin); print(l[-1]["short_id"] if l else "")')"
log "локальный снимок: $SNAPSHOT_ID"

STEP="copy-remote"
restic -r "$REMOTE_REPO" copy --from-repo "$LOCAL_REPO" --from-password-file "$RESTIC_PASS_FILE" --quiet
log "копия на Яндекс Диск: OK"

STEP="check-local"
restic -r "$LOCAL_REPO" check --quiet
STEP="check-remote"
restic -r "$REMOTE_REPO" check --quiet
log "restic check (local+remote): OK"

STEP="retention"
restic -r "$LOCAL_REPO" forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune --quiet
restic -r "$REMOTE_REPO" forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune --quiet
log "retention (7 daily, 4 weekly, 6 monthly; prune): OK"

STEP="done"
exit 0
