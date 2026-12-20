#!/usr/bin/env bash
# Владелец задаёт свои секреты для restic и Яндекс Диска (ввод скрыт; агент значения не видит):
#   /root/.restic-pass  (пароль restic)      — 600 на сервере; дубликат — офлайн в менеджере паролей;
#   /root/yandex-token  (OAuth-токен Диска) — 600 на сервере; проверяется через API Яндекс Диска,
#   папка ioainet-backups создаётся, если её нет.
# Токен передаётся curl через stdin (-H @-), в argv/лог/чат не попадает.
# Запуск: bash scripts/ioainet-restic-owner-secrets.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" </dev/null && SUDO="sudo -n" || true
umask 077

printf 'Пароль restic (скрыт; минимум 20 символов): ' >&2; IFS= read -rs RP1; printf '\n' >&2
printf 'Повторите пароль restic: ' >&2; IFS= read -rs RP2; printf '\n' >&2
[ "$RP1" = "$RP2" ] || { echo "Пароли не совпадают" >&2; exit 1; }
unset RP2
[ "${#RP1}" -ge 20 ] || { echo "Пароль restic короче 20 символов — не принимаю" >&2; exit 1; }

printf 'OAuth-токен Яндекс Диска (скрыт): ' >&2; IFS= read -rs YD_TOKEN; printf '\n' >&2
[ -n "$YD_TOKEN" ] || { echo "пустой токен" >&2; exit 1; }
# Нормализация: убрать CR и пробелы по краям, снять случайный префикс "OAuth "/"Bearer ".
YD_TOKEN="$(printf '%s' "$YD_TOKEN" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
shopt -s nocasematch
if [[ "$YD_TOKEN" =~ ^(oauth|bearer)[[:space:]]+ ]]; then YD_TOKEN="${YD_TOKEN#* }"; fi
shopt -u nocasematch
if printf '%s' "$YD_TOKEN" | grep -q '[[:space:]]'; then echo "токен содержит пробелы/переносы — скопируйте только значение токена" >&2; exit 1; fi

echo "Проверка токена Яндекс Диска..."
out="$(printf 'Authorization: OAuth %s\n' "$YD_TOKEN" | ssh_run "$SUDO curl -sS -m 30 -H @- -H 'Accept: application/json' -w '\n%{http_code}' 'https://cloud-api.yandex.net/v1/disk?fields=user.login,used_space,total_space'")" || {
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
    echo "  1) токен получен на oauth.yandex.ru для приложения с доступами cloud_api:disk.info, cloud_api:disk.read, cloud_api:disk.write;" >&2
    echo "  2) это OAuth access_token приложения Диска, а не ClientID/секрет/пароль приложения/токен другого сервиса;" >&2
    echo "  3) токен ещё действует (отладочный/старый можно отозвать) и у аккаунта есть доступ к Диску;" >&2
    echo "  4) вставляйте только значение: префикс 'OAuth ' скрипт снимает сам." >&2
  fi
  exit 1
fi
login="$(printf '%s' "$body" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{const d=JSON.parse(s);process.stdout.write(String((d.user&&d.user.login)||"?"))}catch(e){process.stdout.write("?")}})')"
echo "Яндекс Диск: токен принят (аккаунт: ${login:-?})"

out="$(printf 'Authorization: OAuth %s\n' "$YD_TOKEN" | ssh_run "$SUDO curl -sS -m 30 -H @- -H 'Accept: application/json' -X PUT -w '\n%{http_code}' 'https://cloud-api.yandex.net/v1/disk/resources?path=ioainet-backups'")" || true
code="$(printf '%s' "$out" | tail -n1)"
case "$code" in
  201) echo "Папка ioainet-backups: создана" ;;
  409) echo "Папка ioainet-backups: уже есть" ;;
  *) echo "WARN: создать папку ioainet-backups: HTTP ${code:-нет} (продолжаю)" >&2 ;;
esac

printf '%s\n' "$RP1" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/.restic-pass'" || { echo "не удалось записать /root/.restic-pass" >&2; exit 1; }
printf '%s\n' "$YD_TOKEN" | ssh_run "$SUDO sh -c 'umask 077; cat > /root/yandex-token'" || { echo "не удалось записать /root/yandex-token" >&2; exit 1; }
ssh_run "$SUDO sh -c 'chmod 600 /root/.restic-pass /root/yandex-token && chown root:root /root/.restic-pass /root/yandex-token'"
unset RP1 YD_TOKEN out body

echo "Готово: /root/.restic-pass и /root/yandex-token на сервере (600). Пароль restic храните также офлайн (менеджер паролей)."
