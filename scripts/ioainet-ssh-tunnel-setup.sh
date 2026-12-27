#!/usr/bin/env bash
# План 1.3.1/1.3.2: отдельный shell-less пользователь тоннеля ioainet-tunnel, GatewayPorts no,
# per-user Match: tunnel — только local forwarding к 9443/81/443/3389 (127.0.0.1), pplx-bridge — только
# remote listen 172.21.0.1:8410. Бэкап sshd-конфига → изменение → sshd -t/reload → тесты → откат при ошибке.
# ВАЖНО (22.12.2026): OpenSSH не раскрывает шаблоны в permitopen/PermitOpen — только явные имена;
# список ниже = активные NPM-хосты (оба порта 80/443). Новый поддомен — добавить в оба списка.
# Запуск: bash scripts/ioainet-ssh-tunnel-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
TUN_KEY="${TUN_KEY:-$ROOT/secrets/ioainet_tunnel_win_ed25519}"
TUN_PUB_FILE="${TUN_PUB_FILE:-$ROOT/secrets/ioainet_tunnel_win_ed25519.pub}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/ssh-tunnel-$TS"
TMPD="$(mktemp -d)"; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -n "$SUDO" ]] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
journal() { mkdir -p "$ROOT/var"; printf '%s ssh-tunnel: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0; USER_CHANGED=0
rollback() {
  local rc=$?; set +e
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат ssh-tunnel (rc=$rc)" >&2
  if ssh_run "$SUDO test -f '$BK/99-ioainet.conf.before'" </dev/null; then
    ssh_run "$SUDO cp -p '$BK/99-ioainet.conf.before' /etc/ssh/sshd_config.d/99-ioainet.conf"
  fi
  ssh_run "$SUDO sshd -t" && ssh_run "$SUDO sh -c 'systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true'" || true
  if [ "$USER_CHANGED" = 1 ]; then
    ssh_run "$SUDO sh -c 'userdel ioainet-tunnel 2>/dev/null || true; rm -rf /var/lib/ioainet-tunnel; getent group ioainet-tunnel >/dev/null && groupdel ioainet-tunnel 2>/dev/null || true'" || true
  fi
  journal "rollback (backup=$BK)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight"
[[ -r "$TUN_KEY" && -r "$TUN_PUB_FILE" ]] || die "нет ключа тоннеля ($TUN_KEY / $TUN_PUB_FILE)"
ssh_run "$SUDO test -f /etc/ssh/sshd_config.d/99-ioainet.conf" || die "нет 99-ioainet.conf"
PUB="$(tr -d '\r\n' < "$TUN_PUB_FILE")"
[[ "$PUB" == ssh-* ]] || die "некорректный публичный ключ тоннеля"

echo "[2/8] Бэкап → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"; cp -p /etc/ssh/sshd_config.d/99-ioainet.conf \"$BK/99-ioainet.conf.before\"'"
ARMED=1

echo "[3/8] Пользователь ioainet-tunnel (без shell, без sudo/docker) + authorized_keys"
ssh_run "$SUDO sh -c 'id ioainet-tunnel >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /var/lib/ioainet-tunnel --shell /usr/sbin/nologin --user-group ioainet-tunnel; usermod -s /usr/sbin/nologin -d /var/lib/ioainet-tunnel ioainet-tunnel'"
USER_CHANGED=1
ssh_run "$SUDO sh -c 'install -d -m 755 -o root -g ioainet-tunnel /var/lib/ioainet-tunnel; install -d -m 700 -o ioainet-tunnel -g ioainet-tunnel /var/lib/ioainet-tunnel/.ssh'"
printf 'restrict,port-forwarding,permitopen="127.0.0.1:9443",permitopen="127.0.0.1:81",permitopen="127.0.0.1:443",permitopen="127.0.0.1:3389",permitopen="212.108.82.12:443",permitopen="212.108.82.12:80",permitopen="auth.ioainet.io:443",permitopen="auth.ioainet.io:80",permitopen="beszel.ioainet.io:443",permitopen="beszel.ioainet.io:80",permitopen="code.ioainet.io:443",permitopen="code.ioainet.io:80",permitopen="core.ioainet.io:443",permitopen="core.ioainet.io:80",permitopen="dsh.ioainet.io:443",permitopen="dsh.ioainet.io:80",permitopen="infra.ioainet.io:443",permitopen="infra.ioainet.io:80",permitopen="logs.ioainet.io:443",permitopen="logs.ioainet.io:80",permitopen="nginx.ioainet.io:443",permitopen="nginx.ioainet.io:80",permitopen="school.ioainet.io:443",permitopen="school.ioainet.io:80",permitopen="status.ioainet.io:443",permitopen="status.ioainet.io:80" %s\n' "$PUB" | ssh_run "$SUDO sh -c 'cat > /var/lib/ioainet-tunnel/.ssh/authorized_keys; chmod 600 /var/lib/ioainet-tunnel/.ssh/authorized_keys; chown ioainet-tunnel:ioainet-tunnel /var/lib/ioainet-tunnel/.ssh/authorized_keys'"
ssh_run "$SUDO sh -c 'id ioainet-tunnel | grep -qE \"sudo|docker\" && exit 1 || true'"

echo "[4/8] sshd: GatewayPorts no, AllowUsers + per-user Match (tunnel local-only, pplx remote 8410)"
ssh_run "$SUDO sh -c 'grep -q \"# ioainet tunnel policy v1\" /etc/ssh/sshd_config.d/99-ioainet.conf || cat >> /etc/ssh/sshd_config.d/99-ioainet.conf' " <<'EOS'
# ioainet tunnel policy v1
Match User ioainet-tunnel
    AllowTcpForwarding local
    GatewayPorts no
    PermitOpen 127.0.0.1:9443 127.0.0.1:81 127.0.0.1:443 127.0.0.1:3389 212.108.82.12:443 212.108.82.12:80 auth.ioainet.io:443 auth.ioainet.io:80 beszel.ioainet.io:443 beszel.ioainet.io:80 code.ioainet.io:443 code.ioainet.io:80 core.ioainet.io:443 core.ioainet.io:80 dsh.ioainet.io:443 dsh.ioainet.io:80 infra.ioainet.io:443 infra.ioainet.io:80 logs.ioainet.io:443 logs.ioainet.io:80 nginx.ioainet.io:443 nginx.ioainet.io:80 school.ioainet.io:443 school.ioainet.io:80 status.ioainet.io:443 status.ioainet.io:80
    PermitTTY no
    AllowAgentForwarding no
Match User pplx-bridge
    AllowTcpForwarding remote
    GatewayPorts clientspecified
    PermitListen 172.21.0.1:8410
    PermitTTY no
    AllowAgentForwarding no
Match all
EOS
ssh_run "$SUDO sh -c 'sed -i \"s/^GatewayPorts clientspecified$/GatewayPorts no/\" /etc/ssh/sshd_config.d/99-ioainet.conf; grep -q \"^AllowUsers.*ioainet-tunnel\" /etc/ssh/sshd_config.d/99-ioainet.conf || sed -i \"s/^AllowUsers /AllowUsers ioainet-tunnel /\" /etc/ssh/sshd_config.d/99-ioainet.conf; sshd -t'"
ssh_run "$SUDO sh -c 'systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true'"

echo "[5/8] sshd -T по пользователям"
for u in ioainet-tunnel pplx-bridge; do
  out="$(ssh_run "$SUDO sshd -T -C user=$u,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=2222" | grep -iE "^(gatewayports|allowtcpforwarding|permitlisten|permitopen|allowusers) " || true)"
  echo "== $u"; echo "$out"
done
ssh_run "$SUDO sshd -T -C user=ioainet-tunnel,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=2222" | grep -qi '^gatewayports no$' || die "gatewayports != no для ioainet-tunnel"
tunnel_t="$(ssh_run "$SUDO sshd -T -C user=ioainet-tunnel,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=2222")"
printf '%s\n' "$tunnel_t" | grep -qi '^allowtcpforwarding local$' || die "tunnel не local-only"
printf '%s\n' "$tunnel_t" | grep -q '127.0.0.1:9443' || die "нет permitopen 9443"
printf '%s\n' "$tunnel_t" | grep -q '127.0.0.1:3389' || die "нет permitopen 3389"
pplx_t="$(ssh_run "$SUDO sshd -T -C user=pplx-bridge,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=2222")"
printf '%s\n' "$pplx_t" | grep -qi '^gatewayports clientspecified$' || die "pplx gatewayports != clientspecified"
printf '%s\n' "$pplx_t" | grep -qi '^permitlisten 172.21.0.1:8410$' || die "pplx permitlisten != 172.21.0.1:8410"

echo "[6/8] Тесты: shell запрещён; local forward 9443 работает; чужой порт и remote forward запрещены"
if timeout 10 ssh -p "$SSH_PORT" -i "$TUN_KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile="$ROOT/var/known_hosts" "ioainet-tunnel@$SSH_HOST" 'id' >/dev/null 2>&1; then
  die "ioainet-tunnel получил shell"
fi
echo "OK: shell для ioainet-tunnel запрещён"
ssh -N -f -p "$SSH_PORT" -i "$TUN_KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile="$ROOT/var/known_hosts" -L 127.0.0.1:19443:127.0.0.1:9443 "ioainet-tunnel@$SSH_HOST"
# найти локальный ssh-процесс этого тоннеля для корректного закрытия
TPID="$(for p in /proc/[0-9]*; do c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null || true); case "$c" in *19443:127.0.0.1:9443*) echo "${p##*/}";; esac; done | head -1)"
sleep 2
code="$(curl -sk -m 8 -o /dev/null -w '%{http_code}' https://127.0.0.1:19443 || true)"
echo "forward 9443 HTTP $code"
[[ "$code" == "200" ]] || die "local forward 9443 не работает (HTTP $code)"
[ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true
ssh -N -f -p "$SSH_PORT" -i "$TUN_KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile="$ROOT/var/known_hosts" -L 127.0.0.1:18080:127.0.0.1:80 "ioainet-tunnel@$SSH_HOST"
TPID2="$(for p in /proc/[0-9]*; do c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null || true); case "$c" in *18080:127.0.0.1:80*) echo "${p##*/}";; esac; done | head -1)"
sleep 2
bad="$(curl -s -m 4 -o /dev/null -w '%{http_code}' http://127.0.0.1:18080 || true)"
[ -n "$TPID2" ] && kill "$TPID2" 2>/dev/null || true
[[ "$bad" != "200" ]] || die "запрещённый forward на :80 прошёл (HTTP $bad)"
echo "OK: forward на :80 отклонён (HTTP ${bad:-fail})"
rf_rc=0; timeout 8 ssh -N -p "$SSH_PORT" -i "$TUN_KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile="$ROOT/var/known_hosts" -R 127.0.0.1:19999:127.0.0.1:80 "ioainet-tunnel@$SSH_HOST" >/dev/null 2>&1 || rf_rc=$?
if [ "$rf_rc" = 0 ] || [ "$rf_rc" = 124 ]; then die "remote forward для ioainet-tunnel разрешён (rc=$rf_rc)"; fi
echo "OK: remote forward для ioainet-tunnel отклонён (rc=$rf_rc)"
echo "OK: remote forward для ioainet-tunnel отклонён"

echo "[7/8] pplx-туннель 8410 не сломан"
ssh_run "$SUDO sh -c 'ss -lntp | grep -q \"172.21.0.1:8410\" && echo OK_LISTEN_8410 || echo WARN_NO_LISTEN_8410'"
ssh_run "$SUDO docker exec -i perplexity-relay node" <<'JS' || die "relay→8410 не проходит"
const net=require('node:net');const s=net.connect({host:'172.21.0.1',port:8410});const t=setTimeout(()=>{s.destroy();process.exit(1)},3000);s.on('connect',()=>{clearTimeout(t);s.destroy();console.log('OK relay→8410');process.exit(0)});s.on('error',(e)=>{clearTimeout(t);console.log('FAIL '+e.code);process.exit(1)});
JS

echo "[8/8] Готово; бэкап $BK"
DONE=1
journal "ssh tunnel setup: user ioainet-tunnel (nologin, key device, permitopen 9443/81/443/3389 local-only), GatewayPorts no + Match pplx-bridge (clientspecified, permitlisten 172.21.0.1:8410); sshd -t/-T OK; tests OK; backup=$BK"
echo "ГОТОВО: тоннель на отдельном пользователе ioainet-tunnel; бэкап $BK"
