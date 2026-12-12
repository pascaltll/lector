#!/usr/bin/env bash
# Informe de calidad de la versión actual (pruebas + simulación + rendimiento + usabilidad + código [+ dispositivo]).
# Uso: tests/informe.sh [--rapido|--completo] [--dispositivo] [--semillas N] [--no-abrir]    (ver docs/PRUEBAS.md)
exec python3 -I "$(dirname "$(readlink -f "$0")")/informe/informe.py" "$@"
