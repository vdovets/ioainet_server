#!/usr/bin/env bash
# 4.4: хост-часть переноса Perplexity MCP: выделенный tunnel-пользователь pplx-bridge,
# restricted authorized_keys (permitlisten 172.21.0.1:8410), GatewayPorts clientspecified,
# ufw allow только из egress-подсети к 172.21.0.1:8410.
# Защита: бэкап sshd/authorized_keys/ufw-вывода → проверка sshd -t → новый SSH-тест → откат.
# Запуск: bash scripts/ioainet-44-perplexity-tunnel.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PUBKEY_FILE="${PUBKEY_FILE:-$ROOT/secrets/ioainet_tunnel_win_ed25519.pub}"
TUNNEL_USER=${TUNNEL_USER:-pplx-bridge}
BRIDGE_IP=${BRIDGE_IP:-172.21.0.1}; BRIDGE_PORT=${BRIDGE_PORT:-8410}
BRIDGE_SUBNET=${BRIDGE_SUBNET:-172.21.0.0/16}
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/44-perplexity-$TS"; TMPD="$(mktemp -d)"; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 44-perplexity-tunnel: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PUBKEY_FILE" ]] || { echo "нет публичного ключа $PUBKEY_FILE" >&2; exit 1; }
PUBKEY="$(tr -d '\n\r' < "$PUBKEY_FILE")"
printf '%s' "$PUBKEY" | grep -qE '^ssh-ed25519 [A-Za-z0-9+/=]+' || { echo "PUBKEY_FILE не ssh-ed25519" >&2; exit 1; }
# ControlMaster: запасной канал на случай проблем с новым sshd-конфигом.
CM="$TMPD/cm"; ssh "${SSH_OPTS[@]}" -o ControlMaster=yes -o ControlPath="$CM" -o ControlPersist=30 -N -f "$SSH_USER@$SSH_HOST"
cm_run() { ssh -S "$CM" -p "$SSH_PORT" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o BatchMode=yes "$SSH_USER@$SSH_HOST" "$@"; }
rollback() {
  set +e; echo "ОШИБКА — откат tunnel-настройки" >&2
  cm_run "$SUDO cp -a '$BK/99-ioainet.conf' /etc/ssh/sshd_config.d/99-ioainet.conf" || ssh_run "$SUDO cp -a '$BK/99-ioainet.conf' /etc/ssh/sshd_config.d/99-ioainet.conf" || true
  cm_run "$SUDO sshd -t && sudo systemctl reload ssh" || ssh_run "$SUDO sshd -t && sudo systemctl reload ssh" || true
  journal "rollback tunnel: sshd config restored"
}
cleanup() { local rc=$?; [ "$rc" != "0" ] && rollback; ssh -S "$CM" -O exit "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 || true; rm -rf "$TMPD" || true; journal "finish rc=$rc"; }
trap cleanup EXIT

echo "[1/6] Бэкап sshd/ufw → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO cp -a /etc/ssh/sshd_config.d/99-ioainet.conf '$BK/99-ioainet.conf'"
ssh_run "$SUDO sh -c 'ufw status numbered > \"$BK/ufw-before.txt\" 2>&1 || true'"

echo "[2/6] Пользователь $TUNNEL_USER (без shell, без пароля)"
if ! ssh_run "id '$TUNNEL_USER' >/dev/null 2>&1"; then
  ssh_run "$SUDO useradd --system --home-dir /var/lib/$TUNNEL_USER --create-home --shell /usr/sbin/nologin '$TUNNEL_USER'"
fi
ssh_run "$SUDO install -d -o '$TUNNEL_USER' -g '$TUNNEL_USER' -m 700 /var/lib/$TUNNEL_USER/.ssh"
printf 'restrict,port-forwarding,permitlisten="%s:%s" %s\n' "$BRIDGE_IP" "$BRIDGE_PORT" "$PUBKEY" > "$TMPD/authorized_keys"
ssh_run "$SUDO install -o '$TUNNEL_USER' -g '$TUNNEL_USER' -m 600 /dev/stdin /var/lib/$TUNNEL_USER/.ssh/authorized_keys" < "$TMPD/authorized_keys"
echo "authorized_keys: restrict,port-forwarding,permitlisten=$BRIDGE_IP:$BRIDGE_PORT"

echo "[3/6] sshd: AllowUsers + GatewayPorts clientspecified"
ssh_run "$SUDO sh -c 'f=/etc/ssh/sshd_config.d/99-ioainet.conf; grep -q \"^AllowUsers .*\\b$TUNNEL_USER\\b\" \"\$f\" || sed -i -E \"s/^AllowUsers.*/AllowUsers ioainet $TUNNEL_USER/\" \"\$f\"; sed -i -E \"s/^GatewayPorts.*/GatewayPorts clientspecified/\" \"\$f\"; grep -q \"^GatewayPorts\" \"\$f\" || echo \"GatewayPorts clientspecified\" >> \"\$f\"'"
ssh_run "$SUDO sshd -t"
ssh_run "$SUDO systemctl reload ssh"
sleep 1
echo "sshd -t OK, reload выполнен; проверка нового соединения"
ssh_run "hostname >/dev/null && echo NEW_SSH_OK" || { echo "новое SSH-соединение не поднялось — откат" >&2; exit 1; }
ssh_run "$SUDO sshd -T | grep -E '^(allowusers|gatewayports) '"

echo "[4/6] ufw: разрешить только из $BRIDGE_SUBNET к $BRIDGE_IP:$BRIDGE_PORT"
if ! ssh_run "$SUDO ufw status | grep -q '$BRIDGE_IP $BRIDGE_PORT/tcp.*$BRIDGE_SUBNET'"; then
  ssh_run "$SUDO ufw allow from $BRIDGE_SUBNET to $BRIDGE_IP port $BRIDGE_PORT proto tcp comment 'ioainet perplexity bridge'"
fi
ssh_run "$SUDO ufw status | grep -E '$BRIDGE_IP $BRIDGE_PORT|8410' || true"

echo "[5/6] Проверка: порт слушает только после туннеля (сейчас может быть пусто)"
ssh_run "$SUDO ss -ltn 2>/dev/null | grep -E '$BRIDGE_IP:$BRIDGE_PORT' || echo 'туннель ещё не поднят — ок'"
echo "[6/6] Готово. Команда на ноутбуке (запускает новый bridge-скрипт):"
echo "  ssh -N -T -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -i C:\\Users\\vdove\\OneDrive\\Desktop\\ioainet_io\\ioainet_tunnel_win_ed25519.txt -p $SSH_PORT -R $BRIDGE_IP:$BRIDGE_PORT:127.0.0.1:8000 $TUNNEL_USER@$SSH_HOST"
journal "4.4 perplexity-tunnel host setup OK: user=$TUNNEL_USER restricted key, GatewayPorts clientspecified, ufw $BRIDGE_SUBNET -> $BRIDGE_IP:$BRIDGE_PORT; backup=$BK"
echo "ГОТОВО: хост-часть туннеля; бэкап $BK"
