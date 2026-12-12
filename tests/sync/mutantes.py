#!/usr/bin/env python3
"""Pruebas de las pruebas: rompe a propósito una pieza del plugin (un «mutante») y comprueba que la simulación
lo detecta. Un mutante que SOBREVIVE es un hueco: falta una prueba. Cada mutante restaura el archivo con git.

    python3 -I mutantes.py [filtro]        (requiere el árbol del plugin sin cambios sin guardar)
"""
import pathlib, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
P = ROOT / "core/plugins/biblioteca.koplugin"
HERE = pathlib.Path(__file__).resolve().parent
M = [
    ("catálogo: cualquier código se toma por «no existe»", "biblioteca_catalog.lua", "if code == 404 then return { data = {}, found = false", "if code ~= 200 then return { data = {}, found = false"),
    ("JSON de la laptop: cualquier fallo se toma por vacío", "biblioteca_cloud.lua", "    if code == 404 then return {} end", "    if code ~= 200 then return {} end"),
    ("se bajan las copias de conflicto", "biblioteca_cloud.lua", " and not Cloud.isConflictCopy(name)", ""),
    ("sin tope de borrados automáticos", "biblioteca_removed.lua", "Removed.MAX_AUTO = 5", "Removed.MAX_AUTO = 5000"),
    ("no se comprueba el tamaño de lo descargado", "biblioteca_cloud_dav.lua", 'if size and size > 0 and lfs.attributes(part, "size") ~= size then', "if false then"),
    ("una descarga fallida deja el .part", "biblioteca_cloud_dav.lua", '    if not ok(code) then\n        os.remove(part)', "    if not ok(code) then"),
    ("no se corrige el desfase de reloj en el progreso", "biblioteca_progress.lua", "if at > 0 then at = at + (skew or 0) end", ""),
    ("el catálogo se escribe sin If-Match", "biblioteca_catalog.lua", 'if tag then headers["If-Match"] = tag end', ""),
    ("altas.json revive cualquier lápida", "biblioteca_removed.lua", "and type(back) == \"table\" and tonumber(back.tomb_at) == tonumber(t.at) then", "and type(back) == \"table\" then"),
    ("un error en una sección tumba las dos", "biblioteca_autosync.lua", "pcall(Cloud.sync, ", "(function(...) return true, Cloud.sync(...) end)("),
    ("«Por leer» ya no se fusiona por clave", "biblioteca_catalog.lua", 'if k == "queue" then', "if false then"),
    ("una Boox borra los subrayados de otra", "biblioteca_annotations.lua", "if type(e) == \"table\" and e.by and e.by ~= by then", "if false then"),
    ("el listado de la nube no se valida", "biblioteca_cloud_dav.lua", 'not res:find("multistatus", 1, true)', "false"),
    ("restaurar cancela una lápida posterior", "biblioteca_removed.lua", 'and op.seen and tonumber(catalog.removed[op.key].at) ~= tonumber(op.seen) then', "and false then"),
    ("MAX_TRIES = 1 (no reintenta el 412)", "biblioteca_catalog.lua", "local MAX_TRIES = 6", "local MAX_TRIES = 1"),
]
only = sys.argv[1] if len(sys.argv) > 1 else ""
alive = []
for name, file, old, new in M:
    if only and only not in name:
        continue
    path = P / file
    src = path.read_text()
    if old not in src:
        print("?? no encuentro el texto (cambió el plugin): %s" % name); alive.append(name + " (texto no encontrado)"); continue
    path.write_text(src.replace(old, new, 1))
    try:
        r = subprocess.run(["luajit", "simulacion.lua", "todo", "30"], cwd=HERE, capture_output=True, text=True, timeout=600)
        out = r.stdout + r.stderr
        killed = r.returncode != 0
        first = next((l.strip() for l in out.splitlines() if "FALLA" in l), "")
        print(("  detectado  " if killed else "  SOBREVIVE  ") + name + (("   ← " + first[:90]) if first else ""))
        if not killed:
            alive.append(name)
    finally:
        subprocess.run(["git", "checkout", "--", str(path)], cwd=ROOT)
print("\n%d de %d detectados" % (len([1 for m in M if not only or only in m[0]]) - len(alive), len([1 for m in M if not only or only in m[0]])))
if alive:
    print("SOBREVIVEN:", *alive, sep="\n  - ")
    sys.exit(1)
