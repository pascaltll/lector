# Boox · Biblioteca — documentación del proyecto

Todo lo construido para la **Boox Go Color 7**: cómo funciona, cómo está hecho y
cómo modificarlo. Última actualización: 5 de diciembre de 2026 (KOReader con el estilo de Biblioteca).

---

## 1. Qué hay

| Pieza | Qué es | Estado |
|---|---|---|
| **Plugin de KOReader** `core/plugins/biblioteca.koplugin/` | Busca y descarga libros legales y documentos de estudio, los ordena en dos espacios (Lectura / Estudio) y los sincroniza con la nube. **Es la pieza principal.** | Funciona, probado en la Boox |
| **App Android** `biblioteca/` | Primera versión en Kotlin + Jetpack Compose con las mismas ideas. | Abandonada y desinstalada de la Boox (el código queda como referencia) |
| **Scripts** `boox.sh`, `koplugin.sh`, `dev.sh`, `shot.sh` | Conexión ADB, despliegue y capturas. | Funcionan |
| **Notas de KOReader** `docs/NOTAS_KOREADER.md` | Cómo funciona KOReader por dentro (plugins, widgets, red, configuración). | Referencia |
| **Maqueta del rediseño** | https://claude.ai/artifact/MNaU6KpmuxLPNCbSyzpVaw | El plugin la implementa |

### Los dos espacios: Lectura y Estudio

Para que las novelas no se mezclen con papers, apuntes y slides, el plugin tiene dos
espacios. Se cambia con el botón de la cabecera (**Estudio →** / **← Lectura**).

| | Lectura | Estudio |
|---|---|---|
| Cabecera | Negra, «BIBLIOTECA · LECTURA» | Azul, «BIBLIOTECA · ESTUDIO» |
| Carpeta | `Download/Libros` | `Download/Estudio/<Materia>/` |
| Fuentes | Gutenberg, Open Library, Internet Archive, GitHub | arXiv, Open Library, Internet Archive, GitHub |
| Inicio | Último subrayado y el libro al pie; Descubrir solo si se activa en Ajustes | Seguir estudiando (con su materia), **Materias**, Recientes, Descubrir (áreas) |
| Biblioteca | «Mis libros», filtros por estado | «Mis estudios», filtros por **materia** |
| Idioma de búsqueda | Propio (por defecto Español) | Propio (por defecto Todos: los papers suelen estar en inglés) |
| Búsqueda | La última búsqueda de cada espacio se guarda aparte | |
| Nube | `Biblioteca/libros/` | `Biblioteca/estudio/<Materia>/` |

**Modos de lectura de Estudio** (`biblioteca_reading.lua`). Ajustes → «Cómo abrir papers y
slides» elige el modo por defecto; en Mis estudios → tocar un PDF → «Modo de lectura…» lo
cambia para ese documento.

| Modo | Qué hace | Claves que escribe en el `.sdr` del documento |
|---|---|---|
| Ajustar al ancho (por defecto) | Recorta márgenes y ocupa todo el ancho | `zoom_mode=contentwidth`, `kopt_trim_page=1` |
| Columna a columna | Papers a dos columnas: baja por una y luego por la otra | `zoom_mode=columns`, `kopt_zoom_factor=1.6`, `kopt_zoom_direction=6` |
| Texto adaptado | Reflujo: letra más grande; fórmulas/figuras pueden descolocarse | `kopt_text_wrap=1` |
| Página original | Sin cambios | `zoom_mode=page`, `kopt_trim_page=3` |

Los tres primeros también suben el contraste (`kopt_contrast=1.5`) para el texto fino de LaTeX.
Se aplica solo la **primera vez** que se abre cada PDF/DjVu desde Biblioteca (si ya tiene `.sdr`,
se respetan sus ajustes). Si la primera página es horizontal (slides), `onReaderReady` cambia
a página completa y quita el reflujo (`biblioteca_view = "diapositivas"`). Los ajustes globales
de KOReader no se tocan: las novelas siguen igual.

**Rediseño «Dos mundos»** (maqueta: https://claude.ai/artifact/MNaU6KpmuxLPNCbSyzpVaw, fila 5–9).
Cada espacio tiene su tema (`MODES[mode].paper/accent/tabs` en `biblioteca_kit.lua`; `UI:render`
fija `PAPER` y `ACCENT`):

- **Lectura = librería**: fondo papel cálido, «Seguir leyendo» con portada grande, «Tu estantería»
  (el último subrayado y el libro al pie, o el libro en grande si no hay; «Descubrir» se activa en Ajustes).
  Cabecera «Lector» con raya doble, barra de abajo con iconos (`icons/`), Buscar en lista de texto y
  Mis libros (Lectura) agrupado en Leyendo · Por empezar · Terminados: tocar abre, mantener da opciones. Barra: Inicio · Buscar · Mis libros · Ajustes.
- **Estudio = escritorio**: fondo blanco, acento azul. Inicio con buscador (idioma a la derecha),
  «Seguir estudiando», **materias en lista** (el círculo marca dónde se descarga; la fila abre la
  materia) y los primeros de Por leer. Barra: Inicio · Buscar · **Por leer** · **Notas** · Ajustes.
- **Materia** (`page_subject`): pestañas Documentos / Por leer / Notas; cada documento muestra año,
  categoría de arXiv y su modo de lectura.
- **Por leer** (`page_queue`, `Store:queue*`): papers guardados con «+ Por leer» en la ficha o
  manteniendo pulsado un resultado. Se guardan sin descargar (clave `queue` en los ajustes, con el
  libro tal cual vino de la búsqueda), con materia y prioridad (Primero / Cuando pueda, flechas ▲▼
  para ordenar). «Descargar» baja directo a su materia si ya se conocen los archivos (arXiv).
- **Notas** (`page_notes`, `Store:marks`): lee los subrayados y notas de KOReader
  (`annotations` del `.sdr` de cada documento), agrupados por documento y filtrables por materia.
  Tocar uno abre el documento en esa página (`state.goto_page` → `onReaderReady`).
  «Exportar a Markdown» escribe `Notas - <materia>.md` en la carpeta de la materia.
- Los dos espacios tienen «Orden» en sus listas (recientes, título, autor, leyendo primero).

**Materias** = subcarpetas de `Download/Estudio`. La materia marcada en Inicio es
donde caen las descargas («Descargar en «Materia» y abrir»; se puede cambiar en la
ficha). En Mis estudios, tocar un documento → *Mover a otra materia…* (mueve el
archivo y sus notas `.sdr`). Puedes copiar tus propios PDF/slides a esas carpetas
(por USB, la nube o KOReader) y aparecen solos.

«Seguir leyendo» solo mira lo abierto fuera de `Download/Estudio`; «Seguir
estudiando», solo lo de dentro.


### KOReader con el estilo de Biblioteca (2026-12-05)

Biblioteca es la única "cara" de KOReader; lo de KOReader queda escondido o con nuestro estilo:

- **Pantalla de inicio**: el explorador de KOReader no se ve nunca. Al arrancar, al cerrar
  cualquier libro y al volver desde el icono aparece Biblioteca (`main.lua`, `init` del
  FileManager → `showFromLauncher`). Atrás en Inicio y la **×** llaman a `Biblioteca:leave()`:
  abren `biblioteca://salir` (la app «Biblioteca» va a la pantalla de inicio de la Boox y
  KOReader queda detrás, así vuelve al instante); si la app no responde, se cierra KOReader.
- **Explorador de archivos**: Ajustes → KOREADER → «Explorador de archivos» (`state.explorer`).
  Se vuelve con el icono, o con «Biblioteca» en el menú de la lupa del explorador.
- **Panel de lectura** también al tocar **arriba**, en el **centro** de la página (como en el lector
  de Boox) o deslizar hacia abajo (en vez del menú de KOReader; la esquina de arriba a la derecha
  sigue poniendo marcadores). Los enlaces y subrayados tienen prioridad sobre estas zonas (en
  `registerPanel` se añade a `touch_zone_dg` que `tap_link` y `readerhighlight_tap` van antes).
- **Rebote del dedo**: en e-ink un toque llega a veces dos veces; el segundo caía en el panel recién
  abierto (en «Biblioteca», abajo a la derecha, y cerraba el libro). `Dialogs.settling()`: los
  diálogos ignoran toques durante 0,45 s tras abrirse (también los `Tap` de `biblioteca_ui`).
- **Todos los accesos a los menús de KOReader abren el panel**: además de nuestras zonas, en la
  instancia del libro se cambian `ui.config.onTapShowConfigMenu` / `onSwipeShowConfigMenu` y
  `ui.menu.onTapShowMenu` / `onSwipeShowMenu`. Antes sus zonas «extendidas» (centro de abajo hasta
  el 80 % de la altura, centro de arriba hasta el 20 %) seguían abriendo sus menús viejos. Los
  eventos `ShowMenu` / `ShowConfigMenu` (Más opciones) no se tocan. `Panel.current` evita abrir dos.
- **Horizontal**: `UI.prepare` (paneles y hojas del lector) usa `min(W, H) / 632` (tope `H / 640` en
  horizontal), la misma escala que en vertical; antes en horizontal todo salía un 25 % más pequeño.
- **Giro de pantalla**: cada libro guarda su giro (`copt_rotation_mode` en su `.sdr`; el general en
  `settings.reader.lua`). Al pasar de un libro en vertical a Biblioteca en horizontal (o al revés)
  la ventana se quedaba en blanco con las medidas viejas: `UI:relayout()` responde a
  `SetDimensions`/`ScreenResize`/`SetRotationMode` y `UI:render()` recalcula si el tamaño o la
  escala cambiaron.
- **Refresco e-ink según la situación** (`biblioteca_eink.lua`): cada toque se marca al instante
  (inversión "fast" de la zona tocada, como los botones de KOReader; no en zonas > 30 % de la
  pantalla ni con `flash_ui` apagado). Cambios pequeños → "ui"; pasar página → "ui" salvo con
  portadas en «Más limpia»; cambiar de pantalla → "flashui" con portadas (resultados, ficha,
  inicio/biblioteca en Lectura) o al acumular restos; cerrar una hoja de más del 35 % de alto →
  "flashui" en esa zona. Se cuentan los cambios sin destello y se limpia cada 1/5/10 según el nivel
  (Ajustes → «Pantalla en Biblioteca», clave `eink_level`: `limpia`, `equilibrada`, `rapida`).
  «Limpiar pantalla» = refresco "full".
- **Medido en la Go Color 7 (dic 2026)**: construir una pantalla de Biblioteca cuesta 16–52 ms y
  pintarla 17–37 ms. El tiempo que se nota es el de la tinta, no el del código.
- **KOReader no reconoce la tinta de la Go Color 7**: `android.isEink()` = false, plataforma
  "none", `isEinkFull()` = false (ver `ffi/framebuffer_android.lua` dentro del APK). Así que
  los modos "ui"/"flashui"/"fast"/"full" **no llegan al panel**: cada refresco solo vuelca la
  ventana entera a Android y el motor de Boox decide la onda según el modo de la app (Regal, HD,
  Velocidad…, en el Centro E-Ink).
- **Solución: `biblioteca_boox.lua`.** Boox añade a Android `android.onyx.ViewUpdateHelper`
  (habla con SurfaceFlinger). Sus métodos están marcados como ocultos para las apps, pero se
  llaman por JNI desde Lua (`android.jni`) y ART los permite porque el hilo de KOReader es nativo
  y no hay código Java que identificar. Se usan `applyGCOnce()` (el próximo volcado será
  completo, GC) y `repaintEverything()`, como hace el propio sistema. `Boox.install()` intercepta
  `refreshFullImp`, `refreshFlashUIImp` y `refreshFlashPartialImp` de la pantalla de KOReader y,
  si la zona es ≥ 35 % de la pantalla (o es "full"), pide GC antes de volcar. Con eso funcionan
  «Limpiar pantalla», los niveles de «Pantalla en Biblioteca» y la limpieza cada N páginas al
  leer. Si algo falla (otro modelo), se desactiva solo y lo deja en el registro.
- **Cómo ver lo que hace el panel**: `adb logcat | grep update_to_display` (controlador SDM de
  Boox). Cada línea es un refresco real: `waveform_mode = 5, update_mode = 0` es el parcial
  normal; `waveform_mode = 2, update_mode = 1` es el completo (limpia). KOReader vuelca siempre
  la ventana entera (`Rect[0 0 1264 1680]`). Medido: un toque tarda ~280–300 ms en verse.
- Otros métodos de `ViewUpdateHelper` aún por probar: `refreshScreen(x, y, w, h, modo)` (refresco
  de una zona), `applyTransientUpdate`, `applyAppScopeUpdate(paquete, …)` (modo de refresco de
  una app) y los de color (`applySaturation`, `applyGammaCorrection`, `applyColorParameter`).
- **Diálogos que se redibujan en su sitio**: `Base:rebuild()` en `biblioteca_dialogs.lua`. Las listas
  (contenidos, notas), la hoja «Letra» y los ajustes avanzados ya no se cierran y reabren al tocar
  una opción o pasar página: un solo refresco parcial (y la zona descubierta si la hoja encoge).
- **Giro**: KOReader quedó en vertical (`closed_rotation_mode = 0`). En los ajustes avanzados la
  pestaña «Girar» va la última, para no tocarla sin querer.
- Gestos del sistema de Boox que KOReader no recibe: deslizar desde el borde de abajo hacia arriba
  (va a la pantalla de inicio) y desde la esquina de abajo a la derecha (Centro E-Ink).
- **Pantallas propias en el lector** (`biblioteca_reader.lua`): Contenidos, Notas y subrayados
  del libro, Ir a página (teclado numérico), Buscar en el libro y sus **resultados**
  (`hookSearch` cambia `ui.search.onShowFindAllResults`; la lista se abre en el primer resultado
  desde la página actual) y la **barra para ir de un resultado a otro** (`gotoResultsItem`: misma
  navegación y marca que KOReader, con nuestra barra «↺ Volver · ‹ · 3 de 12 · p. 7 · › · ✕» y una
  línea con el contexto; mantener ‹ › salta al primero/último; el centro vuelve a la lista), Letra y márgenes (tamaño, interlineado,
  márgenes, tipografía) y Más opciones (menú completo de KOReader, marcador, información).
- **Ajustes avanzados de página y texto** (`biblioteca_options.lua`): hoja de abajo (62 % de la
  pantalla, el texto se ve encima) con pestañas Pantalla · Márgenes · Zoom · Diseño · Letra ·
  Contraste · Más. No se rehace cada opción: se leen las tablas del menú inferior de KOReader
  (`ui.config.options` = `creoptions.lua` o `koptoptions.lua`) y se aplican como su ConfigDialog
  (`ConfigChange` + el evento de la opción). Salen todas, traducidas por KOReader, respetando
  `show_func` / `enabled_func` (gris si no se puede) y con «?» para su explicación. No se ofrece el
  ajuste fino numérico (`more_options`). Se abre desde Letra → «Ajustes avanzados de texto» y desde
  Más opciones.
- **Diálogos de KOReader** (`Dialogs.install`): `InfoMessage`, `ConfirmBox`, `Notification` y
  `ButtonDialog` de todo KOReader (al subrayar, al terminar un libro…) se crean con los nuestros.
  Se cambia `Clase.new` y solo para usos compatibles (sin iconos solos, sin botones extra, no los
  de `Trapper`); si algo falla sale el original (aviso en logcat). Los `ButtonDialog` con varias
  columnas se dibujan como rejilla (`grid`). Ajustes → «Avisos y menús de KOReader» lo desactiva.
- **Barra de estado del libro** (`biblioteca_footer.lua`): KOReader sigue decidiendo cuándo se ve
  y cuándo se actualiza, pero en *la barra del libro abierto* se cambian `paintTo` (dibujo propio:
  línea de progreso del color del espacio, capítulo a la izquierda; hora, página y % a la derecha;
  la batería solo si baja del 20 %), `getHeight` (30 unidades de la maqueta; se instala antes de
  `ReadSettings`, así los márgenes ya cuentan con ella), `TapFooter` (abre el panel) y
  `onHoldFooter` (Ir a página). Ajustes → «Barra de estado del libro» vuelve a la original. Los
  ajustes de la barra en el menú de KOReader no la cambian mientras está la nuestra.
- **Ventana de Biblioteca debajo de un libro**: al abrirse cualquier libro (también desde fuera,
  p. ej. la biblioteca de Boox) se cierra en `onReaderReady`; al crearse el explorador, si quedaba
  una se cierra y se abre otra encima (misma pantalla si era una de las principales).
- **Ajustes de KOReader que cambia una vez** (`koreader_defaults`): mantener pulsada una palabra
  abre el menú de subrayar (`highlight_action_on_single_word`; no hay diccionarios instalados) y
  `start_with = "filemanager"` (antes abría también Favoritos debajo).
- Sigue siendo de KOReader solo su menú completo (Más opciones → «Menú completo de KOReader»).

### App «Biblioteca» (lanzador) — `lanzador/`

Si la Boox tiene Lector **congelada**, el icono no puede abrirla: avisa y hay que descongelarla
en Aplicaciones → Configuración de congelación. En pantalla la app se llama siempre «Lector»
(`core/frontend/gettext.lua` cambia el nombre en los textos heredados).

App Android mínima (paquete `dev.boox.lanzador`, sin interfaz propia) con el icono de
Biblioteca. Al tocarla abre KOReader **directamente en el plugin**:

- Envía a KOReader un intent VIEW con la ruta ficticia `file:///biblioteca/abrir/<marca>`
  (opcional `/estudio` o `/lectura` al final). `main.lua` la reconoce con
  `android.getIntent()` al arrancar (`init`) y al reanudarse (`onResume`); la marca
  (`launch_token` en ajustes) evita reabrir con un intent viejo.
- Si un libro se abrió desde Biblioteca, al cerrarlo se vuelve a Biblioteca
  (`state.return_after_read`).
- **En la barra de abajo de Boox** (en lugar de «Tienda»): Ajustes → Pantalla del sistema →
  Barra de navegación de la pantalla de inicio → tocar «Tienda» para quitarla, añadir
  «Biblioteca» (última página de apps) y arrastrarla. Ahí se admite cualquier app.
  «Configuración de la tienda» no sirve: solo lista tiendas propias de Boox.
- `biblioteca://salir` (en `LeerActivity`): va a la pantalla de inicio de la Boox; lo usa la
  × de Biblioteca (v1.4).
- Icono: `res/drawable/ic_launcher.xml` (libro abierto + lupa azul).
- Traductor (`TraducirActivity`): dos motores, los dos sin internet una vez bajados.
  - **Modelo ligero** (ML Kit, por defecto): rápido, bueno para palabras y frases cortas.
    Si la «traducción» sale igual que el texto (idioma de origen mal detectado), intercambia origen y destino una vez.
  - **Modelo grande** (botón «Modelo grande», `OpusMt.kt`): Opus-MT en ONNX (Xenova/opus-mt-XX-YY, cuantizado),
    el respaldo cuando el ligero traduce mal; ≈115 MB por dirección (es/en/ru, las seis), que se baja de Hugging
    Face la primera vez que se pide (hace falta wifi) a `Android/data/dev.boox.lanzador/files/opus/<origen>-<destino>/`.
    Decodificación voraz con memoria de claves/valores; parte el texto en frases de ≤300 caracteres; muestra el tiempo
    en el título (≈5 s para dos frases en la Boox, con la carga del modelo incluida).
    El partido en piezas (SentencePiece unigram, Viterbi) está hecho en Kotlin leyendo `source.spm`.
- Compilar: `cd lanzador && ./gradlew assembleDebug`; instalar:
  `adb install -r app/build/outputs/apk/debug/app-debug.apk`.
- Onyx la congela sola (`enabled=3`): excluirla en Boox → Ajustes de apps → congelar.

---

## 2. Flujo de trabajo diario

```bash
./boox.sh            # conectar por ADB inalámbrico (busca el puerto solo)
./boox.sh awake      # pantalla siempre encendida mientras desarrollas
./koplugin.sh        # comprueba sintaxis, copia el plugin + la tipografía y reinicia KOReader
./shot.sh nombre     # captura de pantalla -> .shots/nombre.jpg
./shot.sh x tap 632 1615   # tocar en (x,y) y luego capturar (coordenadas reales: 1264×1680)
./boox.sh sleep      # devolver el apagado normal
./dev.sh             # (app Android) compilar, instalar y abrir
```

**Si `./boox.sh` no encuentra el puerto:** en la Boox, Ajustes → Opciones de
desarrollador → *Depuración inalámbrica*: se apaga sola a veces. Vuelve a activarla.
Si pide emparejar de nuevo: `./boox.sh pair PUERTO CODIGO`.

Biblioteca se abre sola al arrancar KOReader (es su pantalla de inicio), así que tras
`./koplugin.sh` ya aparece. Para ver el explorador: Ajustes → «Explorador de archivos».

**Ver errores del plugin:** `adb -s IP:PUERTO logcat | grep -i KOReader`.

**Rarezas de la Boox (Onyx):**
- *Congela* las apps instaladas por ADB ("Activity does not exist") → los scripts ya hacen `pm enable`.
- La rotación automática reinicia KOReader.
- En las capturas, los grises salen verdosos/magenta; en la pantalla real se ven grises.

---

## 3. El plugin por dentro

### 3.1 Archivos

```
biblioteca.koplugin/
├── _meta.lua               nombre y descripción (Gestión de plugins)
├── main.lua                punto de entrada: menú, acción para gestos, abre la ventana
├── biblioteca_kit.lua      piezas de dibujo, medidas, textos y temas (ver 3.3)
├── biblioteca_ui.lua       la ventana: marco, cabecera, pestañas, portadas, navegación
├── biblioteca_home.lua     pantalla Inicio (Lectura y Estudio)
├── biblioteca_search.lua   pantalla Buscar y resultados
├── biblioteca_detail.lua   ficha de un libro y descargas
├── biblioteca_library.lua  Mis libros
├── biblioteca_study.lua    Estudio: materia, Por leer, Notas, materias
├── biblioteca_settings.lua Ajustes y nube
├── biblioteca_dialogs.lua  menús, avisos, confirmaciones y cuadro de texto con nuestro estilo (3.6)
├── biblioteca_panel.lua    panel de lectura dentro de KOReader (3.7)
├── biblioteca_reader.lua   pantallas del lector: contenidos, notas, ir a página, buscar, letra
├── biblioteca_footer.lua   barra de estado del libro con nuestro estilo
├── biblioteca_options.lua  ajustes avanzados de página y texto (de las tablas de KOReader)
├── biblioteca_eink.lua     refresco e-ink según la situación (toques, pantallas, hojas)
├── biblioteca_boox.lua     refresco completo de verdad con el sistema de Boox (JNI)
├── biblioteca_reading.lua  modos de lectura de PDF/DjVu y detección de escaneados (3.8)
├── biblioteca_sources.lua  fuentes: Gutenberg, Open Library, Internet Archive, GitHub, arXiv
├── biblioteca_store.lua    ajustes, registro de descargas, estado de lectura, caché de portadas
├── biblioteca_jobs.lua     trabajos en segundo plano (procesos hijos)
├── biblioteca_http.lua     HTTP con redirecciones manuales, cabeceras, HEAD
└── biblioteca_cloud.lua    sincronización WebDAV
core/resources/fonts/      Literata (licencia OFL) -> se copia a /sdcard/koreader/fonts
```

**Regla de KOReader:** los módulos propios se cargan con `require` **arriba** de
`main.lua` (KOReader solo añade la carpeta del plugin a `package.path` mientras lo
carga) y con prefijo único (`biblioteca_…`) para no chocar con otros plugins.

### 3.2 Idea clave: la interfaz nunca se congela

KOReader tiene un solo hilo: una petición de red normal congela la pantalla.
`biblioteca_jobs.lua` ejecuta cada trabajo en un **proceso hijo** (`fork`, lo mismo
que usa KOReader para re-renderizar libros):

```lua
Jobs.run(
  function() return Sources.byId.gutenberg.search("quijote", "es") end, -- corre en el hijo
  function(resultado, error) ... end,                                  -- vuelve al principal
  function() ... end)                                                   -- (opcional) cada 0,5 s
```

- El hijo devuelve el resultado escribiendo un JSON en `koreader/cache/biblioteca/`.
- El hijo **hereda la memoria** del padre en el momento del fork: por eso el token de
  GitHub se pone en `Sources.byId.github.token` antes de lanzar trabajos.
- Lo que devuelve el hijo debe ser serializable (tablas, textos, números).
- El progreso de descarga se lee del tamaño del archivo `.part` en cada sondeo.
- `job:cancel()` mata el proceso.

### 3.3 La interfaz (`biblioteca_ui.lua` y un archivo por pantalla)

Una sola ventana a pantalla completa (`UI`, un `InputContainer`). Cada pantalla es un
método `UI:page_<nombre>(alto)` que devuelve una lista de widgets apilados.

Cómo está repartido:

- `biblioteca_kit.lua`: las piezas (`box`, `txt`, `tap`…), medidas, colores, textos y `MODES`.
  Medidas y tema cambian en marcha: se fijan con `Kit.setScreen(w, h, k)` / `Kit.setTheme(papel,
  acento)`; los colores del espacio actual se leen como `Kit.PAPER` / `Kit.ACCENT` (no como
  variables locales, que se quedarían con el valor viejo).
- `biblioteca_ui.lua`: la clase `UI` (init, render, refresh, go, giro de pantalla, cabecera,
  pestañas, portadas, abrir libros). Al final carga las pantallas.
- Cada pantalla (`biblioteca_home`, `_search`, `_detail`, `_library`, `_study`, `_settings`) hace
  `local UI = require("biblioteca_ui")` y le añade sus métodos. Al empezar declara solo las
  piezas que usa (`local px, txt, … = Kit.px, Kit.txt, …`).
- Pantalla nueva: archivo `biblioteca_<nombre>.lua` con `function UI:page_<nombre>(bodyH)`, y
  añadir su nombre a la lista del final de `biblioteca_ui.lua`.

| `self.screen` | Método | Qué muestra |
|---|---|---|
| `home` | `page_home` | Último subrayado y libro (Descubrir opcional) |
| `results` | `page_results` | Filtros por fuente, cuadrícula 4×2 de portadas, paginador |
| `detail` | `page_detail` | Ficha: portada, datos, Descargar y leer, otros formatos, **También en**, sinopsis, Más de este autor |
| `library` | `page_library` | Sincronizar, descarga en curso, filtros, lista de libros |
| `settings` | `page_settings` | Idioma, fuentes, carpeta, nube, token GitHub, portadas, acerca de |

**Ciclo de dibujo:** `UI:refresh(modo)` → `render()` reconstruye todos los widgets →
`UIManager:setDirty`. Modos e-ink: `"flashui"` al cambiar de pantalla (limpia
fantasmas), `"ui"` para cambios normales, `"fast"` para la barra de progreso.

**Medidas:** todo se escribe en unidades de la maqueta (632 × 840) y `px(n)` lo
escala a la pantalla real. `face(tipo, n)` da la tipografía (`serif` = Literata,
`sans` = Noto Sans, `sansb` = Noto Sans Bold).

**Piezas reutilizables** (`biblioteca_kit.lua`):

| Función | Para qué |
|---|---|
| `box(w, h, hijo, {border, pad, bg, radius, align, valign})` | Caja de tamaño fijo |
| `tap(widget, al_tocar, al_mantener)` | Hace tocable cualquier cosa |
| `txt(texto, tipo, tamaño, {color, max_width})` | Una línea (recorta con "…") |
| `para(texto, tipo, tamaño, ancho, alto_max, {...})` | Párrafo; recorta si no cabe |
| `pill`, `button`, `bar`, `flow`, `rule`, `col`, `row`, `rowTop`, `vs`, `hs` | Pastillas, botones, barras, filas que se reparten, líneas, grupos, espacios |
| `UI:cover(libro, w, h)` | Portada real (si está en caché) o tipográfica de color |
| `UI:dlCard(descarga, ancho)` | Tarjeta de descarga con barra y Cancelar |
| `UI:pager(página, total)` | Paginador inferior |

**Estado:** `self.st` (alias del `state` de `main.lua`) sobrevive al cerrar y
reabrir la ventana y al pasar del explorador a un libro: resultados, descarga en
curso, sincronización. `UI:live()` da la ventana abierta *ahora* (los trabajos en
segundo plano pueden terminar cuando ya es otra).

**Gestos y teclas:** botones físicos de página y deslizar izquierda/derecha pasan
página; Atrás vuelve (ficha → lista → Inicio → cerrar).

**Trampas aprendidas:**
- KOReader reparte los eventos **primero a los hijos**: si un Tap contiene otro y
  ambos usan el mismo nombre de evento, tocar el de fuera dispara el de dentro. Por
  eso cada `Tap` genera su propio nombre (`TapBiblio17`…).
- `TextBoxWidget` pinta fondo blanco: en cajas de color pásale `bg`.
- `string.upper` estropea las tildes: usa `upper()` del archivo.
- En `VerticalGroup:new(t)` pon `t.align` **antes** de crearlo.
- `Font:getFace` vuelve a escalar por DPI: `face()` ya lo compensa.

### 3.4 Fuentes (`biblioteca_sources.lua`)

Cada fuente es una tabla con:

```lua
local MiFuente = { id = "mifuente", name = "Mi fuente" }
function MiFuente.search(consulta, idioma)  -- idioma: "es", "en"… o nil
  return { libro1, libro2, ... }            -- o nil, "mensaje de error"
end
function MiFuente.details(libro)            -- opcional: rellena libro.formats
  libro.formats = { { label = "EPUB", url = "...", size = 123 } }
  return true
end
function MiFuente.moreQuery(libro) end      -- opcional: consulta para "Más de este autor"
```

Un **libro** es una tabla serializable:

```lua
{ source_id = "gutenberg", id = "2000", title = "Don Quijote",
  authors = "Cervantes Saavedra, Miguel de", year = "1605", language = "Spanish",
  cover_url = "https://…", description = "…",
  formats = { { label = "EPUB", url = "https://…", size = 1106045,
                name = "archivo.epub", title = "EPUB · archivo.epub" } } }
```

Para **añadir una fuente**: escribe la tabla, añádela a `byId` y a `list` al final
del archivo. Aparece sola en la búsqueda, los filtros, Ajustes → Fuentes y "También en".

| Fuente | API | Notas |
|---|---|---|
| Project Gutenberg | `gutenberg.org/ebooks/search.opds/?query=X l.es` | Rápida. URLs de descarga fijas (`.epub3.images`, `.kf8.images`, `.txt.utf-8`). **No usar Gutendex** (tardaba ~2 min). |
| Open Library | `openlibrary.org/search.json` con `ebook_access:public` | Los archivos vienen de `archive.org/metadata/{id}`. |
| Internet Archive | `archive.org/advancedsearch.php` | Solo `mediatype:texts`; excluye préstamo (`inlibrary`, `printdisabled`, `lendinglibrary`, `access-restricted-item`). Muchos son escaneos de Google (EPUB por OCR). |
| GitHub | `api.github.com/search/repositories` con `topic:book` / `topic:ebook` | Archivos de las *releases* o del repositorio. Sin token: 10 búsquedas/min y 60 consultas/h. No filtra por idioma. |
| arXiv (solo Estudio) | `export.arxiv.org/api/query?search_query=all:a AND all:b` | Atom. PDF directo, resumen como sinopsis, categoría (cs.CV…). Sin portadas (tipográficas). |

Cada fuente declara en qué espacio aparece: `modes = { lectura = true, estudio = true }`.

Descartadas: **OAPEN** y **DOAB** (libros académicos en acceso abierto) bloquean
sus APIs a direcciones no autorizadas («You address is not allowed to access this API»).

**"También en"** (`UI:findCopies`): al abrir una ficha busca el mismo libro en las
demás fuentes (no en GitHub, por su límite) comparando apellido del autor y título
(uno contenido en el otro, sin tildes ni signos). Sirve de respaldo si una fuente falla.

### 3.5 Datos guardados en la Boox

| Dónde | Qué |
|---|---|
| `/sdcard/Download/Libros/` | Los libros de Lectura (carpeta cambiable en Ajustes) |
| `/sdcard/Download/Estudio/<Materia>/` | Los documentos de Estudio |
| `/sdcard/koreader/settings/biblioteca.lua` | Ajustes: `lang`, `disabled`, `mode` (`lectura`/`estudio`), `lang_study`, `subject` (materia activa), `download_dir`, `study_dir`, `real_covers`, `github_token`, `cloud` (url/usuario/**contraseña en texto plano**, igual que hace KOReader con su almacenamiento en la nube), `cloud_last_by` (última sincronización de cada espacio), `library` (registro de descargas: ruta → título, autores, fuente, id, formato, portada) |
| `/sdcard/koreader/cache/biblioteca/covers/` | Portadas (`fuente_id.jpg`; `.none` = no tiene) |
| `/sdcard/koreader/fonts/Literata-Regular.ttf` | Tipografía |
| `<libro>.sdr/` junto a cada libro | Lo crea KOReader: progreso, subrayados, estado. El plugin lo **lee** para "Leyendo 42 %" y escribe ahí `biblioteca_view` (modo de lectura) y `biblioteca_scanned` |
| `/sdcard/koreader/biblioteca_neoreader.json` | Progreso de NeoReader (lo escribe la app «Biblioteca» al cerrar un libro): `{ruta: {p, n, t}}` |

Más claves de ajustes (2026-12-05): `reader_lectura` / `reader_estudio` (`neo` o `koreader`),
`scan_view` (modo para escaneados), `reading_panel` (panel propio al tocar arriba/abajo), `queue` (Por leer),
`restyle_koreader` (diálogos de KOReader con nuestro estilo), `own_footer` (barra de estado propia), `koreader_defaults` (versión de los ajustes
de KOReader ya aplicados).

### 3.6 Diálogos con nuestro estilo (`biblioteca_dialogs.lua`)

Sustituyen a los de KOReader con la **misma forma de uso**, así que en las pantallas (`biblioteca_home.lua`…)
solo cambia el `require`: `ButtonDialog` → `Sheet` (hoja que sube desde abajo; "Cancelar",
"Cerrar" y "Listo" se convierten en el botón de abajo; un `  ✓` final marca la opción
elegida), `InfoMessage` → `Alert` (tarjeta; "Título\n\ntexto" pone título), `ConfirmBox`
→ `Confirm`, `Notification` → `Toast` (píldora del color del espacio sobre la barra),
`InputDialog` → `Entry` (arriba, con el teclado de KOReader; necesita
`is_always_active` porque el teclado es otra ventana encima). Todos toman el fondo y
el acento del espacio actual (`Dialogs.kit.theme()`). Se cierran tocando fuera.
Solo `MultiInputDialog` (datos de la nube) sigue siendo el de KOReader.

### 3.7 Lector de Boox (NeoReader) y panel de lectura

- **Leer con** (Ajustes, por espacio): Lectura usa por defecto el lector de Boox;
  Estudio, KOReader. Los **escaneados van siempre a KOReader** y los saltos desde Notas
  también (los subrayados son de KOReader). Manteniendo pulsado un libro: «Abrir en …» el otro.
- KOReader solo sabe abrir enlaces: el plugin abre `biblioteca://leer?ruta=…` y la app
  «Biblioteca» (`LeerActivity`, transparente) abre NeoReader en la misma tarea. Al cerrar
  el libro vuelve a ella, que lee el progreso del proveedor de NeoReader
  (`content://com.onyx.content.database.ContentProvider/Metadata`: `nativeAbsolutePath`,
  `progress` "p/n", `lastAccess`) y lo deja en `koreader/biblioteca_neoreader.json`.
  `Store:readingState` usa lo más reciente de KOReader o NeoReader.
- La app necesita permiso de archivos: `adb shell appops set dev.boox.lanzador MANAGE_EXTERNAL_STORAGE allow`
  (o Ajustes de Android → Apps → Biblioteca → Permisos → Archivos).
- Si Boox congela la app, el enlace no responde: se abre en KOReader y se explica por qué.
- **Panel de lectura** (`biblioteca_panel.lua`): en KOReader, tocar abajo o arriba en la página
  (o deslizar hacia abajo desde arriba) abre nuestro panel en vez de los menús de KOReader
  (zonas `biblioteca_panel_tap`, `biblioteca_panel_top_tap` y `biblioteca_panel_swipe`):
  título, capítulo, página y progreso, y accesos a Contenidos, Ir a página, Notas, Buscar,
  Modo de lectura (PDF) o Letra (EPUB), Limpiar pantalla, Más opciones y volver a Biblioteca.
  Las pantallas son de `biblioteca_reader.lua`. Se desactiva en Ajustes.
- Cambiar el modo desde el panel cierra y reabre el documento en la misma página
  (`ReaderUI:reloadDocument`, aplicando el modo entre el cierre y la reapertura, porque
  al cerrar KOReader guarda sus ajustes encima).

### 3.9 Pantalla e-ink y apertura de libros

- **Modos de Boox (EinkWise)**: Centro de control → Centro E-Ink, con la app delante.
  Por app: modo de actualización (Regal · HD · Velocidad), color (Optimal · Vívido ·
  Personalizado), diseño (DPI), alto contraste, antiparpadeo, y «Código» para aplicar
  configuraciones compartidas. No hay API pública ni actividad exportada para cambiarlo
  desde otra app (no se descompiló el sistema). En 2026-12-05 KOReader estaba en
  **Velocidad**/Vívido. Se abre también deslizando desde la esquina inferior derecha.
  Engranaje ⚙ = opciones avanzadas (pestañas Actualizar · Monitor · Color · Otros).
  **Aplicado el 2026-12-05**: KOReader → HD, «Actualización completa con toque» 20 → 50
  taps (máximo; no se puede apagar), «Mantener activo en segundo plano» 5 min → 1 h;
  «completa al cambiar de página» sigue OFF. NeoReader no usa EinkWise: tiene su menú
  propio (Actualizar): ya estaba en Regal, frecuencia de completa «⊘», para todos los
  documentos. Ajustes → «Modo de pantalla de Boox» lo explica.
- **Icono del lanzador** (v1.3): Boox dibuja el marco redondeado de todos los iconos; el
  nuestro va sin marco, fondo blanco, contorno negro grueso y un color sólido.
- **Lo que sí controla Biblioteca**: cada cuántos pasos de página KOReader limpia la
  pantalla (`UIManager.FULL_REFRESH_COUNT`, sin guardar): novela 8, PDF 4, escaneado 2,
  diapositivas 1. Se pone en `onReaderReady` y se restaura en `onCloseDocument`
  (ajuste `screen_auto`). El panel tiene «Limpiar pantalla» (refresco completo).
- **Abrir un libro**: Biblioteca muestra su propio «Abriendo «título»…» y abre KOReader en
  modo *seamless* (sin el aviso de KOReader); la ventana se queda debajo y se cierra en
  `onReaderReady`, para que no asome el explorador.
- **Progreso con dos lectores**: cuenta lo más avanzado de KOReader y NeoReader (cada uno
  guarda su posición) y «Seguir» abre el libro en el lector donde va más avanzado.

### 3.8 Libros escaneados

- **Detección** (`Reading.isScanned`, se guarda en el `.sdr`): DjVu; registro de Internet
  Archive con imágenes de página (`_jp2.zip`, `_abbyy.gz`, `_hocr.html`); productor del PDF
  de escáner/OCR (LuraDocument, ABBYY, Google…); o PDF sin texto en las primeras páginas.
  (Los PDF de Internet Archive llevan capa de OCR oculta: no basta con mirar si hay texto.)
- En Internet Archive, si es escaneo, el **PDF va primero** («páginas originales») y el
  EPUB/TXT se marcan como «texto reconocido (con errores)»; la ficha lo explica.
- **Modos** (la primera vez que se abre, en los dos espacios; cambiable desde el panel):
  «página limpia» (recorte + contraste 1,5 + `kopt_page_opt` quita el fondo gris),
  «letra grande» (reflujo de k2pdfopt, `kopt_page_scroll = 0`: con desplazamiento
  continuo el reflujo sale en tiras estrechas), «libro viejo o torcido» (+ enderezado 5°,
  contraste 2). **No usar `kopt_background_cleanup`**: con PDF de Google Books deja las
  páginas en blanco (con los de Internet Archive iba bien).

---

### 3.10 Integración con el núcleo de KOReader (`core/`)

`core/` es nuestro: lo que es de la interfaz general se cambia ahí, no con parches en caliente desde
el plugin. Plan completo y orden: `docs/INTEGRACION_KOREADER.md`. Lo ya hecho:

| Cambio | Dónde | Para qué |
|---|---|---|
| Gancho `FileManager.on_shown(fm)` | `core/frontend/apps/filemanager/filemanager.lua` (`showFiles`) | Se llama justo después de mostrar el explorador, en la misma llamada. Biblioteca (`main.lua`) se pone encima ahí, antes de que se pinte nada: no se ve la lista de archivos al arrancar ni al cerrar un libro |
| Avisos de espera (`Dialogs.Wait`) | `biblioteca_dialogs.lua` | «Abriendo…», «Conectando…»: píldora de acento sobre la barra, no cierra con cualquier toque. `Alert:new` la usa solo si el texto es una línea que acaba en «…» |
| Controles de las listas | `biblioteca_reader_list.lua` (`control`) | Interruptor para casillas y círculo para opciones únicas (tres o más casillas seguidas = excluyentes, ver `biblioteca_menu.lua`) |
| `ReaderFooter.skin` | `core/frontend/apps/reader/modules/readerfooter.lua` + `biblioteca_footer.lua` | La barra de estado del libro respeta un `skin` (altura, dibujo, toque, pulsación larga) que le da el plugin; ya no se le sustituyen métodos. La lógica de KOReader (cuándo se muestra, cuánto sitio reserva) no cambia |
| `skin` en búsqueda, subrayado y diccionario | `readersearch.lua`, `readerhighlight.lua`, `readerdictionary.lua` (núcleo) + `biblioteca_reader_search.lua`, `biblioteca_selection.lua` | `skin.results`, `skin.goto_item`, `skin.menu`, `skin.card`: el núcleo las consulta al principio de cada método y, si devuelven true, no sigue; false/nil = lógica original de KOReader. El plugin ya no sustituye esos métodos |
| `Input.key_filter` | `frontend/device/input.lua` (núcleo) + `biblioteca_buttons.lua` | Cada tecla ya interpretada pasa por `key_filter` (un solo punto, también tras suspender); el plugin lo usa para los botones laterales (pasar página, mantener = menú/limpiar). Ya no se sustituye `handleKeyBoardEv` |
| Teclado rápido | `VirtualKeyboard.on_visible` (núcleo) + `Boox.typing` en `biblioteca_boox.lua` + ajuste `fast_typing` | Mientras hay teclado en pantalla se aplica el refresco DU de Boox (respuesta ~43 % más rápida); al cerrarlo se quita. Medición, mandos probados y decisiones en [docs/REFRESCO.md](docs/REFRESCO.md) |
| Idiomas del teclado | `ui/data/keyboardlayouts/ru_keyboard.lua`, `Dialogs.Layouts` (`biblioteca_dialogs_values.lua`), regla `keyboardlayoutdialog` en `biblioteca_dialogs_restyle.lua`, `koreaderDefaults` (v3) en `main.lua` | Mantener pulsada la tecla 🌐 abre siempre la lista «Idioma del teclado» con el estilo de la app: sin arrastre, un toque aplica el idioma. Por defecto español, inglés y ruso (solo si el usuario no había elegido otros). El teclado ruso (ЙЦУКЕН, «ё» como variante de «е») reparte 12 teclas en el ancho de 10. Pruebas: `tests/teclado.lua` |
| Menú de subrayar | `biblioteca_selection.lua`, estilo `wavy` en `readerview.lua`/`readerhighlight.lua` | Como NeoReader: fila de estilos (resaltado, subrayado, ondulado, tachado; el elegido se recuerda) y círculos de color sin nombre (los nombres siguen en los datos, la laptop etiqueta con ellos). El menú se cierra sin destello y, al pasar al diccionario, sigue abierto hasta que la tarjeta lo tapa: una sola actualización de pantalla |
| Gestos del sistema | `ReaderBack.skin.leave` (núcleo) + `main.lua` (plugin) | Los gestos de borde de la Boox llegan a KOReader como la tecla **Atrás**. Antes salía «Location history is empty» y luego «¿Salir de KOReader?». Ahora Atrás vuelve al sitio anterior si se saltó por un enlace y, si no hay historial, sale a Biblioteca sin avisos. Los multideslizamientos de KOReader quedan apagados (disparaban historial, marcadores o índice al deslizar); se activan en Ajustes → Gestos |
| Cuadro de nota | `biblioteca_dialogs_note.lua` + regla en `biblioteca_dialogs_restyle.lua` + `quote` en `readerbookmark.lua` (núcleo) | El «Editar nota» de un subrayado (y «Editar texto subrayado») era el InputDialog original de KOReader: título con raya, botones «Cancelar Pegar Guardar ▲ ▼» apretados. Ahora: título, fecha y página en gris, el texto subrayado citado, una caja que ocupa todo el alto libre sobre el teclado, «Pegar» a la izquierda y «Cancelar / Guardar» a la derecha. Un toque fuera no lo cierra si hay texto escrito; Atrás cancela (y, en una nota nueva, quita el subrayado recién creado como antes). Solo se sustituye el InputDialog que pide `use_available_height` (únicos dos usos en el núcleo) |
| Ventana «Nota» | `NoteView` en `biblioteca_dialogs_note.lua` + `note_view`/`quote` en `readerhighlight.lua` (núcleo) | Lo que sale al tocar un subrayado con nota (antes el TextViewer de KOReader con filas de botones centrados). Ahora una hoja inferior: título, texto subrayado citado, la nota en grande y los cuatro botones en rejilla (Eliminar nota, Editar nota, Eliminar subrayado, Menú subrayar). Solo notas en texto plano; las de HTML/Markdown y el resto de usos de TextViewer quedan como estaban (la regla exige `note_view`). Las notas largas se cortan con «…»; «Editar nota» las muestra enteras |
| Subrayar y anotar | `biblioteca_selection.lua` (botón) + `koreaderDefaults` v6 en `main.lua` | El botón del menú de selección se llamaba «Nota» y no decía que subraya: ahora **«Subrayar y anotar»** (hace lo mismo que Subrayar y abre el cuadro para escribir; Cancelar quita el subrayado recién creado). Un subrayado con nota lleva un lápiz al margen (`highlight_note_marker = sidemark`, solo si no se había elegido otro): sin él no se distinguían de los demás. En libros con márgenes muy estrechos el lápiz queda pegado al borde |
| Líneas de subrayado | `core/frontend/apps/reader/modules/readerview.lua` (`lineColor`, `lineThickness`) | Subrayado, ondulado y tachado se dibujaban con el amarillo del resaltado y 1-2 px: sobre texto negro (escaneos) no se veían. Ahora el trazo usa el color oscurecido al 55 % (negro si no hay color) y mide al menos 2 px escalados |
| Encuadrar este libro | `biblioteca_framing.lua` + botón en «Modo de lectura» (`biblioteca_inbook.lua`) | Para PDF/DjVu con diseño (láminas, capítulos, dos columnas) donde el recorte automático hace saltar el tamaño de la letra. Mide ~40 páginas repartidas (gris a 80 ppp), ignora números de página, texto lateral, bandas y pestañas pegadas al borde, láminas (mucha tinta) y decoración clara, y guarda **una caja para páginas impares y otra para pares** como recorte manual del libro (`bbox` + `kopt_trim_page = 0`, que KOReader ya sabe usar). Percentiles 5/95 con 2 % de holgura: cortar texto es peor que perder un poco de zoom. Si las páginas miden cosas distintas (escaneos) no encuadra y deja el recorte automático. «Quitar el encuadre» vuelve al automático; elegir otro modo de lectura también lo anula. Límite: las láminas a sangre pueden perder un borde. Probado con el Túpac Yupanqui (bilingüe): ×1,22 y sin cortes. Pruebas: `tests/encuadre.lua`. Estudio de 26 PDF en `docs/ENCUADRE.md` |
| Cuadros de valor (`Dialogs.Spin`, `Dialogs.Radio`) | `biblioteca_dialogs_values.lua` + reglas en `biblioteca_dialogs_restyle.lua` | Sustituyen a `SpinWidget` y `RadioButtonWidget` de KOReader con la misma forma de uso (unos 90 usos). `DoubleSpinWidget` (`Dialogs.DoubleSpin`) y `MultiConfirmBox` (`Dialogs.Multi`) también |
| Información del libro | `biblioteca_reader.lua` (`R.info`) | Ficha propia, solo con datos conocidos |
| Ajustes de página | `biblioteca_options.lua` (`optionBlock`) | Nombre en serif, valor actual a la derecha, ayuda en botón redondo |

**Regla de trabajo:** todo cambio lleva comentarios en español que expliquen el *porqué* (no solo el
qué), y se anota aquí y en el documento de `docs/` que corresponda. Un cambio en `core/frontend` exige
compilar el APK (`app/compilar.sh dev`); uno en el plugin se prueba con `./koplugin.sh`.

## 4. La nube (WebDAV)

### 4.1 Cómo se guardan los libros

```
<tu nube>/Biblioteca/
├── biblioteca.json            catálogo: sección "books" (Lectura) y "study" (Estudio)
├── libros/                    Lectura
│   ├── Don Quijote - Miguel de Cervantes Saavedra.epub
│   └── Platero y yo - Juan Ramón Jiménez.epub
└── estudio/                   Estudio: una carpeta por materia
    ├── Física/Attention Is All You Need - Ashish Vaswani.pdf
    └── General/Dilated Neighborhood Attention Transformer - Ali Hassani.pdf
```
Cada espacio se sincroniza desde su propia pantalla (Mis libros / Mis estudios).
Una carpeta nueva en `estudio/` aparece en la Boox como materia nueva.

- Los archivos tienen **el mismo nombre** que en la Boox (`Título - Autor.ext`): se
  pueden ver, subir o borrar a mano desde el ordenador o el móvil.
- `biblioteca.json` es legible y se puede editar:

```json
{
  "books": {
    "Don Quijote - Miguel de Cervantes Saavedra.epub": {
      "title": "Don Quijote", "authors": "Miguel de Cervantes Saavedra",
      "format": "EPUB", "source_id": "gutenberg", "id": "2000",
      "cover_url": "https://…", "progress": 0.926, "status": "reading",
      "read_on": "gocolor7"
    }
  },
  "study": { "General/Dilated Neighborhood Attention Transformer - Ali Hassani.pdf": { "…": "…" } },
  "updated": 1796421900, "updated_by": "gocolor7", "version": 1
}
```

### 4.2 Cómo sincroniza (`Cloud.sync`)

1. Crea `Biblioteca/` y `Biblioteca/libros/` si no existen (MKCOL).
2. Lee `biblioteca.json` y lista `libros/` (PROPFIND).
3. **Sube** lo que solo está en la Boox (PUT) y **baja** lo que solo está en la nube (GET).
4. Fusiona el catálogo: los metadatos se actualizan; el progreso se queda con el más avanzado.
5. Guarda `biblioteca.json`.

**Nunca borra** en ningún lado. Sincronizar dos veces seguidas no hace nada (probado).
Para quitar un libro de la nube, bórralo a mano en la nube.

### 4.3 Servicios

| Servicio | Dirección | Credenciales |
|---|---|---|
| Yandex Disk | `https://webdav.yandex.ru` | Usuario + contraseña de aplicación (id.yandex.ru → Seguridad) |
| Nextcloud / ownCloud | `https://SERVIDOR/remote.php/dav/files/USUARIO` | Usuario + contraseña de aplicación |
| Koofr | `https://app.koofr.net/dav/Koofr` | Correo + contraseña de aplicación |
| NAS (Synology, QNAP…) | La que dé su servicio WebDAV | Usuario del NAS |
| **Google Drive** | No habla WebDAV | Ver 4.4 |

### 4.4 Google Drive (y Dropbox, OneDrive…)

Google Drive exige OAuth (inicio de sesión en el navegador), cosa incómoda en un
lector. Dos caminos:

1. **Puente con rclone (recomendado, sin tocar el plugin):** en un ordenador o NAS
   siempre encendido:
   ```bash
   rclone config                         # añadir "gdrive" (abre el navegador una vez)
   rclone serve webdav gdrive: --addr :8080 --user lector --pass UNA_CLAVE
   ```
   En la Boox: Nube → Otro WebDAV → `http://IP_DEL_ORDENADOR:8080`. Sirve igual para
   Dropbox, OneDrive, Mega, etc.
2. **Proveedor nativo:** añadir a `biblioteca_cloud.lua` un cliente de la API de Drive
   con flujo OAuth de dispositivo (código que se teclea en el móvil). Más trabajo;
   solo vale la pena si no hay ordenador encendido.

### 4.5 Probar sin cuenta (servidor local)

```bash
python3 -m venv ~/.cache/boox-webdav && ~/.cache/boox-webdav/bin/pip install wsgidav cheroot
~/.cache/boox-webdav/bin/wsgidav --config ~/.cache/boox-webdav/wsgidav.yaml   # usuario lector / prueba123
adb -s IP:PUERTO reverse tcp:8080 tcp:8080    # la Boox ve el servidor en 127.0.0.1:8080
```
En la Boox: Nube → Otro WebDAV → `http://127.0.0.1:8080`. Los archivos aparecen en
`~/.cache/boox-webdav/nube/Biblioteca/`. Al terminar: `adb reverse --remove tcp:8080`
y desconectar la nube en Ajustes.

**Truco ADB:** `adb shell input text` no escribe ":" ni borra en KOReader; el ":"
se obtiene deslizando hacia arriba la tecla "." del teclado de KOReader.

---

## 5. Otros plugins de KOReader útiles

Ya incluidos en KOReader (Menú → Herramientas / Ajustes):

| Plugin | Para qué |
|---|---|
| **Almacenamiento en la nube** (cloudstorage) | Explorar Dropbox, FTP o WebDAV y bajar archivos sueltos. Biblioteca sincroniza carpetas enteras; este es para navegar. |
| **Sincronización de progreso** (kosync) | Sincroniza la página exacta entre dispositivos (servidor gratuito de KOReader). Complementa a Biblioteca, que guarda solo el porcentaje. |
| **Catálogo OPDS** | Navegar catálogos (Gutenberg, Standard Ebooks, textos.info…). |
| **Wallabag** | Guardar artículos web y leerlos en la Boox. |
| **Estadísticas de lectura** | Tiempo, páginas por día, calendario. |
| **Calibre** | Conectar con Calibre del ordenador por la red. |
| **News downloader** | Bajar feeds RSS como libros. |
| **Vocabulary builder** | Palabras buscadas en el diccionario, para repasar. |

Ideas de plugins propios (con la misma base de Biblioteca):
- **Sincronización de subrayados** a la nube (exportar los `.sdr` a Markdown en `Biblioteca/notas/`).
- **Lista de deseos**: guardar fichas para descargar más tarde.
- **Standard Ebooks** como fuente (EPUB muy cuidados, dominio público).
- **Asistente de lectura con IA**: resumir capítulo, explicar palabra/pasaje.

---

## 6. Servidor MCP para la Boox (idea, no construido)

Un **servidor MCP** es un programa en el ordenador que expone "herramientas" a
Claude. Con uno para la Boox podrías decir en una conversación *"mándame a la Boox
el Quijote en EPUB"* o *"¿qué estoy leyendo y por dónde voy?"*.

```
Claude ──MCP──▶ servidor (Python/TypeScript en tu PC) ──ADB / WebDAV──▶ Boox
```

Herramientas posibles, reutilizando lo ya hecho:

| Herramienta | Cómo |
|---|---|
| `buscar_libros(consulta, idioma)` | Mismas APIs que `biblioteca_sources.lua` |
| `enviar_a_boox(url_o_archivo)` | Descarga en el PC y `adb push` a `Download/Libros`, **o** lo sube a la nube WebDAV y la Boox lo baja al sincronizar (funciona aunque la Boox no esté conectada por ADB) |
| `mi_biblioteca()` | Lee `biblioteca.json` de la nube: títulos, progreso, estado |
| `subrayados(libro)` | Lee los `.sdr` por ADB |
| `captura_boox()` | `./shot.sh` |

La forma más robusta es usar **la nube como buzón**: el servidor MCP escribe en
`Biblioteca/libros` + `biblioteca.json`, y la Boox sincroniza. Así no depende de la
depuración inalámbrica.

---

## 7. Pendientes conocidos

- App Android: cambiar Gutenberg de Gutendex a OPDS; traer el rediseño, Internet Archive, "También en" y la nube.
- GitHub: falta probar una descarga real (la búsqueda y las fichas sí están probadas).
- Libros descargados con la primera versión no guardaron la URL de su portada (usan portada tipográfica).
- "También en" a veces no encuentra todas las copias (títulos muy distintos entre fuentes).
- Nube: no sincroniza borrados (a propósito); el progreso exacto de página es cosa de kosync.
- Al girar la tablet, Onyx reinicia KOReader (se puede desactivar la rotación automática).
- Estudio: faltan fuentes de libros académicos abiertos (OAPEN/DOAB bloquean su API); candidatos: Semantic Scholar, PubMed Central, LibreTexts, OpenStax.
- Estudio: ideas pendientes: ajustes de lectura propios para PDF (perfiles de KOReader), exportar subrayados por materia, vista de slides.
