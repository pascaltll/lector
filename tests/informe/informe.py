#!/usr/bin/env python3
"""Informe de calidad de una versión: corre todas las pruebas y mide, guarda el resultado en tests/historial/ y
genera un panel HTML con las métricas y su evolución entre versiones.

    tests/informe.sh [--rapido|--completo] [--dispositivo] [--semillas N] [--no-abrir]

Ver docs/PRUEBAS.md.
"""
import argparse, json, os, pathlib, re, statistics, subprocess, sys, tempfile, time, shutil, datetime

ROOT = pathlib.Path(__file__).resolve().parents[2]
HIST = ROOT / "tests/historial"
PLUGIN = ROOT / "core/plugins/biblioteca.koplugin"


def run(cmd, env=None, cwd=ROOT, timeout=1800):
    t = time.time()
    e = dict(os.environ, BOOX_RAIZ=str(ROOT), **(env or {}))
    try:
        r = subprocess.run(cmd, cwd=cwd, env=e, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout or "") + (r.stderr or ""), time.time() - t
    except subprocess.TimeoutExpired as ex:
        return 124, "TIEMPO AGOTADO", time.time() - t


def git(*a):
    r = subprocess.run(["git", *a], cwd=ROOT, capture_output=True, text=True)
    return r.stdout.strip()


# ------------------------------------------------------------------ pruebas
def count(out, ok_re, bad_re):
    ok = len(re.findall(ok_re, out, re.M))
    bad = len(re.findall(bad_re, out, re.M))
    return ok, bad


def suite_simple(name, label, cmd, ok_re, bad_re, what):
    code, out, secs = run(cmd)
    ok, bad = count(out, ok_re, bad_re)
    return dict(id=name, label=label, what=what, passed=(code == 0 and bad == 0), ok=ok, bad=bad, seconds=round(secs, 1), tail=out.strip().splitlines()[-6:])


def suites(args):
    out = []
    out.append(suite_simple("globales", "Nombres sin definir", ["luajit", "tests/globales.lua"], r"todos los nombres", r"indefinid|sin definir:",
                            "Lua no avisa de una variable mal escrita hasta que se ejecuta esa línea; esto las busca en los 63 archivos."))
    with tempfile.TemporaryDirectory() as d:
        out.append(suite_simple("cargar", "Módulos cargan", ["luajit", "tests/cargar.lua", d + "/x.txt"], r"fallan: 0", r"fallan: [1-9]",
                                "Cada módulo del plugin se carga con dependencias de mentira: detecta errores de sintaxis y requires rotos."))
    out.append(suite_simple("opds", "OPDS (catálogos)", ["luajit", "tests/opds/opds.lua"], r"^OK:", r"^(FALLA|FAIL|ERROR)",
                            "Lectura de catálogos OPDS (Komga, Kavita, Calibre): carpetas, portadas, progreso."))
    code, text, secs = run(["tests/sync/correr.sh"], env={"SIN_SIMULACION": "1"})
    sections = re.split(r"^== ", text, flags=re.M)[1:]
    for sec in sections:
        title, _, body = sec.partition("\n")
        ok = len(re.findall(r"^\s*ok:", body, re.M))
        bad = len(re.findall(r"FALLA:|error:", body, re.M))
        pure = re.search(r"(\d+) comprobaciones, (\d+) fallos", body)  # pruebas puras: «N comprobaciones, M fallos»
        if pure and not ok:
            ok, bad = int(pure.group(1)) - int(pure.group(2)), int(pure.group(2))
        out.append(dict(id="sync_" + re.sub(r"\W+", "_", title.strip().lower()), label="Sincronización · " + title.strip(),
                        what="Dos Boox y la laptop sobre un servidor WebDAV de verdad (python): " + title.strip(), passed=bad == 0 and code == 0,
                        ok=ok, bad=bad, seconds=round(secs / max(1, len(sections)), 1), tail=[]))
    return out


def simulation(seeds, json_path):
    code, text, secs = run(["luajit", "simulacion.lua", "todo", str(seeds)], env={"PANEL_JSON": str(json_path)}, cwd=ROOT / "tests/sync")
    results = json.loads(pathlib.Path(json_path).read_text()) if pathlib.Path(json_path).exists() else []
    esc = [r for r in results if not r["name"].startswith("semilla")]
    azar = [r for r in results if r["name"].startswith("semilla")]
    req = sum(r.get("requests") or 0 for r in results)
    return dict(passed=code == 0, scenarios=len(esc), scenarios_ok=sum(r["ok"] for r in esc), seeds=len(azar), seeds_ok=sum(r["ok"] for r in azar),
                requests=req, seconds=round(secs, 1)), results


def contract():
    """Boox simulada contra el servidor REAL de Obsidian (necesita node y el repo del plugin; si no, se omite)."""
    code, text, secs = run(["tests/sync/contrato.sh"], timeout=1800)
    if "contrato omitido" in text:
        return None
    nums = re.findall(r"(\d+) de (\d+) pasan, (\d+) fallos", text)
    ok = sum(int(a) for a, b, c in nums); total = sum(int(b) for a, b, c in nums)
    return dict(id="contrato", label="Contrato con el servidor de Obsidian", what="La Boox simulada habla por HTTP con el servidor REAL del plugin de Obsidian (node): escenarios y recorridos al azar.",
                passed=(ok == total and total > 0), ok=ok, bad=total - ok, seconds=round(secs, 1), tail=text.strip().splitlines()[-4:])


def mutants():
    code, text, secs = run(["python3", "-I", "tests/sync/mutantes.py"], timeout=3600)
    m = re.search(r"(\d+) de (\d+) detectados", text)
    survivors = re.findall(r"^  - (.+)$", text.split("SOBREVIVEN:")[-1], re.M) if "SOBREVIVEN" in text else []
    return dict(killed=int(m.group(1)) if m else 0, total=int(m.group(2)) if m else 0, survivors=survivors, seconds=round(secs, 1))


# ------------------------------------------------------------------ métricas
def lua_json(cmd, cwd=ROOT):
    code, text, _ = run(cmd, cwd=cwd)
    for line in reversed(text.strip().splitlines()):
        try:
            return json.loads(line)
        except ValueError:
            continue
    return None


def code_stats():
    files = sorted(PLUGIN.glob("*.lua"))
    lines = {f.name: sum(1 for _ in f.open(encoding="utf-8", errors="ignore")) for f in files}
    tests = sorted(list((ROOT / "tests").rglob("*.lua")) + list((ROOT / "tests").rglob("*.py")) + list((ROOT / "tests").rglob("*.sh")))
    tlines = sum(sum(1 for _ in f.open(encoding="utf-8", errors="ignore")) for f in tests if "historial" not in f.parts)
    docs = sorted((ROOT / "docs").glob("*.md"))
    big = sorted(lines.items(), key=lambda kv: -kv[1])[:5]
    total = sum(lines.values())
    M = []
    def put(id, value, unit, label, lower=True): M.append(dict(id=id, value=value, unit=unit, label=label, lower=lower))
    put("plugin_archivos", len(files), "archivos", "Archivos del plugin Biblioteca", False)
    put("plugin_lineas", total, "líneas", "Líneas de Lua del plugin")
    put("plugin_mayor", big[0][1], "líneas", "Archivo más grande del plugin (%s)" % big[0][0])
    put("plugin_medio", round(total / max(1, len(files))), "líneas", "Tamaño medio de archivo")
    put("tests_lineas", tlines, "líneas", "Líneas de pruebas y herramientas de prueba", False)
    put("tests_proporcion", round(tlines / max(1, total), 2), "pruebas/código", "Líneas de prueba por línea de plugin", False)
    put("docs_archivos", len(docs), "archivos", "Documentos en docs/", False)
    apks = sorted((ROOT / "dist").glob("lector-*.apk"), key=lambda p: p.stat().st_mtime) if (ROOT / "dist").exists() else []
    if apks:
        put("apk_mb", round(apks[-1].stat().st_size / 1048576, 1), "MB", "Tamaño del último APK compilado (%s)" % apks[-1].name)
    return M, big


def device_metrics(args):
    serial = os.environ.get("ANDROID_SERIAL")
    if not serial:
        _, text, _ = run(["adb", "devices"])
        found = [l.split("\t")[0] for l in text.splitlines()[1:] if l.endswith("\tdevice")]
        serial = found[0] if found else None
    if not serial:
        return None, "No hay dispositivo adb conectado."
    _, listed, _ = run(["adb", "devices"])
    if (serial + "\tdevice") not in listed:
        return None, "El dispositivo %s no responde por adb (¿pantalla apagada o depuración inalámbrica caída?)." % serial
    adb = ["adb", "-s", serial]
    pkg = args.paquete
    model = run(adb + ["shell", "getprop", "ro.product.model"])[1].strip()
    run(adb + ["shell", "pm", "enable", pkg])
    times = []
    for _ in range(3):
        run(adb + ["shell", "am", "force-stop", pkg]); time.sleep(2)
        _, text, _ = run(adb + ["shell", "am", "start", "-W", "-n", pkg + "/org.koreader.launcher.MainActivity"])
        m = re.search(r"TotalTime:\s*(\d+)", text)
        if m: times.append(int(m.group(1)))
        time.sleep(8)
    _, mem, _ = run(adb + ["shell", "dumpsys", "meminfo", pkg])
    pss = re.search(r"TOTAL PSS:\s*(\d+)", mem) or re.search(r"^\s*TOTAL\s+(\d+)", mem, re.M)
    M = []
    def put(id, value, unit, label, lower=True): M.append(dict(id=id, value=value, unit=unit, label=label, lower=lower))
    if times: put("arranque_ms", int(statistics.median(times)), "ms", "Arranque en frío de la app (mediana de %d, %s)" % (len(times), model))
    if pss: put("memoria_mb", round(int(pss.group(1)) / 1024), "MB", "Memoria (PSS) con la app recién abierta")
    if not M:
        return None, "No se pudo medir en %s (¿está instalada la app %s?)." % (model or serial, pkg)
    return M, model


# ------------------------------------------------------------------ informe
def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--rapido", action="store_true", help="por defecto: todo menos mutantes, 60 semillas")
    g.add_argument("--completo", action="store_true", help="300 semillas + pruebas de mutantes (~10 min)")
    ap.add_argument("--dispositivo", action="store_true", help="también mide en la Boox conectada por adb")
    ap.add_argument("--paquete", default="dev.boox.lector.dev")
    ap.add_argument("--semillas", type=int)
    ap.add_argument("--no-abrir", action="store_true")
    args = ap.parse_args()
    seeds = args.semillas or (300 if args.completo else 60)

    version = (ROOT / "app/VERSION").read_text().strip()
    commit = git("rev-parse", "--short", "HEAD")
    dirty = bool(git("status", "--porcelain", "--", "core", "tests/sync", "tests/opds"))
    meta = dict(version=version, commit=commit, branch=git("branch", "--show-current"), dirty=dirty,
                date=datetime.datetime.now().isoformat(timespec="seconds"), mode="completo" if args.completo else "rápido", seeds=seeds)
    print("Versión %s (%s)%s" % (version, commit, " con cambios sin guardar" if dirty else ""))

    print("· pruebas…"); su = suites(args)
    print("· simulación (%d semillas)…" % seeds)
    with tempfile.TemporaryDirectory() as d:
        sim, results = simulation(seeds, pathlib.Path(d) / "sim.json")
    muts = None
    if args.completo:
        print("· contrato con el servidor de Obsidian (unos 4 minutos)…")
        c = contract()
        if c: su.append(c)
        else: print("  omitido: falta node o el plugin de Obsidian")
        print("· mutantes (unos 8 minutos)…"); muts = mutants()
    print("· rendimiento…")
    perf = lua_json(["luajit", "rendimiento.lua"], cwd=ROOT / "tests/sync") or []
    print("· usabilidad…")
    usa = lua_json(["luajit", "tests/usabilidad.lua"]) or dict(metrics=[], findings=[])
    stats, big = code_stats()
    dev, model = (None, None)
    if args.dispositivo:
        print("· dispositivo…"); dev, model = device_metrics(args)
        if dev is None: print("  ", model)

    metrics = {"rendimiento": perf, "usabilidad": usa["metrics"], "codigo": stats, "dispositivo": dev or []}
    tests_ok = sum(s["ok"] for s in su) + sim["scenarios_ok"] + sim["seeds_ok"]
    tests_bad = sum(s["bad"] for s in su) + (sim["scenarios"] - sim["scenarios_ok"]) + (sim["seeds"] - sim["seeds_ok"])
    summary = dict(passed=all(s["passed"] for s in su) and sim["passed"] and (muts is None or not muts["survivors"]),
                   checks=tests_ok + tests_bad, checks_ok=tests_ok, suites=len(su) + 1)
    run_data = dict(meta=meta, summary=summary, suites=su, simulation=sim, mutants=muts, metrics=metrics, findings=usa["findings"],
                    biggest=big, device=model)
    HIST.mkdir(exist_ok=True)
    name = "%s-%s%s.json" % (version, commit, "-sucio" if dirty else "")
    (HIST / name).write_text(json.dumps(run_data, ensure_ascii=False, indent=1))
    history = []
    for f in sorted(HIST.glob("*.json")):
        try: history.append(json.loads(f.read_text()))
        except ValueError: pass
    history.sort(key=lambda r: r["meta"]["date"])
    render(run_data, results, history, HIST / "informe.html")
    print("\n%s  %d comprobaciones, %d fallan · guardado en tests/historial/%s" % ("TODO BIEN" if summary["passed"] else "HAY FALLOS", summary["checks"], tests_bad, name))
    print("Panel:", HIST / "informe.html")
    if not args.no_abrir and shutil.which("xdg-open"):
        subprocess.Popen(["xdg-open", str(HIST / "informe.html")], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return 0 if summary["passed"] else 1


def render(run_data, sim_results, history, out):
    from importlib.machinery import SourceFileLoader
    tpl = (pathlib.Path(__file__).with_name("plantilla.html")).read_text()
    payload = json.dumps(dict(current=run_data, sim=sim_results, history=history), ensure_ascii=False).replace("</", "<\\/")
    out.write_text(tpl.replace("/*DATOS*/", "const DATA=" + payload + ";"))


if __name__ == "__main__":
    sys.exit(main())
