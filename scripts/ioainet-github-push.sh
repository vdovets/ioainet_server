#!/usr/bin/env bash
# Пуш подготовленных веток в GitHub через deploy-ключ workspace.
# 1) ioainet_server: ветка server-standards + тег portal-v<версия>.
# 2) ioainet_io_crm: ветка main.
# Ключ: secrets/github_ioainet_deploy_ed25519 (600, gitignored) — должен быть
# добавлен в оба репозитория как Deploy key с Allow write access.
# Запуск: bash scripts/ioainet-github-push.sh [--check]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="${GITHUB_DEPLOY_KEY:-$ROOT/secrets/github_ioainet_deploy_ed25519}"
KH="${KNOWN_HOSTS:-$ROOT/var/known_hosts}"
CRM_DIR="$ROOT/ioainet_io_crm"
VERSION="$(tr -d '[:space:]' < "$ROOT/docs/portal/VERSION")"
CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

[[ -r "$KEY" ]] || { echo "нет deploy-ключа: $KEY" >&2; exit 1; }
SSH_CMD="ssh -i $KEY -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15 -o UserKnownHostsFile=$KH -o StrictHostKeyChecking=accept-new"
export GIT_SSH_COMMAND="$SSH_CMD"
export GIT_TERMINAL_PROMPT=0

repo_ok() {
  git -c safe.directory='*' ls-remote "git@github.com:vdovets/$1.git" HEAD >/dev/null 2>&1
}
server_ok=0; crm_ok=0
repo_ok ioainet_server && server_ok=1 || true
repo_ok ioainet_io_crm && crm_ok=1 || true
echo "deploy-key access: ioainet_server=$server_ok ioainet_io_crm=$crm_ok"
if [ "$CHECK_ONLY" = "1" ]; then
  git -c safe.directory='*' -C "$ROOT" status -sb | head -1
  git -c safe.directory='*' -C "$CRM_DIR" status -sb | head -1
  [ "$server_ok" = "1" ] && [ "$crm_ok" = "1" ] || { echo "ключ ещё не добавлен в оба репозитория (Settings → Deploy keys, Allow write access)"; exit 2; }
  exit 0
fi
[ "$server_ok" = "1" ] || { echo "нет доступа deploy-ключом к ioainet_server" >&2; exit 2; }
[ "$crm_ok" = "1" ] || { echo "нет доступа deploy-ключом к ioainet_io_crm" >&2; exit 2; }

# 1) сервер: ветка server-standards и тег версии портала
DIRTY="$(git -c safe.directory='*' -C "$ROOT" status --porcelain)"
[[ -z "$DIRTY" ]] || { echo "серверное дерево не чистое:" >&2; printf '%s\n' "$DIRTY" >&2; exit 1; }
git -c safe.directory='*' -C "$ROOT" push origin server-standards:refs/heads/server-standards
TAG="portal-v$VERSION"
if git -c safe.directory='*' -C "$ROOT" rev-parse -q --verify "refs/tags/$TAG" >/dev/null 2>&1; then
  git -c safe.directory='*' -C "$ROOT" push origin "refs/tags/$TAG:refs/tags/$TAG"
else
  echo "нет тега $TAG — тег создаётся успешной выкладкой (sync)" >&2
fi

# 2) CRM: main (remote переключаем на SSH)
DIRTY="$(git -c safe.directory='*' -C "$CRM_DIR" status --porcelain)"
[[ -z "$DIRTY" ]] || { echo "CRM-дерево не чистое:" >&2; printf '%s\n' "$DIRTY" >&2; exit 1; }
git -c safe.directory='*' -C "$CRM_DIR" remote set-url origin "git@github.com:vdovets/ioainet_io_crm.git"
git -c safe.directory='*' -C "$CRM_DIR" push -u origin main

echo "OK: server-standards + $TAG + CRM main отправлены; PR для server-standards можно открыть в GitHub."
