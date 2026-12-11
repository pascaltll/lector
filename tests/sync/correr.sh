#!/usr/bin/env bash
# Pruebas de sincronización (lápidas y progreso): dos Boox y la laptop sobre un WebDAV de mentira. Necesita luajit y python3.
set -e
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'kill $P 2>/dev/null; rm -rf "$T"' EXIT
mkdir "$T/srv" "$T/local"
python3 -I servidor.py 8093 "$T/srv" >/dev/null 2>&1 & P=$!
sleep 1
for prueba in lapidas progreso; do
  rm -rf "$T/srv"/* "$T/local"/*
  echo "== $prueba"
  luajit arnes.lua 8093 "$T/local" $prueba "$T/srv" 2>&1 | grep -v "^sh:"
done
