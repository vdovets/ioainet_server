#!/usr/bin/env bash
# Пересборка локального образа DSH на сервере без пересоздания контейнера:
# бэкап текущего тега → docker build (--network host) → проверка dsh/pnpm.
# При ошибке сборки возвращает прежний образ под тем же тегом.
# Запуск на хосте: bash scripts/ioainet-dsh-image-rebuild.sh [0.3.0-rc.4]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-0.3.0-rc.4}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]] || { echo "некорректная версия: $VERSION" >&2; exit 2; }
IMAGE_PREFIX="${IMAGE_PREFIX:-ioainet/dsh}"
IMAGE="$IMAGE_PREFIX:$VERSION"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP_TAG="$IMAGE_PREFIX:$VERSION-backup-$TS"
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo -n"
journal() { mkdir -p "$ROOT/var"; printf '%s dsh-image-rebuild: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$ROOT/var/ops-journal.log" || true; }
CTX="$(mktemp -d)"
trap 'rm -rf "$CTX"' EXIT
[[ -s "$ROOT/infra/dsh/Dockerfile" ]] || { echo "нет infra/dsh/Dockerfile" >&2; exit 1; }
$SUDO docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "нет текущего образа $IMAGE" >&2; exit 1; }
$SUDO docker tag "$IMAGE" "$BACKUP_TAG"
echo "Бэкап образа: $BACKUP_TAG"
if ! $SUDO docker build --network host -t "$IMAGE" -f "$ROOT/infra/dsh/Dockerfile" "$CTX" > "$ROOT/var/dsh-image-rebuild.log" 2>&1; then
  tail -20 "$ROOT/var/dsh-image-rebuild.log" >&2
  $SUDO docker tag "$BACKUP_TAG" "$IMAGE"
  echo "FAIL: сборка не удалась, прежний образ возвращён" >&2
  journal "FAIL: build $VERSION; backup=$BACKUP_TAG"
  exit 1
fi
VER="$($SUDO docker run --rm --entrypoint dsh "$IMAGE" --version 2>&1 | tr -d '\r' | head -1)"
PNPM="$($SUDO docker run --rm --entrypoint pnpm "$IMAGE" --version 2>&1 | tr -d '\r' | head -1)"
[[ "$VER" = "$VERSION" ]] || { $SUDO docker tag "$BACKUP_TAG" "$IMAGE"; echo "FAIL: dsh --version=$VER" >&2; exit 1; }
[[ -n "$PNPM" ]] || { $SUDO docker tag "$BACKUP_TAG" "$IMAGE"; echo "FAIL: pnpm отсутствует" >&2; exit 1; }
echo "OK: $IMAGE (dsh $VER, pnpm $PNPM); бэкап $BACKUP_TAG"
journal "OK: image=$IMAGE dsh=$VER pnpm=$PNPM backup=$BACKUP_TAG"
