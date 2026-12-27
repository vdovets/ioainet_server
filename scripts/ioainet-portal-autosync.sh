#!/usr/bin/env bash
# Автообновление портала core.ioainet.io.
# Запускается systemd-таймером каждые 60 секунд (и вручную).
# Логика: если рабочее дерево серверного репозитория чистое и HEAD изменился —
# собрать/протестировать/выложить портал через ioainet-sync-portal-html.sh (бэкап,
# проверки, тег). Если изменился чистый CRM-репозиторий — сначала пересобрать
# опубликованный снимок в ioainet_io_crm/portal/crm/ (с временным OUT, чтобы не
# пачкать серверные файлы), закоммитить снимок в CRM-репозитории, затем выложить.
# Best-effort push обоих репо в GitHub (AUTOSYNC_PUSH=1).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CRM="$ROOT/ioainet_io_crm"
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

CRM_STATE="none"
if [ -d "$CRM/.git" ]; then
  CRM_HEAD="$(gitc -C "$CRM" rev-parse --short HEAD 2>/dev/null || true)"
  CRM_DIRTY="$(gitc -C "$CRM" status --porcelain 2>/dev/null || true)"
  if [ -n "$CRM_DIRTY" ]; then CRM_STATE="dirty"; else CRM_STATE="$CRM_HEAD"; fi
fi

LAST_SERVER=""; LAST_CRM=""
if [ -f "$STATE" ]; then
  LAST_SERVER="$(sed -n '1p' "$STATE" 2>/dev/null || true)"
  LAST_CRM="$(sed -n '2p' "$STATE" 2>/dev/null || true)"
fi
NEED_SERVER=0; [ "$SERVER_HEAD" != "$LAST_SERVER" ] && NEED_SERVER=1
NEED_CRM=0; [ "$CRM_STATE" != "$LAST_CRM" ] && NEED_CRM=1
[ "$NEED_SERVER" = "0" ] && [ "$NEED_CRM" = "0" ] && exit 0
log "change detected: server=$SERVER_HEAD (was $LAST_SERVER), crm=$CRM_STATE (was $LAST_CRM)"

# 1) Снимок CRM: только если CRM-репозиторий чистый и изменился.
if [ -d "$CRM/.git" ] && [ "$CRM_STATE" != "dirty" ] && { [ "$NEED_CRM" = "1" ] || [ "$NEED_SERVER" = "1" ]; }; then
  TMP_OUT="$(mktemp -d)/html"
  if PORTAL_OUT="$TMP_OUT" node "$ROOT/scripts/ioainet-portal-build.mjs" --publish-crm >> "$LOG" 2>&1; then
    rm -f "$TMP_OUT"/index.html 2>/dev/null || true
    if [ -n "$(gitc -C "$CRM" status --porcelain 2>/dev/null || true)" ]; then
      gitc -C "$CRM" add portal
      gitc -C "$CRM" -c user.name='ioainet-portal' -c user.email='portal@ioainet.io' \
        commit -q -m "portal: снимок CRM $(gitc -C "$CRM" rev-parse --short HEAD)" >> "$LOG" 2>&1 || true
      CRM_FINAL="$(gitc -C "$CRM" rev-parse --short HEAD 2>/dev/null || echo "$CRM_STATE")"
      log "crm snapshot committed as $CRM_FINAL"
    else
      CRM_FINAL="$CRM_STATE"
    fi
  else
    log "FAILED publish-crm"
    exit 1
  fi
else
  CRM_FINAL="$CRM_STATE"
fi

# 2) Сервер должен оставаться чистым перед выкладкой.
if [ -n "$(gitc -C "$ROOT" status --porcelain 2>/dev/null || true)" ]; then
  log "skip: server tree became dirty before sync"
  exit 0
fi

# 3) Сборка, тесты, бэкап, выкладка, проверки, тег.
if bash "$ROOT/scripts/ioainet-sync-portal-html.sh" >> "$LOG" 2>&1; then
  printf '%s\n%s\n' "$SERVER_HEAD" "$CRM_FINAL" > "$STATE"
  log "OK deployed server=$SERVER_HEAD crm=$CRM_FINAL"
  if [ "${AUTOSYNC_PUSH:-0}" = "1" ]; then
    if bash "$ROOT/scripts/ioainet-github-push.sh" >> "$LOG" 2>&1; then
      log "OK push to GitHub"
    else
      log "push to GitHub failed (non-fatal)"
    fi
  fi
else
  log "FAILED sync for server=$SERVER_HEAD (see log above)"
  exit 1
fi
