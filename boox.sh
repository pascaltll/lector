#!/usr/bin/env bash
# Conexión ADB inalámbrica con la Boox Go Color 7.
# Uso:
#   ./boox.sh              -> conectar (busca el puerto automáticamente)
#   ./boox.sh esperar [orden...] -> esperar a que la Boox vuelva (tras bloquearla),
#                             reconectar y ejecutar la orden. Ej: ./boox.sh esperar ./koplugin.sh
#   ./boox.sh pair PUERTO CODIGO -> emparejar de nuevo (solo si se pierde el vínculo)
#   ./boox.sh awake        -> mantener la pantalla siempre encendida (modo desarrollo)
#   ./boox.sh sleep        -> restaurar el apagado normal (30 min)
#   ./boox.sh status       -> ver estado
set -euo pipefail

BOOX_IP="${BOOX_IP:-192.168.100.45}"
PORT_CACHE="$(dirname "$(readlink -f "$0")")/.boox_port"

serial() { echo "$BOOX_IP:$(cat "$PORT_CACHE" 2>/dev/null)"; }

is_connected() {
  adb devices | grep -q "^$BOOX_IP:.*[[:space:]]device$"
}

find_port() {
  # 1) mDNS (si la red lo permite)
  local p
  p=$(adb mdns services 2>/dev/null | awk -v ip="$BOOX_IP" '/_adb-tls-connect/ && $0 ~ ip {split($NF,a,":"); print a[2]; exit}')
  if [[ -n "$p" ]]; then echo "$p"; return; fi
  # 2) Escaneo de puertos (Android usa 30000-49999 para depuración inalámbrica).
  #    Devuelve todos los abiertos: no todos tienen por qué ser ADB.
  python3 -I - "$BOOX_IP" <<'EOF'
import socket, sys, concurrent.futures as cf
ip = sys.argv[1]
def probe(port):
    s = socket.socket(); s.settimeout(0.4)
    try: return port if s.connect_ex((ip, port)) == 0 else None
    finally: s.close()
with cf.ThreadPoolExecutor(400) as ex:
    for r in ex.map(probe, range(30000, 50000)):
        if r: print(r)
EOF
}

try_port() { # conecta y, si sale bien, recuerda el puerto
  if adb connect "$BOOX_IP:$1" 2>&1 | grep -q "connected to"; then
    echo "$1" > "$PORT_CACHE"
    return 0
  fi
  return 1
}

try_connect() {
  if is_connected; then return 0; fi
  adb disconnect "$(serial)" >/dev/null 2>&1 || true   # una conexión muerta estorba
  # Probar primero el último puerto conocido
  if [[ -s "$PORT_CACHE" ]] && try_port "$(cat "$PORT_CACHE")"; then return 0; fi
  local port
  for port in $(find_port); do
    if try_port "$port"; then return 0; fi
  done
  return 1
}

current() { adb devices | awk -v ip="$BOOX_IP:" 'index($1, ip) == 1 && $2 == "device" {print $1; exit}'; }

connect() {
  if try_connect; then
    current | cut -d: -f2 > "$PORT_CACHE"
    echo "Conectado a $(current)"; return
  fi
  echo "No encontré el puerto. ¿Está la Boox encendida, en la misma WiFi y con 'Depuración inalámbrica' activa?" >&2
  exit 1
}

wait_for() {
  echo "Esperando a la Boox: desbloquéala y enciende la depuración inalámbrica (Ctrl+C para dejarlo)."
  until ping -c1 -W2 "$BOOX_IP" >/dev/null 2>&1 && try_connect; do sleep 10; done
  connect
}

case "${1:-connect}" in
  connect) connect ;;
  esperar) shift; wait_for; if [[ $# -gt 0 ]]; then "$@"; fi ;;
  pair)    adb pair "$BOOX_IP:${2:?puerto}" "${3:?codigo}" ;;
  awake)
    connect
    adb -s "$(serial)" shell 'settings put system screen_off_timeout 2147483647; settings put global stay_on_while_plugged_in 7; svc power stayon true'
    echo "Pantalla siempre encendida (modo desarrollo)." ;;
  sleep)
    connect
    adb -s "$(serial)" shell 'settings put system screen_off_timeout 1800000; settings put global stay_on_while_plugged_in 0; svc power stayon false'
    echo "Apagado automático restaurado (30 min)." ;;
  status)
    adb devices -l | grep "$BOOX_IP" || echo "No conectado"
    adb -s "$(serial)" shell 'echo "timeout: $(settings get system screen_off_timeout)  stay_on: $(settings get global stay_on_while_plugged_in)"' 2>/dev/null || true ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
