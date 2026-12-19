#!/usr/bin/env bash
# Hardening нового сервера ioainet (Hostkey 212.108.82.12) по дереву плана 1.2.
# Запуск ПОСЛЕ снапшота «clean-01» и read-only инвентаризации:
#   bash scripts/ioainet-hardening.sh
# Переменные: SSH_HOST (212.108.82.12), SSH_PORT (22 — текущий root-вход),
#   SSH_USER (root), SSH_KEY (/root/ioainet_server_key), NEW_USER (ioainet), NEW_PORT (2222).
# Защита: бэкап /etc/ssh,/etc/ufw,... + аварийный откат по таймеру (10 мин), пока новая
#         сессия ioainet@2222 не подтверждена; при сбое — откат конфига/порта/UFW.
# Скрипт идемпотентен (можно перезапускать), секреты не печатает.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-22}
SSH_USER=${SSH_USER:-root}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
NEW_USER=${NEW_USER:-ioainet}
NEW_PORT=${NEW_PORT:-2222}
PUBKEY_FILE=${PUBKEY_FILE:-${SSH_KEY}.pub}

[[ -r "$SSH_KEY" ]] || { echo "нет ключа: $SSH_KEY" >&2; exit 1; }
[[ -r "$PUBKEY_FILE" ]] || { echo "нет публичного ключа: $PUBKEY_FILE" >&2; exit 1; }
PUBKEY="$(tr -d '\n\r' < "$PUBKEY_FILE")"

ssh_opts=(-i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=10
          -o UserKnownHostsFile="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}")
ssh_old() { ssh -p "$SSH_PORT" "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new "$SSH_USER@$SSH_HOST" "$@"; }
ssh_new() { ssh -p "$NEW_PORT" "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new "$NEW_USER@$SSH_HOST" "$@"; }

journal() { # запись в локальный журнал операций (если есть)
  local f="$ROOT/var/ops-journal.log"
  mkdir -p "$(dirname "$f")"
  printf '%s hardening: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$f" || true
}

echo "[0/7] Preflight: root-доступ на $SSH_HOST:$SSH_PORT"
ssh_old 'test "$(id -u)" = 0' && echo "root OK"

TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/root/ioainet-hardening-backup-$TS.tar.gz"
echo "[1/7] Бэкап конфигов на сервере → $BK"
ssh_old "set -e; umask 077; tar czf '$BK' /etc/ssh /etc/ufw /etc/default/ufw /etc/fail2ban /etc/apt/apt.conf.d /etc/sudoers.d 2>/dev/null || tar czf '$BK' /etc/ssh; chmod 600 '$BK'; ls -l '$BK'"

# Аварийный откат: восстанавливает ssh/ufw/fail2ban и возвращает root@22 (запускается
# по таймеру, если новая сессия не подтверждена; либо вручную).
ssh_old "cat > /root/ioainet-hardening-rollback.sh <<'EOS'
#!/bin/bash
# Аварийный откат hardening (запускается таймером или вручную).
set -x
tar xzf '$BK' -C / 2>/dev/null || true
rm -f /etc/ssh/sshd_config.d/99-ioainet.conf
rm -f /etc/ssh/sshd_config.d/00-ioainet-auth.conf
rm -rf /etc/systemd/system/ssh.socket.d
systemctl daemon-reload
systemctl restart ssh.socket 2>/dev/null || systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
ufw disable 2>/dev/null || true
systemctl disable --now fail2ban 2>/dev/null || true
EOS
chmod 700 /root/ioainet-hardening-rollback.sh"

echo "[2/7] Обновления ОС, chrony, fail2ban, ufw, unattended-upgrades (только security)"
ssh_old 'set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" dist-upgrade
apt-get -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" install chrony fail2ban ufw unattended-upgrades ca-certificates curl
timedatectl set-timezone Europe/Moscow 2>/dev/null || true
systemctl enable --now chrony 2>/dev/null || true
# unattended-upgrades: автообновление только security-origins (Ubuntu default), без autoreset.
cat > /etc/apt/apt.conf.d/20auto-upgrades <<EOF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
cat > /etc/apt/apt.conf.d/51ioainet-unattended.conf <<EOF
Unattended-Upgrade::Remove-Unused-Dependencies "false";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Mail "0";
EOF
systemctl enable --now unattended-upgrades 2>/dev/null || true
# fail2ban: sshd jail на новом порту 2222, backend=systemd.
mkdir -p /etc/fail2ban/jail.d
cat > /etc/fail2ban/jail.d/ioainet.local <<EOF
[sshd]
enabled = true
port = 2222
backend = systemd
maxretry = 4
bantime = 1h
findtime = 10m
EOF
systemctl enable fail2ban 2>/dev/null || true
'

echo "[3/7] Пользователь $NEW_USER (sudo по ключу), ключ, sshd 22+2222 (переходный этап)"
KEY_B64="$(printf '%s\n' "$PUBKEY" | base64 -w0)"
ssh_old "set -e
id '$NEW_USER' >/dev/null 2>&1 || useradd -m -s /bin/bash '$NEW_USER'
usermod -aG sudo '$NEW_USER'
install -d -m 700 -o '$NEW_USER' -g '$NEW_USER' /home/'$NEW_USER'/.ssh
echo '$PUBKEY' > /home/'$NEW_USER'/.ssh/authorized_keys
chown '$NEW_USER':'$NEW_USER' /home/'$NEW_USER'/.ssh/authorized_keys
chmod 600 /home/'$NEW_USER'/.ssh/authorized_keys
echo '$NEW_USER ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-ioainet
chmod 440 /etc/sudoers.d/90-ioainet
visudo -cf /etc/sudoers.d/90-ioainet
# Переходный sshd: порт 22 (root по ключу) + 2222 (ioainet), без паролей.
mkdir -p /etc/ssh/sshd_config.d
# sshd: первое полученное значение побеждает; 00-* перекрывает 50-cloud-init.conf
printf '%s\n' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' > /etc/ssh/sshd_config.d/00-ioainet-auth.conf
cat > /etc/ssh/sshd_config.d/99-ioainet.conf <<EOF
# ioainet hardening (переходный этап)
Port 22
Port '$NEW_PORT'
PermitRootLogin yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers $NEW_USER root
GatewayPorts no
X11Forwarding no
MaxAuthTries 3
EOF
if systemctl is-active --quiet ssh.socket 2>/dev/null; then
  mkdir -p /etc/systemd/system/ssh.socket.d
  cat > /etc/systemd/system/ssh.socket.d/10-ioainet-port.conf <<EOF
[Socket]
ListenStream=
ListenStream=22
ListenStream='$NEW_PORT'
EOF
  systemctl daemon-reload
fi
sshd -t
systemctl restart ssh.socket 2>/dev/null || systemctl restart ssh 2>/dev/null || systemctl restart sshd
ss -tlnp | grep -E ':(22|'$NEW_PORT')\\b' || true
"
sleep 2
echo "Проверка второй сессии $NEW_USER@$SSH_HOST:$NEW_PORT (переходный этап)…"
ssh_new 'id; sudo -n true && echo "sudo OK"; hostname'
echo "Вторая сессия работает; закрываем root/22 и убираем переходный этап"
journal "transition ok: $NEW_USER@$SSH_HOST:$NEW_PORT"

echo "[4/7] Финальный sshd: только $NEW_USER, порт $NEW_PORT; страховочный таймер отката 10 мин"
ssh_old "set -e
# Таймер отката: если не подтвердим новую сессию за 10 минут — вернётся root@22.
systemctl stop ioainet-ssh-rollback.timer 2>/dev/null || true
systemd-run --unit=ioainet-ssh-rollback --on-active=10min --timer-property=AccuracySec=10s /root/ioainet-hardening-rollback.sh >/dev/null
cat > /etc/ssh/sshd_config.d/99-ioainet.conf <<EOF
# ioainet hardening (финальный этап)
Port '$NEW_PORT'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers $NEW_USER
GatewayPorts no
X11Forwarding no
MaxAuthTries 3
EOF
if systemctl is-active --quiet ssh.socket 2>/dev/null; then
  cat > /etc/systemd/system/ssh.socket.d/10-ioainet-port.conf <<EOF
[Socket]
ListenStream=
ListenStream='$NEW_PORT'
EOF
  systemctl daemon-reload
fi
sshd -t
systemctl restart ssh.socket 2>/dev/null || systemctl restart ssh 2>/dev/null || systemctl restart sshd
sleep 1
ss -tlnp | grep -E ':($NEW_PORT|22)\\b' || true
"
sleep 2
echo "Проверка финальной сессии $NEW_USER@$SSH_HOST:$NEW_PORT…"
ssh_new 'id -u; sudo -n true && echo "sudo OK"; hostname'
if ssh -p "$SSH_PORT" "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new "$SSH_USER@$SSH_HOST" 'true' 2>/dev/null; then
  echo "ОШИБКА: root@$SSH_PORT всё ещё пускает — откат" >&2
  ssh_new 'sudo /root/ioainet-hardening-rollback.sh' || true
  exit 1
fi
echo "root@$SSH_PORT закрыт — OK"
ssh_new 'sudo systemctl stop ioainet-ssh-rollback.timer 2>/dev/null || true; sudo systemctl reset-failed ioainet-ssh-rollback.timer 2>/dev/null || true'
journal "final ssh ok: root disabled, $NEW_USER@$SSH_HOST:$NEW_PORT"

echo "[5/7] UFW: deny incoming, allow $NEW_PORT/80/443; порт 22 закрыт"
ssh_new "sudo ufw --force reset >/dev/null
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow $NEW_PORT/tcp comment 'ioainet ssh'
sudo ufw allow 80/tcp comment 'http'
sudo ufw allow 443/tcp comment 'https'
sudo ufw --force enable
sudo ufw status verbose
sudo systemctl enable --now fail2ban 2>/dev/null || true"

echo "[6/7] DOCKER-USER guard (oneshot после docker.service; IPv4/IPv6) + уведомление SSH-входов"
ssh_new "sudo tee /usr/local/sbin/ioainet-docker-user.sh >/dev/null <<'EOS'
#!/usr/bin/env bash
# Ограничение опубликованных Docker-портов: снаружи — только 80/443 (и установленный docker
# bridge-трафик), остальное в FORWARD/DOCKER-USER дропается. Запускается после docker.service.
set -u
apply() {
  local ipt=\"\$1\" cmd=\"\$2\"
  command -v \"\$cmd\" >/dev/null 2>&1 || return 0
  \"\$ipt\" -w -S DOCKER-USER >/dev/null 2>&1 || \"\$ipt\" -w -N DOCKER-USER >/dev/null 2>&1 || return 0
  \"\$ipt\" -w -F DOCKER-USER
  \"\$ipt\" -w -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  \"\$ipt\" -w -A DOCKER-USER -i lo -j ACCEPT
  \"\$ipt\" -w -A DOCKER-USER -i br+ -j ACCEPT
  \"\$ipt\" -w -A DOCKER-USER -i veth+ -j ACCEPT
  \"\$ipt\" -w -A DOCKER-USER -p tcp -m multiport --dports 80,443 -j ACCEPT
  \"\$ipt\" -w -A DOCKER-USER -j DROP
}
apply /usr/sbin/iptables iptables
apply /usr/sbin/ip6tables ip6tables
exit 0
EOS
sudo chmod 755 /usr/local/sbin/ioainet-docker-user.sh
sudo tee /etc/systemd/system/ioainet-docker-user.service >/dev/null <<'EOS'
[Unit]
Description=ioainet DOCKER-USER guard (allow only 80/443 inbound from outside)
After=docker.service
Wants=docker.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ioainet-docker-user.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOS
sudo systemctl daemon-reload
sudo systemctl enable ioainet-docker-user.service
sudo /usr/local/sbin/ioainet-docker-user.sh || true

sudo mkdir -p /etc/ioainet
sudo tee /etc/ioainet/notify.conf >/dev/null <<'EOS'
# Заполнить владельцу (chmod 640 root:ioainet): TELEGRAM_BOT_TOKEN=, TELEGRAM_CHAT_ID=
# Пока пусто — вход логируется в journald (tag ioainet-ssh).
EOS
sudo chmod 640 /etc/ioainet/notify.conf
sudo chgrp '$NEW_USER' /etc/ioainet/notify.conf
sudo tee /etc/ssh/sshrc >/dev/null <<'EOS'
#!/bin/sh
# Уведомление о каждом SSH-входе по ключу: journald + Telegram (если настроен notify.conf).
[ -n \"\$SSH_CONNECTION\" ] || exit 0
set -- \$SSH_CONNECTION
CIP=\"\$1\"
U=\"\$(id -un)\"
logger -t ioainet-ssh \"SSH login user=\$U from=\$CIP\"
if [ -r /etc/ioainet/notify.conf ]; then
  . /etc/ioainet/notify.conf
  if [ -n \"\${TELEGRAM_BOT_TOKEN:-}\" ] && [ -n \"\${TELEGRAM_CHAT_ID:-}\" ]; then
    curl -s -m 5 \"https://api.telegram.org/bot\${TELEGRAM_BOT_TOKEN}/sendMessage\" \\
      --data-urlencode \"chat_id=\${TELEGRAM_CHAT_ID}\" \\
      --data-urlencode \"text=ioainet SSH login: \$U from \$CIP\" >/dev/null 2>&1 || true
  fi
fi
exit 0
EOS
sudo chmod 755 /etc/ssh/sshrc
"
ssh_new 'ssh_src=$(sudo grep -c "^$(getent passwd ioainet | cut -d: -f6)" /etc/passwd >/dev/null 2>&1; true); hostname; timedatectl 2>/dev/null | head -3; sudo ufw status | head -8; sudo systemctl is-enabled ioainet-docker-user.service fail2ban unattended-upgrades 2>/dev/null || true'

echo "[7/7] Готово. Проверка: ssh -p $NEW_PORT -i $SSH_KEY $NEW_USER@$SSH_HOST"
journal "hardening done: $NEW_USER@$SSH_HOST:$NEW_PORT (UFW 2222/80/443, root/22 закрыт)"
