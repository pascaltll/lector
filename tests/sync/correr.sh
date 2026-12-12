#!/usr/bin/env bash
# Pruebas de sincronización (lápidas y progreso): dos Boox y la laptop sobre un WebDAV de mentira. Necesita luajit y python3.
set -e
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'kill $P 2>/dev/null; rm -rf "$T"' EXIT
mkdir "$T/srv" "$T/local"
python3 -I servidor.py 8093 "$T/srv" >/dev/null 2>&1 & P=$!
sleep 1
for prueba in lapidas progreso carrera fallos; do
  rm -rf "$T/srv"/* "$T/local"/*
  echo "== $prueba"
  luajit arnes.lua 8093 "$T/local" $prueba "$T/srv" 2>&1 | grep -v "^sh:"
done
echo "== fusión (pura)"
luajit fusion.lua | tail -2
echo "== sin ETag"
kill $P 2>/dev/null; rm -rf "$T/srv"/* "$T/local"/*
SIN_ETAG=1 python3 -I servidor.py 8093 "$T/srv" >/dev/null 2>&1 & P=$!
sleep 1
luajit arnes.lua 8093 "$T/local" sin_etag "$T/srv" 2>&1 | grep -v "^sh:"
if [ -z "${SIN_SIMULACION:-}" ]; then
echo "== simulación (varias Boox, laptop, nube; fallos de red; recorridos al azar)"
# Los escenarios van en un proceso y las semillas se reparten entre los núcleos (PARTES procesos).
# Variables: SEMILLAS (60), PARTES (núcleos, máx. 4), LIMITE (s por prueba, 30), VERBOSO=1 (nombre de cada prueba), TRAZA=1.
PARTES=${PARTES:-$(n=$(nproc 2>/dev/null || echo 2); [ "$n" -gt 4 ] && n=4; echo "$n")}
salidas=()
luajit simulacion.lua escenarios > "$T/esc.txt" 2>&1 & pids=($!)
for ((p = 0; p < PARTES; p++)); do
  PARTES=$PARTES PARTE=$p luajit simulacion.lua azar "${SEMILLAS:-60}" > "$T/azar$p.txt" 2>&1 & pids+=($!)
done
malo=0
for pid in "${pids[@]}"; do wait "$pid" || malo=1; done
cat "$T/esc.txt" "$T"/azar*.txt | grep -v "^  ok\|^$\|^==" | grep -v "pasan, 0 fallos" || true
echo "escenarios: $(grep -c '^  ok' "$T/esc.txt") ok · semillas al azar: $(cat "$T"/azar*.txt | grep -c '^  ok') ok"
test "$malo" -eq 0
fi
