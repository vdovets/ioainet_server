#!/usr/bin/env bash
# Обновить статику портала на сервере (/opt/stacks/portal/html) из infra/portal/html без пересоздания стека.
# Защита: бэкап html (3 последних html.bak-*), правка только статики, порт не меняется; проверка через тоннель.
# Запуск: bash scripts/ioainet-sync-portal-html.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
DOMAIN=${DOMAIN:-core.ioainet.io}
HTML_SRC="$ROOT/infra/portal/html"
HTML_DST=/opt/stacks/portal/html
TS="$(date -u +%Y%m%dT%H%M%SZ)"
LOCAL_PORT=${LOCAL_PORT:-$((22043 + RANDOM % 500))}
TMPD="$(mktemp -d)"; PID=""

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s sync-portal-html: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null || true; rm -rf "$TMPD"; }
trap cleanup EXIT

[[ -d "$HTML_SRC" && -s "$HTML_SRC/index.html" ]] || { echo "нет статики: $HTML_SRC" >&2; exit 1; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true
ssh_run "$SUDO test -d '$HTML_DST'" || { echo "нет $HTML_DST на сервере (стек portal ещё не развёрнут?)" >&2; exit 1; }

# 1) Бэкап статики (ротация: 3 последних html.bak-*)
ssh_run "$SUDO cp -a '$HTML_DST' '$HTML_DST.bak-$TS'"
ssh_run "$SUDO sh -c 'ls -1dt /opt/stacks/portal/html.bak-* 2>/dev/null | tail -n +4 | while IFS= read -r d; do rm -rf -- \"\$d\"; done'"

# 2) Раскладка новой статики (атомарно по файлам; статика читается только на чтение контейнером)
tar -C "$HTML_SRC" -cf - . | ssh_run "$SUDO tar -C '$HTML_DST' -xf -"
ssh_run "$SUDO sh -c 'chown -R root:root /opt/stacks/portal && chmod -R a+rX /opt/stacks/portal'"

# 3) Проверка через тоннель: новая страница отдаётся с 200; снаружи — 403
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LOCAL_PORT:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
PID=$!
sleep 2
code="$(curl -sS -m 20 -o "$TMPD/plan.html" -w '%{http_code}' --resolve "$DOMAIN:$LOCAL_PORT:127.0.0.1" "https://$DOMAIN:$LOCAL_PORT/plan.html" 2>"$TMPD/err" || echo ERR)"
if [ "$code" = "200" ]; then
  grep -q 'План развёртывания инфраструктуры' "$TMPD/plan.html" || { echo "новая страница не похожа на план" >&2; exit 1; }
  tunnel_note="через тоннель plan.html 200 (контент ок)"
elif [ "$code" = "302" ]; then
  ssh_run "$SUDO docker exec portal wget -q -O - http://127.0.0.1/plan.html" > "$TMPD/plan-direct.html"
  grep -q 'План развёртывания инфраструктуры' "$TMPD/plan-direct.html" || { echo "новая страница не похожа на план (portal)" >&2; exit 1; }
  tunnel_note="через тоннель plan.html 302 → auth (Authelia), содержимое в portal ок"
else
  echo "через тоннель plan.html: $code" >&2; cat "$TMPD/err" >&2 || true; exit 1
fi
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$SSH_HOST" "https://$DOMAIN/" 2>"$TMPD/err" || echo ERR)"
[ "$ext" = "403" ] || { echo "снаружи не 403: $ext" >&2; exit 1; }

journal "html synced: plan.html/status updated, $tunnel_note external=403, backup html.bak-$TS"
echo "OK: статика портала обновлена; $tunnel_note; снаружи 403; бэкап html.bak-$TS"
