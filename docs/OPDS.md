# OPDS: cómo funciona y cómo sustituirlo

Estudio del plugin `core/plugins/opds.koplugin` (2.491 líneas) para reemplazarlo por una
fuente propia dentro de Biblioteca. **Todavía no se ha cambiado nada.**

## Qué es OPDS

Un catálogo OPDS es una página web que describe libros en un formato fijo. Tiene dos
versiones y el plugin entiende las dos:

| Versión | Formato | Quién la usa |
|---|---|---|
| 1.x | XML (Atom) | Gutenberg, Standard Ebooks, textos.info, Calibre |
| 2.0 | JSON | servidores nuevos |

Cada entrada trae título, autor, portada y enlaces. Según el tipo de enlace, la entrada es
un libro (se descarga) o una carpeta (otro catálogo). El catálogo también declara dónde se
busca (OpenSearch o una plantilla con `{searchTerms}`), cuál es la página siguiente y si
pide usuario y contraseña.

## Qué hay dentro del plugin

| Archivo | Líneas | Qué hace | ¿Hay que copiarlo? |
|---|---|---|---|
| `opdsparser.lua` | 111 | Lee el XML (usa `luxl`) | Sí, casi igual |
| `opdsbrowser.lua` | 2.025 | Pantallas, catálogos, descargas, sincronización | Solo una parte |
| `opdspse.lua` | 205 | Leer cómics por streaming (PSE) | No, salvo que lo uses |
| `main.lua` | 145 | Menú, catálogos de fábrica | Solo la lista |

Dentro de `opdsbrowser.lua`:

| Parte | Líneas aprox. | Decisión |
|---|---|---|
| Leer el catálogo y pedirlo con usuario/contraseña, avisos de error | 100 | Copiar |
| Entradas OPDS 1 → libros | 180 | Copiar y adaptar |
| Entradas OPDS 2 → libros | 100 | Copiar y adaptar |
| Encontrar la búsqueda del catálogo | 40 | Copiar |
| Navegar por carpetas, página siguiente | 150 | Decidir (ver abajo) |
| Añadir, editar y borrar catálogos | 300 | Rehacer en Ajustes con nuestro estilo |
| Descargar archivos, elegir nombre y formato | 280 | Ya lo hace `biblioteca_http` y `biblioteca_detail` |
| Lista de descargas y sincronización automática | 400 | No, salvo que lo uses |
| Filtros (facetas), préstamos | 100 | No |

## Qué tiene ya Biblioteca

`biblioteca_sources.lua` define cada fuente con `search(consulta, idioma)` y devuelve libros
con `{ id, title, authors, language, cover_url, formats = { {label, url} } }`. Gutenberg ya
se consulta por su OPDS. Falta: **usuario y contraseña** en `biblioteca_http`.

## Plan de sustitución

1. Copiar el lector XML a `biblioteca_opds.lua`.
2. Una fuente genérica `opds` que recibe `{ nombre, url, usuario, clave }`: descubre la
   búsqueda, pide la página, convierte entradas (1.x y 2.0) a libros.
3. Ajustes → "Mis catálogos": añadir, editar y borrar, con textos.info de ejemplo.
4. Añadir usuario/contraseña a `Http.get` y `Http.download`.
5. Quitar `opds.koplugin` cuando lo anterior funcione.

Estimación: unas 400 líneas nuevas contra 2.491.

## Preguntas abiertas

- ¿Se usa navegar por categorías (carpetas) o basta con buscar?
- ¿Hay un servidor propio (Calibre, Kavita…) con usuario y contraseña?
- ¿Se usan cómics por streaming o la sincronización automática?

## Estado

**Fase A hecha** (`biblioteca_opds.lua`, `biblioteca_settings_catalogs.lua`):
- Lee catálogos OPDS 1.x (Atom) y 2.0 (JSON), con enlaces relativos y varios autores.
- Descubre la búsqueda por OpenSearch o por plantilla (`{searchTerms}`, `{?query}`).
- Usuario y contraseña (Basic) solo hacia el servidor de cada catálogo (`Http.setCredentials`).
- Ajustes → Buscar → «Mis catálogos»: añadir, editar, probar y borrar. Viene textos.info.
- Probado en la Boox con textos.info: buscar, ver la ficha, descargar y abrir el EPUB.

Pendiente: probar contra un Calibre o Kavita reales, navegar por carpetas (fase C),
cómics por streaming (fase B), y rehacer el diálogo de añadir catálogo con nuestro estilo
(hoy usa el de KOReader, igual que el de la nube). La búsqueda lee solo la primera página.

## Servidores de prueba y hallazgos (fases A y B)

Probado con Komga, Kavita y Calibre reales (contenedores en la laptop, de uno en uno por la memoria) y con textos.info.

| Servidor | Dirección del catálogo | Autenticación | Notas |
|---|---|---|---|
| Komga | `http://IP:25600/opds/v1.2/catalog` | Basic (usuario = correo) | La búsqueda devuelve series: se siguen un nivel hasta los libros |
| Kavita | `http://IP:5000/api/opds/<clave>` | Clave dentro de la dirección, sin usuario | Plantilla de búsqueda relativa; antepone un símbolo de lectura a los títulos y repite el libro en «Continue Reading from:» |
| Calibre (calibre-server) | `http://IP:8080/opds` | **Digest** por defecto sin HTTPS | La plantilla `{searchTerms}` va en un enlace `rel="search"`; los usuarios no admiten `@` |

- **Autenticación** (`biblioteca_http.lua`): el cliente no envía nada la primera vez, lee el `401` y elige Digest si el servidor lo ofrece, o Basic. Recuerda la elección por servidor. Las credenciales solo viajan al servidor al que pertenecen, también tras redirecciones.
- **Streaming de cómics (OPDS-PSE)**: el enlace `http://vaemendis.net/opds-pse/stream` trae `{pageNumber}` y el total de páginas (el prefijo del espacio de nombres cambia: `pse:`, `p5:`). Kavita y Komga numeran desde 0. Visor propio (`biblioteca_streaming.lua`): baja cada página en un proceso aparte, prepara las 2 siguientes, borra todo al cerrar y recuerda la última página. Kavita guarda además el progreso por su cuenta al pedir las imágenes.
- Formato de imagen: se decide por los primeros bytes del archivo (el lector de imágenes usa la extensión).

## Explorar catálogos (fase C)

Entrada: Inicio › «Mis catálogos ›» (junto a Descubrir) y «Explorar ›» en los resultados de Buscar. Pantalla `browse` (`biblioteca_browse.lua`):
- Carpetas en lista, libros en la misma cuadrícula que la búsqueda (`UI:bookGrid`), migas de pan y «‹ Subir» (también el botón atrás). Subir no vuelve a pedir la carpeta.
- Cada carpeta se pide en un proceso aparte (`Opds.browse`). Si el servidor anuncia `rel="next"` (probado con Calibre a 2 por página), la página siguiente se añade sola al llegar a la última.
- Un error muestra el motivo y «Reintentar». La ficha de un libro vuelve a la misma carpeta.
- Probado: Komga (raíz › All series › serie › libro, con progreso de streaming), Calibre con Digest (categorías, Newest paginado, error con el servidor apagado).

## Prueba con biblioteca grande

Biblioteca ficticia de 1 096 archivos y 2,3 GB (640 EPUB, 214 PDF, 79 TXT, 163 CBZ en 25 series; ~80 archivos de 8 a 121 MB; nombres con acentos, `&`, `#`, `%`, muy largos), clonando 3 libros reales con otro título, autor, serie e idioma. El generador y los servidores viven fuera del repo (`~/Code/boox_apps/servidor-pruebas`).

Rastreo completo del árbol con el código real (`biblioteca_opds` + `biblioteca_http`), desde la laptop:

| Servidor | Libros | Páginas | Tiempo | Errores |
|---|---|---|---|---|
| Calibre (30 por página) | 1 099 de 1 099 | 396 | 10 s | 0 |
| Komga (20 por página) | 1 021 de 1 021 (sin TXT: no los admite) | 272 | 31 s | 0 |
| Kavita (20 por página) | 938 de 938 (cifra de su propia API) | 729 | 18 s | 0 |

En la Boox: entrar a una carpeta o pasar de página, 1,3–2,3 s; búsqueda dentro de un catálogo, ~4 s; descarga de un EPUB de 27 MB, ~4 s; memoria de la app 51 MB al abrir, ~80 MB tras navegar, 155 MB con cómics de 12 MB por página.

Defectos que salieron y se corrigieron:
- Con 628 series había que pasar ~70 páginas: botón **Buscar** dentro del catálogo, precarga de la siguiente tanda una página antes del final y marcador «3 / 5+».
- Una página de cómic mayor de ~8 MB decodificada no cabe en la caché de imágenes de KOReader y no se dibujaba (el visor mostraba «Cargando…» para siempre): las páginas se cargan con `file_do_cache = false` y el fallo queda en el registro.
- Caché de portadas sin tope: se queda con las 1 200 más recientes (la poda no se ha ejercitado en el dispositivo).

Límites conocidos: con páginas de 12 MB, cada giro tarda 9–20 s (el servidor extrae la página de un CBZ de 121 MB; la red no es el cuello); con cómics normales es instantáneo. Kavita junta como «series» cada archivo de una biblioteca de libros.

## Cierre

`opds.koplugin` de KOReader retirado (2 491 líneas), junto a su entrada en `pluginloader.lua` y en el menú de búsqueda. Verificado en el dispositivo que la app abre y que explorar, buscar, descargar y leer en streaming funcionan sin él.

## Cierre de los tres pendientes

- **Progreso hacia Komga.** Komga *no* anota la página al servirla por PSE (comprobado: sigue sin progreso tras pedir páginas). Se le avisa con `PATCH /api/v1/books/{id}/read-progress` (`{page, completed}`, página de base 1 como el visor). Se envía 4 s después del último giro y, al cerrar, lo último sin esperar; llegar a la última página marca «completado». Abrir el visor **no** envía nada (si no, una Boox recién instalada pisaría con la página 1 el progreso real del servidor). Kavita lo anota solo al servir las páginas, así que no se le envía. La dirección de la API sale de la del streaming (`O.progressEndpoint`; funciona también con Komga detrás de un prefijo). Hace falta `Http.send` (método y cuerpo con la misma negociación Basic/Digest). Probado contra el Komga real: 204, 404 con un libro inexistente y 401 con la contraseña mala; en la Boox, página 5 → «5», última → «completado», salir rápido desde la 2 → «2» y la ficha dice «Continuar en la página 2 de 6».
- **Zoom.** Pellizcar hacia afuera, o «Ampliar esta página» en el menú, abre la página en el visor de imágenes de KOReader (zoom, desplazar, girar, tamaño original). Detalle que costó: el visor de cómics es una ventana modal y KOReader coloca las no modales *debajo*; el zoom necesita `modal = true`.
- **Portadas en las carpetas.** Se leen del feed (Kavita las trae en cada serie). Komga no las pone en OPDS, pero se derivan de `/api/v1/series/{id}/thumbnail` (no en listas como `latest`). Se muestran solo si la mayoría de las carpetas de la lista las tienen (la raíz de Komga y los autores de Calibre quedan como antes) y una miniatura que ya falló (404) deja esa fila sin ella.

Pendiente: seguir en la página que dice el servidor al abrir (hoy solo se envía, no se lee), y que el zoom conserve la página al girar el dispositivo.
