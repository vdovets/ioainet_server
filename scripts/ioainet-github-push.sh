#!/usr/bin/env bash
# Пуш подготовленных веток в GitHub токеном из secrets/github_pat.
# 1) ioainet_server: ветка server-standards + тег portal-v<версия>.
# 2) ioainet_io_crm: ветка main.
# Токен в workspace: secrets/github_pat (600, gitignored). Переопределить:
#   GITHUB_TOKEN_FILE=/path/to/token bash scripts/ioainet-github-push.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CRM_DIR="$ROOT/ioainet_io_crm"
TOKEN_FILE="${GITHUB_TOKEN_FILE:-$ROOT/secrets/github_pat}"
VERSION="$(tr -d '[:space:]' < "$ROOT/docs/portal/VERSION")"
TAG="portal-v$VERSION"

[[ -r "$TOKEN_FILE" ]] || { echo "нет файла токена: $TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE")"
[[ -n "$TOKEN" ]] || { echo "пустой токен: $TOKEN_FILE" >&2; exit 1; }

TMPD="$(mktemp -d)"
AP="$TMPD/askpass.sh"
cat > "$AP" <<'EOS'
#!/bin/sh
case "$1" in
  *Username*) printf '%s\n' x-access-token ;;
  *Password*) printf '%s\n' "$GH_TOKEN" ;;
esac
EOS
chmod 700 "$AP"
cleanup() { rm -f "$AP"; rmdir "$TMPD" 2>/dev/null || true; }
trap cleanup EXIT

export GH_TOKEN="$TOKEN"
export GIT_ASKPASS="$AP"
export GIT_TERMINAL_PROMPT=0
# отключаем любые сохранённые credential helper, чтобы не подставился старый токен
GIT="git -c safe.directory=* -c credential.helper="

DIRTY="$($GIT -C "$ROOT" status --porcelain)"
[[ -z "$DIRTY" ]] || { echo "серверное дерево не чистое:" >&2; printf '%s\n' "$DIRTY" >&2; exit 1; }
DIRTY="$($GIT -C "$CRM_DIR" status --porcelain)"
[[ -z "$DIRTY" ]] || { echo "CRM-дерево не чистое:" >&2; printf '%s\n' "$DIRTY" >&2; exit 1; }

echo "== ioainet_server: server-standards + $TAG"
$GIT -C "$ROOT" push "https://github.com/vdovets/ioainet_server.git" \
  server-standards:refs/heads/server-standards
if $GIT -C "$ROOT" rev-parse -q --verify "refs/tags/$TAG" >/dev/null 2>&1; then
  $GIT -C "$ROOT" push "https://github.com/vdovets/ioainet_server.git" \
    "refs/tags/$TAG:refs/tags/$TAG"
else
  echo "нет тега $TAG — тег создаёт успешная выкладка portal:sync" >&2
fi

echo "== ioainet_io_crm: main"
$GIT -C "$CRM_DIR" push "https://github.com/vdovets/ioainet_io_crm.git" \
  main:refs/heads/main

echo "OK: server-standards + $TAG + CRM main отправлены."
