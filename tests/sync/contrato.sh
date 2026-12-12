#!/usr/bin/env bash
# Prueba de contrato: la Boox simulada habla con el servidor REAL del plugin de Obsidian (node), no con el de mentira.
# Necesita node y el repositorio del plugin (privado): $OBSIDIAN_LECTOR o ~/Code/obsidian-lector. Sin él, se omite.
# Uso: tests/sync/contrato.sh [semillas=8]     Tarda unos 4 minutos (cada petición es una llamada a curl).
cd "$(dirname "$(readlink -f "$0")")"
REPO="${OBSIDIAN_LECTOR:-$HOME/Code/obsidian-lector}"
if ! command -v node >/dev/null || [ ! -f "$REPO/src/sync/server.js" ]; then
  echo "contrato omitido: falta node o el plugin de Obsidian en $REPO"; exit 0
fi
SEMILLAS="${1:-8}"
export BACKEND=real
luajit simulacion.lua escenarios 2>&1 | grep -v "^  ok" > /tmp/contrato.$$.esc &
p1=$!
luajit simulacion.lua azar "$SEMILLAS" 2>&1 | grep -v "^  ok" > /tmp/contrato.$$.azar &
p2=$!
wait $p1; wait $p2
cat /tmp/contrato.$$.esc /tmp/contrato.$$.azar | grep -v "^$\|^==\|las más lentas\|  [0-9.]* s " ; rm -f /tmp/contrato.$$.*
