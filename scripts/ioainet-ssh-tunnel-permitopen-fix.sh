#!/usr/bin/env bash
# Фикс тоннеля владельца (22.12.2026): OpenSSH НЕ разворачивает шаблон '*.ioainet.io' в
# authorized_keys permitopen и PermitOpen — SOCKS (-D 1080) получал 'administratively prohibited'
# для всех имён *.ioainet.io, хотя local forward на 127.0.0.1:9443 работал.
# Решение: заменить шаблоны на явный список имён активных NPM-хостов (оба порта 80/443) и в
# sshd 99-ioainet.conf, и в authorized_keys ключа устройства. Бэкап → sshd -t → reload → тесты →
# авто-откат при ошибке.
# Запуск: bash scripts/ioainet-ssh-tunnel-permitopen-fix.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
TUN_KEY="${TUN_KEY:-$ROOT/secrets/ioainet_tunnel_win_ed25519}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/ssh-tunnel-permitopen-$TS"
HOSTS=(auth.ioainet.io beszel.ioainet.io code.ioainet.io core.ioainet.io dsh.ioainet.io infra.ioainet.io logs.ioainet.io nginx.ioainet.io school.ioainet.io status.ioainet.io)
TMPD="$(mktemp -d)"; umask 077
trap 'rm -rf "$TMPD"' EXIT
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -n "$SUDO" ]] || { echo "FAIL: нет sudo -n" >&2; exit 1; }

# Списки permitopen: базовые + явные имена (80/443)
BASE=("127.0.0.1:9443" "127.0.0.1:81" "127.0.0.1:443" "127.0.0.1:3389" "212.108.82.12:443" "212.108.82.12:80")
ALL=("${BASE[@]}")
for h in "${HOSTS[@]}"; do ALL+=("$h:443" "$h:80"); done
SSHD_LIST="${ALL[*]}"
AK_OPTS="restrict,port-forwarding"
for d in "${ALL[@]}"; do AK_OPTS+=",permitopen=\"$d\""; done
PUB="$(tr -d '\r\n' < "$ROOT/secrets/ioainet_tunnel_win_ed25519.pub")"
[[ "$PUB" == ssh-* ]] || { echo "FAIL: плохой публичный ключ тоннеля" >&2; exit 1; }
printf '%s %s\n' "$AK_OPTS" "$PUB" > "$TMPD/authorized_keys.new"

# Новый sshd-конфиг: заменить строку PermitOpen в Match User ioainet-tunnel
ssh_run "$SUDO cat /etc/ssh/sshd_config.d/99-ioainet.conf" </dev/null > "$TMPD/99-ioainet.conf.old"
node - "$TMPD/99-ioainet.conf.old" "$TMPD/99-ioainet.conf.new" "$SSHD_LIST" <<'JS'
const fs=require('fs');const [src,dst,permit]=process.argv.slice(2);
const text=fs.readFileSync(src,'utf8');
const newText=text.replace(/^\s*PermitOpen\s+.*$/m,'    PermitOpen '+permit);
if(newText===text) { console.error('PermitOpen line not found'); process.exit(1); }
fs.writeFileSync(dst,newText);
JS

# Бэкап
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"; cp -p /etc/ssh/sshd_config.d/99-ioainet.conf \"$BK/99-ioainet.conf.before\"; cp -p /var/lib/ioainet-tunnel/.ssh/authorized_keys \"$BK/authorized_keys.before\"'" </dev/null
echo "backup=$BK"

restore() {
  ssh_run "$SUDO sh -c \"cp -p '$BK/99-ioainet.conf.before' /etc/ssh/sshd_config.d/99-ioainet.conf; cp -p '$BK/authorized_keys.before' /var/lib/ioainet-tunnel/.ssh/authorized_keys; chown ioainet-tunnel:ioainet-tunnel /var/lib/ioainet-tunnel/.ssh/authorized_keys; chmod 600 /var/lib/ioainet-tunnel/.ssh/authorized_keys; sshd -t && (systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true)\"" </dev/null || true
}
on_fail() { echo "FAIL: откат из $BK" >&2; restore; exit 1; }

# Применить
cat "$TMPD/99-ioainet.conf.new" | ssh_run "$SUDO sh -c 'cat > /etc/ssh/sshd_config.d/99-ioainet.conf && chmod 644 /etc/ssh/sshd_config.d/99-ioainet.conf'" || on_fail
cat "$TMPD/authorized_keys.new" | ssh_run "$SUDO sh -c 'cat > /var/lib/ioainet-tunnel/.ssh/authorized_keys && chmod 600 /var/lib/ioainet-tunnel/.ssh/authorized_keys && chown ioainet-tunnel:ioainet-tunnel /var/lib/ioainet-tunnel/.ssh/authorized_keys'" || on_fail
ssh_run "$SUDO sshd -t" </dev/null || on_fail
ssh_run "$SUDO sh -c 'systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true'" </dev/null || on_fail
sleep 1

# Проверка конфигурации
eff="$(ssh_run "$SUDO sshd -T -C user=ioainet-tunnel,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=2222" </dev/null)"
printf '%s\n' "$eff" | grep -q 'core\.ioainet\.io:443' || { echo "FAIL: в sshd -T нет core.ioainet.io:443" >&2; on_fail; }
if printf '%s\n' "$eff" | grep -q '\*\.ioainet\.io'; then echo "FAIL: шаблон *.ioainet.io остался" >&2; on_fail; fi
echo "OK: sshd -T — явные имена в PermitOpen"

# Проверка SOCKS тоннелем владельца
SP=""
cleanup_sp() { [ -n "$SP" ] && kill "$SP" 2>/dev/null || true; wait "$SP" 2>/dev/null || true; SP=""; }
trap 'cleanup_sp; rm -rf "$TMPD"' EXIT
ssh -N -p "$SSH_PORT" -i "$TUN_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$TMPD/kh" \
  -L 127.0.0.1:19443:127.0.0.1:9443 -D 127.0.0.1:11180 "ioainet-tunnel@$SSH_HOST" >"$TMPD/ssh.log" 2>&1 &
SP=$!; sleep 3
code="$(curl -sk -m 8 -o /dev/null -w '%{http_code}' https://127.0.0.1:19443 || true)"
echo "local 9443 HTTP $code"; [[ "$code" == 200 ]] || { cat "$TMPD/ssh.log" >&2; on_fail; }
for h in core.ioainet.io auth.ioainet.io infra.ioainet.io; do
  c="$(curl -s -m 10 -k -o /dev/null -w '%{http_code}' --socks5-hostname 127.0.0.1:11180 "https://$h" || true)"
  u="$(curl -s -m 10 -k -o /dev/null -w '%{redirect_url}' --socks5-hostname 127.0.0.1:11180 "https://$h" || true)"
  echo "SOCKS $h -> HTTP $c ${u:+($u)}"
  [[ "$c" != 000 ]] || { cat "$TMPD/ssh.log" >&2; on_fail; }
done
bad="$(curl -s -m 6 -o /dev/null -w '%{http_code}' --socks5-hostname 127.0.0.1:11180 https://example.com || true)"
echo "SOCKS example.com (должен быть запрещён) HTTP ${bad:-000}"
[[ "$bad" == 000 ]] || { echo "FAIL: чужой домен прошёл через SOCKS" >&2; on_fail; }
cleanup_sp
echo "DONE: тоннель исправлен, бэкап $BK"
