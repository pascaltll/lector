#!/usr/bin/env bash
# Corre la simulación y deja un panel HTML con el resultado.
# Uso: tests/sync/panel.sh [semillas=60] [salida.html]     (se abre solo si hay navegador y no pones NO_ABRIR=1)
set -e
cd "$(dirname "$(readlink -f "$0")")"
SEMILLAS=${1:-60}; SALIDA=${2:-"${TMPDIR:-/tmp}/panel-sincronizacion.html"}
J=$(mktemp); trap 'rm -f "$J"' EXIT
set +e; PANEL_JSON="$J" luajit simulacion.lua todo "$SEMILLAS" | tail -12; estado=${PIPESTATUS[0]}; set -e
python3 -I panel.py "$J" "$SALIDA"
[ -z "${NO_ABRIR:-}" ] && command -v xdg-open >/dev/null && (xdg-open "$SALIDA" >/dev/null 2>&1 &)
exit "$estado"
