# KOReader: cómo funciona y cómo hacer plugins

Notas sacadas del código fuente de KOReader v2026.07.1 y de la instalación real en la Boox Go Color 7.

> **`core/` es nuestro.** Es una copia de KOReader recortada: se quitaron el código de otros aparatos,
> las pruebas, la documentación, los teclados de otros idiomas y casi todos los plugins (ver
> «Plugins que quedan»). No se actualiza sola desde KOReader: si queremos algo de una versión nueva,
> se compara a mano y se trae. Las pruebas propias están en `tests/` (`tests/correr.sh`).

## Arquitectura

- **Lua (LuaJIT)** para toda la interfaz y la lógica: `frontend/`.
- **C/C++** (koreader-base) para lo pesado: CREngine (EPUB, FB2, MOBI, HTML…),
  MuPDF (PDF, CBZ, XPS), DjVuLibre, renderizado de fuentes y refresco de pantalla.
- La interfaz **no usa Android**: KOReader dibuja todo en un framebuffer y decide
  cómo refrescar la pantalla e-ink. Por eso se ve igual en Kobo, Kindle, Boox…
- Dos "apps" principales que alojan plugins:
  - `FileManager` (`frontend/apps/filemanager/`): explorador y biblioteca.
  - `ReaderUI` (`frontend/apps/reader/`): el libro abierto.
  Cada una crea **su propia instancia** de cada plugin. `self.ui` apunta a la que te contiene.

## Archivos en la Boox (`/sdcard/koreader/`)

| Ruta | Qué es |
|---|---|
| `settings.reader.lua` | Ajustes globales (`G_reader_settings`). Tabla Lua plana. |
| `settings/*.lua` | Ajustes de cada plugin. |
| `settings/statistics.sqlite3` | Estadísticas de lectura (plugin `statistics`). |
| `history.lua` | Libros abiertos recientemente. |
| `defaults.custom.lua` | Sobrescribe valores de `defaults.lua`. |
| `settings/directory_defaults.lua` | Ajustes por carpeta (p. ej. letra más grande en /Books/x). |
| `plugins/` | **Plugins de usuario** (está en `extra_plugin_paths`). |
| `styletweaks/` | CSS extra para los libros. |
| `<libro>.sdr/metadata.epub.lua` | Progreso, subrayados y ajustes de ese libro (junto al libro, `document_metadata_folder = "doc"`). |

Los ajustes propios de Biblioteca (nube, catálogos OPDS, progreso, papelera) los guarda el plugin en su propio almacén (`biblioteca_store`), no en `settings.reader.lua`.

## Anatomía de un plugin

```
miplugin.koplugin/
├── _meta.lua    -- return { fullname = _("…"), description = _("…") }
└── main.lua     -- return WidgetContainer:extend{ name = "miplugin", … }
```

- `name` es obligatorio y único. Debe coincidir con el nombre de la carpeta sin `.koplugin`
  (lo usa `plugins_disabled` en los ajustes).
- `is_doc_only = true` → solo se carga con un libro abierto.
- `init()` se llama al crear la instancia.
- **Módulos propios**: KOReader solo añade la carpeta del plugin a `package.path`
  *mientras lo carga* (`frontend/pluginloader.lua`). Haz todos los `require` de tus
  módulos al principio de `main.lua` y ponles un prefijo único (`biblioteca_http`), porque
  `package.loaded` es global para todos los plugins.
- Para desactivar un plugin desde el código: `return { disabled = true }`.

### Menú

```lua
function P:init() self.ui.menu:registerToMainMenu(self) end
function P:addToMainMenu(menu_items)
    menu_items.mi_clave = { text = _("Texto"), sorting_hint = "search", callback = function() … end }
end
```
`sorting_hint`: `"main"`, `"tools"`, `"more_tools"`, `"search"`, `"setting"`, `"device"`…
(ver `frontend/ui/elements/filemanager_menu_order.lua` y `reader_menu_order.lua`).
Si la clave no está en esos archivos, el elemento se añade al final de esa sección.
Se puede poner `sub_item_table = {…}` para submenús y `checked_func` para casillas.

### Eventos

Cualquier método `on<Evento>` del plugin recibe ese evento:
`onReaderReady`, `onPageUpdate(pageno)`, `onPosUpdate`, `onCloseDocument`,
`onSuspend`, `onResume`, `onFlushSettings` (guardar ajustes), `onNetworkConnected`…
Devuelve `true` para "consumir" el evento.
Para lanzar uno: `self.ui:handleEvent(Event:new("Nombre", args))` o `UIManager:broadcastEvent`.

### Acciones para gestos (Dispatcher)

```lua
Dispatcher:registerAction("mi_accion", { category = "none", event = "MiEvento",
    title = _("Mi acción"), general = true })   -- general / filemanager / reader
function P:onMiEvento() … end
```
Después aparece en Ajustes → Gestos y se puede asignar a un toque, deslizamiento o tecla.

### Widgets útiles (`frontend/ui/widget/`)

| Widget | Uso |
|---|---|
| `InfoMessage` | Aviso. `timeout = n` lo cierra solo. |
| `ConfirmBox` | Sí/No: `ok_text`, `ok_callback`, `cancel_text`, `cancel_callback`. |
| `InputDialog` | Texto. `buttons = {{ {text, callback, is_enter_default} }}`, `dialog:getInputText()`, `dialog:onShowKeyboard()`. |
| `ButtonDialog` | Lista de botones en filas: `buttons = { {btn, btn}, {}, {btn} }` (`{}` = separador). |
| `Menu` | Lista paginada a pantalla completa. `item_table = {{text, mandatory, callback}}`. |
| `TextViewer` | Texto largo con scroll. |
| `MultiInputDialog`, `SpinWidget`, `CheckButton`, `Notification`… | |

Se muestran con `UIManager:show(w)` y se cierran con `UIManager:close(w)`.

**Ojo con `Menu`**: su `onMenuSelect` por defecto **cierra el menú** tras el callback.
Para navegar dentro hay que heredar (`Menu:extend{}`) y sobrescribir `onMenuSelect`.
La flecha "volver" de abajo aparece si defines `onReturn`, y se activa cuando `#self.paths > 0`.
`switchItemTable(titulo, items)` cambia el contenido sin crear otro widget.

### Ajustes persistentes

```lua
local LuaSettings = require("luasettings")
self.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/miplugin.lua")
self.settings:readSetting("clave", valor_por_defecto)
self.settings:saveSetting("clave", valor); self.settings:flush()
G_reader_settings:readSetting("download_dir")  -- ajustes globales
self.ui.doc_settings                           -- ajustes del libro abierto
```

### Red

- `NetworkMgr:runWhenOnline(fn)`: si no hay WiFi, la activa o pregunta, y después ejecuta `fn`.
- HTTP con LuaSocket/LuaSec: `socket.skip(1, http.request{ url, sink = ltn12.sink.table(t) })`.
  **Es bloqueante**: muestra un `InfoMessage` y llama a `UIManager:forceRePaint()` antes,
  para que se vea.
- Timeouts: `socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)`
  y, al terminar, `socketutil:reset_timeout()`.
- JSON: `require("json").decode(texto, JSON.decode.simple)` o `require("rapidjson")`.
- Para trabajos largos sin congelar la interfaz: `Trapper:dismissableRunInSubprocess(fn)`
  (Biblioteca usa `biblioteca_jobs`, que lanza un proceso aparte y devuelve el resultado).

### Abrir un libro

```lua
if self.ui.document then self.ui:switchDocument(path)  -- desde el lector
else self.ui:openFile(path) end                        -- desde el FileManager
```

### Utilidades

`util.getSafeFilename(nombre, carpeta)`, `util.makePath(dir)`, `util.htmlToPlainTextIfHtml`,
`util.urlEncode`, `util.trim`, `require("ffi/util").template("Hola %1", x)` (traducciones con variables),
`lfs.attributes(path, "mode")` (¿existe?), `logger.dbg/info/warn` (salen en `adb logcat`).

## Plugins que quedan

`biblioteca` (el nuestro), `statistics` (lo usa Biblioteca), `gestures`, `hotkeys`, `keepalive`,
`autosuspend`, `autostandby` y `autowarmth`. El resto de los de KOReader se quitó (OPDS, Wallabag, nube,
exportar, vocabulario, editor de texto, perfiles, etc.): el catálogo OPDS y la nube son de Biblioteca
(`biblioteca_opds`, `biblioteca_cloud`). Para aprender cómo se hace un plugin, lo más cercano es
`statistics` (SQLite, eventos de lectura) y el propio `biblioteca.koplugin`.

## Particularidades de la Boox (Onyx)

- Onyx **"congela" automáticamente las apps instaladas por ADB** (`isAutoFreeze`):
  aparece `enabled=3` y "Activity does not exist". Se arregla con
  `adb shell pm enable <paquete>` (ya incluido en `dev.sh` y `koplugin.sh`).
  Para que no vuelva a pasar, desactiva la congelación de esa app en los ajustes de apps de Onyx.
- KOReader rota la pantalla por su cuenta: las coordenadas de `adb shell input tap` cambian
  según la orientación.
- `adb shell input text "..."` escribe en el teclado propio de KOReader.

## Flujo de desarrollo

1. Editar `core/plugins/biblioteca.koplugin/*.lua`.
2. `tests/correr.sh` (módulos, OPDS y sincronización, sin red).
3. `app/compilar.sh dev`, `./boox.sh` y `app/instalar.sh dev` para probar en la Boox (o `./koplugin.sh` para
   copiar solo el plugin sin recompilar).
4. Errores: `adb logcat | grep -iE "KOReader|lua"`.
