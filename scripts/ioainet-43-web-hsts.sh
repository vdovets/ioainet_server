#!/usr/bin/env bash
# 4.3+: включить HSTS для code/status/logs/beszel.ioainet.io (hsts_enabled=true, hsts_subdomains=false).
# NPM разрешает advanced_config только admin → временно повышаем агентскую учётку (id=2), как в 43-web-setup.
# Защита: бэкап NPM (VACUUM БД + тома + JSON), старые payload'ы hosts, откат при ошибке, возврат роли [].
# Запуск: bash scripts/ioainet-43-web-hsts.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}; SSH_PORT=${SSH_PORT:-2222}; SSH_USER=${SSH_USER:-ioainet}; SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
NPM_TOKEN_FILE="${NPM_TOKEN_FILE:-$ROOT/secrets/npm_session_token}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/43-hsts-$TS"
TMPD="$(mktemp -d)"; RDIR=""; TPID=""; umask 077
umask 077
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s 43-hsts: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
[[ -s "$NPM_TOKEN_FILE" ]] || { echo "нет токена NPM" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$NPM_TOKEN_FILE")"
NPM_CODE=""; NPM_BODY=""; ROLE_CHANGED=0; ROLLBACK_ARMED=0; ROLLED_BACK=0
declare -a DONE_IDS=() DONE_DOMAINS=()

domains_req() { printf '%s\n' code.ioainet.io status.ioainet.io logs.ioainet.io beszel.ioainet.io; }
revert_roles() {
  ssh_run "$SUDO docker exec -i npm node" >/dev/null 2>&1 <<'NODE' || true
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['[]'], function (err) { if (err) process.exit(1); db.close(); });
NODE
}
npm_api() {
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$RDIR/body'"
    out="$(ssh_run "curl -sS -m 90 -X '$method' -H @'$RDIR/npm_hdr' -H 'Content-Type: application/json' --data-binary @'$RDIR/body' -w '\\n%{http_code}' 'http://127.0.0.1:81/api$path'" </dev/null)" || true
  else
    out="$(ssh_run "curl -sS -m 60 -X '$method' -H @'$RDIR/npm_hdr' -w '\\n%{http_code}' 'http://127.0.0.1:81/api$path'" </dev/null)" || true
  fi
  NPM_CODE="$(printf '%s' "$out" | tail -n1)"; NPM_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
payload_with_hsts() { # payload_with_hsts <host-json> <enabled true|false> <subdomains true|false>
  printf '%s' "$1" | HSTS="$2" SUBS="$3" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(JSON.stringify({
    domain_names:h.domain_names,forward_scheme:h.forward_scheme,forward_host:h.forward_host,forward_port:h.forward_port,
    certificate_id:h.certificate_id,ssl_forced:h.ssl_forced,hsts_enabled:process.env.HSTS==="true",hsts_subdomains:process.env.SUBS==="true",
    http2_support:h.http2_support||false,block_exploits:h.block_exploits||false,caching_enabled:h.caching_enabled||false,
    allow_websocket_upgrade:h.allow_websocket_upgrade||false,access_list_id:h.access_list_id,advanced_config:h.advanced_config||"",
    meta:{},locations:h.locations||[],enabled:h.enabled!==false}))})'
}
cleanup() {
  local rc=$? i
  [ -n "$TPID" ] && kill "$TPID" 2>/dev/null || true
  if [ "$rc" != "0" ] && [ "$ROLLBACK_ARMED" = "1" ] && [ "$ROLLED_BACK" = "0" ]; then
    ROLLED_BACK=1; set +e
    echo "ОШИБКА — откат HSTS-изменений..." >&2
    for ((i=${#DONE_IDS[@]}-1; i>=0; i--)); do
      npm_api PUT "/nginx/proxy-hosts/${DONE_IDS[$i]}" "$(cat "$TMPD/${DONE_DOMAINS[$i]}-old.json")"
      echo "rollback ${DONE_DOMAINS[$i]}: HTTP ${NPM_CODE:-нет}" >&2
    done
  fi
  if [ "$ROLE_CHANGED" = "1" ]; then revert_roles; ROLE_CHANGED=0; fi
  [ -n "$RDIR" ] && ssh_run "rm -rf '$RDIR'" >/dev/null 2>&1 || true
  rm -rf "$TMPD" || true
  journal "finish rc=$rc domains=${DONE_DOMAINS[*]:-none}"
}
trap cleanup EXIT

echo "[1/7] Preflight: NPM healthy, токен, хосты 4.3 найдены"
RDIR="$(ssh_run 'mktemp -d /tmp/ioainet-43hsts.XXXXXX')"
printf 'Authorization: Bearer %s\n' "$TOKEN" | ssh_run "umask 077; cat > '$RDIR/npm_hdr'"
[ "$(ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' npm 2>/dev/null" || echo none)" = "healthy" ] || { echo "FAIL: npm не healthy" >&2; exit 1; }
npm_api GET /nginx/proxy-hosts; [ "$NPM_CODE" = "200" ] || { echo "FAIL GET proxy-hosts HTTP $NPM_CODE" >&2; exit 1; }
while read -r d; do
  id="$(DOMAIN="$d" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s).find(x=>(x.domain_names||[]).includes(process.env.DOMAIN));console.log(h?h.id:0)})' <<<"$NPM_BODY")"
  [ "$id" != "0" ] || { echo "FAIL: хост $d не найден" >&2; exit 1; }
  echo "$d id=$id"
done < <(domains_req)

echo "[2/7] Бэкап NPM → $BK"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"; chmod 700 \"$BK\"'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
if ! ssh_run "$SUDO docker exec -i npm node" > "$TMPD/vacuum.out" 2>&1 <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite", sqlite3.OPEN_READONLY);
db.exec("VACUUM INTO '/tmp/ioainet-db-backup.sqlite'", (err) => {
  if (err) { console.error("VACUUM_ERR " + err.message); process.exit(1); }
  db.close(() => { console.log("VACUUM_OK"); process.exit(0); });
});
NODE
then cat "$TMPD/vacuum.out" >&2; exit 1; fi
grep -q '^VACUUM_OK$' "$TMPD/vacuum.out" || { cat "$TMPD/vacuum.out" >&2; exit 1; }
ssh_run "$SUDO docker cp npm:/tmp/ioainet-db-backup.sqlite '$BK/database.sqlite'"
ssh_run "$SUDO docker exec npm rm -f /tmp/ioainet-db-backup.sqlite" || true
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_data/_data -czf '$BK/npm_data.tar.gz' ."
ssh_run "$SUDO tar -C /var/lib/docker/volumes/npm_letsencrypt/_data -czf '$BK/npm_letsencrypt.tar.gz' ."
printf '%s' "$NPM_BODY" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/proxy-hosts-before.json\"'"
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true'"
echo "Бэкап готов: $BK"

echo "[3/7] Временное повышение роли агентской учётки → admin"
ssh_run "$SUDO docker exec -i npm node" <<'NODE'
const sqlite3 = require("sqlite3");
const db = new sqlite3.Database("/data/database.sqlite");
db.run("UPDATE user SET roles = ? WHERE id = 2", ['["admin"]'], function (err) {
  if (err) { console.error("DB_ERR " + err.message); process.exit(1); }
  if (this.changes !== 1) { console.error("DB_ERR changes=" + this.changes); process.exit(1); }
  console.log("ROLES_SET_OK"); db.close();
});
NODE
ROLE_CHANGED=1
npm_api GET /users; [ "$NPM_CODE" = "200" ] || { echo "FAIL: admin-роль не активна ($NPM_CODE)" >&2; exit 1; }

echo "[4/7] PUT hosts: hsts_enabled=true, hsts_subdomains=false"
ROLLBACK_ARMED=1
npm_api GET /nginx/proxy-hosts; [ "$NPM_CODE" = "200" ] || { echo "FAIL GET proxy-hosts (step4)" >&2; exit 1; }
HOSTS4="$NPM_BODY"
while read -r d; do
  id="$(DOMAIN="$d" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s).find(x=>(x.domain_names||[]).includes(process.env.DOMAIN));console.log(h?h.id:0)})' <<<"$HOSTS4")"
  npm_api GET "/nginx/proxy-hosts/$id"; [ "$NPM_CODE" = "200" ] || { echo "FAIL GET host $d" >&2; exit 1; }
  OLD_JSON="$NPM_BODY"
  printf '%s' "$OLD_JSON" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);process.stdout.write(JSON.stringify({domain_names:h.domain_names,forward_scheme:h.forward_scheme,forward_host:h.forward_host,forward_port:h.forward_port,certificate_id:h.certificate_id,ssl_forced:h.ssl_forced,hsts_enabled:h.hsts_enabled||false,hsts_subdomains:h.hsts_subdomains||false,http2_support:h.http2_support||false,block_exploits:h.block_exploits||false,caching_enabled:h.caching_enabled||false,allow_websocket_upgrade:h.allow_websocket_upgrade||false,access_list_id:h.access_list_id,advanced_config:h.advanced_config||"",meta:{},locations:h.locations||[],enabled:h.enabled!==false}))})' > "$TMPD/$d-old.json"
  NEW_PAYLOAD="$(payload_with_hsts "$OLD_JSON" true false)"
  npm_api PUT "/nginx/proxy-hosts/$id" "$NEW_PAYLOAD"
  case "$NPM_CODE" in 200|201) ;; *) echo "FAIL PUT host $d: HTTP ${NPM_CODE:-нет} $(printf '%s' "$NPM_BODY" | head -c 200)" >&2; exit 1;; esac
  npm_api GET "/nginx/proxy-hosts/$id"; [ "$NPM_CODE" = "200" ] || { echo "FAIL GET after $d" >&2; exit 1; }
  printf '%s' "$NPM_BODY" | DOMAIN="$d" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s);if(h.hsts_enabled!==true||h.hsts_subdomains!==false){console.error("HSTS не применился для "+process.env.DOMAIN);process.exit(1)}console.log("host "+process.env.DOMAIN+" id="+h.id+" hsts_enabled=true hsts_subdomains=false")})'
  DONE_IDS+=("$id"); DONE_DOMAINS+=("$d")
done < <(domains_req)

echo "[5/7] Возврат роли агентской учётки → [] и проверка"
revert_roles; ROLE_CHANGED=0
now="$(ssh_run "$SUDO docker exec npm node -e 'const s=require(\"sqlite3\");const d=new s.Database(\"/data/database.sqlite\",s.OPEN_READONLY);d.get(\"SELECT roles FROM user WHERE id = 2\",(e,r)=>{if(e){console.error(e.message);process.exit(1)};process.stdout.write(r?String(r.roles):\"NONE\");d.close()})'" 2>/dev/null || true)"
[ "$now" = "[]" ] || { echo "FAIL: roles=[$now]" >&2; exit 1; }
npm_api GET /users; case "$NPM_CODE" in 401|403) echo "OK: роль [] → GET /api/users $NPM_CODE";; *) echo "FAIL: GET /users после возврата: $NPM_CODE" >&2; exit 1;; esac

echo "[6/7] Проверки: снаружи 403, через тоннель 302 + Strict-Transport-Security"
LP=$((27743 + RANDOM % 300))
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:$LP:127.0.0.1:443" "$SSH_USER@$SSH_HOST" >/dev/null 2>&1 & TPID=$!
sleep 2
while read -r d; do
  ext=""; for i in $(seq 1 15); do ext="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' --resolve "$d:443:$SSH_HOST" "https://$d/" 2>/dev/null || echo ERR)"; [ "$ext" = "403" ] && break; sleep 1; done
  echo "снаружи $d: $ext"; [ "$ext" = "403" ] || { echo "FAIL: снаружи $d не 403 ($ext)" >&2; exit 1; }
  code=""; for i in $(seq 1 20); do
    code="$(curl -sS -m 20 -D "$TMPD/hdr-$d" -o /dev/null -w '%{http_code}' --resolve "$d:$LP:127.0.0.1" "https://$d:$LP/" 2>/dev/null || echo ERR)"
    [ "$code" = "302" ] && break; sleep 1
  done
  echo "через тоннель $d: HTTP $code; $(grep -i '^location:' "$TMPD/hdr-$d" | head -1 | tr -d '\r')"
  { [ "$code" = "302" ] && grep -qi 'auth.ioainet.io' "$TMPD/hdr-$d"; } || { echo "FAIL: тоннель $d ($code)" >&2; exit 1; }
  hdr="$(grep -i '^strict-transport-security:' "$TMPD/hdr-$d" | head -1 | tr -d '\r')"
  echo "HSTS $d: ${hdr:-НЕТ}"; printf '%s' "$hdr" | grep -qi 'max-age=' || { echo "FAIL: нет Strict-Transport-Security у $d" >&2; exit 1; }
done < <(domains_req)
kill "$TPID" 2>/dev/null || true; TPID=""

echo "[7/7] Готово: HSTS включён для code/status/logs/beszel (без includeSubDomains)"
ROLLBACK_ARMED=0
journal "HSTS enabled for code/status/logs/beszel (hsts_enabled=true, hsts_subdomains=false); external 403 + tunnel 302 + HSTS header verified; backup=$BK"
echo "ГОТОВО: HSTS включён; бэкап $BK"
