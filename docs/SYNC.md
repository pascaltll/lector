# Sincronización en la nube: estado y diseño

## Qué hay hoy

Código en `core/plugins/biblioteca.koplugin`: `biblioteca_cloud.lua` (algoritmo), `biblioteca_cloud_dav.lua` (WebDAV), `biblioteca_autosync.lua` (cuándo), `biblioteca_settings_cloud.lua` (ajustes).

- **Transporte:** WebDAV. Sirve la laptop (plugin de Obsidian «lector», carpeta `Biblioteca/` del vault) y cualquier WebDAV (Yandex, Nextcloud, Koofr, NAS).
- **Qué se sincroniza:** archivos (`libros/`, `estudio/<materia>/`), catálogo `biblioteca.json` (metadatos y progreso), y solo con la laptop vinculada: posiciones, subrayados, borrados de subrayados, «Por leer», reemplazo de PDF reconocidos.
- **Cuándo:** automático solo con la laptop (al abrir Biblioteca, al cerrar un documento, vigilando «Por leer» cada 20 s). Con otros WebDAV, manual desde Ajustes.
- **Encontrar la laptop:** descubrimiento en la red local (`Lector.find`). Fuera de casa no hay forma de llegar.
- **Regla actual:** nunca borra; sube lo que solo está en la Boox, baja lo que solo está en la nube; el progreso se queda con el más avanzado.

## Medido (algoritmo real contra un WebDAV de prueba, 585 libros / 130 MB)

| Caso | Resultado |
|---|---|
| Primera sincronización (red local) | 6,7 s, 590 peticiones, una por archivo, en serie |
| Sin cambios | 0,1 s, 5 peticiones |
| 50 libros borrados en la Boox | **los 50 vuelven a bajarse** |
| Error 500 en la subida n.º 300 | aborta todo; quedan 299 subidos y **el catálogo no se guarda** (se pierden progreso y metadatos de esa tanda); el reintento retoma y sube los 286 que faltan |

La escala no es un problema; los huecos son de diseño.

## Huecos (por gravedad)

1. **Sin borrados:** no hay lápidas. Borrar un libro en la Boox para liberar espacio lo resucita en la siguiente sincronización. Tampoco se puede borrar «de todos lados».
2. **Un fallo aborta todo:** `error()` corta la sincronización; el catálogo se escribe solo al final.
3. **Catálogo único sin control de concurrencia:** leer, fusionar y escribir `biblioteca.json` entero sin `If-Match`. Dos dispositivos que sincronicen casi a la vez pisan los cambios del otro (`Cloud.pushMarks` hace lo mismo).
4. **Progreso «el más avanzado gana»:** volver a leer un libro desde el principio nunca baja el progreso; no hay marca de tiempo para saber cuál es el más reciente.
5. **Cambios detectados solo por nombre:** un archivo con el mismo nombre y otro contenido no se actualiza (salvo PDF reconocidos desde la laptop, por `versiones.json`).
6. **Solo en la red local:** el descubrimiento es por LAN. Fuera de casa no hay sincronización.
7. **Sin reporte parcial:** el usuario no ve qué se subió, qué falló ni por qué.
8. **Contraseña del WebDAV en texto plano** en los ajustes del dispositivo.

## Propuesta

1. **Lápidas y papelera.** Dos acciones distintas: «Quitar de este dispositivo» (lápida local: no se vuelve a bajar, sigue en la nube) y «Borrar de todos» (el archivo pasa a `Biblioteca/papelera/`, nunca se destruye; el resto de dispositivos lo quitan).
2. **Un archivo, un error.** Cada subida o bajada se aísla; la sincronización sigue, guarda siempre el catálogo y avisa «subí 560, fallaron 25: …».
3. **Catálogo dividido.** `Biblioteca/meta/<clave>.json` por libro más un índice pequeño. Dos dispositivos casi nunca escriben el mismo archivo; el índice se escribe con `If-Match` (ETag) y se reintenta fusionando si responde 412.
4. **Marcas de tiempo.** Cada grupo de campos (progreso, estado, subrayados) lleva `at` y `by`. Gana el más reciente; si la diferencia de página es grande, la Boox pregunta «continuar en la página N (leída en la laptop)».
5. **Detección por tamaño y fecha** (`getcontentlength` + `getlastmodified`/ETag), no solo por nombre.
6. **Fuera de casa.** Segunda dirección en los ajustes (nombre de Tailscale, `http://nombre-laptop:puerto`): primero se busca en la LAN, si no responde se usa esa. Tailscale cifra el tráfico; no se abre ningún puerto a internet.
7. **Los catálogos OPDS (Komga, Kavita…) no se sincronizan** entre dispositivos por defecto: llevan credenciales.

## Lápidas y papelera (diseño cerrado)

**Principio:** nada destructivo viaja por el protocolo. El servidor de la laptop sigue sin aceptar `DELETE` ni `MOVE` (es una carpeta de tu vault). Borrar «de todos» es **escribir una lápida**; el archivo en la nube no se toca. La papelera es el conjunto de lápidas: restaurar = quitar la lápida, y el archivo vuelve a estar disponible al instante. Vaciarla de verdad se hace en la laptop, con la papelera de Obsidian.

Cada lado escribe solo sus archivos (como el resto de la sincronización), así no hay dos escritores sobre lo mismo:

| Dónde | Quién escribe | Contenido |
|---|---|---|
| `biblioteca.json` → `removed` | las Boox | `"libros/a.epub": { at, by }` |
| `Biblioteca/quitados.json` | la laptop | `"libros/a.epub": { at }` (borrado o movido en Obsidian) |
| ajustes de cada Boox | esa Boox | `applied` (lápidas ya atendidas), `skip` (quitados solo aquí), `pending` (operaciones sin enviar), `confirmed` |

**Dos acciones en la Boox**
- *Quitar de este dispositivo*: se borra el archivo local y la clave entra en `skip`. La nube y los demás no cambian; no se vuelve a bajar. Se deshace con «Volver a bajar».
- *Borrar de todos*: se borra el archivo local y se anota una operación pendiente. En la siguiente sincronización, si el libro está en la nube, se escribe la lápida; si nunca llegó a subirse, no hay nada que ocultar y la operación se descarta.

**Qué hace cada Boox al ver una lápida** (`Removed.plan`)
| Situación | Resultado |
|---|---|
| Tengo el archivo y está en la nube (o la lápida viene de la laptop) | se borra el local |
| Tengo el archivo y **no** hay copia en la nube | se conserva (nunca se pierde la única copia) |
| Ya la atendí y el archivo vuelve a estar aquí (lo descargué otra vez) | cuenta como «volver a añadir»: se quita la lápida y se sube. No usa fechas del archivo, así que no depende de relojes |
| No tengo el archivo | no se baja ni se sube |
| Llegan más de 5 borrados en una sincronización (p. ej. un `git checkout` en el vault) | se retienen y la Boox avisa; no se borra nada hasta confirmarlo en la papelera |

**Papelera de Obsidian (laptop):** al borrar un archivo de `Biblioteca/libros` o `Biblioteca/estudio` en Obsidian se escribe su lápida en `quitados.json` (y se quita si lo recuperas). Un renombrado es «lápida del nombre viejo»: la otra Boox baja el nuevo y quita el viejo. Las lápidas de la laptop no se pueden restaurar desde la Boox (el archivo ya está en la papelera de Obsidian); se recuperan allí.

**Fuera de este diseño:** otros WebDAV (Yandex, Nextcloud) usan las lápidas de `biblioteca.json`; no tienen `quitados.json`.

### Estado

Hecho en la Boox: `biblioteca_removed.lua` (lógica pura), integración en `Cloud.sync`, acciones «Quitar de este dispositivo» / «Borrar de todos» (solo con nube vinculada; sin nube queda el borrado de siempre), mover de materia = renombrar, y la pantalla Ajustes › Nube › Papelera.
Hecho en la laptop (`obsidian-lector`, `src/removed.js`): lápidas al borrar o renombrar en Obsidian y al recuperar. El servidor WebDAV no cambió.

Pruebas: `tests/sync/correr.sh` (22 comprobaciones con dos Boox y la laptop: quitar aquí, borrar de todos, restaurar, volver a añadir, nunca subido, única copia, sin conexión, tope de borrados, lápida de la laptop) y `node test/removed.test.js` en el plugin.

Sin verificar aún en dispositivos reales: la pantalla de la papelera en la Boox y el plugin nuevo en tu Obsidian (el `build` deja el resultado en `dist/`, no toca tu vault).

## Progreso de lectura (diseño cerrado)

Cada ficha de `biblioteca.json` guarda `progress`, `status`, `read_at` (hora de la lectura), `read_on` (nombre, para mostrar) y `read_by` (id único de esa Boox; dos Boox del mismo modelo se llaman igual).

- **Se sube** solo si aquí *te moviste* (cambio de ≥ 0,5 %) desde lo último acordado. Abrir un libro en el 0 % nunca pisa el 80 % de otro lado, y volver a leer desde el principio sí baja el progreso si es más reciente.
- **No se aplica en silencio.** Si otro dispositivo leyó después y la diferencia es de ≥ 3 %, queda una *oferta*; al abrir el libro se pregunta «en <dispositivo> leíste este libro hace 2 h, hasta el 60 %. Aquí vas por el 0 %» con «Seguir en el 60 %» / «Quedarme en el 0 %». Tocar fuera cuenta como quedarse. Sea cual sea la respuesta, no se vuelve a preguntar por esa lectura.
- **Si los dos leyeron sin sincronizar**, gana la hora más reciente.
- **El salto** lo hace `main.lua` con el libro ya abierto (`GotoPercent` / `GotoPage`), por lo que sirve con cualquier formato, también PDF nunca abiertos. Escribir `last_percent` en el archivo de ajustes del libro no funcionó en esta versión de KOReader.
- No hay oferta en libros que se abren con el lector de Boox (guarda su posición aparte).
- **Migración:** las fichas antiguas no tienen `read_at`: nunca generan ofertas, y la primera Boox que lea el libro las reemplaza. Una ficha antigua con más progreso que el local se pierde esa vez.
- Los PDF con la laptop siguen con su lógica de páginas (`biblioteca_position.lua`).
- Estado por Boox (`progress_state`): crece con una entrada por libro leído; no se poda al borrar el libro.

Código: `biblioteca_progress.lua` (decisión pura y estado), `biblioteca_resume.lua` (la pregunta), gancho en `UI:openBook` y `Biblioteca:onReaderReady`. Pruebas: `tests/sync/correr.sh` (14 comprobaciones de progreso, 22 de lápidas).

## Catálogo con varias Boox (diseño cerrado)

**Medido antes de decidir.** Con un gancho que lanza la sincronización de B justo antes de que A escriba, se perdían el progreso y la lápida de B: la carrera era real. Hay cuatro escritores del catálogo en la Boox (`Cloud.sync`, `pushMarks` al cerrar un documento, `syncQueue` cada 20 s con Biblioteca abierta y las operaciones pendientes), así que ocurre incluso con **una sola** Boox.

**Decisión: no dividir en un archivo por libro.** La propuesta inicial (`meta/<clave>.json` + índice) convertía una sincronización de 5 peticiones en cientos (una por libro, o un `PROPFIND` más un ETag local por cada una), cambiaba el formato y obligaba a reescribir cómo Obsidian lee el catálogo, todo para resolver un problema de concurrencia. Se hizo lo que lo resuelve sin eso:

1. **Escritura condicional.** Se lee el catálogo con su `ETag` y se escribe con `If-Match`.
2. **Fusión de tres vías.** Si responde 412 (otro escribió en medio), se vuelve a leer y se aplican *solo nuestros cambios* (base = lo que leímos, nuestro, el de ahora) sobre lo nuevo, y se reintenta (hasta 6 veces). No hay que repetir efectos secundarios de la sincronización.
3. **Reglas de la fusión** (`biblioteca_catalog.lua`, pura y probada):
   - Cada sección (`books`, `study`, `positions`, `annotations`, `epub_marks`, `deleted`, `removed`, `queue`…) se fusiona clave por clave: lo que solo tocó uno se conserva; borrar una clave (restaurar una lápida) también cuenta.
   - Misma ficha de libro: se parte de la de ahora y se aplican los campos que cambiamos; el grupo de progreso (`progress`, `status`, `read_at`, `read_on`, `read_by`) viaja junto y gana el de `read_at` más reciente.
   - Mismo valor en otras secciones: gana la hora más reciente (`time`/`at`) y, si no hay, lo nuestro.
4. **Servidor de la laptop:** sirve el catálogo con `ETag` y rechaza con 412 un `PUT` condicional desfasado. Comprobar y reemplazar es atómico (un candado): 4 escrituras simultáneas con el mismo ETag dan un 201 y tres 412.
5. **Sin ETag** (un WebDAV que no lo soporte): se escribe como antes, sin protección pero sin romper nada.
6. **Se rinde** con «no se pudo guardar el catálogo (412)» si el catálogo cambia en los 6 intentos; el archivo nunca queda corrupto.

El formato de `biblioteca.json` no cambia: Obsidian lo sigue leyendo igual.

Pruebas: `tests/sync/correr.sh` (lápidas 22, progreso 14, carreras 8, fusión 11, sin ETag 1) y `node test/server.test.js` del plugin. Las carreras también se ejecutaron contra el servidor real del plugin.

Límite: en una fusión donde dos dispositivos cambian la **misma** lista de subrayados de un documento a la vez, gana la última escritura (no se mezclan los subrayados uno a uno).

## Orden de trabajo

1. Pruebas automáticas del algoritmo con el arnés (servidor WebDAV mínimo + `Cloud.sync` real) para cada hueco, antes de cambiarlo.
2. Fallo aislado + catálogo siempre guardado (2).
3. Lápidas y papelera (1).
4. ~~Marcas de tiempo (4)~~ hecho; catálogo con varias Boox (3) hecho con ETag y fusión, sin dividirlo.
5. Segunda dirección por Tailscale (6).
6. Verificación en la Boox con la laptop real.

Compatibilidad: el formato nuevo debe leer el catálogo viejo (`version = 1`) y migrarlo al primer uso; el plugin de Obsidian necesita el cambio correspondiente (lápidas, `meta/`, papelera).

## Robustez (arreglos de diciembre de 2026)

- **Leer el catálogo:** solo un 404 significa «todavía no existe». Cualquier otro fallo (503, 429, JSON cortado) detiene la sincronización sin escribir nada; antes se tomaba por «catálogo vacío» y se escribía encima del de verdad. Lo mismo vale para los JSON de la laptop (`quitados.json`, `laptop.json`…): un fallo de lectura ya no equivale a «vacío».
- **«Por leer»** (`queue`, un arreglo) se fusiona por `key`, no por posición.
- **Descargas:** van a `.part`, se comprueba el tamaño anunciado y ante cualquier corte no queda nada a medias. Las copias `nombre (conflicto …).ext` que guarda la laptop no se bajan como libros.
- **Una sección no tira a la otra:** `estudio` y `libros` devuelven su resultado por separado.
- **Lápida que revive:** si en la laptop borras un libro con lápida de la Boox y luego lo vuelves a poner, la laptop escribe `altas.json` (`{clave: {tomb_at}}`, con la hora de **esa** lápida); si coincide con la del catálogo, la Boox la quita y baja el libro (`Removed.revive`).
- Pruebas: `tests/sync/fallos.lua`.
- **Relojes:** la Boox estima cuánto se adelanta o atrasa el servidor con su cabecera `Date` (se ignora por debajo de 2 min) y publica las horas de lectura y de página ya corregidas (`Dav.skew`). Así una Boox con la hora mal ni gana ni pierde siempre los empates. Las horas de «Por leer» siguen sin corregirse.

> Panorama de todas las pruebas y métricas por versión: [PRUEBAS.md](PRUEBAS.md).

## Simulación (pruebas de todo el sistema)

`tests/sync/simulacion.lua` ejecuta el código REAL de sincronización (Cloud, Catalog, Removed, Progress, Marks,
Annotations, Position, Queue y `Auto.start`) contra un mundo simulado, sin red ni servidor: varias Boox (con
reloj propio y desfasado), la laptop con las reglas del plugin de Obsidian, y una nube WebDAV genérica
(con o sin ETag, que sobrescribe). La red falla a propósito (503, 429, 500, 200 con página de portal, descarga
cortada, 412 por otra Boox escribiendo en medio, wifi apagado, laptop apagada).

- `sim/mundo.lua` el mundo; `sim/invariantes.lua` lo que debe cumplirse al asentarse; `sim/escenarios.lua` casos con
  nombre; `sim/azar.lua` recorridos al azar (una semilla = siempre la misma secuencia).
- Correr: `tests/sync/correr.sh` (lo hace también `tests/correr.sh`). Variables: `SEMILLAS` (60), `PARTES`
  (procesos, máx. 4), `LIMITE` (segundos por prueba antes de cortar, 30), `VERBOSO=1` (nombre de cada prueba al
  empezar), `TRAZA=1` (últimas peticiones al fallar), `FILTRO="texto"` (solo escenarios cuyo nombre lo contenga).
- Una semilla que falla: `SEMILLA=n luajit tests/sync/simulacion.lua azar` (`SINRELOJ=1` iguala los relojes).
  El mensaje trae la lista de acciones; cada prueba lenta o atascada se corta con «TIEMPO AGOTADO» y muestra
  las últimas peticiones. Al final se listan las 5 pruebas más lentas.
- Contra el servidor real de Obsidian: `BACKEND=real luajit simulacion.lua escenarios` (o `tests/sync/contrato.sh`).
- Panel visual (herramienta del repositorio): `tests/sync/panel.sh [semillas] [salida.html]` corre la simulación y
  genera un HTML de un solo archivo (sin servidor) y lo abre. Muestra el resumen, los escenarios (con buscador y
  «solo fallos»), una cuadrícula de semillas, la reproducción paso a paso de la que elijas, los motivos del fallo,
  las últimas peticiones y las pruebas más lentas. `NO_ABRIR=1` no abre el navegador. El HTML lo hace `panel.py`
  a partir del JSON que escribe `simulacion.lua` cuando existe `PANEL_JSON`. Los escenarios con nombre no tienen
  lista de acciones (están en `sim/escenarios.lua`); las semillas sí.

- **Pruebas de las pruebas:** `python3 -I tests/sync/mutantes.py [filtro]` rompe a propósito 15 piezas del plugin
  (una por una, restaurando con git) y exige que la simulación lo note. Un mutante que «sobrevive» es un hueco
  en las pruebas. Hoy se detectan los 15. Si cambias esas líneas, actualiza la lista en el script. Tarda ~8 min.
- Invariante de reposo: con todo asentado, otra ronda de sincronización no debe cambiar nada en la nube.

Errores reales que encontró (ya corregidos): subrayados de dos Boox sobre el mismo PDF se pisaban (ahora cada
elemento lleva `by`), un 200 con HTML al listar la nube se tomaba por «nube vacía», y un «restaurar» viejo
cancelaba un «borrar de todos» más nuevo de otra Boox (ahora `restore` lleva la hora de la lápida vista).

Límites conocidos (no se afirman en las pruebas): «Por leer» es una lista por Boox (con varias gana la última
que sincroniza); borrar en una Boox y volver a poner el libro en la laptop antes de sincronizar → gana el borrado;
un PUT que miente con 200 no se puede detectar; lecturas con menos de 2 min de diferencia pueden empatar (la
corrección de reloj solo actúa por encima de esa tolerancia).
