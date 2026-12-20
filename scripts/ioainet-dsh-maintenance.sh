#!/usr/bin/env bash
# 4.1.3: обслуживание DSH (dsh.ioainet.io): backup | restart | update <version> [--force].
# backup  — tar.gz профиля /opt/stacks/dsh/home (600) + sha256 в /opt/backups/dsh-<label>-<TS>/
# restart — бэкап профиля → restart dsh через Portainer API → healthy → HTTP → обновить launch URL (600)
# update  — бэкап профиля и stack-файла → сборка ioainet/dsh:<version> (--network host) → dsh --version в образе
#           → PUT стека через Portainer API → healthy → версия в контейнере → HTTP; при ошибке откат stack-файла.
# После успешного update обновляет infra/dsh/Dockerfile и docker-compose.yml (закоммитить).
# Launch URL перечитывается из логов в /root/dsh-launch-url.txt (600), значение не печатается.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
PT_TOKEN_FILE="${PT_TOKEN_FILE:-$ROOT/secrets/portainer_api_token}"
STACK_NAME=${STACK_NAME:-dsh}
CONTAINER=${CONTAINER:-dsh}
IMAGE_PREFIX=${IMAGE_PREFIX:-ioainet/dsh}
DSH_IP=${DSH_IP:-172.19.0.50}
DSH_DOMAIN=${DSH_DOMAIN:-dsh.ioainet.io}
EP_NAME=${EP_NAME:-local}
TS="$(date -u +%Y%m%dT%H%M%SZ)"
TMPD="$(mktemp -d)"
umask 077

MODE="${1:-}"; shift || true
VERSION="${1:-}"; FORCE="${2:-}"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
journal() { mkdir -p "$ROOT/var"; printf '%s dsh-maint: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
chronos() { mkdir -p "$ROOT/var/chronos"; node "$ROOT/scripts/chronos-event.mjs" --file "$ROOT/var/chronos/events.jsonl" --calendar server --source server --title "$1" --summary "$2" --tags dsh,maintenance --severity info --status done --key "$3" >/dev/null 2>&1 || true; }
EP_ID=""; STACK_ID=""; API_CODE=""; API_BODY=""; BK=""; UPDATED=0; OLD_PAYLOAD=""
cleanup() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$UPDATED" = "1" ]; then rollback_stack || true; fi
  unset TOKEN 2>/dev/null || true
  rm -rf "$TMPD" || true
}
trap cleanup EXIT

[[ -s "$PT_TOKEN_FILE" ]] || { echo "нет токена Portainer: $PT_TOKEN_FILE" >&2; exit 1; }
TOKEN="$(tr -d '\n\r' < "$PT_TOKEN_FILE")"

api_raw() { # api_raw <method> <path> [payload]
  local method="$1" path="$2" payload="${3:-}" out=""
  if [ -n "$payload" ]; then
    local rp="/tmp/ioainet-dsh-payload-$$.json"
    printf '%s' "$payload" | ssh_run "umask 077; cat > '$rp'"
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 180 -H @- -X '$method' -H 'Content-Type: application/json' --data-binary @'$rp' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
    ssh_run "rm -f '$rp'" || true
  else
    out="$(printf 'X-API-Key: %s\n' "$TOKEN" | ssh_run "curl -sk -m 60 -H @- -X '$method' -w '\n%{http_code}' 'https://127.0.0.1:9443/api$path'")" || true
  fi
  API_CODE="$(printf '%s' "$out" | tail -n1)"; API_BODY="$(printf '%s\n' "$out" | sed '$d')"
}
container_health() { ssh_run "$SUDO docker inspect -f '{{.State.Health.Status}}' '$CONTAINER' 2>/dev/null" || echo none; }
wait_healthy() {
  local tries="${1:-60}" i st="none"
  for i in $(seq 1 "$tries"); do
    st="$(container_health)"
    [ "$st" = "healthy" ] && { echo "$CONTAINER: healthy"; return 0; }
    sleep 2
  done
  echo "$CONTAINER: $st (не healthy)" >&2; return 1
}
masked_logs() { ssh_run "$SUDO docker logs --tail 60 '$CONTAINER' 2>&1" | sed -E 's/(token=)[^&"[:space:]]+/\1***/g; s/([?&][A-Za-z0-9_]+=)[^&"[:space:]]+/\1***/g' | tail -20 || true; }
save_launch_url() {
  local url
  url="$(ssh_run "$SUDO docker logs '$CONTAINER' 2>&1" | sed -E 's/\x1B\[[0-9;]*[mK]//g' | grep -oE 'https?://[^[:space:]"]+' | grep -i 'token=' | tail -1 || true)"
  if [ -n "$url" ]; then
    printf '%s\n' "$url" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/dsh-launch-url.txt; chmod 600 /root/dsh-launch-url.txt'"
    echo "launch URL сохранён в /root/dsh-launch-url.txt (600, значение не печатается)"
  else
    echo "WARN: launch URL с token= в логах не найден" >&2
  fi
}
backup_profile() {
  local label="$1" count
  BK="/opt/backups/dsh-$label-$TS"
  ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\" && chmod 700 \"$BK\"'"
  ssh_run "$SUDO tar -C /opt/stacks/dsh -czf '$BK/home.tar.gz' home"
  ssh_run "$SUDO sh -c 'cd \"$BK\" && sha256sum home.tar.gz > manifest.sha256 && chmod 600 home.tar.gz manifest.sha256'"
  count="$(ssh_run "$SUDO tar -tzf '$BK/home.tar.gz' | wc -l")"
  echo "Бэкап профиля DSH: $BK/home.tar.gz (записей: $count, sha256 в manifest.sha256)"
}
build_image() {
  local version="$1" rdir="/tmp/ioainet-dsh-build-$$" ver
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]] || { echo "некорректная версия: $version" >&2; exit 2; }
  [[ -s "$ROOT/infra/dsh/Dockerfile" ]] || { echo "нет infra/dsh/Dockerfile" >&2; exit 1; }
  sed "s#@deepseek-ai/dsh@[^ ]*#@deepseek-ai/dsh@$version#" "$ROOT/infra/dsh/Dockerfile" | ssh_run "umask 077; mkdir -p '$rdir'; cat > '$rdir/Dockerfile'"
  if ! ssh_run "$SUDO docker build --network host -t '$IMAGE_PREFIX:$version' -f '$rdir/Dockerfile' '$rdir'" > "$TMPD/build.log" 2>&1; then
    tail -20 "$TMPD/build.log" >&2
    ssh_run "rm -rf '$rdir'" || true
    echo "docker build FAIL — текущий контейнер не тронут." >&2; exit 1
  fi
  tail -2 "$TMPD/build.log"
  ssh_run "rm -rf '$rdir'" || true
  ver="$(ssh_run "$SUDO docker run --rm --entrypoint dsh '$IMAGE_PREFIX:$version' --version 2>&1" | tr -d '\r' | head -1)"
  [ "$ver" = "$version" ] || { echo "dsh --version в образе: [$ver], ожидалось $version — стоп." >&2; exit 1; }
  echo "Образ $IMAGE_PREFIX:$version собран (dsh --version: $ver)"
}
rollback_stack() {
  set +e
  echo "ОТКАТ: возвращаю прежний stack-файл $STACK_NAME через Portainer API" >&2
  api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$OLD_PAYLOAD"
  if [ "$API_CODE" = "200" ] || [ "$API_CODE" = "201" ]; then
    wait_healthy 60 || true
    save_launch_url || true
    echo "ОТКАТ выполнен: PUT stack HTTP $API_CODE, health=$(container_health)" >&2
  else
    echo "ОТКАТ FAIL: PUT stack HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 200)" >&2
  fi
  journal "rollback after failed update: stack=$STACK_ID PUT HTTP=${API_CODE:-нет} health=$(container_health)"
  chronos "DSH: откат после неудачного обновления" "Возвращён прежний stack-файл dsh; контейнер остался на прежней версии." "dsh-rollback-$TS"
  set -e
}

case "$MODE" in
  backup)
    backup_profile "${VERSION:-profile}"
    journal "profile backup: $BK/home.tar.gz"
    chronos "DSH: бэкап профиля" "Профиль /opt/stacks/dsh/home сохранён в $BK/home.tar.gz с sha256." "dsh-backup-$TS"
    echo "Готово: $BK"
    ;;
  restart)
    echo "[1/5] Бэкап профиля перед рестартом"
    backup_profile restart
    echo "[2/5] Поиск endpoint/стека через Portainer API"
    api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
    EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
    echo "[3/5] Рестарт контейнера $CONTAINER через Portainer API"
    api_raw POST "/endpoints/$EP_ID/docker/containers/$CONTAINER/restart"
    case "$API_CODE" in 200|204) echo "restart: HTTP $API_CODE" ;; *) echo "restart: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 200)" >&2; exit 1 ;; esac
    echo "[4/5] Ожидание healthy и обновление launch URL"
    sleep 2
    if ! wait_healthy; then masked_logs >&2; exit 1; fi
    save_launch_url
    echo "[5/5] HTTP-проверка"
    CODE="$(ssh_run "$SUDO curl -sS -m 15 -o /dev/null -w '%{http_code}' -H 'Host: $DSH_DOMAIN' 'http://$DSH_IP:3080/'" 2>/dev/null || echo ERR)"
    case "$CODE" in 2??|3??|4??) echo "HTTP $CODE — отвечает" ;; *) echo "HTTP: $CODE — FAIL" >&2; exit 1 ;; esac
    journal "restart: backup=$BK, restart HTTP 200/204, healthy, HTTP $CODE; launch URL refreshed"
    chronos "DSH: безопасный рестарт" "Бэкап профиля, рестарт через Portainer API, healthy, HTTP $CODE; launch URL обновлён." "dsh-restart-$TS"
    echo "Готово: DSH перезапущен, healthy; если рестарт менял launch token — новая ссылка в /root/dsh-launch-url.txt (600)."
    ;;
  update)
    [ -n "$VERSION" ] || { echo "использование: $0 update <version> [--force]" >&2; exit 2; }
    [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]] || { echo "некорректная версия: $VERSION" >&2; exit 2; }
    echo "[1/7] Preflight: endpoint и стек $STACK_NAME"
    api_raw GET /endpoints; [ "$API_CODE" = "200" ] || { echo "GET /endpoints HTTP ${API_CODE:-нет}" >&2; exit 1; }
    EP_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const e=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!e)process.exit(1);process.stdout.write(String(e.Id))})' "$EP_NAME")"
    api_raw GET /stacks; [ "$API_CODE" = "200" ] || { echo "GET /stacks HTTP ${API_CODE:-нет}" >&2; exit 1; }
    STACK_ID="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const h=JSON.parse(s).find(x=>x.Name===process.argv[1]);if(!h)process.exit(1);process.stdout.write(String(h.Id))})' "$STACK_NAME")"
    api_raw GET "/stacks/$STACK_ID/file"; [ "$API_CODE" = "200" ] || { echo "GET stack file HTTP ${API_CODE:-нет}" >&2; exit 1; }
    OLD_CONTENT="$(printf '%s' "$API_BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s);process.stdout.write(d.StackFileContent||"")})')"
    [ -n "$OLD_CONTENT" ] || { echo "пустой stack-файл $STACK_NAME" >&2; exit 1; }
    CUR_VERSION="$(printf '%s' "$OLD_CONTENT" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const m=s.match(/image:\s*ioainet\/dsh:([^\s]+)/);if(!m)process.exit(1);process.stdout.write(m[1])})')"
    echo "Текущая версия в стеке: $CUR_VERSION; целевая: $VERSION"
    if [ "$CUR_VERSION" = "$VERSION" ] && [ "$FORCE" != "--force" ]; then
      echo "Уже на версии $VERSION — нечего обновлять (--force — пересобрать и перепроверить)."; exit 0
    fi
    echo "[2/7] Бэкап профиля и stack-файла (для отката)"
    backup_profile update
    printf '%s' "$OLD_CONTENT" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stack-before.yml\" && chmod 600 \"$BK/stack-before.yml\"'"
    OLD_PAYLOAD="$(STACK_FILE="$OLD_CONTENT" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:[],prune:false}))')"
    echo "Бэкап stack-файла: $BK/stack-before.yml"
    echo "[3/7] Сборка нового образа $IMAGE_PREFIX:$VERSION"
    build_image "$VERSION"
    echo "[4/7] Подготовка нового stack-файла"
    if [ "$CUR_VERSION" = "$VERSION" ]; then
      NEW_CONTENT="$OLD_CONTENT"
    else
      NEW_CONTENT="$(printf '%s' "$OLD_CONTENT" | NEW_TAG="$IMAGE_PREFIX:$VERSION" node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const r=s.replace(/image:\s*ioainet\/dsh:[^\s]+/, "image: "+process.env.NEW_TAG);if(r===s){console.error("image tag не заменён");process.exit(1)}process.stdout.write(r)})')"
    fi
    printf '%s' "$NEW_CONTENT" | ssh_run "$SUDO sh -c 'umask 077; cat > \"$BK/stack-after.yml\" && chmod 600 \"$BK/stack-after.yml\"'"
    NEW_PAYLOAD="$(STACK_FILE="$NEW_CONTENT" node -e 'process.stdout.write(JSON.stringify({stackFileContent:process.env.STACK_FILE,env:[],prune:false}))')"
    echo "[5/7] PUT стека $STACK_NAME через Portainer API (откат при ошибке)"
    api_raw PUT "/stacks/$STACK_ID?endpointId=$EP_ID" "$NEW_PAYLOAD"
    case "$API_CODE" in 200|201) ;; *) echo "PUT stack: HTTP ${API_CODE:-нет} $(printf '%s' "$API_BODY" | head -c 300)" >&2; exit 1 ;; esac
    UPDATED=1
    echo "Стек обновлён (HTTP $API_CODE); ждём healthy"
    sleep 4
    if ! wait_healthy 60; then masked_logs >&2; echo "новый контейнер не healthy — откат." >&2; exit 1; fi
    echo "[6/7] Проверка версии и HTTP"
    RUN_VER="$(ssh_run "$SUDO docker exec '$CONTAINER' dsh --version 2>&1" | tr -d '\r' | head -1)"
    [ "$RUN_VER" = "$VERSION" ] || { echo "версия в контейнере: [$RUN_VER], ожидалось $VERSION — откат." >&2; exit 1; }
    CODE="$(ssh_run "$SUDO curl -sS -m 15 -o /dev/null -w '%{http_code}' -H 'Host: $DSH_DOMAIN' 'http://$DSH_IP:3080/'" 2>/dev/null || echo ERR)"
    case "$CODE" in 2??|3??|4??) echo "HTTP $CODE — отвечает" ;; *) echo "HTTP: $CODE — FAIL, откат." >&2; exit 1 ;; esac
    save_launch_url
    UPDATED=0
    echo "[7/7] Фиксация версии в репозитории (infra/dsh/*)"
    VERSION="$VERSION" node -e '
      const fs=require("fs");
      const v=process.env.VERSION;
      const df="infra/dsh/Dockerfile", dc="infra/dsh/docker-compose.yml";
      let a=fs.readFileSync(df,"utf8"); a=a.replace(/@deepseek-ai\/dsh@[^\s]+/, "@deepseek-ai/dsh@"+v); fs.writeFileSync(df,a);
      let b=fs.readFileSync(dc,"utf8"); b=b.replace(/image:\s*ioainet\/dsh:[^\s]+/, "image: ioainet/dsh:"+v); fs.writeFileSync(dc,b);
      console.log("обновлены "+df+" и "+dc+" → "+v);
    '
    journal "update OK: $CUR_VERSION -> $VERSION; stack=$STACK_ID; backup=$BK; healthy; HTTP $CODE; launch URL refreshed"
    chronos "DSH: обновление $CUR_VERSION → $VERSION" "Сборка образа, PUT стека через Portainer API, healthy, HTTP $CODE; бэкап профиля и stack-файла в /opt/backups." "dsh-update-$VERSION-$TS"
    echo "Готово: DSH обновлён до $VERSION; бэкап/откат: $BK; закоммитьте изменения infra/dsh/*."
    ;;
  *)
    echo "использование: $0 backup [label] | restart | update <version> [--force]" >&2; exit 2
    ;;
esac
