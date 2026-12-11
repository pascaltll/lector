#!/usr/bin/env bash
# Prueba rápida: copia solo el plugin y reinicia la app.   Uso: ./koplugin.sh
# La copia tiene prioridad sobre la que trae la app; ./app/instalar.sh la quita.
# Logs del plugin:  adb -s IP:PUERTO logcat | grep -i KOReader
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
./boox.sh >/dev/null
S="${BOOX_IP:-192.168.100.45}:$(cat .boox_port)"
PLUGIN=core/plugins/biblioteca.koplugin
for f in $PLUGIN/*.lua; do luajit -b "$f" /dev/null; done   # chequeo de sintaxis
adb -s "$S" shell rm -rf /sdcard/koreader/plugins/biblioteca.koplugin   # sin restos de versiones viejas
adb -s "$S" push $PLUGIN /sdcard/koreader/plugins/ | tail -1
adb -s "$S" shell mkdir -p /sdcard/koreader/fonts
adb -s "$S" push core/resources/fonts/Literata-Regular.ttf /sdcard/koreader/fonts/ | tail -1          # Literata (OFL)
# La app de desarrollo si está; si no, la de producción.  APP=… para elegir otra.
if [[ -z "${APP:-}" ]]; then
  APP=dev.boox.lector
  adb -s "$S" shell pm list packages | tr -d '\r' | grep -qx "package:dev.boox.lector.dev" && APP=dev.boox.lector.dev
fi
adb -s "$S" shell pm enable "$APP" >/dev/null      # Onyx congela apps
adb -s "$S" shell am force-stop "$APP"             # los plugins se cargan al arrancar
adb -s "$S" shell am start -n "$APP/org.koreader.launcher.MainActivity" >/dev/null 2>&1 # no usar monkey: enciende el giro automático
echo "Plugin instalado (copia de desarrollo); $APP reiniciada."
