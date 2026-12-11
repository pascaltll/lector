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
