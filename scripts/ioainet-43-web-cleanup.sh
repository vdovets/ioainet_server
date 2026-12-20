#!/usr/bin/env bash
# 4.3: обслуживание NPM — удалить proxy-hosts 4.3 (code/status/logs/beszel) по доменам.
# Сертификаты НЕ удаляются (переиспользуются; LE rate limit). Роль агента не меняется.
# Запуск: bash scripts/ioainet-43-web-cleanup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
NPM_TOKEN_FILE="${NPM_TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
TMPD="$(mktemp -d)"; RDIR=""; trap 'rm -rf "$TMPD"; [ -n "$RDIR" ] && ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "rm -rf '"'"'$RDIR'"'"'" >/dev/null 2>&1 || true' EXIT
umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-web-cleanup: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$NPM_TOKEN_FILE" ]] || { echo "нет токена NPM" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$NPM_TOKEN_FILE")"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-43wclean.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/npm_hdr'"
npm_api() {
  local method="$1" path="$2" out=""
  out="$(ssh_run "curl -sS -m 90 -X '$method' -H @'$RDIR/npm_hdr' -w '\\n%{http_code}' 'http://127.0.0.1:81/api$path'" </dev/null)" || true
  NPM_CODE="$(printf '%s' "$out" | tail -n1)"; NPM_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
NPM_CODE=""; NPM_BODY=""
npm_api GET /nginx/proxy-hosts
[ "$NPM_CODE" = "200" ] || { echo "FAIL GET proxy-hosts: HTTP ${NPM_CODE:-нет}" >&2; exit 1; }
DEL_IDS="$(printf '%s' "$NPM_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);const doms=["code.ioainet.io","status.ioainet.io","logs.ioainet.io","beszel.ioainet.io"];const ids=d.filter(h=>(h.domain_names||[]).some(x=>doms.includes(x))).map(h=>h.id);console.log(ids.join(" "))})')"
if [ -z "$DEL_IDS" ]; then echo "Хостов 4.3 нет — чистить нечего"; exit 0; fi
for id in $DEL_IDS; do
  npm_api DELETE "/nginx/proxy-hosts/$id"
  echo "DELETE host $id → HTTP ${NPM_CODE:-нет}"
  case "$NPM_CODE" in 200|204) ;; *) echo "FAIL: не удалось удалить host $id" >&2; exit 1;; esac
done
journal "deleted 4.3 proxy-hosts: $DEL_IDS (certificates kept)"
echo "Готово: удалены host(s) $DEL_IDS; сертификаты сохранены"
