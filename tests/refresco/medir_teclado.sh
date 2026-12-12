#!/usr/bin/env bash
# Mide, en la Boox real, qué le llega al panel por cada tecla del teclado de búsqueda.
# Uso: tests/refresco/medir_teclado.sh <modo|base> [teclas=6]
#   base   no toca nada (lo que hace hoy la app)
#   N      fuerza ese modo de ViewUpdateHelper (applyTransientUpdate) antes de escribir
#   lua:…  ejecuta ese código Lua (con `Boox` y `V` = ViewUpdateHelper) antes de escribir
# Salida: una línea por tecla "latencia_ms onda modo_actualización banderas", y un resumen.
# Fuente de verdad: las líneas «SDM update_to_display» del registro del sistema, que dicen qué
# onda y qué actualización llegan de verdad al panel. Solo corre en la app «dev» (sonda).
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/../.."
MODO="${1:?uso: medir_teclado.sh <modo|base> [teclas]}"; TECLAS="${2:-6}"
S="192.168.100.45:$(cat .boox_port)"; A="adb -s $S"
PKG=dev.boox.lector.dev
tap() { $A shell input tap "$1" "$2"; }
if [[ "$MODO" == base ]]; then $A shell rm -f /sdcard/koreader/sonda.lua
else
  T=$(mktemp)
  if [[ "$MODO" == lua:* ]]; then printf 'local V = Boox.VIEW_UPDATE\n%s\n' "${MODO#lua:}" > "$T"
  else printf 'Boox.call(Boox.VIEW_UPDATE,"applyTransientUpdate","(I)V",%s)\n' "$MODO" > "$T"; fi
  $A push "$T" /sdcard/koreader/sonda.lua >/dev/null; rm -f "$T"
fi
$A shell am force-stop $PKG; $A shell am start -n $PKG/org.koreader.launcher.MainActivity >/dev/null 2>&1
sleep 14; tap 1100 424; sleep 9; tap 632 800; sleep 3; tap 1070 1360; sleep 5   # Seguir → menú → Buscar
$A logcat -c
XS=(70 195 320 445 570 695 820 945 1070)
for ((i = 0; i < TECLAS; i++)); do
  $A shell "echo TAP \$(date +%H:%M:%S.%N | cut -c1-12); input tap ${XS[$((i % 9))]} 1210" > /tmp/tap_$$.txt
  sleep 1.8
  cat /tmp/tap_$$.txt | sed 's/^/@/'
done > /tmp/taps_$$.txt
$A logcat -d 2>/dev/null | grep "SDM .*update_to_display" > /tmp/sdm_$$.txt || true
python3 -I - "$MODO" /tmp/taps_$$.txt /tmp/sdm_$$.txt <<'PY'
import re, sys, statistics as st
modo, taps, sdm = sys.argv[1:4]
def sec(t): h, m, s = t.split(":"); return int(h) * 3600 + int(m) * 60 + float(s)
T = [sec(l.split()[-1]) for l in open(taps) if "TAP" in l]
U = []
for l in open(sdm):
    m = re.match(r"\S+ (\S+) .*waveform_mode = (\d+), update_mode = (\d+), Rect\[([\d ]+)\], flags = (\S+)", l)
    if m: U.append((sec(m.group(1)), m.group(2), m.group(3), m.group(4), m.group(5)))
lat, filas = [], []
for t in T:
    nxt = [u for u in U if u[0] >= t - 0.05 and u[0] < t + 1.7]
    if nxt:
        u = nxt[0]; lat.append((u[0] - t) * 1000); filas.append("%4d ms  onda %s  modo %s  banderas %s  rect %s" % ((u[0] - t) * 1000, u[1], u[2], u[4], u[3]))
    else: filas.append("sin actualización")
print("\n".join(filas))
print("RESUMEN modo=%s teclas=%d con_actualizacion=%d latencia_mediana=%s ms  actualizaciones_por_tecla=%.2f" % (
    modo, len(T), len(lat), "%.0f" % st.median(lat) if lat else "-", len(U) / max(1, len(T))))
PY
rm -f /tmp/tap_$$.txt /tmp/taps_$$.txt /tmp/sdm_$$.txt
