#!/usr/bin/env bash
# Обновить статику портала на сервере (/opt/stacks/portal/html).
# Порядок: чистое дерево → сборка+тесты в temp → бэкап html (3 копии) →
# раскладка → проверка через тоннель (plan+crm) и 403 снаружи → тег portal-v<версия>.
# Запуск: bash scripts/ioainet-sync-portal-html.sh
# Переопределяемо: SSH_HOST, SSH_PORT, SSH_USER, SSH_KEY, KNOWN_HOSTS, DOMAIN,
# PORTAL_COMMIT, ALLOW_DIRTY=1 (только осознанно).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
if [ -z "${SSH_KEY:-}" ]; then
  for cand in "$ROOT/secrets/ioainet_server_key" /root/ioainet_server_key /tmp/ioainet_server_key "$ROOT/secrets/ioainet_server_key_rsa"; do
    [ -r "$cand" ] && { SSH_KEY="$cand"; break; }
  done
fi
[ -n "${SSH_KEY:-}" ] && [ -r "$SSH_KEY" ] || { echo "нет SSH-ключа к серверу (SSH_KEY): secrets/ioainet_server_key, /root/ioainet_server_key, /tmp/ioainet_server_key" >&2; exit 1; }
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
DOMAIN=${DOMAIN:-core.ioainet.io}
HTML_DST=/opt/stacks/portal/html
TS="$(date -u +%Y%m%dT%H%M%SZ)"
LOCAL_PORT=${LOCAL_PORT:-$((22043 + RANDOM % 500))}
TMPD="$(mktemp -d)"; PID=""
VERSION="$(tr -d '[:space:]' < "$ROOT/docs/portal/VERSION")"
[[ -n "$VERSION" ]] || { echo "нет версии: docs/portal/VERSION" >&2; exit 1; }

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s sync-portal-html: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null || true; rm -rf "$TMPD"; }
trap cleanup EXIT

# 0) Чистое дерево и сборка/тесты в temp (исходники не трогаем)
if [ "${ALLOW_DIRTY:-0}" != "1" ]; then
  DIRTY="$(git -c safe.directory='*' -C "$ROOT" status --porcelain 2>/dev/null || true)"
  [[ -z "$DIRTY" ]] || { echo "рабочее дерево не чистое — выкладка запрещена (portal-rules §5):" >&2; printf '%s\n' "$DIRTY" >&2; exit 1; }
fi
PORTAL_COMMIT="${PORTAL_COMMIT:-$(git -c safe.directory='*' -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo '—')}"
export PORTAL_OUT="$TMPD/html"
export PORTAL_COMMIT
echo "[0/4] сборка и тесты портала → $PORTAL_OUT"
node "$ROOT/scripts/ioainet-portal-build.mjs"
node "$ROOT/scripts/ioainet-portal-test.mjs"
HTML_SRC="$PORTAL_OUT"

[[ -d "$HTML_SRC" && -s "$HTML_SRC/index.html" ]] || { echo "нет статики: $HTML_SRC" >&2; exit 1; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true
ssh_run "$SUDO test -d '$HTML_DST'" || { echo "нет $HTML_DST на сервере (стек portal ещё не развёрнут?)" >&2; exit 1; }

# 1) Бэкап статики (ротация: 3 последних html.bak-*)
ssh_run "$SUDO cp -a '$HTML_DST' '$HTML_DST.bak-$TS'"
ssh_run "$SUDO sh -c 'ls -1dt /opt/stacks/portal/html.bak-* 2>/dev/null | tail -n +4 | while IFS= read -r d; do rm -rf -- \"\$d\"; done'"

# 2) Раскладка новой статики (атомарно по файлам; статика читается только на чтение контейнером)
tar -C "$HTML_SRC" -cf - . | ssh_run "$SUDO tar -C '$HTML_DST' -xf -"
ssh_run "$SUDO sh -c 'chown -R root:root /opt/stacks/portal && chmod -R a+rX /opt/stacks/portal'"

# 3) Проверка через тоннель: plan и CRM отдаются (200 или 302→auth с проверкой в portal); снаружи — 403
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LOCAL_PORT:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 &
PID=$!
sleep 2
check_page() { # check_page <путь> <grep-строка> <имя-для-журнала>
  local path="$1" needle="$2" label="$3" wantver="${4:-$VERSION}" code
  code="$(curl -sS -m 20 -o "$TMPD/$label.html" -w '%{http_code}' --resolve "$DOMAIN:$LOCAL_PORT:127.0.0.1" "https://$DOMAIN:$LOCAL_PORT$path" 2>"$TMPD/err" || echo ERR)"
  if [ "$code" = "200" ]; then
    grep -q "$needle" "$TMPD/$label.html" || { echo "$path: страница не похожа ($label)" >&2; exit 1; }
    if [ "$wantver" = "@any" ]; then grep -q 'name="build-version"' "$TMPD/$label.html" || { echo "$path: нет build-version" >&2; exit 1; }; else grep -q "v$wantver" "$TMPD/$label.html" || { echo "$path: версия не v$wantver" >&2; exit 1; }; fi
    echo "$path 200 (контент/версия ок)"
  elif [ "$code" = "302" ]; then
    ssh_run "$SUDO docker exec portal wget -q -O - http://127.0.0.1$path" > "$TMPD/$label-direct.html"
    grep -q "$needle" "$TMPD/$label-direct.html" || { echo "$path: страница не похожа (portal, $label)" >&2; exit 1; }
    if [ "$wantver" = "@any" ]; then grep -q 'name="build-version"' "$TMPD/$label-direct.html" || { echo "$path: нет build-version (portal)" >&2; exit 1; }; else grep -q "v$wantver" "$TMPD/$label-direct.html" || { echo "$path: версия не v$wantver (portal)" >&2; exit 1; }; fi
    if [ "$wantver" = "@any" ]; then echo "$path 302→auth (проверено в portal, build-version есть)"; else echo "$path 302→auth (проверено в portal, версия v$wantver)"; fi
  else
    echo "через тоннель $path: $code" >&2; cat "$TMPD/err" >&2 || true; exit 1
  fi
}
check_page "/plan.html" "docs/ioainet-plan-tree.md" plan
check_page "/crm/index.html" "CRM: обзор" crm "@any"
ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$SSH_HOST" "https://$DOMAIN/" 2>"$TMPD/err" || echo ERR)"
if [ "$ext" = "403" ]; then
  ext_note="403"
elif [ "$ext" = "302" ] || [ "$ext" = "401" ]; then
  # Запуск с самого сервера: его IP входит в ACL «Tunnel only», поэтому ожидается
  # 302/401 на Authelia. Внешний 403 проверяется с другого хоста (контейнер/агент).
  ext_note="$ext (запрос с сервера, IP в ACL; внешний 403 — с другого хоста)"
else
  echo "снаружи не 403/302: $ext" >&2; exit 1
fi

# 4) Тег версии на коммит сборки (не переписываем)
TAG="portal-v$VERSION"
if git -c safe.directory='*' -C "$ROOT" rev-parse -q --verify "refs/tags/$TAG" >/dev/null 2>&1; then
  tag_note="тег $TAG уже есть"
else
  git -c safe.directory='*' -C "$ROOT" tag "$TAG"
  tag_note="создан тег $TAG на $(git -c safe.directory='*' -C "$ROOT" rev-parse --short HEAD)"
fi

journal "html synced v$VERSION: plan+crm ok, external=$ext_note, backup html.bak-$TS, $tag_note"
echo "OK: портал v$VERSION обновлён; plan+crm проверены; снаружи: $ext_note; бэкап html.bak-$TS; $tag_note"
echo "Напоминание: пуш тега вручную — git push origin $TAG"
