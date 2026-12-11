#!/usr/bin/env bash
# Compila nuestra app y la firma.   Uso: app/compilar.sh dev|prod
# El APK queda en dist/. KOReader se compila en su contenedor oficial (podman).
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
CANAL="${1:?uso: app/compilar.sh dev|prod}"
KO="${KOREADER_DIR:-$PWD/../koreader-boox}"
JOBS="${JOBS:-2}"   # con 8 GB de RAM, más no cabe

BASE="$(cat app/VERSION)"
NUMERO=$((1000 + $(git rev-list --count HEAD)))          # siempre creciente: Android lo exige
if [[ "$CANAL" == prod ]]; then
  [[ "$(git branch --show-current)" == main ]] || { echo "Producción solo se compila desde la rama main." >&2; exit 1; }
  [[ -z "$(git status --porcelain)" ]] || { echo "Hay cambios sin guardar en git." >&2; exit 1; }
  VERSION="$BASE"
else
  VERSION="$BASE-dev.$NUMERO"
fi
[[ "$(git -C "$KO" rev-parse HEAD)" == "$(cat app/UPSTREAM)" ]] \
  || { echo "KOReader no está en la versión fijada en app/UPSTREAM." >&2; exit 1; }

python3 -I app/aplicar.py "$KO" "$CANAL" "$NUMERO" "$VERSION"

rm -f "$KO"/koreader-android-arm64*.apk
podman run --rm \
  --userns=keep-id:uid=1001,gid=1001 --security-opt label=disable \
  -v "$(readlink -f "$KO")":/home/ko/koreader \
  -v koboox-ccache:/home/ko/.cache:U -v koboox-gradle:/home/ko/.gradle:U \
  -w /home/ko/koreader \
  -e PARALLEL_JOBS="$JOBS" -e ANDROID_VERSION="$NUMERO" -e ANDROID_NAME="$VERSION" \
  docker.io/koreader/koandroid:2.0.0-22.04 ./kodev release android-arm64

mkdir -p dist
APK="dist/lector-$VERSION.apk"
app/firmar.sh "$(ls "$KO"/koreader-android-arm64*.apk | head -1)" "$APK"
printf '{"code": %s, "version": "%s", "channel": "%s", "file": "%s"}\n' \
  "$NUMERO" "$VERSION" "$CANAL" "$(basename "$APK")" > "dist/$CANAL.json"
echo "APK listo: $APK"
