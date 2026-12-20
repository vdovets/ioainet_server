#!/usr/bin/env bash
# Fix ssh.socket drop-in quoting warning: ListenStream='2222' -> ListenStream=2222.
# Backup -> fix -> daemon-reload -> systemd-analyze verify -> check sshd on 2222.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
SSH_RUN() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO="sudo"; SSH_RUN "sudo -n true" </dev/null >/dev/null 2>&1 || SUDO=""
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/ssh-socket-fix-$TS"
F="/etc/systemd/system/ssh.socket.d/10-ioainet-port.conf"
SSH_RUN "$SUDO sh -c 'umask 077; mkdir -p $BK && cp -a $F $BK/10-ioainet-port.conf'"
echo "backup: $BK"
cat > /tmp/ssh-socket-fix.conf <<'CONF'
[Socket]
ListenStream=
ListenStream=2222
CONF
SSH_RUN "$SUDO sh -c 'cat > $F && chmod 644 $F' " < /tmp/ssh-socket-fix.conf || true
# The above pipeline may not pass stdin through sh -c; use tee fallback:
cat /tmp/ssh-socket-fix.conf | SSH_RUN "$SUDO tee $F >/dev/null"
SSH_RUN "$SUDO chmod 644 $F"
SSH_RUN "$SUDO systemctl daemon-reload"
echo "== file:"; SSH_RUN "$SUDO cat $F"
echo "== verify:"; SSH_RUN "$SUDO systemd-analyze verify ssh.socket 2>&1 | grep -E 'ssh.socket|10-ioainet-port' | head -5 || true"
echo "== listening:"; SSH_RUN "$SUDO ss -ltnp 2>/dev/null | grep ':2222 ' | head -3 || ssh -p 2222 -i $SSH_KEY -o BatchMode=yes -o StrictHostKeyChecking=no ioainet@$SSH_HOST true && echo SSH_OK"
echo "== units:"; SSH_RUN "systemctl is-active ssh.service ssh.socket 2>/dev/null | tr '\n' ' '; echo"
echo "OK"
