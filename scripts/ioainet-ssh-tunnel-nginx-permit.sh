#!/usr/bin/env bash
# Добавить nginx.ioainet.io (80/443) в PermitOpen sshd и permitopen ключа ioainet-tunnel (SOCKS-тоннель).
# Защита: бэкап -> правка -> sshd -t -> reload -> проверка sshd -T и SOCKS; авто-откат при ошибке.
# Запуск: SSH_KEY=/tmp/ioainet_server_key KNOWN_HOSTS=/tmp/ioainet_known_hosts bash scripts/ioainet-ssh-tunnel-nginx-permit.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
TUN_KEY="${TUN_KEY:-$ROOT/secrets/ioainet_tunnel_win_ed25519}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/ssh-tunnel-nginx-$TS"
TMPD="$(mktemp -d)"; umask 077
SP=""
cleanup() { [ -n "$SP" ] && kill "$SP" 2>/dev/null || true; rm -rf "$TMPD"; }
trap cleanup EXIT
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -n "$SUDO" ]] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
journal() { mkdir -p "$ROOT/var"; printf '%s ssh-nginx-permit: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }

ssh_run "$SUDO cat /etc/ssh/sshd_config.d/99-ioainet.conf" </dev/null > "$TMPD/99.old"
ssh_run "$SUDO cat /var/lib/ioainet-tunnel/.ssh/authorized_keys" </dev/null > "$TMPD/ak.old"

node - "$TMPD/99.old" "$TMPD/99.new" "$TMPD/ak.old" "$TMPD/ak.new" <<'JS' > "$TMPD/changed"
const fs=require('fs');
const [cOld,cNew,aOld,aNew]=process.argv.slice(2);
const add=['nginx.ioainet.io:443','nginx.ioainet.io:80'];
let changed=0;
let c=fs.readFileSync(cOld,'utf8');
const m=c.match(/^\s*PermitOpen\s+(.*)$/m);
if(!m){ console.error('PermitOpen line not found'); process.exit(1); }
let toks=m[1].trim().split(/\s+/);
for(const t of add) if(!toks.includes(t)){ toks.push(t); changed++; }
c=c.replace(/^\s*PermitOpen\s+.*$/m,'    PermitOpen '+toks.join(' '));
fs.writeFileSync(cNew,c);
let a=fs.readFileSync(aOld,'utf8');
a=a.split('\n').map(line=>{
  if(!line.includes('permitopen=')) return line;
  const sp=line.indexOf(' ');
  if(sp<0) return line;
  let opts=line.slice(0,sp);
  for(const t of add) if(!opts.includes('permitopen="'+t+'"')){ opts+=',permitopen="'+t+'"'; changed++; }
  return opts+line.slice(sp);
}).join('\n');
fs.writeFileSync(aNew,a);
console.log(changed);
JS
CHANGE_LOG="$(cat "$TMPD/changed")"
if [ "$CHANGE_LOG" = "0" ]; then echo "OK: nginx.ioainet.io уже в PermitOpen и authorized_keys — ничего не менял"; exit 0; fi
echo "Изменений: $CHANGE_LOG"

ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"; cp -p /etc/ssh/sshd_config.d/99-ioainet.conf \"$BK/99-ioainet.conf.before\"; cp -p /var/lib/ioainet-tunnel/.ssh/authorized_keys \"$BK/authorized_keys.before\"'" </dev/null
echo "backup=$BK"

restore() {
  ssh_run "$SUDO sh -c \"cp -p '$BK/99-ioainet.conf.before' /etc/ssh/sshd_config.d/99-ioainet.conf; cp -p '$BK/authorized_keys.before' /var/lib/ioainet-tunnel/.ssh/authorized_keys; chown ioainet-tunnel:ioainet-tunnel /var/lib/ioainet-tunnel/.ssh/authorized_keys; chmod 600 /var/lib/ioainet-tunnel/.ssh/authorized_keys\"" </dev/null || true
  ssh_run "$SUDO sshd -t" </dev/null || true
  ssh_run "$SUDO sh -c 'systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true'" </dev/null || true
  journal "ROLLBACK из $BK"
}
on_fail() { echo "FAIL: откат из $BK" >&2; restore; exit 1; }

cat "$TMPD/99.new" | ssh_run "$SUDO sh -c 'cat > /etc/ssh/sshd_config.d/99-ioainet.conf && chmod 644 /etc/ssh/sshd_config.d/99-ioainet.conf'" || on_fail
cat "$TMPD/ak.new" | ssh_run "$SUDO sh -c 'cat > /var/lib/ioainet-tunnel/.ssh/authorized_keys && chmod 600 /var/lib/ioainet-tunnel/.ssh/authorized_keys && chown ioainet-tunnel:ioainet-tunnel /var/lib/ioainet-tunnel/.ssh/authorized_keys'" || on_fail
ssh_run "$SUDO sshd -t" </dev/null || on_fail
ssh_run "$SUDO sh -c 'systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true'" </dev/null || on_fail
sleep 1

eff="$(ssh_run "$SUDO sshd -T -C user=ioainet-tunnel,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=2222" </dev/null)"
printf '%s\n' "$eff" | grep -q 'nginx\.ioainet\.io:443' || { echo "FAIL: в sshd -T нет nginx.ioainet.io:443" >&2; on_fail; }
echo "OK: sshd -T — nginx.ioainet.io в PermitOpen"

ssh -N -p "$SSH_PORT" -i "$TUN_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$TMPD/kh" -D 127.0.0.1:11181 "ioainet-tunnel@$SSH_HOST" >"$TMPD/ssh.log" 2>&1 &
SP=$!; sleep 3
code="$(curl -s -m 10 -k -o /dev/null -w '%{http_code}' --socks5-hostname 127.0.0.1:11181 https://nginx.ioainet.io || true)"
echo "SOCKS nginx.ioainet.io -> HTTP $code"
if [ "$code" != "200" ]; then cat "$TMPD/ssh.log" >&2; on_fail; fi
bad="$(curl -s -m 6 -o /dev/null -w '%{http_code}' --socks5-hostname 127.0.0.1:11181 https://example.com || true)"
echo "SOCKS example.com (должен быть запрещён) HTTP ${bad:-000}"
if [ "${bad:-000}" != "000" ]; then echo "FAIL: чужой домен прошёл через SOCKS" >&2; on_fail; fi
kill "$SP" 2>/dev/null || true; wait "$SP" 2>/dev/null || true; SP=""
echo "DONE: nginx.ioainet.io разрешён в тоннеле; бэкап $BK"
journal "OK nginx.ioainet.io в PermitOpen; backup=$BK"
