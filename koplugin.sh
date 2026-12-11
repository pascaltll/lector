#!/usr/bin/env bash
# Copia el plugin de KOReader a la Boox y reinicia KOReader.   Uso: ./koplugin.sh
# Logs del plugin:  adb -s IP:PUERTO logcat | grep -i KOReader
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
./boox.sh >/dev/null
S="${BOOX_IP:-192.168.100.45}:$(cat .boox_port)"
for f in koreader-plugin/biblioteca.koplugin/*.lua; do luajit -b "$f" /dev/null; done   # chequeo de sintaxis
adb -s "$S" shell rm -rf /sdcard/koreader/plugins/biblioteca.koplugin   # sin restos de versiones viejas
adb -s "$S" push koreader-plugin/biblioteca.koplugin /sdcard/koreader/plugins/ | tail -1
adb -s "$S" shell mkdir -p /sdcard/koreader/fonts
adb -s "$S" push koreader-plugin/fonts/. /sdcard/koreader/fonts/ | tail -1          # Literata (OFL)
adb -s "$S" shell pm enable org.koreader.launcher >/dev/null      # Onyx congela apps
adb -s "$S" shell am force-stop org.koreader.launcher            # los plugins se cargan al arrancar
adb -s "$S" shell am start -n org.koreader.launcher/.MainActivity >/dev/null 2>&1 # no usar monkey: enciende el giro automático
echo "Plugin instalado; KOReader reiniciado."
