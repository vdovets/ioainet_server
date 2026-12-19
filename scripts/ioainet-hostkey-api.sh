#!/usr/bin/env bash
# Hostkey Invapi helper для сервера ioainet (212.108.82.12, id 21258).
# Токен API читается из secrets/hostkey_api_key (600); ключи/токены не печатаются.
# Использование:
#   bash scripts/ioainet-hostkey-api.sh status             # карточка сервера
#   bash scripts/ioainet-hostkey-api.sh reinstall-status   # статус текущей переустановки
#   bash scripts/ioainet-hostkey-api.sh snapshots          # список снапшотов (async)
#   bash scripts/ioainet-hostkey-api.sh snapshot <name>    # создать снапшот (async, ждёт результата)
#   bash scripts/ioainet-hostkey-api.sh power-on           # включить сервер (eq/on)
#   bash scripts/ioainet-hostkey-api.sh power-off          # выключить сервер (eq/off)
# Переменные: HOSTKEY_API (https://invapi.hostkey.ru), SERVER_ID (21258).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY_FILE="${HOSTKEY_API_KEY_FILE:-$ROOT/secrets/hostkey_api_key}"
API="${HOSTKEY_API:-https://invapi.hostkey.ru}"
SERVER_ID="${SERVER_ID:-21258}"

[[ -r "$KEY_FILE" ]] || { echo "нет файла ключа: $KEY_FILE" >&2; exit 1; }
API_KEY="$(tr -d '\n\r' < "$KEY_FILE")"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
umask 077

# Весь JSON разбираем node (не python): ключи и сессионный токен не выводятся.
node_json() { node -e '
let s=""; process.stdin.on("data", c => s += c).on("end", () => {
  let d; try { d = JSON.parse(s); } catch (e) { console.error("не JSON:", s.slice(0, 300)); process.exit(1); }
  const fn = process.argv[1];
  if (fn === "login") {
    const r = d.result;
    if (!r || typeof r !== "object") { console.error(JSON.stringify(d)); process.exit(1); }
    process.stdout.write(r.token);
  } else if (fn === "status") {
    const sd = d.server_data || {};
    console.log(JSON.stringify({
      result: d.result, id: sd.id, name: sd.name, status: sd.status,
      admin_locked: sd.admin_locked, admin_suspended: sd.admin_suspended,
      OS: d.OS, IP: (d.IP || []).map(i => i.IP), reinstall: d.reinstall,
      snapshots: undefined
    }, null, 1));
  } else if (fn === "callback") {
    console.log(JSON.stringify(d));
  } else if (fn === "raw") {
    console.log(JSON.stringify(d, null, 1));
  }
});' "$1"; }

login() {
  curl -s -m 20 -X POST "$API/auth.php" \
    --data-urlencode "action=login" --data-urlencode "key=$API_KEY" \
  | node_json login > "$tmp"
  [[ -s "$tmp" ]] || { echo "login: пустой токен" >&2; exit 1; }
  TOKEN="$(cat "$tmp")"
}

api() { # api <file> <action> [extra curl args...]
  local file="$1" action="$2"; shift 2
  curl -s -m 20 -X POST "$API/$file.php" \
    --data-urlencode "action=$action" --data-urlencode "token=$TOKEN" "$@"
}

wait_callback() { # wait_callback <key> [attempts]
  local key="$1" n="${2:-30}" i out
  for i in $(seq 1 "$n"); do
    out="$(api eq_callback check --data-urlencode "key=$key")"
    case "$out" in
      *'"result":"Not ready"'*|*'"result": "Not ready"'*) sleep 5 ;;
      *) printf '%s' "$out"; return 0 ;;
    esac
  done
  echo "callback timeout: $key" >&2; return 1
}

login

case "${1:-}" in
  status)
    api eq show --data-urlencode "id=$SERVER_ID" | node_json status
    ;;
  reinstall-status)
    key="$(api eq show --data-urlencode "id=$SERVER_ID" | node_json raw | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);console.log(typeof d.reinstall==="string"?d.reinstall:"")})')"
    [[ -n "$key" ]] || { echo "reinstall: ключ отсутствует (переустановка не запущена?)"; exit 0; }
    api eq_callback check --data-urlencode "key=$key"
    echo
    ;;
  snapshots)
    cb="$(api vm get_snapshot --data-urlencode "id=$SERVER_ID" --data-urlencode "type=snapshot" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);console.log(d.callback||"")})')"
    [[ -n "$cb" ]] || { echo "get_snapshot: нет callback"; exit 1; }
    wait_callback "$cb"
    echo
    ;;
  snapshot)
    name="${2:?укажите имя снапшота (5..30 символов)}"
    [[ ${#name} -ge 5 && ${#name} -le 30 ]] || { echo "имя должно быть 5..30 символов" >&2; exit 1; }
    cb="$(api vm create_snapshot --data-urlencode "id=$SERVER_ID" --data-urlencode "name=$name" --data-urlencode "type=snapshot" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);if(d.result!=="OK"){console.error(JSON.stringify(d));process.exit(1)}console.log(d.callback||"")})')"
    [[ -n "$cb" ]] || { echo "create_snapshot: нет callback"; exit 1; }
    wait_callback "$cb" 60
    echo
    ;;
  power-on)
    api eq on --data-urlencode "id=$SERVER_ID"
    echo
    ;;
  power-off)
    api eq off --data-urlencode "id=$SERVER_ID"
    echo
    ;;
  *)
    sed -n '3,12p' "$0"; exit 2
    ;;
esac
