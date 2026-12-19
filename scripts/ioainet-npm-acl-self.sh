#!/usr/bin/env bash
# NPM Access List «Tunnel only»: гарантирует allow 127.0.0.1/32, 172.16.0.0/12 и IP сервера.
# Зачем IP сервера: SSH-туннель с -D (SOCKS5) на сервере ходит в core.ioainet.io через
# публичный IP сервера, и NPM видит источник 212.108.82.12. Без этой строки SOCKS получает 403.
# Из интернета это ничего не открывает: источник — только сам сервер.
# Идемпотентно; пароль NPM читается из secrets/npm_admin_password и не печатается.
# ВАЖНО: list/GET без ?expand=clients,items не отдаёт клиентов — поэтому читаем с expand.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
SELF_IP=${SELF_IP:-212.108.82.12}

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
N_PW="$(tr -d '\n\r' < "$ROOT/secrets/npm_admin_password")"
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT; umask 077

api() { # api <method> <path> <payload-file|""> <token|"">
  local method="$1" path="$2" payload="${3:-}" token="${4:-}"
  local cmd="umask 077; curl -sS -m 60 -X '$method' 'http://127.0.0.1:81/api$path' -H 'Content-Type: application/json'"
  [ -n "$token" ] && cmd="$cmd -H 'Authorization: Bearer $token'"
  if [ -n "$payload" ]; then ssh_run "$cmd --data-binary @-" < "$payload"
  else ssh_run "$cmd"; fi
}

LOGIN="$(N_PW="$N_PW" node -e 'console.log(JSON.stringify({identity:"info@ioainet.io",secret:process.env.N_PW}))')"
printf '%s' "$LOGIN" > "$TMPD/login.json"
api POST /tokens "$TMPD/login.json" "" > "$TMPD/login.out"
N_TOKEN="$(node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s); if(!d.token){console.error("NPM login failed");process.exit(1)} process.stdout.write(d.token)})' < "$TMPD/login.out")"

api GET /nginx/access-lists "" "$N_TOKEN" > "$TMPD/list.json"
ACL_ID="$(node -e 'const l=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); const a=l.find(x=>x.name==="Tunnel only"); if(!a){console.error("ACL Tunnel only not found");process.exit(1)} process.stdout.write(String(a.id))' "$TMPD/list.json")"
api GET "/nginx/access-lists/$ACL_ID?expand=clients,items" "" "$N_TOKEN" > "$TMPD/acl.json"

node -e '
const fs = require("fs");
const acl = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const required = ["127.0.0.1/32", "172.16.0.0/12", process.argv[2] + "/32"];
const clients = (acl.clients || []).map(c => ({directive: c.directive, address: c.address}));
let changed = false;
for (const addr of required) {
  if (!clients.some(c => c.directive === "allow" && c.address === addr)) {
    clients.push({directive: "allow", address: addr});
    changed = true;
  }
}
if (changed) {
  fs.writeFileSync(process.argv[3], JSON.stringify({
    name: acl.name, satisfy_any: !!acl.satisfy_any, pass_auth: !!acl.pass_auth,
    items: (acl.items || []).map(i => ({username: i.username, password: i.password})),
    clients
  }));
  console.log("NEED_UPDATE");
} else {
  console.log("UNCHANGED");
}
console.log("clients BEFORE: " + JSON.stringify(acl.clients || []));
' "$TMPD/acl.json" "$SELF_IP" "$TMPD/acl-put.json" > "$TMPD/plan.txt"
cat "$TMPD/plan.txt"

if grep -q '^NEED_UPDATE' "$TMPD/plan.txt"; then
  api PUT "/nginx/access-lists/$ACL_ID" "$TMPD/acl-put.json" "$N_TOKEN" > "$TMPD/put.out"
  node -e 'const d=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); if (!d || d.id == null) { console.error("ACL update failed: " + JSON.stringify(d).slice(0,200)); process.exit(1); } console.log("ACL updated: id=" + d.id);' "$TMPD/put.out"
fi

api GET "/nginx/access-lists/$ACL_ID?expand=clients,items" "" "$N_TOKEN" > "$TMPD/acl2.json"
node -e '
const acl = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
const required = ["127.0.0.1/32", "172.16.0.0/12", process.argv[2] + "/32"];
const ok = required.every(addr => (acl.clients || []).some(c => c.directive === "allow" && c.address === addr));
console.log("clients AFTER:  " + JSON.stringify(acl.clients || []));
console.log("VERIFY " + (ok ? "OK" : "FAIL"));
process.exit(ok ? 0 : 1);
' "$TMPD/acl2.json" "$SELF_IP"
