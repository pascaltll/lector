#!/usr/bin/env python3
"""Mide los refrescos de la pantalla de la Boox al cambiar de pestaña en Biblioteca.

Uso: abre Biblioteca en vertical y ejecuta  ./medir.py [rondas]

Para cada toque lee el registro del controlador de pantalla (update_to_display):
  primero  ms hasta el primer refresco (incluye lo que tarda adb en inyectar el toque)
  último   ms hasta el último refresco
  n        cuántas veces se refrescó la pantalla
  limpios  cuántos fueron completos (con destello)
"""
import datetime
import pathlib
import re
import statistics
import subprocess
import sys
import time

AQUI = pathlib.Path(__file__).resolve().parent
SERIAL = "192.168.100.45:" + (AQUI / ".boox_port").read_text().strip()
TOQUES = [("Por leer", 630), ("Notas", 884), ("Ajustes", 1137), ("Inicio", 125)]
Y = 1617
LINEA = re.compile(r"^(\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}).*update_to_display.*waveform_mode = (\d+), update_mode = (\d+)")


def shell(orden):
    return subprocess.run(["adb", "-s", SERIAL, "shell", orden], capture_output=True, text=True, check=True).stdout


def hora(texto):
    return datetime.datetime.strptime("2000-" + texto, "%Y-%m-%d %H:%M:%S.%f")


def medir(x):
    inicio = shell('date "+%m-%d %H:%M:%S.%N"').strip()[:18]
    shell(f"input tap {x} {Y}")
    time.sleep(3)
    registro = shell(f'logcat -d -T "{inicio}" | grep update_to_display || true')
    vistos = [(hora(m[1]) - hora(inicio), m[3] == "1") for m in map(LINEA.match, registro.splitlines()) if m]
    if not vistos:
        return None
    ms = [d.total_seconds() * 1000 for d, _ in vistos]
    return min(ms), max(ms), len(vistos), sum(limpio for _, limpio in vistos)


def main():
    rondas = int(sys.argv[1]) if len(sys.argv) > 1 else 3
    datos = {nombre: [] for nombre, _ in TOQUES}
    for _ in range(rondas):
        for nombre, x in TOQUES:
            r = medir(x)
            if r:
                datos[nombre].append(r)
    print(f"{'pantalla':10} {'primero':>8} {'último':>8} {'n':>4} {'limpios':>8}")
    for nombre, filas in datos.items():
        if not filas:
            print(f"{nombre:10} sin refrescos")
            continue
        primero, ultimo, n, limpios = (statistics.median(c) for c in zip(*filas))
        print(f"{nombre:10} {primero:6.0f}ms {ultimo:6.0f}ms {n:4.1f} {limpios:8.1f}")


if __name__ == "__main__":
    main()
