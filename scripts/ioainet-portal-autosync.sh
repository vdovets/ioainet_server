#!/usr/bin/env bash
# Автообновление портала core.ioainet.io.
# Запускается systemd-таймером каждые 60 секунд (и вручную).
# Логика: если рабочее дерево серверного репозитория чистое и HEAD изменился —
# обновить claims, собрать/протестировать/выложить портал через
# ioainet-sync-portal-html.sh (бэкап, проверки, тег).
# Best-effort push серверного репозитория в GitHub (AUTOSYNC_PUSH=1).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATE="$ROOT/var/portal-autosync.state"
LOG="$ROOT/var/portal-autosync.log"
LOCK="$ROOT/var/portal-autosync.lock"
mkdir -p "$ROOT/var"
exec 9>"$LOCK"
flock -n 9 || exit 0

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG"; }
gitc() { git -c safe.directory='*' "$@"; }

[ -d "$ROOT/.git" ] || exit 0
SERVER_HEAD="$(gitc -C "$ROOT" rev-parse --short HEAD 2>/dev/null || true)"
[ -n "$SERVER_HEAD" ] || exit 0
SERVER_DIRTY="$(gitc -C "$ROOT" status --porcelain 2>/dev/null || true)"
if [ -n "$SERVER_DIRTY" ]; then
  if [ "$(cat "$STATE.dirty" 2>/dev/null || true)" != "$SERVER_HEAD" ]; then
    log "skip: server tree dirty at $SERVER_HEAD"
    printf '%s\n' "$SERVER_HEAD" > "$STATE.dirty"
  fi
  exit 0
fi
rm -f "$STATE.dirty"

LAST_SERVER=""
if [ -f "$STATE" ]; then
  LAST_SERVER="$(sed -n '1p' "$STATE" 2>/dev/null || true)"
fi
[ "$SERVER_HEAD" = "$LAST_SERVER" ] && exit 0
log "change detected: server=$SERVER_HEAD (was $LAST_SERVER)"

# claims.json зависит от page-hash страниц: обновить и закоммитить автоматически.
TMP_CLAIMS="$(mktemp -d)/html"
if PORTAL_OUT="$TMP_CLAIMS" node "$ROOT/scripts/ioainet-portal-build.mjs" --write-claims >> "$LOG" 2>&1; then
  rm -f "$TMP_CLAIMS/index.html" 2>/dev/null || true
  if [ -n "$(gitc -C "$ROOT" status --porcelain -- docs/portal/claims.json 2>/dev/null || true)" ]; then
    gitc -C "$ROOT" add docs/portal/claims.json
    gitc -C "$ROOT" -c user.name='ioainet-portal' -c user.email='portal@ioainet.io' \
      commit -q -m "portal: claims" >> "$LOG" 2>&1 || true
    SERVER_FINAL="$(gitc -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "$SERVER_HEAD")"
    log "claims.json committed as $SERVER_FINAL"
  else
    SERVER_FINAL="$SERVER_HEAD"
  fi
else
  log "FAILED claims update"
  exit 1
fi

# Сервер должен оставаться чистым перед выкладкой.
if [ -n "$(gitc -C "$ROOT" status --porcelain 2>/dev/null || true)" ]; then
  log "skip: server tree became dirty before sync"
  exit 0
fi

if bash "$ROOT/scripts/ioainet-sync-portal-html.sh" >> "$LOG" 2>&1; then
  printf '%s\n' "$SERVER_FINAL" > "$STATE"
  log "OK deployed server=$SERVER_FINAL"
  if [ "${AUTOSYNC_PUSH:-0}" = "1" ]; then
    if bash "$ROOT/scripts/ioainet-github-push.sh" >> "$LOG" 2>&1; then
      log "OK push to GitHub"
    else
      log "push to GitHub failed (non-fatal)"
    fi
  fi
else
  log "FAILED sync for server=$SERVER_FINAL (see log above)"
  exit 1
fi
