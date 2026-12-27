#!/usr/bin/env bash
# Перенос 14 проектных сессий ioinet в DSH ioinet + глобальный AGENTS.md.
# Запуск на хосте ioinet (ioainet, без sudo): bash scripts/ioainet-dsh-sessions-migrate.sh
# Источник: var/dsh-sessions-ioainet-20261227.tar.gz (только --root-ioainet_io--).
# Бэкап существующего каталога/AGENTS → распаковка → права 700/600, 1000:1000 → проверки.
# /workspace и crypto не переносятся: в архиве их нет, скрипт это проверяет.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCHIVE="${ARCHIVE:-$ROOT/var/dsh-sessions-ioainet-20261227.tar.gz}"
DSH_HOME="${DSH_HOME:-/opt/stacks/dsh/home}"
SESSIONS_DIR="${SESSIONS_DIR:-$DSH_HOME/sessions}"
AGENTS_SRC="${AGENTS_SRC:-$ROOT/AGENTS.md}"
AGENTS_DST="${AGENTS_DST:-$DSH_HOME/AGENTS.md}"
TARGET_NAME="--root-ioainet_io--"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP="/opt/backups/dsh-sessions-migrate-$TS"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
umask 077
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo -n"

say() { printf '%s\n' "$*"; }
journal() { mkdir -p "$ROOT/var"; printf '%s dsh-sessions-migrate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }

[[ -s "$ARCHIVE" ]] || { say "нет архива: $ARCHIVE" >&2; exit 1; }
[[ -s "$AGENTS_SRC" ]] || { say "нет AGENTS.md: $AGENTS_SRC" >&2; exit 1; }
mkdir -p "$SESSIONS_DIR"

say "[1/5] Проверка архива: только $TARGET_NAME, 14 сессий, без lock/чужих путей"
LIST="$STAGE/list.txt"
tar -tzf "$ARCHIVE" > "$LIST"
if grep -Ev "^${TARGET_NAME}/(|session-[A-Za-z0-9._-]+/(|session\.v4\.jsonl\.zstd))$" "$LIST" | grep -q .; then
  say "в архиве есть недопустимые пути:" >&2
  grep -Ev "^${TARGET_NAME}/(|session-[A-Za-z0-9._-]+/(|session\.v4\.jsonl\.zstd))$" "$LIST" | head -10 >&2
  exit 1
fi
if grep -q 'session\.lock' "$LIST"; then say "в архиве есть session.lock — стоп" >&2; exit 1; fi
COUNT_FILES="$(grep -c 'session\.v4\.jsonl\.zstd$' "$LIST" || true)"
[[ "$COUNT_FILES" = "14" ]] || { say "ожидалось 14 сессий, в архиве: $COUNT_FILES" >&2; exit 1; }

say "[2/5] Бэкап: $BACKUP"
$SUDO mkdir -p "$BACKUP" && $SUDO chmod 700 "$BACKUP"
if [[ -e "$SESSIONS_DIR/$TARGET_NAME" ]]; then
  $SUDO tar -C "$SESSIONS_DIR" -czf "$BACKUP/sessions-$TARGET_NAME.tar.gz" -- "$TARGET_NAME"
  $SUDO chmod 600 "$BACKUP/sessions-$TARGET_NAME.tar.gz"
fi
if [[ -e "$AGENTS_DST" ]]; then $SUDO cp -a "$AGENTS_DST" "$BACKUP/AGENTS.md"; $SUDO chmod 600 "$BACKUP/AGENTS.md"; fi

say "[3/5] Распаковка 14 сессий в $SESSIONS_DIR/$TARGET_NAME"
mkdir -p "$STAGE/extract"
tar -xzf "$ARCHIVE" -C "$STAGE/extract" --no-same-owner
[[ -d "$STAGE/extract/$TARGET_NAME" ]] || { say "в архиве нет $TARGET_NAME" >&2; exit 1; }
[[ "$(find "$STAGE/extract/$TARGET_NAME" -type f -name 'session.v4.jsonl.zstd' | wc -l)" = "14" ]] || { say "после распаковки не 14 файлов" >&2; exit 1; }
rm -rf "$SESSIONS_DIR/$TARGET_NAME"
mv "$STAGE/extract/$TARGET_NAME" "$SESSIONS_DIR/$TARGET_NAME"
find "$SESSIONS_DIR/$TARGET_NAME" -type d -exec chmod 700 {} +
find "$SESSIONS_DIR/$TARGET_NAME" -type f -exec chmod 600 {} +
$SUDO find "$SESSIONS_DIR/$TARGET_NAME" ! -user 1000 -exec chown 1000:1000 {} + 2>/dev/null || true
$SUDO find "$SESSIONS_DIR/$TARGET_NAME" ! -group 1000 -exec chgrp 1000 {} + 2>/dev/null || true
chmod 700 "$SESSIONS_DIR"

say "[4/5] Глобальный AGENTS.md → $AGENTS_DST"
$SUDO install -m 600 -o 1000 -g 1000 "$AGENTS_SRC" "$AGENTS_DST"
if [[ "$(stat -c '%u:%g %a' "$SESSIONS_DIR/$TARGET_NAME")" != "1000:1000 700" ]]; then $SUDO chown 1000:1000 "$SESSIONS_DIR/$TARGET_NAME"; chmod 700 "$SESSIONS_DIR/$TARGET_NAME"; fi

say "[5/5] Проверка"
FILES="$(find "$SESSIONS_DIR/$TARGET_NAME" -type f -name 'session.v4.jsonl.zstd' | wc -l)"
LOCKS="$(find "$SESSIONS_DIR/$TARGET_NAME" -type f -name 'session.lock' | wc -l)"
[[ "$FILES" = "14" ]] || { say "FAIL: файлов $FILES" >&2; exit 1; }
[[ "$LOCKS" = "0" ]] || { say "FAIL: session.lock $LOCKS" >&2; exit 1; }
BADPERM="$(find "$SESSIONS_DIR/$TARGET_NAME" \( -type d ! -perm 700 -o -type f ! -perm 600 \) | wc -l)"
[[ "$BADPERM" = "0" ]] || { say "FAIL: файлов/каталогов с неверными правами: $BADPERM" >&2; exit 1; }
say "OK: 14 сессий, lock=0, права 700/600, AGENTS.md на месте; бэкап $BACKUP"
journal "OK: sessions=$FILES lock=$LOCKS agents=1 backup=$BACKUP"
