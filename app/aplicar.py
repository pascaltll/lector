#!/usr/bin/env python3
"""Convierte una copia limpia de KOReader en nuestra app. Uso: aplicar.py KOREADER CANAL NUMERO VERSION

Primero deja como venían los archivos que tocamos, así se puede repetir sin acumular.
Si una versión nueva de KOReader cambia alguna de estas líneas, se detiene y dice cuál.
"""
import pathlib
import shutil
import subprocess
import sys

AQUI = pathlib.Path(__file__).resolve().parent
ko = pathlib.Path(sys.argv[1]).resolve()
canal = sys.argv[2]
numero, version = int(sys.argv[3]), sys.argv[4]
APP_ID = {"prod": "dev.boox.lector", "dev": "dev.boox.lector.dev"}[canal]
NOMBRE = {"prod": "Lector", "dev": "Lector dev"}[canal]

lanzador = ko / "platform/android/luajit-launcher"
res = lanzador / "app/src/main/res"


def limpio(repo, *rutas):
    subprocess.run(["git", "-C", str(repo), "checkout", "-q", "--", *rutas], check=True)


def cambiar(archivo, antes, despues):
    texto = archivo.read_text()
    if texto.count(antes) != 1:
        sys.exit(f"No encaja el cambio en {archivo}:\n{antes}")
    archivo.write_text(texto.replace(antes, despues))


limpio(lanzador, "app/build.gradle", "app/src")
limpio(ko, "frontend/pluginloader.lua", "frontend/device/android/device.lua",
       "resources/koreader.png", "resources/koreader.svg")

# 1. Identidad propia: se instala junto al KOReader oficial, sin pisarlo.
gradle = lanzador / "app/build.gradle"
cambiar(gradle, 'applicationId "org.koreader.launcher"', f'applicationId "{APP_ID}"')
cambiar(gradle, "manifestPlaceholders.APP_NAME = projectName", f'manifestPlaceholders.APP_NAME = "{NOMBRE}"')
# 2. Sin actualizaciones oficiales (instalarían el KOReader original). El instalador
#    de Android se queda: lo usa nuestro actualizador (biblioteca_update.lua).
cambiar(ko / "frontend/device/android/device.lua", "hasOTAUpdates = android.ota.isEnabled,",
        "hasOTAUpdates = function() return false end,")


# 2b. KOReader solo vuelve a extraer sus archivos cuando cambia la versión de KOReader:
#     una actualización nuestra no se notaría. Se extraen cuando cambia la de la app, y
#     solo se da por hecho si la extracción terminó entera.
assets = lanzador / "app/src/main/java/org/koreader/launcher/Assets.kt"
cambiar(assets, "        return if (isNewBundle(activity)) {\n",
        """        val done = File(activity.filesDir, "lector-build")
        val build = BuildConfig.VERSION_CODE.toString()
        return if (!done.exists() || done.readText() != build) {
""")
cambiar(assets, "            val result = bootstrap(activity)\n",
        """            val result = bootstrap(activity)
            if (result) done.writeText(build)
""")
cambiar(assets, "    private fun isNewBundle(context: Context): Boolean {",
        """    @Suppress("unused")
    private fun isNewBundle(context: Context): Boolean {""")

# 3. Logo.
def png(destino, lado, dibujo=None):
    """El logo cuadrado; con `dibujo` < lado, centrado sobre transparente y sin fondo."""
    svg = (AQUI / "logo.svg").read_text()
    if dibujo:
        svg = svg.replace('<rect width="108" height="108" fill="#000"/>', "")
    orden = ["magick", "-background", "none", "-density", str(72 * lado // 108 * 2), "svg:-",
             "-resize", f"{lado}x{lado}", str(destino)]
    subprocess.run(orden, input=svg.encode(), check=True)


for carpeta, lado in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    png(res / f"mipmap-{carpeta}/icon.png", lado)
    png(res / f"mipmap-{carpeta}/icon_foreground.png", lado * 9 // 4, dibujo=True)
png(ko / "resources/koreader.png", 256)
shutil.copy(AQUI / "logo.svg", ko / "resources/koreader.svg")
colores = [f for f in res.glob("values*/*.xml") if 'name="icon_release"' in f.read_text()]
for f in colores:
    lineas = f.read_text().split("\n")
    f.write_text("\n".join('    <color name="icon_release">#000000</color>' if 'name="icon_release"' in l else l
                           for l in lineas))

# 4. Nuestro plugin viaja dentro de la app. Una copia en koreader/plugins (la que
#    pone ./koplugin.sh al desarrollar) tiene prioridad sobre la de dentro.
plugin = ko / "plugins/biblioteca.koplugin"
shutil.rmtree(plugin, ignore_errors=True)
shutil.copytree(AQUI.parent / "koreader-plugin/biblioteca.koplugin", plugin)
fuentes = AQUI.parent / "koreader-plugin/fonts"
for fuente in fuentes.glob("*.ttf"):
    shutil.copy(fuente, ko / "resources/fonts" / fuente.name)
repo = (AQUI / "REPO").read_text().strip() if (AQUI / "REPO").exists() else ""
(plugin / "biblioteca_version.lua").write_text(
    f'return {{ code = {numero}, version = "{version}", channel = "{canal}"'
    + (f', repo = "{repo}"' if repo else "") + ' }\n')
cambiar(ko / "frontend/pluginloader.lua", '''    return discovered
end''', '''    -- Si un plugin está dos veces, vale el último: el de la carpeta de datos.
    local last, unique = {}, {}
    for i, plugin in ipairs(discovered) do last[plugin.name] = i end
    for i, plugin in ipairs(discovered) do
        if last[plugin.name] == i then table.insert(unique, plugin) end
    end
    return unique
end''')

print(f"Listo: {NOMBRE} ({APP_ID})")
