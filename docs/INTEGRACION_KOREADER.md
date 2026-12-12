# Integrar nuestros cambios en el núcleo de KOReader

`core/` ya es nuestro (ver NOTAS_KOREADER.md), pero casi todo lo que cambia la interfaz sigue
viviendo en el plugin `biblioteca.koplugin` como **parches en caliente** sobre el código de
KOReader. Funcionan, pero cada parche es una costura: puede fallar en silencio (hay `pcall` y
vuelta al original), hay que mantener reglas de «cuándo aplica» y a veces se ve el original un
instante (el explorador de archivos al volver de un libro).

## Parches actuales y su sitio natural en el núcleo

| Parche en el plugin | Qué hace | Dónde iría en `core/frontend` | Qué se gana |
|---|---|---|---|
| `biblioteca_dialogs_restyle` (`Class.new` de InfoMessage, ConfirmBox, Notification, ButtonDialog) | Cambia los avisos de KOReader por los nuestros si «encajan» | `ui/widget/{infomessage,confirmbox,notification,buttondialog}.lua` pasan a ser los nuestros | Sin reglas `fits`, sin `pcall`, sin «sale el original»; todos los avisos con el mismo estilo |
| Arranque: Biblioteca tapa el `FileManager` (`main.lua`, `hideExplorer`) | Abre nuestra pantalla encima del explorador | `apps/filemanager/filemanager.lua` / `reader.lua`: arrancar y volver de un libro directo a Biblioteca | **Quita de raíz el parpadeo** del menú antiguo; arranque más rápido |
| `biblioteca_footer` (`paintTo` de la barra) | Dibuja la barra de estado a nuestro estilo | `apps/reader/modules/readerfooter.lua` | Una sola implementación; sin sustituir métodos por instancia |
| `biblioteca_menu`, `biblioteca_options` (leen las tablas del menú y de `ConfigDialog`) | Menú completo y ajustes de página con nuestra interfaz | `ui/widget/touchmenu.lua`, `configdialog.lua` | Los cuadros de valor (SpinWidget, RadioButtonWidget…) con el mismo diseño; sin traducir tablas |
| `biblioteca_reader_search`, `biblioteca_selection` (`onShowFindAllResults`, `onShowHighlightMenu`, `showDict`) | Búsqueda, menú de subrayado y diccionario propios | `readersearch.lua`, `readerhighlight.lua`, `readerdictionary.lua` | Sin interceptar métodos; menos fragilidad |
| `biblioteca_buttons` (`input.handleKeyBoardEv`) | Botones laterales | `device/android/device.lua` / `device/input.lua` | Sin envolver el manejador de teclas |
| `biblioteca_boox` (refresco por JNI) | Refresco completo de Boox | `device/android/` + `ffi/framebuffer` | El refresco deja de ser un parche sobre `Screen` |
| `biblioteca_marks` (`getPageBoxesFromPositions`) | Subrayados traídos de la laptop | `document/` | Menor; se puede dejar en el plugin |

Lo que **se queda en el plugin** (es producto, no parche): Biblioteca (pantallas, catálogos, estudio),
sincronización, papelera, actualizaciones.

## Coste y riesgo

- Un cambio en `core/frontend` **no se prueba en segundos**: `koplugin.sh` solo copia el plugin. Hace
  falta `app/compilar.sh dev` (contenedor podman, varios minutos con 8 GB) y reinstalar. Por eso se
  agrupa en tandas.
- Las pruebas (`tests/cargar.lua`, `tests/globales.lua`) cargan el plugin; hay que extenderlas para
  cargar también los widgets del núcleo que cambiemos.
- Al ser un fork sin seguimiento de KOReader, tocar el núcleo no añade deuda de actualización que
  no tengamos ya (`core/` no se actualiza solo).

## Orden propuesto

1. **Arranque y vuelta de un libro directo a Biblioteca** (arregla el parpadeo de raíz).
2. **Diálogos** (los cuatro widgets) y cuadros de valor que faltan (SpinWidget, DoubleSpinWidget,
   RadioButtonWidget, MultiConfirmBox).
3. **Barra de estado** y **menús/ajustes** (touchmenu, configdialog).
4. Búsqueda, subrayado, diccionario.
5. Botones laterales y refresco de Boox.

Cada tanda: mover el código al núcleo, borrar el parche del plugin, probar en la Boox, y comprobar
que `tests/correr.sh` sigue verde.

## Estado

- **Tanda 1 (hecha):** arranque y vuelta de un libro directo a Biblioteca con `FileManager.on_shown`.
- **Tanda 2 (hecha):** cuadros de valor (`Spin`, `DoubleSpin`, `Radio`, `Multi`) y interruptores. Los cuatro avisos
  (InfoMessage, ConfirmBox, Notification, ButtonDialog) **se quedan** con el mecanismo de `Class.new`:
  mover sus archivos al núcleo no daba ninguna ventaja (las mismas piezas de dibujo viven en el plugin) y
  sí un riesgo de romper los ~90 usos.
- **Tanda 3 (hecha, con ajuste):** barra de estado con `ReaderFooter.skin` (núcleo). El menú completo y los
  ajustes de página **no necesitan cambio en el núcleo**: ya leen las tablas de KOReader sin parchear
  ningún método, y se abren desde nuestro panel, no desde el `TouchMenu`.
- **Tanda 4 (hecha):** búsqueda (resultados e ir a resultado), menú de subrayado y ficha de diccionario/Wikipedia
  con `skin` en el núcleo. Verificado en la Boox (APK 1081): búsqueda, lista de resultados y barra de navegación.
- **Tanda 5 (hecha, con ajuste):** botones laterales con `Input.key_filter` (núcleo; verificado en APK 1083: volumen
  abajo/arriba pasa y vuelve de página). El refresco de Boox (`biblioteca_boox.lua`) se queda en el plugin: envuelve
  tres métodos del framebuffer de Android, solo toca esa instancia y moverlo al núcleo no reduce riesgo.
