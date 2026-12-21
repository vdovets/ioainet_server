#!/usr/bin/env bash
# План 6.3.1: развернуть counter на новом VPS (решение владельца #23: нужен, разворачиваем заранее).
# Внутренний стек (без портов/NPM-маршрута; DNS/NPM/ACL/SSO — позже с журналом stratum.today).
# Перенос: app/counter.py, update-geoip.sh, salt, консистентный backup counter.db, GeoIP-файлы; Portainer stack; таймер GeoIP.
# Бэкап → перенос → проверка (health/stats/целостность БД) → откат при ошибке.
# Запуск: bash scripts/ioainet-counter-setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NEW_KEY=${NEW_KEY:-/root/ioainet_server_key}; NEW_HOST=${NEW_HOST:-212.108.82.12}; NEW_USER=${NEW_USER:-ioainet}
OLD_KEY=${OLD_KEY:-/workspace/ops/ssh/id_ed25519_stratum}; OLD_HOST=${OLD_HOST:-172.20.0.1}; OLD_USER=${OLD_USER:-agent}
SSH_NEW=(-p 2222 -i "$NEW_KEY" -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
SSH_OLD=(-p 2222 -i "$OLD_KEY" -o UserKnownHostsFile="$ROOT/var/known_hosts" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no)
ssh_new() { ssh "${SSH_NEW[@]}" "$NEW_USER@$NEW_HOST" "$@"; }
ssh_old() { ssh "${SSH_OLD[@]}" "$OLD_USER@$OLD_HOST" "$@"; }
SUDO=""; ssh_new "sudo -n true" </dev/null >/dev/null 2>&1 && SUDO="sudo -n" || true
[ -n "$SUDO" ] || { echo "FAIL: нет sudo -n" >&2; exit 1; }
PT_TOKEN="$(tr -d '\n\r' < "$ROOT/secrets/portainer_api_token")"
TS="$(date -u +%Y%m%dT%H%M%SZ)"; BK="/opt/backups/counter-$TS"
TMPD="$(mktemp -d)"; umask 077
journal() { mkdir -p "$ROOT/var"; printf '%s counter: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
ARMED=0; DONE=0; EP_ID=0; STACK_ID=0; CREATED_STACK=0; HAD_DIR=0
RDIR="$(ssh_new 'mktemp -d /tmp/ioainet-counter.XXXXXX')"
printf 'X-API-Key: %s\n' "$PT_TOKEN" | ssh_new "umask 077; cat > '$RDIR/pt_hdr'"
PT_CODE=""; PT_BODY=""
pt_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_new "umask 077; cat > '$RDIR/pt_body'"
    out="$(ssh_new "curl -sk -m 120 -H @'$RDIR/pt_hdr' -X '$method' -H 'Content-Type: application/json' --data-binary @'$RDIR/pt_body' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  else
    out="$(ssh_new "curl -sk -m 60 -H @'$RDIR/pt_hdr' -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  PT_CODE="$(printf '%s' "$out" | tail -n1)"; PT_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
json_expr() { printf '%s' "$1" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{let d;try{d=JSON.parse(s)}catch(e){console.error("не JSON");process.exit(1)}const v=eval(process.argv[1]);process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v))})' "$2"; }
rollback() {
  local rc=$?; set +e
  [ "$DONE" = 1 ] && { rm -rf "$TMPD"; exit "$rc"; }
  [ "$ARMED" = 1 ] || { rm -rf "$TMPD"; exit "$rc"; }
  echo "FAIL: откат counter (rc=$rc)" >&2
  if [ "$CREATED_STACK" = 1 ] && [ "$STACK_ID" != 0 ]; then pt_api DELETE "/stacks/$STACK_ID?endpointId=$EP_ID"; fi
  ssh_new "$SUDO rm -f /etc/systemd/system/ioainet-counter-geoip-update.timer /etc/systemd/system/ioainet-counter-geoip-update.service" || true
  ssh_new "$SUDO systemctl daemon-reload" >/dev/null 2>&1 || true
  if [ "$HAD_DIR" = 0 ] && [ "${KEEP_FAILED:-0}" != 1 ]; then ssh_new "$SUDO rm -rf /opt/stacks/counter" || true; fi
  ssh_old "$SUDO rm -f /opt/stacks/counter/data/counter-export.sqlite" >/dev/null 2>&1 || true
  ssh_new "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  journal "rollback (backup /opt/backups/counter-$TS)"
  rm -rf "$TMPD"; exit "$rc"
}
trap rollback EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

echo "[1/8] Preflight"
ssh_old "$SUDO docker inspect -f '{{.State.Health.Status}}' counter" | grep -q '^healthy$' || die "старый counter не healthy"
pt_api GET /endpoints; [ "$PT_CODE" = 200 ] || die "GET endpoints HTTP $PT_CODE"
EP_ID="$(json_expr "$PT_BODY" '(d.find(e=>e.Name==="local")||{}).Id||0')"; [ "$EP_ID" != 0 ] || die "нет endpoint local"
pt_api GET /stacks; [ "$PT_CODE" = 200 ] || die "GET stacks HTTP $PT_CODE"
EXISTS="$(json_expr "$PT_BODY" 'd.some(x=>x.Name==="counter")?1:0')"; [ "$EXISTS" = 0 ] || die "стек counter уже есть"
if ssh_new "$SUDO docker inspect counter >/dev/null 2>&1"; then die "контейнер counter на новом VPS уже есть"; fi
old_api() { local p="$1"; ssh_old "$SUDO docker exec counter python -c 'import urllib.request,sys;print(urllib.request.urlopen(sys.argv[1]).read().decode())'" "http://127.0.0.1:8080/$p"; }
new_api() { local p="$1"; ssh_new "$SUDO docker exec counter python -c 'import urllib.request,sys;print(urllib.request.urlopen(sys.argv[1]).read().decode())'" "http://127.0.0.1:8080/$p"; }
OLD_HEALTH="$(old_api health)"
OLD_STATS="$(old_api stats)"
OLD_TOTAL="$(printf '%s' "$OLD_STATS" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>process.stdout.write(String(JSON.parse(s).total)))')"
printf '%s' "$OLD_HEALTH" > "$TMPD/old-health.json"
echo "old counter: healthy, total=$OLD_TOTAL"

echo "[2/8] Консистентный дамп counter.db на old host"
printf '%s\n' 'import sqlite3' 'src=sqlite3.connect("/data/counter.db")' 'dst=sqlite3.connect("/data/counter-export.sqlite")' 'src.backup(dst)' 'dst.close(); src.close()' 'print("EXPORT_OK")' | ssh_old "$SUDO docker exec -i counter python -" | grep -q '^EXPORT_OK$' || die "sqlite backup на old host не удался"

echo "[3/8] Бэкап нового каталога (если был) → $BK"
ssh_new "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
if ssh_new "$SUDO test -d /opt/stacks/counter"; then HAD_DIR=1; ssh_new "$SUDO cp -a /opt/stacks/counter '$BK/before'"; fi
ARMED=1

echo "[4/8] Перенос app/update/salt/DB (salt и app не печатаем)"
ssh_new "$SUDO mkdir -p /opt/stacks/counter/app /opt/stacks/counter/data /opt/stacks/counter/secrets"
ssh_old "$SUDO cat /opt/stacks/counter/app/counter.py" | ssh_new "$SUDO tee /opt/stacks/counter/app/counter.py >/dev/null"
ssh_old "$SUDO cat /opt/stacks/counter/update-geoip.sh" | ssh_new "$SUDO tee /opt/stacks/counter/update-geoip.sh >/dev/null"
ssh_old "$SUDO cat /opt/stacks/counter/secrets/counter-salt" | ssh_new "$SUDO tee /opt/stacks/counter/secrets/counter-salt >/dev/null"
ssh_old "$SUDO cat /opt/stacks/counter/data/counter-export.sqlite" | ssh_new "$SUDO tee /opt/stacks/counter/data/counter.db >/dev/null"
ssh_new "$SUDO sh -c 'chmod 600 /opt/stacks/counter/secrets/counter-salt; chmod 755 /opt/stacks/counter/update-geoip.sh; chmod -R a+rX /opt/stacks/counter/app; chmod 644 /opt/stacks/counter/data/counter.db'"
ssh_old "$SUDO rm -f /opt/stacks/counter/data/counter-export.sqlite" || true
ssh_new "$SUDO test -s /opt/stacks/counter/secrets/counter-salt" || die "salt пуст"
sha_old="$(ssh_old "$SUDO sha256sum /opt/stacks/counter/secrets/counter-salt | awk '{print \$1}'")"
sha_new="$(ssh_new "$SUDO sha256sum /opt/stacks/counter/secrets/counter-salt | awk '{print \$1}'")"
[ "$sha_old" = "$sha_new" ] || die "salt не совпал"
echo "salt OK (sha совпал, не печатаю)"

echo "[5/8] Перенос GeoIP-файлов (country/city/city.bin; GeoIP вне restic)"
ssh_old "$SUDO tar -C /opt/stacks/counter/data -I 'gzip -1' -cf - geoip.csv geoip-city.csv geoip-city.csv.bin" | ssh_new "$SUDO tar -C /opt/stacks/counter/data -I 'gzip -1' -xf -"
ssh_new "$SUDO sh -c 'chown -R root:root /opt/stacks/counter/data && chmod -R a+rX /opt/stacks/counter/data'"
ssh_new "$SUDO test -s /opt/stacks/counter/data/geoip.csv" || die "нет geoip.csv"
ssh_new "$SUDO test -s /opt/stacks/counter/data/geoip-city.csv" || die "нет geoip-city.csv"

echo "[6/8] Проверка БД и compose"
ssh_new "$SUDO tee /opt/stacks/counter/docker-compose.yml >/dev/null" < "$ROOT/infra/counter/docker-compose.yml"
ssh_new "$SUDO docker run --rm -v /opt/stacks/counter/data:/data python:3.13-slim@sha256:608ead88b4be5e5f73e861b3fc7cc07076c9565a907051140a252e4d7be36534 python -c 'import sqlite3; db=sqlite3.connect(\"file:/data/counter.db?mode=ro\",uri=True); print(\"INTEGRITY:\", db.execute(\"pragma integrity_check\").fetchone()[0]); print(\"ROWS:\", db.execute(\"select count(*) from visits\").fetchone()[0]); db.close()'" | tee "$TMPD/dbcheck.txt"
grep -q '^INTEGRITY: ok$' "$TMPD/dbcheck.txt" || die "integrity_check не ok"
NEW_ROWS="$(grep '^ROWS:' "$TMPD/dbcheck.txt" | awk '{print $2}')"
echo "DB OK, visits=$NEW_ROWS"
ssh_new "$SUDO docker compose -f /opt/stacks/counter/docker-compose.yml config -q" || die "compose counter не валиден"

echo "[7/8] Стек counter через Portainer + таймер GeoIP"
PT_PAYLOAD="$(node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({name:"counter",stackFileContent:fs.readFileSync(process.argv[1],"utf8"),env:[]}))' "$ROOT/infra/counter/docker-compose.yml")"
pt_api POST "/stacks/create/standalone/string?endpointId=$EP_ID" "$PT_PAYLOAD"
case "$PT_CODE" in 200|201) ;; *) die "создание стека HTTP $PT_CODE";; esac
STACK_ID="$(json_expr "$PT_BODY" 'd.Id||0')"; [ "$STACK_ID" != 0 ] || die "нет Id стека"; CREATED_STACK=1
st="none"; for i in $(seq 1 90); do st="$(ssh_new "$SUDO docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' counter 2>/dev/null" || echo none)"; [ "$st" = healthy ] && break; sleep 2; done
[ "$st" = healthy ] || { ssh_new "$SUDO docker inspect counter --format 'state={{json .State}}' 2>&1" >&2 || true; ssh_new "$SUDO docker logs --tail 120 counter 2>&1" >&2 || true; die "counter не healthy ($st)"; }
echo "stack id=$STACK_ID healthy"
ssh_new "$SUDO tee /etc/systemd/system/ioainet-counter-geoip-update.service >/dev/null" < "$ROOT/infra/counter/ioainet-counter-geoip-update.service"
ssh_new "$SUDO tee /etc/systemd/system/ioainet-counter-geoip-update.timer >/dev/null" < "$ROOT/infra/counter/ioainet-counter-geoip-update.timer"
ssh_new "$SUDO systemctl daemon-reload"
ssh_new "$SUDO systemctl enable --now ioainet-counter-geoip-update.timer" >/dev/null 2>&1 || die "не включился geoip timer"
ssh_new "$SUDO systemctl is-enabled ioainet-counter-geoip-update.timer" | grep -q '^enabled$' || die "geoip timer не enabled"

echo "[8/8] Проверки API counter"
NEW_HEALTH="$(new_api health)"
NEW_STATS="$(new_api stats)"
NEW_TOTAL="$(printf '%s' "$NEW_STATS" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>process.stdout.write(String(JSON.parse(s).total)))')"
echo "new health: $NEW_HEALTH"
echo "new stats: total=$NEW_TOTAL (old snapshot total=$OLD_TOTAL)"
[ "$NEW_TOTAL" = "$OLD_TOTAL" ] || die "total не совпал со снимком старого ($NEW_TOTAL != $OLD_TOTAL)"
printf '%s' "$NEW_HEALTH" | grep -q '"ok": true' || die "health не ok"
printf '%s' "$NEW_HEALTH" | grep -q '"geo": true' || die "geo не загружен"
printf '%s' "$NEW_HEALTH" | grep -q '"city": true' || die "city не загружен"
ssh_new "$SUDO docker inspect counter --format 'readonly={{.HostConfig.ReadonlyRootfs}} caps={{json .HostConfig.CapDrop}} ports={{json .NetworkSettings.Ports}} health={{.State.Health.Status}}'" | tee "$TMPD/inspect.txt"
grep -q 'readonly=true' "$TMPD/inspect.txt" || die "контейнер не read_only"
grep -q 'health=healthy' "$TMPD/inspect.txt" || die "не healthy на финале"
DONE=1
journal "counter deployed внутренне (без NPM/портов): stack=$STACK_ID healthy, rows=$NEW_ROWS total=$NEW_TOTAL, geo/city OK, read_only, geoip timer enabled; backup=$BK"
echo "ГОТОВО: counter развёрнут внутренне (стек $STACK_ID, health/geo/city OK, total=$NEW_TOTAL), read_only, без портов и NPM-маршрута; GeoIP-таймер включён; DNS/NPM/ACL/SSO — позже с журналом; бэкап $BK"
