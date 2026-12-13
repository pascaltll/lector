#!/usr/bin/env bash
# Todas las pruebas que no necesitan red ni servidores. Necesita luajit y python3.
# Uso: tests/correr.sh
set -u
cd "$(dirname "$(readlink -f "$0")")/.."
export BOOX_RAIZ="$PWD"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fallos=0
paso() { local nombre="$1"; shift; if "$@" >"$T/salida" 2>&1; then echo "ok    $nombre"; else echo "FALLA $nombre"; sed 's/^/        /' "$T/salida" | tail -15; fallos=$((fallos + 1)); fi; }

paso "nombres sin definir"   luajit tests/globales.lua
paso "módulos cargan"        luajit tests/cargar.lua "$T/exports.txt"
paso "OPDS (catálogos)"      luajit tests/opds/opds.lua
paso "refresco (modo rápido)" luajit tests/refresco/modos.lua
paso "teclados (idiomas)"     luajit tests/teclado.lua
paso "subrayado (estilos)"    luajit tests/subrayado.lua
paso "encuadre (por libro)"   luajit tests/encuadre.lua
sincro() { local o; o=$(tests/sync/correr.sh 2>&1); echo "$o"; ! grep -qE "[1-9][0-9]* fallos|FALLA|stack traceback" <<<"$o" && grep -q "0 fallos" <<<"$o"; }
paso "sincronización"        sincro
echo; [ "$fallos" -eq 0 ] && echo "todo bien" || { echo "$fallos prueba(s) fallan"; exit 1; }
