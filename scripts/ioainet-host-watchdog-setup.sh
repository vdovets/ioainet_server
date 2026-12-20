#!/usr/bin/env bash
# 4.5: замена контейнерного autoheal на host-watchdog (root systemd timer + root-owned allowlist).
# Второе мнение Perplexity — docs/sessions/2026-12-20-second-opinion-autoheal-watchdog.md.
# Что делает: preflight → бэкап (Portainer stack monitor file/env + inspect autoheal + host-файлы) →
# установка /usr/local/sbin/ioainet-host-watchdog.sh, /etc/ioainet/host-watchdog.allowlist, root unit/timer →
# Portainer PUT стека monitor БЕЗ сервиса autoheal (env сохраняется; лишний контейнер autoheal удаляется) →
# проверки (autoheal нет, POST restart в socket-proxy-clients запрещён, kuma/dozzle healthy) →
# e2e-тест host-watchdog → при ошибке откат (стек monitor с autoheal обратно, новые host-файлы удаляются).
# Запуск: bash scripts/ioainet-host-watchdog-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
EP_NAME=${EP_NAME:-local}
STACK_NAME=${STACK_NAME:-monitor}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/45-host-watchdog-$TS"
TMPD="$(mktemp -d)"; RDIR=""; umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 45-host-watchdog: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; ROLLBACK_ARMED=0; ROLLED_BACK=0; HOST_FILES=0; STACK_ARMED=0

api_raw() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sk -m 120 -X '$method' -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  else
    out="$(ssh_run "curl -sk -m 60 -X '$method' -H @'$RDIR/hdr' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$path'" </dev/null)" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
api_put_file() {
  ssh_run "umask 077; cat > '$RDIR/body'" < "$2"
  local out; out="$(ssh_run "curl -sk -m 120 -X PUT -H @'$RDIR/hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'https://127.0.0.1:9443/api$1'" </dev/null)" || true
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
health_of() { ssh_run "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' '$1' 2>/dev/null" || echo none; }

rollback() {
  [ "$ROLLBACK_ARMED" = "1" ] || return 0
  [ "$ROLLED_BACK" = "1" ] && return 0
  ROLLED_BACK=1; set +e
  echo "ОШИБКА — откат host-watchdog..." >&2
  ssh_run "$SUDO systemctl disable --now ioainet-host-watchdog.timer" >/dev/null 2>&1 || true
  if [ "$HOST_FILES" = "1" ]; then
    ssh_run "$SUDO sh -c 'rm -f /etc/systemd/system/ioainet-host-watchdog.service /etc/systemd/system/ioainet-host-watchdog.timer /usr/local/sbin/ioainet-host-watchdog.sh /etc/ioainet/host-watchdog.allowlist; systemctl daemon-reload'" >/dev/null 2>&1 || true
    echo "откат: новые host-файлы/юниты удалены" >&2
  fi
  if [ "$STACK_ARMED" = "1" ] && [ -f "$TMPD/monitor-old-payload.json" ]; then
    api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/monitor-old-payload.json"
    echo "откат: PUT стека $STACK_NAME (старый compose с autoheal) → HTTP ${API_CODE:-нет}" >&2
    local st="none" i
    for i in $(seq 1 60); do st="$(health_of autoheal)"; [ "$st" = "healthy" ] && break; sleep 2; done
    echo "откат: autoheal health=$st" >&2
  fi
  journal "rollback: host_files_removed=$HOST_FILES stack_restored=$STACK_ARMED"
}
cleanup() {
  local rc=$?
  set +e
  [ "$rc" != "0" ] && rollback
  if [ -n "$RDIR" ]; then ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true; fi
  rm -rf "$TMPD"
  exit "$rc"
}
trap cleanup EXIT

echo "[1/8] Preflight: файлы, Portainer, стек $STACK_NAME, контейнеры"
for f in "$ROOT/scripts/ioainet-host-watchdog-host.sh" "$ROOT/infra/host-watchdog/ioainet-host-watchdog.service" "$ROOT/infra/host-watchdog/ioainet-host-watchdog.timer" "$ROOT/infra/host-watchdog/host-watchdog.allowlist" "$ROOT/infra/monitor/docker-compose.yml"; do
  [[ -s "$f" ]] || { echo "нет файла $f" >&2; exit 1; }
done
grep -qE '^  autoheal:' "$ROOT/infra/monitor/docker-compose.yml" && { echo "FAIL: в repo compose monitor ещё есть сервис autoheal" >&2; exit 1; }
ssh_run "$SUDO bash -n /dev/null" >/dev/null 2>&1 || { echo "sudo недоступен" >&2; exit 1; }
for c in kuma dozzle autoheal socket-proxy-clients; do
  st="$(health_of "$c")"; echo "$c health=$st"
  case "$c" in autoheal|socket-proxy-clients) ;; *) [ "$st" = "healthy" ] || { echo "FAIL: $c не healthy ($st)" >&2; exit 1; };; esac
done
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-45wd.XXXXXX')"
printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/hdr'"
api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const x=JSON.parse(s).find(v=>v.Name===process.argv[1]);if(!x)process.exit(1);process.stdout.write(String(x.Id))})' "$STACK_NAME")"
echo "endpoint=$EP_ID stack=$STACK_NAME id=$STACK_ID"

echo "[2/8] Бэкап: Portainer stack file/env, inspect autoheal, host-файлы → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>fs.writeFileSync(process.argv[1],JSON.parse(s).StackFileContent||""))' "$TMPD/monitor-old.yml"
api_raw GET "/stacks/$STACK_ID"; [ "$API_CODE" = "200" ] || { echo "GET stack HTTP $API_CODE" >&2; exit 1; }
printf '%s' "$API_BODY" | node -e 'const fs=require("fs");let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const j=JSON.parse(s);fs.writeFileSync(process.argv[1],JSON.stringify((j.Env||[]).map(e=>({name:e.name,value:e.value}))))})' "$TMPD/monitor-old-env.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$TMPD/monitor-old.yml" "$TMPD/monitor-old-env.json" "$TMPD/monitor-old-payload.json"
node -e 'const fs=require("fs");const o={stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:JSON.parse(fs.readFileSync(process.argv[2],"utf8")),prune:false};fs.writeFileSync(process.argv[3],JSON.stringify(o))' "$ROOT/infra/monitor/docker-compose.yml" "$TMPD/monitor-old-env.json" "$TMPD/monitor-new-payload.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/monitor-stack-before.yml\"'" < "$TMPD/monitor-old.yml"
node -e 'const fs=require("fs");const e=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).map(x=>({name:x.name,value:/TOKEN|SECRET|KEY|PASSWORD/i.test(x.name)?"***":x.value}));fs.writeFileSync(process.argv[2],JSON.stringify(e))' "$TMPD/monitor-old-env.json" "$TMPD/monitor-env-before.masked.json"
ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/monitor-env-before.masked.json\"'" < "$TMPD/monitor-env-before.masked.json"
ssh_run "$SUDO sh -c 'umask 077; docker inspect autoheal > \"$BK/autoheal-inspect-before.json\" 2>/dev/null || true; for f in /usr/local/sbin/ioainet-host-watchdog.sh /etc/ioainet/host-watchdog.allowlist /etc/systemd/system/ioainet-host-watchdog.service /etc/systemd/system/ioainet-host-watchdog.timer; do [ -e \"\$f\" ] && cp -a \"\$f\" \"$BK/\"; done; chmod 600 \"$BK\"/* 2>/dev/null || true'"
echo "Бэкап готов: $BK"

echo "[3/8] Установка host-скрипта, allowlist и systemd unit/timer (root)"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p /etc/ioainet; cat > /usr/local/sbin/ioainet-host-watchdog.sh; chmod 700 /usr/local/sbin/ioainet-host-watchdog.sh; chown root:root /usr/local/sbin/ioainet-host-watchdog.sh'" < "$ROOT/scripts/ioainet-host-watchdog-host.sh"
ssh_run "$SUDO sh -c 'umask 077; cat > /etc/ioainet/host-watchdog.allowlist; chmod 644 /etc/ioainet/host-watchdog.allowlist; chown root:root /etc/ioainet/host-watchdog.allowlist'" < "$ROOT/infra/host-watchdog/host-watchdog.allowlist"
for u in ioainet-host-watchdog.service ioainet-host-watchdog.timer; do
  ssh_run "$SUDO sh -c 'umask 077; cat > /etc/systemd/system/$u; chmod 644 /etc/systemd/system/$u; chown root:root /etc/systemd/system/$u'" < "$ROOT/infra/host-watchdog/$u"
done
HOST_FILES=1
ssh_run "$SUDO bash -n /usr/local/sbin/ioainet-host-watchdog.sh"
ssh_run "$SUDO systemd-analyze verify /etc/systemd/system/ioainet-host-watchdog.service /etc/systemd/system/ioainet-host-watchdog.timer" || echo "WARN: systemd-analyze verify (см. вывод)"
ssh_run "$SUDO systemctl daemon-reload"
ssh_run "$SUDO systemctl enable --now ioainet-host-watchdog.timer"
ssh_run "$SUDO systemctl is-enabled ioainet-host-watchdog.timer; sudo -n systemctl list-timers ioainet-host-watchdog.timer --no-pager | head -3" || true
ssh_run "$SUDO stat -c '%a %U:%G %n' /usr/local/sbin/ioainet-host-watchdog.sh /etc/ioainet/host-watchdog.allowlist /etc/systemd/system/ioainet-host-watchdog.service /etc/systemd/system/ioainet-host-watchdog.timer"

echo "[4/8] Portainer PUT стека $STACK_NAME без сервиса autoheal (env сохраняется)"
ROLLBACK_ARMED=1; STACK_ARMED=1
api_put_file "/stacks/$STACK_ID?endpointId=$EP_ID" "$TMPD/monitor-new-payload.json"
case "$API_CODE" in 200|201) ;; *) echo "FAIL PUT stack: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1;; esac
echo "PUT stack HTTP $API_CODE"
for i in $(seq 1 30); do ssh_run "$SUDO docker inspect autoheal >/dev/null 2>&1" || break; sleep 1; done
if ssh_run "$SUDO docker inspect autoheal >/dev/null 2>&1"; then
  echo "autoheal остался после PUT (prune=false) — удаляю контейнер явно"
  ssh_run "$SUDO docker rm -f autoheal >/dev/null"
fi
for c in kuma dozzle; do
  st="none"
  for i in $(seq 1 90); do st="$(health_of "$c")"; [ "$st" = "healthy" ] && break; sleep 1; done
  echo "$c health=$st"; [ "$st" = "healthy" ] || { echo "FAIL: $c не healthy после PUT ($st)" >&2; exit 1; }
done
if ssh_run "$SUDO docker ps -a --format '{{.Names}}' | grep -qx autoheal"; then echo "FAIL: контейнер autoheal ещё существует" >&2; exit 1; fi
echo "OK: контейнера autoheal нет"

echo "[5/8] Проверка: в socket-proxy-clients нет клиентов с POST restart"
posts="$(ssh_run "$SUDO docker ps --format '{{.Names}}' | while read -r c; do v=\$(docker inspect -f '{{index .Config.Labels \"socket-proxy.allow.post\"}}' \"\$c\" 2>/dev/null || true); [ -n \"\$v\" ] && [ \"\$v\" != '<no value>' ] && echo \"\$c=\$v\"; done; true")"
if [ -n "$posts" ]; then echo "FAIL: остались POST-allowlist клиенты: $posts" >&2; exit 1; fi
echo "OK: контейнеров с socket-proxy.allow.post нет"
post_code="$(ssh_run "$SUDO docker exec -i perplexity-relay node" 2>/dev/null <<'JS' | tr -d '\r\n' || echo ERR
fetch('http://socket-proxy-clients:2375/containers/npm/restart',{method:'POST'}).then(r=>{console.log(r.status)}).catch(e=>{console.log('ERR '+e.message)})
JS
)"
echo "POST restart через socket-proxy-clients из proxy_net: $post_code"
case "$post_code" in 403|405|401) ;; *) echo "FAIL: POST restart не запрещён ($post_code)" >&2; exit 1;; esac

echo "[6/8] e2e-тест host-watchdog (временные unhealthy-контейнеры; удаляются в конце)"
bash "$ROOT/scripts/ioainet-host-watchdog-test.sh"

echo "[7/8] Проверка таймера и журнала"
ssh_run "$SUDO systemctl is-active ioainet-host-watchdog.timer"
ssh_run "$SUDO systemctl list-timers ioainet-host-watchdog.timer --no-pager" | head -3
ssh_run "$SUDO journalctl -u ioainet-host-watchdog.service -n 5 --no-pager" | tail -5

echo "[8/8] Готово: host-watchdog установлен, autoheal удалён, POST restart через socket-proxy-clients запрещён"
ROLLBACK_ARMED=0; STACK_ARMED=0
journal "host-watchdog installed: autoheal container removed, monitor stack updated (no autoheal), socket-proxy POST clients none, e2e passed; backup=$BK"
echo "ГОТОВО: host-watchdog (root systemd timer 30s, allowlist /etc/ioainet/host-watchdog.allowlist); бэкап $BK"
