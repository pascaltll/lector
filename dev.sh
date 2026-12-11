#!/usr/bin/env bash
# Compila la app, la instala en la Boox y la abre.  Uso: ./dev.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
./boox.sh >/dev/null
S="${BOOX_IP:-192.168.100.45}:$(cat .boox_port)"
(cd biblioteca && JAVA_HOME="$HOME/Android/jdk21" ./gradlew assembleDebug --console=plain -q)
adb -s "$S" install -r biblioteca/app/build/outputs/apk/debug/app-debug.apk
adb -s "$S" shell pm enable dev.boox.biblio >/dev/null  # Onyx "congela" las apps nuevas
adb -s "$S" shell monkey -p dev.boox.biblio -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
echo "Instalada y abierta en la Boox."
