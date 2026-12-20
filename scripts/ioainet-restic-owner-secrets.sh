#!/usr/bin/env bash
# Владелец задаёт свои секреты для restic и Яндекс Диска (ввод скрыт; агент значения не видит):
#   /root/.restic-pass  (пароль restic) — 600 на сервере; дубликат — офлайн в менеджере паролей;
#   oauth:  /root/yandex-token (OAuth-токен REST API Диска) — 600, проверка через cloud-api.yandex.net;
#   webdav: /root/.restic-webdav-login + /root/.restic-webdav-pass (логин + пароль приложения «Файлы WebDAV»)
#           — 600, проверка PROPFIND на https://webdav.yandex.ru и создание папки ioainet-backups (MKCOL).
# Учётные данные передаются curl через stdin (-H @- / -K -), в argv/лог/чат не попадают.
# Режимы: oauth (по умолчанию) — OAuth-токен REST API; webdav — логин Яндекса + пароль приложения «Файлы WebDAV»;
#         oauth-app — сохранить ClientID и Client secret своего OAuth-приложения (для будущих авторизаций/refresh).
# Запуск: bash scripts/ioainet-restic-owner-secrets.sh [oauth|webdav|oauth-app]
set -euo pipefail
MODE="${1:-oauth}"
case "$MODE" in oauth|webdav|oauth-app) ;; *) echo "usage: bash scripts/ioainet-restic-owner-secrets.sh [oauth|webdav|oauth-app]" >&2; exit 2;; esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
umask 077

if [ "$MODE" = "oauth-app" ]; then
  # Своё OAuth-приложение Яндекса (например, «backups»): ClientID + Client secret → 600 на сервере.
  printf 'ClientID вашего OAuth-приложения Яндекса: ' >&2; IFS= read -r YC_ID; printf '\n' >&2
  YC_ID="$(printf '%s' "$YC_ID" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  [ -n "$YC_ID" ] || { echo "пустой ClientID" >&2; exit 1; }
  if printf '%s' "$YC_ID" | grep -q '[\\"[:space:]]'; then echo "ClientID содержит недопустимые символы/пробелы" >&2; exit 1; fi
  printf 'Client secret приложения (скрыт): ' >&2; IFS= read -rs YC_SECRET; printf '\n' >&2
  YC_SECRET="$(printf '%s' "$YC_SECRET" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  [ -n "$YC_SECRET" ] || { echo "пустой Client secret" >&2; exit 1; }
  if printf '%s' "$YC_SECRET" | grep -q '[\\"[:space:]]'; then echo "Client secret содержит недопустимые символы/пробелы" >&2; exit 1; fi
  printf '%s\n' "$YC_ID" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/yandex-client-id'" || { echo "не удалось записать /root/yandex-client-id" >&2; exit 1; }
  printf '%s\n' "$YC_SECRET" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/yandex-client-secret'" || { echo "не удалось записать /root/yandex-client-secret" >&2; exit 1; }
  ssh_run "$SUDO sh -c 'chmod 600 /root/yandex-client-id /root/yandex-client-secret && chown root:root /root/yandex-client-id /root/yandex-client-secret'"
  unset YC_ID YC_SECRET
  echo "Готово (oauth-app): /root/yandex-client-id и /root/yandex-client-secret на сервере (600). Текущий токен /root/yandex-token не изменён."
  exit 0
fi

printf 'Пароль restic (скрыт; минимум 20 символов): ' >&2; IFS= read -rs RP1; printf '\n' >&2
printf 'Повторите пароль restic: ' >&2; IFS= read -rs RP2; printf '\n' >&2
[ "$RP1" = "$RP2" ] || { echo "Пароли не совпадают" >&2; exit 1; }
unset RP2
[ "${#RP1}" -ge 20 ] || { echo "Пароль restic короче 20 символов — не принимаю" >&2; exit 1; }

if [ "$MODE" = "webdav" ]; then
  printf 'Логин Яндекса (email аккаунта, на чьём Диске папка ioainet-backups): ' >&2; IFS= read -r YD_LOGIN; printf '\n' >&2
  YD_LOGIN="$(printf '%s' "$YD_LOGIN" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  [ -n "$YD_LOGIN" ] || { echo "пустой логин" >&2; exit 1; }
  if printf '%s' "$YD_LOGIN" | grep -q '[\\"[:space:]]'; then echo "логин содержит недопустимые символы или пробелы" >&2; exit 1; fi
  printf 'Пароль приложения для WebDAV (скрыт; создаётся в Яндекс ID → Пароли приложений → «Файлы WebDAV»): ' >&2; IFS= read -rs YD_APP_PASS; printf '\n' >&2
  YD_APP_PASS="$(printf '%s' "$YD_APP_PASS" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  [ -n "$YD_APP_PASS" ] || { echo "пустой пароль приложения" >&2; exit 1; }
  if printf '%s' "$YD_APP_PASS" | grep -q '[\\"[:space:]]'; then echo "пароль содержит недопустимые символы или пробелы" >&2; exit 1; fi
  WEBDAV_CFG="$(printf 'user = "%s:%s"' "$YD_LOGIN" "$YD_APP_PASS")"
  echo "Проверка WebDAV https://webdav.yandex.ru/ ..."
  out="$(printf '%s\n' "$WEBDAV_CFG" | ssh_run "$SUDO curl -sS -m 30 -K - -X PROPFIND -H 'Depth: 0' -o /dev/null -w '%{http_code}' 'https://webdav.yandex.ru/'")" || {
    echo "WebDAV Яндекса недоступен с сервера" >&2; exit 1;
  }
  code="$(printf '%s' "$out" | tail -n1)"
  case "$code" in
    200|207) echo "WebDAV: вход принят (HTTP $code)" ;;
    401) echo "WebDAV: 401 — неверный логин или пароль приложения. Нужен пароль приложения типа «Файлы»/«Файлы WebDAV» (не основной пароль Яндекса). Новый пароль приложения иногда начинает работать не сразу (до 2–3 часов)." >&2; exit 1 ;;
    403) echo "WebDAV: 403 — доступ запрещён (проверьте тариф Яндекс 360 и права пароля приложения)." >&2; exit 1 ;;
    *) echo "WebDAV: неожиданный ответ HTTP ${code:-нет}" >&2; exit 1 ;;
  esac
  out="$(printf '%s\n' "$WEBDAV_CFG" | ssh_run "$SUDO curl -sS -m 30 -K - -X PROPFIND -H 'Depth: 0' -o /dev/null -w '%{http_code}' 'https://webdav.yandex.ru/ioainet-backups'")" || true
  code="$(printf '%s' "$out" | tail -n1)"
  if [ "$code" = "207" ] || [ "$code" = "200" ]; then
    echo "Папка ioainet-backups: уже есть"
  else
    out="$(printf '%s\n' "$WEBDAV_CFG" | ssh_run "$SUDO curl -sS -m 30 -K - -X MKCOL -o /dev/null -w '%{http_code}' 'https://webdav.yandex.ru/ioainet-backups'")" || true
    code="$(printf '%s' "$out" | tail -n1)"
    case "$code" in
      201) echo "Папка ioainet-backups: создана" ;;
      405) echo "Папка ioainet-backups: уже есть" ;;
      *) echo "не удалось создать папку ioainet-backups (HTTP ${code:-нет}) — создайте её вручную в веб-интерфейсе Диска и повторите." >&2; exit 1 ;;
    esac
  fi
  printf '%s\n' "$RP1" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/.restic-pass'" || { echo "не удалось записать /root/.restic-pass" >&2; exit 1; }
  printf '%s\n' "$YD_LOGIN" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/.restic-webdav-login'" || { echo "не удалось записать /root/.restic-webdav-login" >&2; exit 1; }
  printf '%s\n' "$YD_APP_PASS" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/.restic-webdav-pass'" || { echo "не удалось записать /root/.restic-webdav-pass" >&2; exit 1; }
  ssh_run "$SUDO sh -c 'chmod 600 /root/.restic-pass /root/.restic-webdav-login /root/.restic-webdav-pass && chown root:root /root/.restic-pass /root/.restic-webdav-login /root/.restic-webdav-pass'"
  unset RP1 YD_APP_PASS WEBDAV_CFG out
  echo "Готово (WebDAV): /root/.restic-pass, /root/.restic-webdav-login, /root/.restic-webdav-pass на сервере (600). Пароль restic храните офлайн (менеджер паролей)."
  exit 0
fi

printf 'OAuth-токен Яндекс Диска (скрыт): ' >&2; IFS= read -rs YD_TOKEN; printf '\n' >&2
[ -n "$YD_TOKEN" ] || { echo "пустой токен" >&2; exit 1; }
# Нормализация: убрать CR и пробелы по краям, снять случайный префикс "OAuth "/"Bearer ".
YD_TOKEN="$(printf '%s' "$YD_TOKEN" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
shopt -s nocasematch
if [[ "$YD_TOKEN" =~ ^(oauth|bearer)[[:space:]]+ ]]; then YD_TOKEN="${YD_TOKEN#* }"; fi
shopt -u nocasematch
if printf '%s' "$YD_TOKEN" | grep -q '[[:space:]]'; then echo "токен содержит пробелы/переносы — скопируйте только значение токена" >&2; exit 1; fi

echo "Проверка токена Яндекс Диска..."
out="$(printf 'Authorization: OAuth %s\n' "$YD_TOKEN" | ssh_run "$SUDO curl -sS -m 30 -H @- -H 'Accept: application/json' -w '\n%{http_code}' 'https://cloud-api.yandex.net/v1/disk/resources?path=disk%3A%2F&fields=name'")" || {
  echo "API Яндекс Диска недоступен с сервера" >&2; exit 1;
}
code="$(printf '%s' "$out" | tail -n1)"
body="$(printf '%s\n' "$out" | sed '$d')"
if [ "$code" != "200" ]; then
  echo "токен Яндекс Диска не принят: HTTP ${code:-нет}" >&2
  desc="$(printf '%s' "$body" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{process.stdout.write(String(JSON.parse(s).description||""))}catch(e){}})' 2>/dev/null || true)"
  if [ -n "$desc" ]; then echo "ответ API: $desc" >&2; fi
  if [ "$code" = "401" ]; then
    echo "401 = токен недействителен/просрочен/не того типа. Проверьте:" >&2
    echo "  1) токен получен по ссылке «получить OAuth-токен» на https://yandex.ru/dev/yandex-360/mcp/ru/disk (client_id da1cbaa895264f08a7f883ba39427032) или в своём OAuth-приложении с cloud_api:disk.read/write;" >&2
    echo "  2) это access_token со страницы, а не ClientID/секрет/пароль приложения/WebDAV-пароль;" >&2
    echo "  3) токен скопирован полностью и ещё действует; при выдаче отмечены все доступы;" >&2
    echo "  4) префикс 'OAuth ' скрипт снимает сам; вставляйте только значение." >&2
  fi
  if [ "$code" = "403" ]; then
    echo "403 = у токена нет прав на Диск. При получении токена на странице MCP Диска отметьте все доступы или выдайте права cloud_api:disk.read, cloud_api:disk.write." >&2
  fi
  exit 1
fi
dname="$(printf '%s' "$body" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{const d=JSON.parse(s);process.stdout.write(String(d.name||"ok"))}catch(e){process.stdout.write("ok")}})')"
echo "Яндекс Диск: токен принят (доступ к корню Диска: ${dname:-ok})"

out="$(printf 'Authorization: OAuth %s\n' "$YD_TOKEN" | ssh_run "$SUDO curl -sS -m 30 -H @- -H 'Accept: application/json' -X PUT -w '\n%{http_code}' 'https://cloud-api.yandex.net/v1/disk/resources?path=ioainet-backups'")" || true
code="$(printf '%s' "$out" | tail -n1)"
case "$code" in
  201) echo "Папка ioainet-backups: создана" ;;
  409) echo "Папка ioainet-backups: уже есть" ;;
  403) echo "нет прав на запись в Диск (нужен cloud_api:disk.write у токена)" >&2; exit 1 ;;
  *) echo "WARN: создать папку ioainet-backups: HTTP ${code:-нет} (продолжаю)" >&2 ;;
esac

printf '%s\n' "$RP1" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/.restic-pass'" || { echo "не удалось записать /root/.restic-pass" >&2; exit 1; }
printf '%s\n' "$YD_TOKEN" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/yandex-token'" || { echo "не удалось записать /root/yandex-token" >&2; exit 1; }
ssh_run "$SUDO sh -c 'chmod 600 /root/.restic-pass /root/yandex-token && chown root:root /root/.restic-pass /root/yandex-token'"
unset RP1 YD_TOKEN out body

echo "Готово: /root/.restic-pass и /root/yandex-token на сервере (600). Пароль restic храните также офлайн (менеджер паролей)."
