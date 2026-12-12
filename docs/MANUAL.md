# Manual de uso: Lector en la Boox

Para quien usa la app. Si quieres tocar el código, mira [HANDOFF.md](HANDOFF.md).

## Qué es

**Lector** es la app de lectura y estudio de la Boox Go Color 7. Junto con su plugin **Biblioteca** te deja:

- buscar y descargar libros y documentos de fuentes legales (dominio público y acceso abierto);
- conectar tus propios catálogos (Calibre, Komga, Kavita, textos.info);
- leer EPUB, PDF, cómics y libros escaneados;
- subrayar, anotar y consultar el diccionario;
- sincronizar libros, progreso y subrayados con tu laptop (Obsidian) o con una nube WebDAV.

## Primeros pasos

1. Descarga el APK desde **Releases** del repositorio de GitHub e instálalo. Hay dos apps que pueden convivir: **Lector** (la de diario) y **Lector dev** (la de pruebas).
2. Abre **Biblioteca** (el icono del lanzador). Se abre en la pestaña **Inicio**.
3. Si Onyx congela la app (aparece un copo de nieve o «Activity does not exist»), desactiva la congelación de Lector en la pantalla de Apps de la Boox.
4. Opcional: pon «Biblioteca» en la barra de abajo de la Boox, en lugar de «Tienda» (Ajustes › Pantalla del sistema › Barra de navegación).

## La pantalla principal

La barra de abajo tiene cuatro pestañas:

| Pestaña | Para qué |
|---|---|
| **Inicio** | «Seguir leyendo», tus libros descargados y descubrir libros por género |
| **Buscar** | Buscar en las fuentes y en tus catálogos |
| **Mis libros** | Todo lo que tienes, con filtros y orden |
| **Ajustes** | Todas las opciones |

Arriba a la derecha, el botón **Estudio →** (o **← Lectura**) cambia de espacio.

### Lectura y Estudio

| | Lectura | Estudio |
|---|---|---|
| Cabecera | Negra | Azul |
| Para | Novelas y libros | Papers, apuntes y slides |
| Carpeta | `Download/Libros` | `Download/Estudio/<Materia>/` |
| Fuentes | Gutenberg, Open Library, Internet Archive, GitHub | arXiv, Open Library, Internet Archive, GitHub |
| Barra | Inicio · Buscar · Mis libros · Ajustes | Inicio · Buscar · Por leer · Notas · Ajustes |

En Estudio los documentos se ordenan por **materia** (una carpeta cada una). La materia marcada en Inicio es donde caen las descargas. Puedes copiar tus propios PDF a esas carpetas y aparecen solos.

## Buscar y descargar

1. Toca **Buscar**, escribe y elige el idioma si hace falta (en Estudio, por defecto, todos).
2. Los resultados salen agrupados por fuente. Toca uno para ver su ficha.
3. **Descargar y leer** lo baja y lo abre. En Estudio también puedes guardar un paper con **+ Por leer** sin descargarlo.

## Tus catálogos (Calibre, Komga, Kavita…)

En Inicio, toca **Mis catálogos ›**. Ahí eliges un servidor o añades el tuyo (la dirección y, si lo pide, usuario y contraseña).

- Puedes **explorar** el catálogo por carpetas, series o autores, y **buscar** dentro de él. Las series muestran su portada cuando el servidor la ofrece.
- Las descargas funcionan con los tres servidores.
- **Cómics en streaming (Kavita, Komga):** se leen página a página sin descargarlos. Toca el borde izquierdo o derecho para cambiar de página y el centro para el menú. Con **Ampliar esta página** (o pellizcando hacia afuera) haces zoom, mueves y giras la imagen. Al cerrar, las páginas temporales se borran.
- **Komga** recuerda por dónde vas: la app le avisa unos segundos después de cada giro y al salir, y marca el cómic como leído al llegar a la última página. Abrir un cómic no cambia lo que Komga ya tenía. Kavita lo anota solo.
- El streaming de Komga solo funciona con cómics CBZ.

## Leer un libro

**Toca el centro de la pantalla** para abrir el panel de lectura:

| Botón | Qué hace |
|---|---|
| Contenidos | El índice del libro |
| Ir a página | Salta a otra página |
| Notas | Tus subrayados y notas de este libro |
| Buscar | Busca dentro del libro |
| Letra | Tamaño, interlineado, márgenes y tipografía |
| Limpiar pantalla | Borra la «estela» de la pantalla e-ink |
| Más opciones | Ajustes avanzados, marcador, información del libro |
| Biblioteca | Vuelve a Biblioteca |

Pasa de página deslizando o con los botones laterales (Ajustes › A tu gusto › Botones laterales cambia cuál avanza).

### Subrayar, anotar y buscar una palabra

Mantén pulsada una palabra y arrastra para seleccionar. Sale un menú con:

- cuatro colores de subrayado con su significado: **Importante**, **Duda**, **Idea**, **Vocabulario**;
- **Subrayar**, **Nota**, **Copiar** y **Buscar**;
- **Diccionario**, que abre la definición (con varios diccionarios y, en Wikipedia, otros idiomas);
- **Traducir**, que abre el traductor de Android.

El diccionario solo funciona si tienes diccionarios instalados en KOReader; si no, dice «Sin resultados» y ofrece traducir.

### PDF de estudio

En Estudio, cada PDF puede abrirse en distintos modos (Ajustar al ancho, Columna a columna, Texto adaptado, Página original). Se cambia en Ajustes › «Cómo abrir papers y slides», o por documento en **Mis estudios › tocar el PDF › Modo de lectura**. Las slides horizontales se ven enteras.

### Libros escaneados

Los PDF escaneados se abren con KOReader y se limpian de la «estela» cada pocas páginas. Ajustes › «Libros escaneados» elige el modo.

## Mis libros

- Filtros: **Todos**, **Leyendo**, **Sin empezar**, **Terminados** (en Estudio, por materia).
- **Orden:** recientes, título, autor, leyendo primero.
- Toca un libro para ver su ficha: **Abrir**, **Seguir** o, si lo leíste en otro dispositivo más adelante, **Continuar en la página N de M**.
- Para quitar un libro tienes **dos acciones distintas** (solo si tienes la nube vinculada):
  - **Quitar de este dispositivo:** libera espacio aquí; el archivo sigue en la nube y no vuelve a bajarse solo.
  - **Borrar de todos:** lo quita de todos tus dispositivos. El archivo no se destruye: pasa a la **papelera**.
- En Estudio, **Mover a otra materia…** cambia el libro de carpeta junto con sus notas.

## Nube y laptop

### Vincular la laptop (recomendado)

1. En Obsidian, activa la sincronización del plugin **Lector** y pulsa **Vincular Boox** (muestra un código de 6 cifras que vale 2 minutos).
2. En la Boox: **Ajustes › Nube (WebDAV) › Mi laptop (Obsidian)**. Busca tu laptop en la red local; escribe el código.
3. Ambos deben estar en la **misma Wi-Fi**.

Una vez vinculada, la sincronización es automática: al abrir Biblioteca, al cerrar un libro y vigilando la lista «Por leer».

### Qué se sincroniza

- Los archivos (`libros/` y `estudio/<materia>/`).
- El catálogo: títulos, estado y progreso.
- Con la laptop: la página donde te quedaste, tus subrayados (y sus borrados), la lista «Por leer» y los PDF a los que la laptop les ha reconocido el texto.

### Progreso entre dispositivos

Gana lo que leíste **más recientemente**. Si en otro dispositivo leíste más adelante, al abrir el libro la Boox te pregunta si quieres **continuar en esa página**. Si la diferencia es pequeña (menos de un 3 %), no pregunta.

### Papelera y protección

- **Ajustes › Nube (WebDAV) › Papelera…** lista lo que se borró «de todos» y permite restaurarlo.
- Si de golpe se tendrían que borrar **más de 5** libros, la Boox no lo hace sola: espera a que lo confirmes.
- Si un libro solo existe en la Boox (nunca llegó a la nube), no se borra.
- Si borras un libro en Obsidian, la Boox lo quita también; si lo recuperas de la papelera de Obsidian, vuelve.

### Otra nube WebDAV

También puedes usar Yandex Disk, Nextcloud, Koofr o un NAS. En ese caso la sincronización es manual (**Mis libros › Sincronizar**) y no incluye posiciones ni subrayados.

## Ajustes

| Sección | Qué tiene |
|---|---|
| **Leer** | Con qué leer, cómo abrir papers y escaneados, limpieza de pantalla, modo de pantalla de la Boox |
| **A tu gusto** | Botones laterales, barra de abajo, pantalla de reposo (una frase tuya, la portada o la de la Boox) |
| **KOReader** | Panel de lectura, barra de estado, estilo de avisos y menús, explorador de archivos |
| **Buscar** | Idioma, fuentes, Mis catálogos, portadas de internet, token de GitHub |
| **La app** | Actualizaciones |
| **Archivos** | Carpeta de descargas, Nube (WebDAV), borrar portadas guardadas, Acerca de |

La app avisa de las versiones nuevas una vez al día, o al tocar **Ajustes › La app › Actualizaciones**.

## Si algo falla

| Síntoma | Qué hacer |
|---|---|
| «No encuentro tu laptop» | Abre Obsidian, activa la sincronización y comprueba que ambos están en la misma Wi-Fi |
| La app no abre («Activity does not exist») | Desactiva la congelación de Lector en las Apps de Onyx |
| La pantalla se ve con «estela» | Panel de lectura › **Limpiar pantalla**, o cambia el modo de pantalla en Ajustes |
| Un libro vuelve a aparecer tras quitarlo | Usa **Quitar de este dispositivo** (no «Borrar de todos») y revisa la Papelera |
| Se giró la pantalla y la app se reinició | Onyx reinicia la app al girar; desactiva la rotación automática |
| El diccionario dice «Sin resultados» | Instala diccionarios en KOReader o usa **Traducir** |
