#!/usr/bin/env bash
# 4.5: e2e-тест host-watchdog (прод-контейнеры не трогает; временные контейнеры удаляются в конце).
# Проверяет: перезапуск только по правилу label autoheal=true + имя в allowlist + unhealthy;
# без метки / без allowlist — не трогает; cooldown; лимит перезапусков; DRY_RUN; отсутствие allowlist → rc!=0.
# Запуск: bash scripts/ioainet-host-watchdog-test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
NAME="wd-selftest-$$"; NAME_NOLABEL="wd-selftest-nolabel-$$"; NAME_NOALLOW="wd-selftest-noallow-$$"
rc=0
ssh_run "$SUDO env NAME=$NAME NAME_NOLABEL=$NAME_NOLABEL NAME_NOALLOW=$NAME_NOALLOW bash -s" <<'INNER' || rc=$?
set -euo pipefail
WD=/usr/local/sbin/ioainet-host-watchdog.sh
IMAGE=willfarrell/autoheal@sha256:32c8af3a84e4fbdb71e6081d51725204aa357c53b0e2ef2c3b168ed79d34942e
STATE="$(mktemp -d /tmp/wd-state.XXXXXX)"; ALLOW="$(mktemp /tmp/wd-allow.XXXXXX)"
LOG=/tmp/wd-selftest.log
cleanup() { docker rm -f "$NAME" "$NAME_NOLABEL" "$NAME_NOALLOW" >/dev/null 2>&1 || true; rm -rf "$STATE" "$ALLOW" "$LOG"; }
trap cleanup EXIT
[ -x "$WD" ] || { echo "FAIL: нет $WD"; exit 1; }
printf '%s\n' "$NAME" "$NAME_NOLABEL" > "$ALLOW"
make_container() { # make_container <name> <label|nolabel>
  local n="$1" lbl="$2"
  docker rm -f "$n" >/dev/null 2>&1 || true
  if [ "$lbl" = "label" ]; then
    docker run -d --name "$n" --label autoheal=true --health-cmd 'exit 1' --health-interval 2s --health-retries 1 --health-start-period 1s --entrypoint sh "$IMAGE" -c 'sleep 120' >/dev/null
  else
    docker run -d --name "$n" --health-cmd 'exit 1' --health-interval 2s --health-retries 1 --health-start-period 1s --entrypoint sh "$IMAGE" -c 'sleep 120' >/dev/null
  fi
}
wait_unhealthy() { local n="$1" st i; for i in $(seq 1 25); do st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$n" 2>/dev/null || echo none)"; [ "$st" = unhealthy ] && { echo "ok: $n unhealthy"; return 0; }; sleep 1; done; echo "FAIL: $n не стал unhealthy ($st)"; return 1; }
run_wd() { env WATCHDOG_ALLOWLIST_FILE="$ALLOW" WATCHDOG_STATE_DIR="$STATE" WATCHDOG_STOP_TIMEOUT=2 "$@" "$WD" 2>&1 | tee "$LOG"; }
started() { docker inspect -f '{{.State.StartedAt}}' "$1"; }

make_container "$NAME" label
make_container "$NAME_NOLABEL" nolabel
make_container "$NAME_NOALLOW" label
wait_unhealthy "$NAME"; wait_unhealthy "$NAME_NOLABEL"; wait_unhealthy "$NAME_NOALLOW"
b_name="$(started "$NAME")"; b_nl="$(started "$NAME_NOLABEL")"; b_na="$(started "$NAME_NOALLOW")"

echo "-- run 1: $NAME (label+allowlist) перезапускается; NOLABEL (allowlist без метки) и NOALLOW (метка без allowlist) — нет"
run_wd WATCHDOG_COOLDOWN=120 WATCHDOG_MAX_RESTARTS=3 WATCHDOG_WINDOW=1800
a_name="$(started "$NAME")"; a_nl="$(started "$NAME_NOLABEL")"; a_na="$(started "$NAME_NOALLOW")"
[ "$a_name" != "$b_name" ] && echo "OK: $NAME перезапущен" || { echo "FAIL: $NAME не перезапущен"; exit 1; }
[ "$a_nl" = "$b_nl" ] && echo "OK: $NAME_NOLABEL без метки не тронут" || { echo "FAIL: $NAME_NOLABEL перезапущен без метки"; exit 1; }
[ "$a_na" = "$b_na" ] && echo "OK: $NAME_NOALLOW без allowlist не тронут" || { echo "FAIL: $NAME_NOALLOW перезапущен без allowlist"; exit 1; }
cnt="$(wc -l < "$STATE/$NAME.restarts" 2>/dev/null || echo 0)"
[ "$cnt" = "1" ] && echo "OK: state=1" || { echo "FAIL: state=$cnt"; exit 1; }

echo "-- run 2: cooldown 120s — немедленный повторный запуск не перезапускает"
run_wd WATCHDOG_COOLDOWN=120 WATCHDOG_MAX_RESTARTS=3 WATCHDOG_WINDOW=1800
a2_name="$(started "$NAME")"
[ "$a2_name" = "$a_name" ] && echo "OK: cooldown skip" || { echo "FAIL: cooldown не сработал"; exit 1; }

echo "-- run 3: cap MAX_RESTARTS=1, COOLDOWN=0 — лимит исчерпан, перезапуска нет"
wait_unhealthy "$NAME"
b3="$(started "$NAME")"
run_wd WATCHDOG_COOLDOWN=0 WATCHDOG_MAX_RESTARTS=1 WATCHDOG_WINDOW=1800
a3="$(started "$NAME")"
[ "$a3" = "$b3" ] && echo "OK: cap не перезапускает" || { echo "FAIL: cap перезапустил"; exit 1; }
grep -q "лимит перезапусков" "$LOG" && echo "OK: лог cap" || { echo "FAIL: нет лога cap"; exit 1; }

echo "-- run 4: DRY_RUN=1, свежее state — перезапуска нет, лог DRY_RUN"
make_container "$NAME" label; wait_unhealthy "$NAME"; b4="$(started "$NAME")"
rm -rf "$STATE"; mkdir -p "$STATE"
run_wd WATCHDOG_COOLDOWN=0 WATCHDOG_MAX_RESTARTS=3 WATCHDOG_WINDOW=1800 WATCHDOG_DRY_RUN=1
a4="$(started "$NAME")"
[ "$a4" = "$b4" ] && echo "OK: DRY_RUN не перезапускает" || { echo "FAIL: DRY_RUN перезапустил"; exit 1; }
grep -q "DRY_RUN" "$LOG" && echo "OK: лог DRY_RUN" || { echo "FAIL: нет лога DRY_RUN"; exit 1; }

echo "-- run 5: нечитаемый allowlist — ненулевой rc, ничего не перезапускает"
rcb=0
env WATCHDOG_ALLOWLIST_FILE=/nonexistent WATCHDOG_STATE_DIR="$STATE" "$WD" >"$LOG" 2>&1 || rcb=$?
[ "$rcb" != 0 ] && echo "OK: без allowlist rc=$rcb" || { echo "FAIL: без allowlist rc=0"; exit 1; }
INNER
if [ "$rc" != "0" ]; then echo "FAIL: host-watchdog e2e (rc=$rc)" >&2; exit 1; fi
echo "OK: host-watchdog e2e пройден (временные контейнеры удалены)"
journal() { mkdir -p "$ROOT/var"; printf '%s 45-host-watchdog-test: ok (temp unhealthy containers: allowlisted restarted once; no-label/no-allowlist untouched; cooldown/cap/DRY_RUN verified; removed)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/var/ops-journal.log" || true; }
journal
