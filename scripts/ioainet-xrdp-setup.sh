#!/usr/bin/env bash
# План 5.1: XRDP + XFCE на loopback 127.0.0.1:3389; ufw 3389 не открывать;
# отдельный непривилегированный пользователь ioainet-desktop (без sudo/docker, пароль — владелец);
# проверка: слушает только 127.0.0.1, снаружи 3389 закрыт, туннель 13389 достигает XRDP,
# временный тестовый пользователь проходит RDP auth-only, затем удаляется.
# Бэкап → установка/конфиг → проверки → откат при ошибке.
# Запуск: bash scripts/ioainet-xrdp-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true" </dev/null >/dev/null 2>&1 && SUDO="sudo -n" || true
[ -n "$SUDO" ] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
TUN_KEY="${TUN_KEY:-$ROOT/secrets/ioainet_tunnel_win_ed25519}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/xrdp-$TS"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s xrdp: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0; USER_CREATED=0; TEST_CREATED=0; TUN_PID=""
rollback() {
  local rc=$?; set +e
  [ "$TUN_PID" ] && kill "$TUN_PID" 2>/dev/null || true
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат xrdp (rc=$rc)" >&2
  ssh_run "$SUDO sh -c 'systemctl disable --now xrdp xrdp-sesman 2>/dev/null || true'" || true
  if [ "$TEST_CREATED" = 1 ]; then ssh_run "$SUDO sh -c 'pkill -TERM -u ioainet-rdptest 2>/dev/null || true; sleep 1; userdel -r ioainet-rdptest >/dev/null 2>&1 || userdel -r -f ioainet-rdptest >/dev/null 2>&1 || true'" || true; fi
  if [ "$USER_CREATED" = 1 ]; then ssh_run "$SUDO userdel -r ioainet-desktop >/dev/null 2>&1 || true" || true; fi
  if ssh_run "$SUDO test -f '$BK/xrdp.ini.before'" </dev/null; then ssh_run "$SUDO cp -p '$BK/xrdp.ini.before' /etc/xrdp/xrdp.ini" || true; fi
  ssh_run "$SUDO systemctl daemon-reload" || true
  journal "rollback (backup=$BK)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight"
ssh_run "$SUDO test -f /etc/ufw/ufw.conf" || die "нет ufw"
ssh_run "$SUDO ufw status | grep -q 'Status: active'" || die "ufw не active"
if ssh_run "$SUDO ufw status | grep -qE '^3389(/tcp)?[[:space:]]+ALLOW'"; then die "3389 уже открыт в ufw — неожиданно"; fi
if ssh_run "$SUDO sh -c 'ss -lntp | grep -q \":3389 \"'"; then
  ssh_run "$SUDO sh -c 'ss -lntp | grep \":3389 \" | grep -q \"127.0.0.1:3389\" && ss -lntp | grep \":3389 \" | grep -q xrdp'" || die "3389 слушает не xrdp/не loopback"
  echo "INFO: существующий xrdp на 127.0.0.1:3389 (перезапустим)"
fi
[[ -r "$TUN_KEY" ]] || die "нет ключа тоннеля $TUN_KEY"
echo "OS: $(ssh_run '. /etc/os-release; echo $PRETTY_NAME')"

echo "[2/8] Бэкап → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"; for f in /etc/xrdp/xrdp.ini /etc/xrdp/sesman.ini /etc/xrdp/startwm.sh /etc/ufw/user.rules /etc/ufw/user6.rules; do [ -f \"\$f\" ] && cp -p \"\$f\" \"$BK/\$(basename \$f).before\"; done; ufw status numbered > \"$BK/ufw.before\" 2>&1 || true; getent passwd > \"$BK/passwd.before\"'"
ARMED=1

echo "[3/8] Установка xrdp, xfce4, xfce4-terminal, dbus-x11, xvfb, freerdp3-x11"
ssh_run "DEBIAN_FRONTEND=noninteractive $SUDO apt-get update -qq" >/dev/null
ssh_run "DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y --no-install-recommends xrdp xorgxrdp xfce4 xfce4-terminal dbus-x11 xvfb freerdp3-x11" >/dev/null
ssh_run "$SUDO test -x /usr/sbin/xrdp" || die "xrdp не установлен"
ssh_run "$SUDO sh -c 'command -v startxfce4 >/dev/null'" || die "startxfce4 не установлен"
ssh_run "$SUDO test -f /etc/xrdp/xrdp.ini" || die "нет /etc/xrdp/xrdp.ini"

echo "[4/8] xrdp.ini: порт только 127.0.0.1:3389 (в [Globals])"
ssh_run "$SUDO python3 -" <<'PY'
p='/etc/xrdp/xrdp.ini'
lines=open(p,encoding='utf-8').read().splitlines()
in_glob=False; done=False; out=[]
for l in lines:
    s=l.strip()
    if s.startswith('['): in_glob=(s=='[Globals]')
    if in_glob and s.startswith('port='):
        if not done:
            out.append('port=tcp://127.0.0.1:3389'); done=True
    elif in_glob and s.startswith('address='):
        out.append('address=127.0.0.1')
    else:
        out.append(l)
if not done:
    try:
        idx=next(i for i,l in enumerate(out) if l.strip()=='[Globals]')
        out.insert(idx+1,'port=tcp://127.0.0.1:3389')
    except StopIteration:
        raise SystemExit('no [Globals] in xrdp.ini')
open(p,'w',encoding='utf-8').write('\n'.join(out)+'\n')
print('xrdp.ini listen -> 127.0.0.1:3389')
PY
ssh_run "$SUDO grep -nE '^\[Globals\]|^port=|^address=' /etc/xrdp/xrdp.ini | head -6"

echo "[5/8] Пользователь ioainet-desktop (без sudo/docker; пароль — владелец)"
if ! ssh_run "$SUDO id ioainet-desktop >/dev/null 2>&1"; then
  ssh_run "$SUDO adduser --disabled-password --gecos '' ioainet-desktop >/dev/null"
  USER_CREATED=1
fi
ssh_run "$SUDO usermod -L ioainet-desktop"
ssh_run "$SUDO usermod -s /bin/bash -d /home/ioainet-desktop ioainet-desktop"
ssh_run "$SUDO chmod 700 /home/ioainet-desktop"
ssh_run "$SUDO tee /home/ioainet-desktop/.xsession >/dev/null" <<'EOS'
#!/bin/sh
ulimit -u 512 -n 2048 -f 2097152 2>/dev/null || true
export XDG_RUNTIME_DIR="/tmp/runtime-$(id -u)"
mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
exec dbus-launch --exit-with-session startxfce4
EOS
ssh_run "$SUDO chown ioainet-desktop:ioainet-desktop /home/ioainet-desktop/.xsession && $SUDO chmod 755 /home/ioainet-desktop/.xsession"
ssh_run "$SUDO sh -c 'id -nG ioainet-desktop | grep -qE \"(^| )(sudo|docker)( |$)\" && exit 1 || true'" || die "ioainet-desktop в sudo/docker!"

echo "[6/8] Запуск xrdp/xrdp-sesman и проверка loopback/ufw"
ssh_run "$SUDO systemctl enable --now xrdp xrdp-sesman"
sleep 2
ssh_run "$SUDO systemctl is-active xrdp xrdp-sesman" | tr '\n' ' '; echo
LISTEN="$(ssh_run "$SUDO ss -lntp | grep ':3389 ' || true")"
echo "LISTEN: $LISTEN"
printf '%s\n' "$LISTEN" | grep -q '127\.0\.0\.1:3389' || die "xrdp не слушает 127.0.0.1:3389"
if printf '%s\n' "$LISTEN" | grep -qE '(^|[[:space:]])(\*|0\.0\.0\.0|\[::\]):3389'; then die "xrdp слушает не только loopback: $LISTEN"; fi
ssh_run "$SUDO ufw status | grep -qE '^3389(/tcp)?[[:space:]]+ALLOW' && exit 1 || true" || die "3389 в ufw!"
echo "OK: xrdp слушает только 127.0.0.1:3389; ufw 3389 не открыт"

SINCE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "[7/8] Тесты: внешний скан 3389 закрыт; туннель 13389→3389; RDP auth-only (временный пользователь)"
# внешний скан с локальной машины
if timeout 4 bash -c '</dev/tcp/212.108.82.12/3389' >/dev/null 2>&1; then die "3389 доступен снаружи!"; else echo "OK: снаружи 3389 закрыт"; fi
# туннель владельца: локальный 13389 → VPS 3389
ssh -N -f -p "$SSH_PORT" -i "$TUN_KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile="$ROOT/var/known_hosts" -L 127.0.0.1:13389:127.0.0.1:3389 "ioainet-tunnel@$SSH_HOST"
TUN_PID="$(for p in /proc/[0-9]*; do c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null || true); case "$c" in *13389:127.0.0.1:3389*) echo "${p##*/}";; esac; done | head -1)"
sleep 1
node - <<'JS' || die "туннель 13389 не получил RDP-ответ"
const net=require('node:net');
const s=net.connect({host:'127.0.0.1',port:13389});
const req=Buffer.from([3,0,0,19,14,224,0,0,0,0,0,1,0,8,0,3,0,0,0]);
const t=setTimeout(()=>{console.error('timeout');s.destroy();process.exit(1)},5000);
s.on('connect',()=>s.write(req));
s.on('data',d=>{clearTimeout(t);console.log('RDP ответ через туннель: '+d.length+' байт');s.destroy();process.exit(d.length>=4&&d[0]===3?0:1)});
s.on('error',e=>{clearTimeout(t);console.error(e.code);process.exit(1)});
JS
[ -n "$TUN_PID" ] && kill "$TUN_PID" 2>/dev/null || true; TUN_PID=""
# временный пользователь для auth-only
RDP_PASS="$(openssl rand -hex 12)"
ssh_run "$SUDO sh -c 'pkill -TERM -u ioainet-rdptest 2>/dev/null || true; sleep 1; userdel -r ioainet-rdptest >/dev/null 2>&1 || userdel -r -f ioainet-rdptest >/dev/null 2>&1 || true'" || true
ssh_run "$SUDO useradd -m -s /bin/bash ioainet-rdptest"
TEST_CREATED=1
ssh_run "$SUDO sh -c 'echo \"ioainet-rdptest:$RDP_PASS\" | chpasswd'"
ssh_run "$SUDO cp /home/ioainet-desktop/.xsession /home/ioainet-rdptest/.xsession && $SUDO chown ioainet-rdptest:ioainet-rdptest /home/ioainet-rdptest/.xsession && $SUDO chmod 755 /home/ioainet-rdptest/.xsession"
CLIENT="$(ssh_run "$SUDO sh -c 'command -v xfreerdp || command -v xfreerdp3 || true'")"
[ -n "$CLIENT" ] || die "не найден xfreerdp/xfreerdp3"
echo "RDP client: $CLIENT"
RDP_RC=0
ssh_run "$SUDO bash -s" > "$TMPD/rdp.out" 2>&1 <<EOS || RDP_RC=$?
Xvfb :99 -screen 0 1024x768x24 >/dev/null 2>&1 &
XV=\$!
sleep 1
DISPLAY=:99 timeout 14 '$CLIENT' /v:127.0.0.1:3389 /u:ioainet-rdptest /p:'$RDP_PASS' /cert:ignore /size:800x600 /log-level:WARN >/tmp/ioainet-rdp.log 2>&1 &
CP=\$!
sleep 8
echo "RDP_PROCS:"
pgrep -u ioainet-rdptest -a 2>/dev/null | head -12 || true
wait \$CP
echo "RDP_CLIENT_RC=\$?"
kill \$XV 2>/dev/null || true
tail -5 /tmp/ioainet-rdp.log || true
exit 0
EOS
echo "xfreerdp output:"; tail -15 "$TMPD/rdp.out" || true
if grep -qiE 'LOGON_FAILURE|Authentication failure|ERRCONNECT_LOGON_FAILURE|status 0x' "$TMPD/rdp.out"; then die "RDP вход не прошёл"; fi
ssh_run "$SUDO bash -c 'journalctl -u xrdp --since \"$SINCE\" --no-pager | grep -qiE \"X server could not be started|Can.t create session\" && exit 1 || true'" || die "XRDP не стартовал X-сессию (X server could not be started)"
if grep -qE 'xfce4-session|xfwm4|xfdesktop|startxfce4|Xorg' "$TMPD/rdp.out"; then echo "OK: RDP-сессия XFCE запущена"; grep -E 'xfce4-session|xfwm4|xfdesktop|startxfce4|Xorg' "$TMPD/rdp.out" | head -3; else die "XFCE-процессы не найдены в RDP-сессии"; fi
ssh_run "$SUDO pkill -TERM -u ioainet-rdptest 2>/dev/null || true" || true
sleep 1
ssh_run "$SUDO sh -c 'pkill -TERM -u ioainet-rdptest 2>/dev/null || true; sleep 1; userdel -r ioainet-rdptest >/dev/null 2>&1 || userdel -r -f ioainet-rdptest >/dev/null 2>&1 || true'"; TEST_CREATED=0
unset RDP_PASS
unset RDP_PASS

echo "[8/8] Готово"
DONE=1
journal "XRDP+XFCE установлен: listen 127.0.0.1:3389, ufw 3389 закрыт, туннель 13389 получает RDP-ответ; пользователь ioainet-desktop (без sudo/docker, пароль не задан — владелец: passwd); backup=$BK"
echo "ГОТОВО: XRDP+XFCE на 127.0.0.1:3389; пользователь ioainet-desktop; владельцу задать пароль: sudo passwd ioainet-desktop; бэкап $BK"
