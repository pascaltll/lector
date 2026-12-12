# Traspaso: Lector (Boox)

Para quien continúe el proyecto, persona o agente. Todo lo de abajo se comprobó en el código y en la Boox real. Para usarla, mira [MANUAL.md](MANUAL.md).

## Qué es y cómo está repartido

Dos proyectos que se desarrollan en paralelo y comparten un contrato de archivos:

| Proyecto | Dónde | Qué es |
|---|---|---|
| **Lector (Boox)** | este repositorio, público: `github.com/pascaltll/lector` | App de la Boox Go Color 7: un KOReader recortado (`core/`) con nuestro plugin **Biblioteca** y un lanzador |
| **Lector (Obsidian)** | `~/Code/obsidian-lector`, privado: `pascaltll/obsidian-lector` | Plugin de Obsidian en la laptop: lector de PDF/EPUB y servidor de sincronización |

Ramas de este repo: `main` es producción (la app **Lector**, `dev.boox.lector`) y `dev` es lo nuevo (**Lector dev**, `dev.boox.lector.dev`). El flujo completo está en [FLUJO.md](FLUJO.md).

## Cómo trabajar

```bash
git checkout dev
tests/correr.sh                 # nombres sin definir, módulos, OPDS y sincronización (sin red)
app/compilar.sh dev             # ~1 min, en un contenedor podman; deja el APK en dist/
./boox.sh                       # conecta por ADB inalámbrico (descubre el puerto solo)
app/instalar.sh dev             # instala por ADB
./koplugin.sh                   # alternativa rápida: copia solo el plugin
```

- Requisitos: `luajit`, `python3`, `podman`, `adb`. La Boox necesita «Depuración inalámbrica» activa; se apaga sola a veces.
- **Abrir la app:** `adb shell am start -n dev.boox.lector.dev/org.koreader.launcher.MainActivity`. No uses `monkey`: activa el giro de pantalla.
- Pantalla: 1264×1680. Pestañas (centros): Inicio (157,1617), Buscar (471,1617), Mis libros (789,1617), Ajustes (1106,1617).
- Errores: `adb logcat | grep -iE "KOReader|lua"`.
- Producción: `app/publicar.sh "qué cambió"` desde `main`, con todo guardado en git y `app/VERSION` subido. **La clave de firma** está en `~/.config/biblioteca/{firma.keystore,firma.clave}`, fuera del repo; nunca la subas y haz copia: sin ella hay que desinstalar para actualizar.

## Reglas del proyecto

- **Nada de `Co-Authored-By` ni de Claude como colaborador en los commits**, en ninguno de los dos repos. Es una regla de la persona dueña del proyecto y prevalece sobre cualquier plantilla.
- No fusionar `dev` en `main` ni publicar versión sin que lo pida.
- Textos de la interfaz y comentarios en español.
- Lua es **LuaJIT 5.1**: no existe el operador `//`.
- Información personal (correo, nombre) no va en peticiones a servicios externos.
- Si arrancas servidores o contenedores de prueba, páralos al terminar.

## El código

Todo el código propio está en `core/plugins/biblioteca.koplugin/` (63 archivos `.lua`: los módulos `biblioteca_*` y `main.lua`). El resto de `core/` es KOReader recortado: quedan solo los plugins `statistics`, `gestures`, `hotkeys`, `keepalive`, `autosuspend`, `autostandby` y `autowarmth`. **No se reciben actualizaciones de KOReader**: si una corrección suya hace falta, se copia a mano. Más detalle en [NOTAS_KOREADER.md](NOTAS_KOREADER.md).

### Piezas clave

| Pieza | Archivos | Idea |
|---|---|---|
| Interfaz | `biblioteca_ui.lua` y un archivo por pantalla (`_home`, `_browse`, `_library`, `_detail`, `_settings`…) | Todo se dibuja con un kit propio (`biblioteca_kit.lua`) y diálogos propios (`biblioteca_dialogs.lua`). Las pantallas **añaden métodos a `UI`** |
| No congelar la pantalla | `biblioteca_jobs.lua` | `Jobs.run(trabajo, al_terminar)` corre en un proceso aparte; los errores se lanzan con `error(msg, 0)` |
| Red | `biblioteca_http.lua` | Basic y Digest por servidor; `Http.get/download/send` |
| Datos de la app | `biblioteca_store.lua` | `store:get/set` (ajustes y catálogo local) |
| Fuentes de búsqueda | `biblioteca_sources.lua` | Gutenberg, Open Library, Internet Archive, GitHub, arXiv |
| OPDS | `biblioteca_opds.lua`, `biblioteca_browse.lua`, `biblioteca_streaming.lua` | Atom y JSON, streaming PSE, progreso hacia Komga. Detalle en [OPDS.md](OPDS.md) |
| Nube | `biblioteca_cloud*.lua`, `biblioteca_autosync.lua`, `biblioteca_catalog.lua`, `biblioteca_removed.lua`, `biblioteca_progress.lua` | Ver abajo y [SYNC.md](SYNC.md) |
| Lectura | `biblioteca_reader*.lua`, `biblioteca_panel.lua`, `biblioteca_selection*.lua`, `biblioteca_options.lua` | Panel de lectura, selección y diccionario, ajustes avanzados |

### Trampas conocidas del código

- **Dos instancias del plugin:** KOReader crea una por el explorador de archivos y otra por el lector. Para estado compartido usa el `state` del módulo (o `self.st`), **no** `self.plugin`.
- **Pantalla e-ink:** hay que refrescar a mano tras ciertos diálogos de Android (`biblioteca_boox.clean`).
- **Salto a una página al abrir:** escribir `last_percent` en el sidecar no funciona en este KOReader; se usa `state.jump` y `GotoPercent`/`GotoPage` en `onReaderReady`.
- **`cancel_callback`** de los diálogos también se dispara al tocar fuera.
- Los módulos se cargan con `require` desde el plugin: pon prefijo `biblioteca_` a los nuevos, porque `package.loaded` es global.

## Sincronización (resumen)

Transporte WebDAV. La laptop (plugin de Obsidian) o cualquier WebDAV. El contrato de archivos dentro de `Biblioteca/` es de **un solo escritor por archivo**:

| Archivo | Quién escribe | Qué tiene |
|---|---|---|
| `biblioteca.json` | la Boox | Catálogo: libros, estudio, posiciones, subrayados, lápidas, cola «Por leer» |
| `quitados.json` | la laptop | Lápidas de lo borrado en Obsidian |
| `laptop.json`, `marcas.json`, `borrados.json`, `porleer.json`, `versiones.json` | la laptop | Posiciones, subrayados, borrados de subrayados, cambios de «Por leer», PDF reconocidos |
| `papelera/` | la Boox | Lo borrado «de todos» (nunca se destruye) |

Reglas que no hay que romper:

1. **Un archivo que falla no detiene la sincronización**, y el catálogo se guarda siempre (`result.failed`).
2. **Lápidas** (`removed["libros/a.epub"] = {at, by}`): «Quitar de este dispositivo» es local; «Borrar de todos» deja lápida y manda el archivo a la papelera. Máximo 5 borrados automáticos por sincronización (`MAX_AUTO`); más se retienen hasta confirmar. Un libro que solo existe en esta Boox no se borra.
3. **Progreso por fecha** (`read_at`): gana lo leído más recientemente; ofrece «Continuar en la página…» si la diferencia es ≥ 3 %.
4. **Concurrencia del catálogo:** lectura con ETag y escritura con `If-Match`; si responde 412 se relee y se fusiona (`Catalog.merge`, hasta 6 intentos). Sin ETag, `PUT` normal. El servidor de Obsidian calcula el ETag solo sobre el catálogo.
5. Fuera de casa no hay sincronización (se descubre la laptop por la red local). Es un pendiente decidido: «dejarlo para después».

## Pruebas

`tests/correr.sh` corre todo lo que no necesita servidores:

| Prueba | Qué comprueba |
|---|---|
| `tests/globales.lua` | Que ningún archivo use un nombre global sin definir |
| `tests/cargar.lua` | Que todos los módulos carguen con KOReader simulado |
| `tests/opds/opds.lua` | Catálogos de ejemplo de Kavita, Komga, Calibre y textos.info (datos en `tests/opds/datos/`, con la clave de Kavita sustituida por una ficticia) |
| `tests/sync/` | Lápidas, progreso, carreras entre dos Boox y fusión, contra un WebDAV de mentira |

`tests/servidores/` (a mano, con servidores reales): `rastreo.lua`, `progreso_komga.lua`, `auth.lua`. Los servidores de prueba (Komga, Kavita, Calibre en contenedores podman) viven fuera del repo, en `~/Code/boox_apps/servidor-pruebas/`, con sus credenciales en un archivo con permisos 600. Las bibliotecas de prueba ocupan unos 5 GB.

## Estado y pendientes

Hecho recientemente: cierre de OPDS (Calibre, Komga, Kavita, streaming, zoom, progreso, portadas), sincronización (lápidas, papelera, progreso por fecha, concurrencia) y una limpieza de código y de `core/`.

Pendiente, de más a menos importante:

1. Fusionar `dev` en `main` y publicar versión (`dev` lleva bastantes cambios de más).
2. Seis pantallas largas que se pueden dividir: `page_detail`, `R.list`, el menú de selección, `R.textSheet`, `Panel.show` y `libActions` (80–120 líneas cada una; cada cambio pide prueba en la Boox).
3. Komga: abrir un cómic en la página que diga el servidor (hoy solo se envía, no se lee).
4. Sincronización fuera de casa (Tailscale).
5. Portadas para la navegación OPDS 2 (JSON).
6. Mejora de OCR de escaneos con modelos actuales (Qwen, DeepSeek u otros), pendiente.
7. Doc histórico: `DOCUMENTACION.md` es del 5 de diciembre y tiene partes obsoletas (p. ej. dice que la nube no sincroniza borrados). Lo vigente está en `docs/`.

## Mapa de documentos

| Documento | Para qué |
|---|---|
| [MANUAL.md](MANUAL.md) | Uso de la app |
| [FLUJO.md](FLUJO.md) | Ramas, publicar, órdenes |
| [PRUEBAS.md](PRUEBAS.md) | Todas las pruebas, métricas por versión e informe (`tests/informe.sh`) |
| [SYNC.md](SYNC.md) | Diseño de la sincronización (las secciones «Estado» y «cerrado» son lo vigente) |
| [OPDS.md](OPDS.md) | Catálogos y cómics |
| [NOTAS_KOREADER.md](NOTAS_KOREADER.md) | Cómo funciona KOReader por dentro y cómo hacer plugins |
| `../DOCUMENTACION.md` | Historia del diseño; consultar con cuidado |

## Rarezas de la Boox (Onyx)

- Onyx **congela** las apps instaladas por ADB (`enabled=3`, «Activity does not exist»): `adb shell pm enable dev.boox.lector.dev` (la de producción es `dev.boox.lector`).
- La rotación automática reinicia la app.
- En las capturas los grises salen verdosos; en la pantalla real son grises.
- Si `./boox.sh` no encuentra el puerto, vuelve a activar la depuración inalámbrica en la Boox.
