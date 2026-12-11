#!/usr/bin/env bash
# Captura de pantalla de la Boox -> .shots/NOMBRE.jpg   Uso: ./shot.sh nombre [tap X Y]...
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
S="${BOOX_IP:-192.168.100.45}:$(cat .boox_port)"
name=${1:-shot}; shift || true
while [[ $# -ge 3 && $1 == tap ]]; do adb -s "$S" shell input tap "$2" "$3"; sleep 2.5; shift 3; done
# a veces la captura llega cortada por wifi: reintentar
for try in 1 2 3 4; do
  adb -s "$S" exec-out screencap -p > ".shots/$name.png"
  if magick ".shots/$name.png" -flatten -resize 700x ".shots/$name.jpg" 2>/dev/null; then rm ".shots/$name.png"; break; fi
  sleep 1
done
echo ".shots/$name.jpg"
