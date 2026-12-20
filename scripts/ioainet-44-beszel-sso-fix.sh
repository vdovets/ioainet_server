#!/usr/bin/env bash
# 4.4: исправить SSO-прокси для Beszel (и всех SSO-хостов): Authelia authz не должен
# получать клиентский заголовок Authorization (PocketBase шлёт raw token → "invalid scheme" → 401/302).
# Меняем только сниппет /opt/stacks/nginx/snippets/authelia-location.conf (bind-mount в NPM).
# Защита: бэкап → правка → nginx -t → reload → проверка через тоннель; откат при ошибке.
# Запуск: bash scripts/ioainet-44-beszel-sso-fix.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
SNIP=/opt/stacks/nginx/snippets/authelia-location.conf
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/44-beszel-sso-$TS"
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 44-beszel-sso: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
ROLLED=0; TOUCHED=0
rollback() { set +e; echo "ОШИБКА — откат SSO-сниппета" >&2; ssh_run "$SUDO cp -a '$BK/authelia-location.conf' '$SNIP'"; ssh_run "$SUDO docker exec npm nginx -t" >/dev/null 2>&1 && ssh_run "$SUDO docker exec npm nginx -s reload" >/dev/null 2>&1 || true; journal "rollback SSO snippet"; }
cleanup() { local rc=$?; [ "$rc" != 0 ] && [ "$TOUCHED" = 1 ] && [ "$ROLLED" = 0 ] && { ROLLED=1; rollback; }; rm -rf "$TMPD" 2>/dev/null || true; }
TMPD="$(mktemp -d)"; umask 077
trap cleanup EXIT

echo "[1/5] Preflight"
ssh_run "$SUDO test -s '$SNIP'" || { echo "нет $SNIP" >&2; exit 1; }
ssh_run "$SUDO docker ps --format '{{.Names}}' | grep -qx npm" || { echo "npm не запущен" >&2; exit 1; }

echo "[2/5] Бэкап → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO cp -a '$SNIP' '$BK/authelia-location.conf'"

echo "[3/5] Правка сниппета: proxy_set_header Authorization \"\" в authz-location"
if ssh_run "$SUDO grep -q 'proxy_set_header Authorization \"\"' '$SNIP'"; then
  echo "уже применено"
else
  TOUCHED=1
  ssh_run "$SUDO python3 - '$SNIP'" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
needle = 'location /internal/authelia/authz {'
if needle not in t:
    raise SystemExit('location authz не найден')
line = 'proxy_set_header Authorization "";  # 4.4: PocketBase raw token не должен попадать в authz (Authelia invalid scheme)\n'
t = t.replace(needle, needle + '\n' + line, 1)
open(p, 'w').write(t)
PY
fi

echo "[4/5] nginx -t и reload"
ssh_run "$SUDO docker exec npm nginx -t" || { echo "nginx -t FAIL" >&2; exit 1; }
ssh_run "$SUDO docker exec npm nginx -s reload"
sleep 1

echo "[5/5] Проверка: Beszel POST с PocketBase-подобным Authorization проходит Authelia (не 302 на auth)"
# Из самого NPM-контейнера: запрос к https://127.0.0.1 с Host beszel.ioainet.io и Authorization: raw...
# Ожидаем не 302 на auth.ioainet.io (пусть даже 401/404 от PocketBase — главное, что не redirect на login).
out="$(ssh_run "$SUDO docker exec -i npm sh -c 'curl -sk -m 15 -o /dev/null -w \"%{http_code} %{redirect_url}\" -H \"Host: beszel.ioainet.io\" -H \"Authorization: testtoken\" https://127.0.0.1/api/collections/systems/records'" || true)"
echo "beszel probe: $out"
case "$out" in
  302*|301*) echo "ВНИМАНИЕ: всё ещё redirect на $out" >&2; exit 1;;
esac
TOUCHED=0
journal "SSO fix applied: Authorization stripped from authz subrequest (beszel/PocketBase writes fixed); backup=$BK"
echo "ГОТОВО: SSO-сниппет исправлен; бэкап $BK"
