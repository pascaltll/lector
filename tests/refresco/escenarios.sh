#!/usr/bin/env bash
# Recorre acciones típicas de la app en la Boox real y anota qué le llega al panel en cada una:
# número de actualizaciones, ondas (waveform_mode), tipo y banderas, y la latencia de la primera.
# Fuente: líneas «SDM update_to_display» del registro del sistema (ver docs/REFRESCO.md).
# Uso: tests/refresco/escenarios.sh        (app «dev» instalada, Boox despierta, Biblioteca en inicio)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/../.."
S="192.168.100.45:$(cat .boox_port)"; A="adb -s $S"; PKG=dev.boox.lector.dev
tap() { $A shell input tap "$1" "$2"; }
tecla() { $A shell input keyevent "$1"; }
R=$(mktemp); trap 'rm -f "$R"' EXIT
escenario() { # nombre, comandos…  (cada comando es una función de shell)
  local nombre="$1"; shift
  sleep 4; $A logcat -c
  local t0; t0=$($A shell 'date +%H:%M:%S.%N | cut -c1-12' | tr -d '\r')
  "$@"; sleep 3.5
  $A logcat -d 2>/dev/null | grep "SDM .*update_to_display" | sed "s|^|$nombre\t$t0\t|" >> "$R" || true
  echo "$nombre	$t0	(fin)" >> "$R"
}
# FORZAR=N aplica ese modo (applyTransientUpdate) durante todo el recorrido, para compararlo con el normal.
if [[ -n "${FORZAR:-}" ]]; then
  T=$(mktemp); echo "Boox.call(Boox.VIEW_UPDATE,'applyTransientUpdate','(I)V',$FORZAR)" > "$T"
  $A push "$T" /sdcard/koreader/sonda.lua >/dev/null; rm -f "$T"
else $A shell rm -f /sdcard/koreader/sonda.lua; fi
$A shell am force-stop $PKG; $A shell am start -n $PKG/org.koreader.launcher.MainActivity >/dev/null 2>&1; sleep 14
# Coordenadas de la interfaz de Biblioteca (pantalla 1264×1680)
pestana_libros() { tap 790 1618; }
pestana_ajustes() { tap 1106 1618; }
pestana_inicio() { tap 156 1618; }
pagina_siguiente() { tap 1130 1500; }
seguir_leyendo() { tap 800 810; }
pasar_pagina() { tecla 25; }
panel_lectura() { tap 632 1655; }
cerrar_panel() { tap 632 1655; }
escenario "pestaña Mis libros" pestana_libros
escenario "lista: página siguiente" pagina_siguiente
escenario "pestaña Ajustes" pestana_ajustes
escenario "pestaña Inicio" pestana_inicio
escenario "abrir libro (Seguir leyendo)" seguir_leyendo
sleep 12
escenario "pasar página (lectura) 1" pasar_pagina
escenario "pasar página (lectura) 2" pasar_pagina
escenario "panel de lectura" panel_lectura
escenario "cerrar panel" cerrar_panel
python3 -I - "$R" <<'PY'
import re, sys, collections, datetime
def sec(t): h, m, x = t.split(":"); return int(h) * 3600 + int(m) * 60 + float(x)
filas = collections.OrderedDict()
for l in open(sys.argv[1]):
    p = l.rstrip("\n").split("\t")
    if len(p) < 3: continue
    f = filas.setdefault(p[0], {"t0": sec(p[1]), "u": []})
    m = re.search(r"SDM +: .*?(\d\d:\d\d:\d\d\.\d+)?.*waveform_mode = (\d+), update_mode = (\d+), Rect\[([\d ]+)\], flags = (\S+)", p[-1])
    hora = re.match(r"\S+ (\d\d:\d\d:\d\d\.\d+)", p[-1])
    if m and hora: f["u"].append((sec(hora.group(1)), m.group(2), m.group(3), m.group(5)))
print("%-30s %-4s %-12s %s" % ("acción", "n", "1ª respuesta", "ondas (onda/modo/banderas)"))
for k, f in filas.items():
    u = f["u"]
    print("%-30s %-4d %-12s %s" % (k, len(u), ("%.0f ms" % ((u[0][0] - f["t0"]) * 1000)) if u else "-", "  ".join("%s/%s/%s" % x[1:] for x in u[:5]) or "-"))
PY
