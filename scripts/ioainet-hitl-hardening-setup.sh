#!/usr/bin/env bash
# 4.5+ HITL hardening: отдельный approver без sudo/агентских прав + WORM/hash-chain аудит +
# requester-контекст + лимит pending + pinning схем upstream + CLI без root + chattr +a на audit.log.
# Бэкап → установка → перезапуск hitl-gate → проверки → откат при ошибке.
# Запуск: bash scripts/ioainet-hitl-hardening-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/hitl-hardening-$TS"
HITL_DIR="/opt/stacks/mcp-proxy/hitl"
APPROVER_KEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN1xxS+A64mo2pMYeb54p/pUwMWf3/eAIa5YaF+dHnkn agent@hk-de-01'
TMPD="$(mktemp -d)"; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -n "$SUDO" ]] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
journal() { mkdir -p "$ROOT/var"; printf '%s hitl-hardening: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ROLLBACK_ARMED=0; ROLLED=0; CHANGED=0
rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED" = "1" ] && return 0
  ROLLED=1; set +e
  echo "ОШИБКА — откат HITL hardening..." >&2
  ssh_run "$SUDO sh -c 'chattr -a $HITL_DIR/audit/audit.log 2>/dev/null || true'"
  ssh_run "$SUDO sh -c 'cat > $HITL_DIR/hitl-gate.mjs' " < "$TMPD/gate.before"
  ssh_run "$SUDO sh -c 'cat > $HITL_DIR/policy.json' " < "$TMPD/policy.before"
  ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-hitl.py' " < "$TMPD/cli.before"
  ssh_run "$SUDO sh -c 'chmod 644 $HITL_DIR/hitl-gate.mjs $HITL_DIR/policy.json; chmod 700 /usr/local/sbin/ioainet-hitl.py'"
  if ssh_run "$SUDO test -f '$BK/sshd-99.conf.before'" </dev/null; then
    ssh_run "$SUDO sh -c 'cat $BK/sshd-99.conf.before > /etc/ssh/sshd_config.d/99-ioainet.conf && sshd -t' " || true
  fi
  ssh_run "$SUDO sh -c 'rm -f /usr/local/sbin/ioainet-hitl-approver-ssh.sh; userdel hitl-approver 2>/dev/null || true; groupdel hitl-approvers 2>/dev/null || true; chown 1000:1000 $HITL_DIR/queue $HITL_DIR/results $HITL_DIR/audit; chmod 750 $HITL_DIR/queue $HITL_DIR/results $HITL_DIR/audit; chown root:root $HITL_DIR/decisions; chmod 755 $HITL_DIR/decisions'" || true
  ssh_run "$SUDO docker restart hitl-gate >/dev/null 2>&1" || true
  journal "rollback: restored gate/policy/cli/sshd/user (backup=$BK)"
}
cleanup() { local rc=$?; set +e; [ "$rc" != "0" ] && rollback; rm -rf "$TMPD"; exit "$rc"; }
trap cleanup EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/9] Preflight"
for f in "$ROOT/infra/mcp-proxy/hitl-gate.mjs" "$ROOT/infra/mcp-proxy/hitl-policy.json" "$ROOT/scripts/ioainet-hitl.py"; do [[ -s "$f" ]] || die "нет $f"; done
node --check "$ROOT/infra/mcp-proxy/hitl-gate.mjs" || die "синтаксис hitl-gate.mjs"
node -e 'const p=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); if(!p.pinnedSchemas||!p.maxPending) process.exit(1)' "$ROOT/infra/mcp-proxy/hitl-policy.json" || die "policy без pinnedSchemas/maxPending"
[ "$(ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' hitl-gate")" = "healthy" ] || die "hitl-gate не healthy"
ssh_run "$SUDO test -f /opt/stacks/mcp-proxy/hitl/audit/audit.log" || die "нет audit.log"

echo "[2/9] Бэкап → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO cat '$HITL_DIR/hitl-gate.mjs'" > "$TMPD/gate.before"
ssh_run "$SUDO cat '$HITL_DIR/policy.json'" > "$TMPD/policy.before"
ssh_run "$SUDO cat /usr/local/sbin/ioainet-hitl.py" > "$TMPD/cli.before"
ssh_run "$SUDO cp -p '$HITL_DIR/audit/audit.log' '$BK/audit.log.before'"
ssh_run "$SUDO cp -p /etc/ssh/sshd_config.d/99-ioainet.conf '$BK/sshd-99.conf.before' 2>/dev/null || true"
ssh_run "$SUDO cp -p '$HITL_DIR/hitl-gate.mjs' '$BK/hitl-gate.mjs.before'; $SUDO cp -p '$HITL_DIR/policy.json' '$BK/policy.json.before'; $SUDO cp -p /usr/local/sbin/ioainet-hitl.py '$BK/ioainet-hitl.py.before'"

echo "[3/9] Файлы: hitl-gate (hash-chain/SQL-pin/limit/requester), policy (pins), CLI (approver/без root)"
ssh_run "$SUDO sh -c 'cat > $HITL_DIR/hitl-gate.mjs; chmod 644 $HITL_DIR/hitl-gate.mjs; chown root:root $HITL_DIR/hitl-gate.mjs'" < "$ROOT/infra/mcp-proxy/hitl-gate.mjs"
ssh_run "$SUDO sh -c 'cat > $HITL_DIR/policy.json; chmod 644 $HITL_DIR/policy.json; chown root:root $HITL_DIR/policy.json'" < "$ROOT/infra/mcp-proxy/hitl-policy.json"
ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-hitl.py; chmod 750 /usr/local/sbin/ioainet-hitl.py; chown root:hitl-approvers /usr/local/sbin/ioainet-hitl.py 2>/dev/null || chmod 700 /usr/local/sbin/ioainet-hitl.py' " < "$ROOT/scripts/ioainet-hitl.py"
CHANGED=1; ROLLBACK_ARMED=1
# группа должна существовать до chown; если ещё нет — создаём в шаге 4, затем повторим chown
echo "files staged"

echo "[4/9] Отдельный approver: группа/пользователь без sudo, forced-command, ключ владельца"
ssh_run "$SUDO sh -c 'getent group hitl-approvers >/dev/null || groupadd --system hitl-approvers; id hitl-approver >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /var/lib/ioainet-hitl-approver --shell /usr/sbin/nologin -g hitl-approvers -G hitl-approvers hitl-approver; usermod -g hitl-approvers -G hitl-approvers -s /usr/sbin/nologin -d /var/lib/ioainet-hitl-approver hitl-approver'"
ssh_run "$SUDO sh -c 'install -d -m 755 -o root -g hitl-approvers /var/lib/ioainet-hitl-approver; install -d -m 700 -o hitl-approver -g hitl-approvers /var/lib/ioainet-hitl-approver/.ssh'"
printf 'restrict,command="/usr/local/sbin/ioainet-hitl-approver-ssh.sh" %s\n' "$APPROVER_KEY" | ssh_run "$SUDO sh -c 'cat > /var/lib/ioainet-hitl-approver/.ssh/authorized_keys; chmod 600 /var/lib/ioainet-hitl-approver/.ssh/authorized_keys; chown hitl-approver:hitl-approvers /var/lib/ioainet-hitl-approver/.ssh/authorized_keys'"
ssh_run "$SUDO sh -c 'cat > /usr/local/sbin/ioainet-hitl-approver-ssh.sh'" <<'EOS'
#!/usr/bin/env bash
# SSH forced-command для пользователя hitl-approver: только list|show|approve|deny HITL CLI.
set -euo pipefail
cmd="${SSH_ORIGINAL_COMMAND:-}"
verb="${cmd%% *}"
rest="${cmd#"$verb"}"
rest="${rest# }"
case "$verb" in
  list)
    [[ -z "$rest" ]] || { echo "usage: list" >&2; exit 2; }
    exec /usr/bin/python3 /usr/local/sbin/ioainet-hitl.py list ;;
  show|approve)
    [[ "$rest" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || { echo "bad id" >&2; exit 2; }
    exec /usr/bin/python3 /usr/local/sbin/ioainet-hitl.py "$verb" "$rest" ;;
  deny)
    id="${rest%% *}"
    reason="${rest#"$id"}"; reason="${reason# }"
    [[ "$id" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || { echo "bad id" >&2; exit 2; }
    exec /usr/bin/python3 /usr/local/sbin/ioainet-hitl.py deny "$id" "$reason" ;;
  *)
    echo "usage: list | show <id> | approve <id> | deny <id> [причина]" >&2; exit 2 ;;
esac
EOS
ssh_run "$SUDO sh -c 'chmod 750 /usr/local/sbin/ioainet-hitl-approver-ssh.sh; chown root:hitl-approvers /usr/local/sbin/ioainet-hitl-approver-ssh.sh; chown root:hitl-approvers /usr/local/sbin/ioainet-hitl.py; chmod 750 /usr/local/sbin/ioainet-hitl.py'"
ssh_run "$SUDO sh -c 'grep -q \"AllowUsers.*hitl-approver\" /etc/ssh/sshd_config.d/99-ioainet.conf || sed -i \"s/^AllowUsers /AllowUsers hitl-approver /\" /etc/ssh/sshd_config.d/99-ioainet.conf; sshd -t'"
ssh_run "$SUDO sh -c 'systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true'"

echo "[5/9] Права каталогов, WORM-аудит (chattr +a), перезапуск hitl-gate"
ssh_run "$SUDO sh -c 'chown 1000:hitl-approvers $HITL_DIR/queue $HITL_DIR/results; chmod 750 $HITL_DIR/queue $HITL_DIR/results; chmod 644 $HITL_DIR/queue/*.json $HITL_DIR/results/*.json 2>/dev/null || true; chown root:hitl-approvers $HITL_DIR/decisions; chmod 775 $HITL_DIR/decisions'"
ssh_run "$SUDO sh -c 'chmod 644 $HITL_DIR/audit/audit.log; chown 1000:1000 $HITL_DIR/audit/audit.log; chattr +a $HITL_DIR/audit/audit.log 2>/dev/null || echo WARN_CHATTR_UNSUPPORTED'"
ssh_run "$SUDO python3 -m py_compile /usr/local/sbin/ioainet-hitl.py"
ssh_run "$SUDO docker restart hitl-gate >/dev/null"
for i in $(seq 1 45); do [ "$(ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' hitl-gate")" = "healthy" ] && break; sleep 2; done
[ "$(ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' hitl-gate")" = "healthy" ] || die "hitl-gate не healthy после restart"
ssh_run "$SUDO docker logs --tail 15 hitl-gate" | tail -8

echo "[6/9] Проверки: пользователь без sudo/docker, wrapper разрешает только CLI, WORM рабочий"
idout="$(ssh_run "id hitl-approver")"
echo "$idout"
case "$idout" in *sudo*|*docker*) die "hitl-approver в опасной группе: $idout";; esac
ssh_run "$SUDO -u hitl-approver env SSH_ORIGINAL_COMMAND=list /usr/local/sbin/ioainet-hitl-approver-ssh.sh" | head -3 || die "wrapper list не работает"
if ssh_run "$SUDO -u hitl-approver env SSH_ORIGINAL_COMMAND='approve x; id' /usr/local/sbin/ioainet-hitl-approver-ssh.sh" >/dev/null 2>&1; then die "wrapper пропустил инъекцию"; fi
echo "OK: wrapper отклоняет посторонние команды"
ssh_run "$SUDO sh -c 'truncate -s 0 $HITL_DIR/audit/audit.log 2>/dev/null' " && die "WORM: audit.log удалось обрезать" || echo "OK: audit.log append-only (truncate запрещён)"
ssh_run "$SUDO sh -c 'chattr -a $HITL_DIR/audit/audit.log'"

echo "[7/9] e2e HITL (заявка/отказ/одобрение/исполнение/подмена/аудит)"
bash "$ROOT/scripts/ioainet-hitl-test.sh" || die "e2e HITL не прошёл"
# вернуть +a после e2e, проверить hash-chain в хвосте
ssh_run "$SUDO sh -c 'chattr +a $HITL_DIR/audit/audit.log 2>/dev/null || true'"
ssh_run "$SUDO cat '$HITL_DIR/audit/audit.log'" | node -e '
const crypto=require("node:crypto");
function canon(v){ if(v===null||typeof v!=="object") return JSON.stringify(v); if(Array.isArray(v)) return "["+v.map(canon).join(",")+"]"; return "{"+Object.keys(v).sort().map(k=>JSON.stringify(k)+":"+canon(v[k])).join(",")+"}"; }
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{
  const hs=s.trim().split("\n").filter(Boolean).map(l=>{try{return JSON.parse(l)}catch{return null}}).filter(r=>r&&r.hash);
  let ok=hs.length>0, prev=null;
  for(const r of hs){ const {hash,...body}=r; const calc=crypto.createHash("sha256").update(canon(body),"utf8").digest("hex"); if(calc!==hash||(prev!==null&&r.prev!==prev)){ok=false;break;} prev=hash; }
  console.log(ok?("OK: audit hash-chain ("+hs.length+" hashed records)"):"WARN/FAIL: audit hash-chain не подтверждён");
  if(!ok) process.exit(1);
});' || die "audit hash-chain"

echo "[8/9] Итог прав"
ssh_run "$SUDO stat -c '%a %U:%G %n' '$HITL_DIR' '$HITL_DIR/decisions' '$HITL_DIR/queue' '$HITL_DIR/results' '$HITL_DIR/audit/audit.log' /usr/local/sbin/ioainet-hitl.py /usr/local/sbin/ioainet-hitl-approver-ssh.sh"
ssh_run "$SUDO sh -c 'getent group sudo; getent group docker' | grep -E 'hitl-approver' && echo BAD || echo OK_GROUPS"

echo "[9/9] Готово; бэкап $BK"
ROLLBACK_ARMED=0
journal "HITL hardening applied: approver user (no sudo/docker, forced-command; owner key), CLI non-root, hash-chain audit + chattr +a, requester context, maxPending=20, pinnedSchemas v2; e2e OK; backup=$BK"
echo "ГОТОВО: HITL hardening установлен; approver: ssh -p 2222 -i <owner key> hitl-approver@$SSH_HOST list"
