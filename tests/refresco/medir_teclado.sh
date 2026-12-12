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
# La sonda (solo app «dev») corre al arrancar: aplica el modo pedido y, pasados unos segundos, abre un cuadro de
# texto estándar de KOReader (con su teclado). Así la medición no depende de qué libro o pantalla haya.
T=$(mktemp)
{
  echo 'local V = Boox.VIEW_UPDATE'
  if [[ "$MODO" == lua:* ]]; then echo "${MODO#lua:}"
  elif [[ "$MODO" != base ]]; then echo "Boox.call(V,'applyTransientUpdate','(I)V',$MODO)"; fi
  cat <<'LUA'
local UIManager = require("ui/uimanager")
UIManager:scheduleIn(9, function()
    local InputDialog = require("ui/widget/inputdialog")
    UIManager:show(InputDialog:new{ title = "medición", input = "", buttons = {{ { text = "x", callback = function() end } }} })
end)
LUA
} > "$T"
$A push "$T" /sdcard/koreader/sonda.lua >/dev/null; rm -f "$T"
$A shell am force-stop $PKG; $A shell am start -n $PKG/org.koreader.launcher.MainActivity >/dev/null 2>&1
sleep 26; tap 630 503; sleep 3   # arranque, cuadro de texto de la sonda y toque en el campo (saca el teclado)
# Comprobación: ¿hay teclado en pantalla? (filas horizontales grises seguidas en la mitad de abajo;
# una página de lectura no las tiene). Si no, medir no tendría sentido.
hay_teclado() {
  local raw; raw=$(mktemp)
  $A shell 'screencap /sdcard/_k.raw' && $A pull /sdcard/_k.raw "$raw" >/dev/null 2>&1   # por tubería llega truncado
  python3 -I - "$raw" <<'PY'
import sys, struct
d = open(sys.argv[1], "rb").read(); w, h = struct.unpack("<II", d[:8]); px = d[len(d) - w * h * 4:]
filas = 0
for y in range(int(h * 0.62), h, 2):
    fila = px[y * w * 4:(y + 1) * w * 4]
    grises = sum(1 for i in range(0, w * 4, 16) if 100 <= min(fila[i:i + 3]) <= 215)  # ni blanco ni negro: la rejilla de teclas (gris, con o sin tinte)
    if grises > (w // 4) * 0.7: filas += 1
sys.exit(0 if filas >= 3 else 1)
PY
  local r=$?; rm -f "$raw"; return $r
}
for _i in 1 2 3 4; do hay_teclado && break; sleep 2; done
hay_teclado || { echo "ERROR: no hay teclado en pantalla (¿se abrió otro libro? ¿la búsqueda no se abrió?)" >&2; exit 2; }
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
lat, fin, filas = [], [], []
for t in T:
    nxt = [u for u in U if u[0] >= t - 0.05 and u[0] < t + 1.7]
    if nxt:
        u = nxt[0]; lat.append((u[0] - t) * 1000)
        fin.append((max(x[0] for x in nxt if x[0] < t + 0.6) - t) * 1000) # última actualización pegada a la primera
        filas.append("%4d ms  onda %s  modo %s  banderas %s  rect %s" % ((u[0] - t) * 1000, u[1], u[2], u[4], u[3]))
    else: filas.append("sin actualización")
print("\n".join(filas))
import os
if os.environ.get("VERBOSO"):
    t0 = T[0] if T else 0
    for u in U: print("  [panel] t=%+.3fs onda %s modo %s banderas %s rect %s" % (u[0] - t0, u[1], u[2], u[4], u[3]))
    for t in T: print("  [toque] t=%+.3fs" % (t - t0))
print("RESUMEN modo=%s teclas=%d con_actualizacion=%d primera_respuesta=%s ms  ultima_respuesta=%s ms  actualizaciones_por_tecla=%.2f" % (
    modo, len(T), len(lat), "%.0f" % st.median(lat) if lat else "-", "%.0f" % st.median(fin) if fin else "-", len(U) / max(1, len(T))))
PY
rm -f /tmp/tap_$$.txt /tmp/taps_$$.txt /tmp/sdm_$$.txt
