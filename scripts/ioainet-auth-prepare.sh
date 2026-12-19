#!/usr/bin/env bash
# Подготовка файлов Authelia (SSO 2FA) на сервере: секреты 600, конфиг, users-заглушка, NPM-сниппеты.
# Не меняет работающие сервисы: стек auth ещё не развёрнут, сниппеты подключаются при обновлении стека nginx.
# Секреты не печатаются; если на сервере секрет уже есть, а локальной копии нет — стоп (не перезаписывать).
# Запуск: bash scripts/ioainet-auth-prepare.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH_HOST=${SSH_HOST:-212.108.82.12}
SSH_PORT=${SSH_PORT:-2222}
SSH_USER=${SSH_USER:-ioainet}
SSH_KEY=${SSH_KEY:-/root/ioainet_server_key}
SSH_OPTS=(-p "$SSH_PORT" -i "$SSH_KEY" -o UserKnownHostsFile="${KNOWN_HOSTS:-$ROOT/var/known_hosts}" -o ConnectTimeout=10 -o BatchMode=yes)
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="/opt/backups/auth-prepare-$TS"
AUTH_IMG="authelia/authelia:4.39.28@sha256:bd97cff4fcbf715b5ff1f9ae286afbe6033afce385302520b0368122d43a6f54"

ssh_run() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$SSH_HOST" "$@"; }
journal() { mkdir -p "$ROOT/var"; printf '%s auth-prepare: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
umask 077
SUDO=""; ssh_run "sudo -n true >/dev/null 2>&1" && SUDO="sudo -n" || true
[[ -f "$ROOT/infra/auth/configuration.yml" && -d "$ROOT/infra/nginx/snippets" ]] || { echo "нет infra/auth или snippets" >&2; exit 1; }

echo "[1/5] Бэкап текущих /opt/stacks/auth и сниппетов"
ssh_run "$SUDO sh -c 'umask 077; mkdir -p \"$BK\"'"
ssh_run "$SUDO test -d /opt/stacks/auth" && ssh_run "$SUDO tar -C /opt/stacks -czf '$BK/auth-before.tar.gz' auth" || true
ssh_run "$SUDO test -d /opt/stacks/nginx/snippets" && ssh_run "$SUDO tar -C /opt/stacks/nginx -czf '$BK/nginx-snippets-before.tar.gz' snippets" || true
ssh_run "$SUDO sh -c 'chmod 600 \"$BK\"/* 2>/dev/null || true; chmod 700 \"$BK\"'"

echo "[2/5] Каталоги и секреты (600, не печатаются)"
ssh_run "$SUDO mkdir -p /opt/stacks/auth/secrets /opt/stacks/auth/data /opt/stacks/nginx/snippets"
ssh_run "$SUDO chmod 700 /opt/stacks/auth/secrets /opt/stacks/auth/data"
ssh_run "$SUDO chmod 755 /opt/stacks/auth /opt/stacks/nginx/snippets"
mkdir -p "$ROOT/secrets"; chmod 700 "$ROOT/secrets"
for pair in "session:auth_session_secret" "storage:auth_storage_encryption_key"; do
  remote_name="${pair%%:*}"
  local_file="$ROOT/secrets/${pair#*:}"
  if [ ! -s "$local_file" ]; then
    if ssh_run "$SUDO test -s '/opt/stacks/auth/secrets/$remote_name'"; then
      echo "На сервере уже есть секрет $remote_name, а локальной копии $local_file нет — стоп (не перезаписываю)." >&2
      exit 1
    fi
    node -e 'process.stdout.write(require("crypto").randomBytes(32).toString("hex"))' > "$local_file"
    chmod 600 "$local_file"
  fi
  ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/auth/secrets/$remote_name'" < "$local_file"
  ssh_run "$SUDO chmod 600 '/opt/stacks/auth/secrets/$remote_name'"
done

echo "[3/5] Конфиг и сниппеты NPM (из git-рабочей копии)"
ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/auth/configuration.yml; chmod 644 /opt/stacks/auth/configuration.yml'" < "$ROOT/infra/auth/configuration.yml"
tar -C "$ROOT/infra/nginx/snippets" -cf - . | ssh_run "$SUDO tar -C /opt/stacks/nginx/snippets -xf -"
ssh_run "$SUDO sh -c 'chown -R root:root /opt/stacks/nginx/snippets && chmod -R a+rX /opt/stacks/nginx/snippets'"

echo "[4/5] users_database.yml (пустая заглушка, если файла ещё нет)"
if ! ssh_run "$SUDO test -s /opt/stacks/auth/users_database.yml"; then
  printf 'users: {}\n' | ssh_run "$SUDO sh -c 'umask 077; cat > /opt/stacks/auth/users_database.yml; chmod 600 /opt/stacks/auth/users_database.yml'"
  echo "Создан пустой users_database.yml; пользователя добавит владелец скриптом scripts/ioainet-auth-user.sh"
else
  ssh_run "$SUDO chmod 600 /opt/stacks/auth/users_database.yml"
  echo "users_database.yml уже есть — не трогаю"
fi

echo "[5/5] Валидация конфигурации Authelia (validate-config, без применения)"
if ! ssh_run "$SUDO docker run --rm --entrypoint /app/authelia \
  -e AUTHELIA_SESSION_SECRET_FILE=/config/secrets/session \
  -e AUTHELIA_STORAGE_ENCRYPTION_KEY_FILE=/config/secrets/storage \
  -v /opt/stacks/auth/configuration.yml:/config/configuration.yml:ro \
  -v /opt/stacks/auth/users_database.yml:/config/users_database.yml:ro \
  -v /opt/stacks/auth/secrets:/config/secrets:ro \
  -v /opt/stacks/auth/data:/config/data \
  '$AUTH_IMG' validate-config --config /config/configuration.yml" > "$TMPD/val.out" 2>&1; then
  tail -5 "$TMPD/val.out" >&2; echo "validate-config не прошёл — стоп." >&2
  exit 1
fi
tail -3 "$TMPD/val.out"

journal "files ready: auth config/snippets/secrets/users-stub; backup=$BK; validate-config OK"
echo "Готово: файлы и секреты Authelia подготовлены; бэкап $BK; validate-config OK."
