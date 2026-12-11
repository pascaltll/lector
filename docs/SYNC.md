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

## Orden de trabajo

1. Pruebas automáticas del algoritmo con el arnés (servidor WebDAV mínimo + `Cloud.sync` real) para cada hueco, antes de cambiarlo.
2. Fallo aislado + catálogo siempre guardado (2).
3. Lápidas y papelera (1).
4. Marcas de tiempo (4) y catálogo dividido con ETag (3).
5. Segunda dirección por Tailscale (6).
6. Verificación en la Boox con la laptop real.

Compatibilidad: el formato nuevo debe leer el catálogo viejo (`version = 1`) y migrarlo al primer uso; el plugin de Obsidian necesita el cambio correspondiente (lápidas, `meta/`, papelera).
