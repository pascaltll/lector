#!/usr/bin/env bash
# Instala por ADB el APK ya compilado.   Uso: app/instalar.sh dev|prod
# (La primera vez. Después la app se actualiza sola con app/publicar.sh.)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
CANAL="${1:?uso: app/instalar.sh dev|prod}"
APP=dev.boox.lector; [[ "$CANAL" == dev ]] && APP=dev.boox.lector.dev
APK="dist/$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["file"])' "dist/$CANAL.json")"
./boox.sh >/dev/null
S="${BOOX_IP:-192.168.100.45}:$(cat .boox_port)"
adb -s "$S" install -r "$APK"
adb -s "$S" shell pm enable "$APP" >/dev/null
adb -s "$S" shell appops set --uid "$APP" MANAGE_EXTERNAL_STORAGE allow   # leer tus libros
adb -s "$S" shell appops set "$APP" REQUEST_INSTALL_PACKAGES allow        # actualizarse
adb -s "$S" shell rm -rf /sdcard/koreader/plugins/biblioteca.koplugin    # manda la que trae la app
adb -s "$S" shell am start -n "$APP/org.koreader.launcher.MainActivity" >/dev/null
echo "$APP instalada."
