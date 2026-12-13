# Encuadre de PDF: lo aprendido de 26 documentos

Se midieron los 26 PDF que había en la Boox (hasta 100 páginas de cada uno, solo lectura, copias en el portátil).
Sirve de base para `biblioteca_framing.lua` («Encuadrar este libro»).

| Tipo | Ejemplos | Qué pasa | Qué conviene |
|---|---|---|---|
| Papers y apuntes digitales | Attention, LoRA, Doersch, Deep Learning, Vygotsky | Márgenes grandes (7–19 % por lado) y muy regulares | Una sola caja para todo el libro; el zoom gana 1,15–1,5× |
| Libros limpios pero irregulares | Este dolor no es mío, Novelas ejemplares, Networks | El recorte automático por página hace saltar la letra (en Networks, 45 % de los pasos de página cambian >10 %) | Caja del libro, con valores distintos para impares y pares |
| Escaneos | Fujimori (13 tamaños de página), Darwin, Orwell | Los tamaños varían: una caja fija en puntos no sirve | Recorte automático por página con limpieza (modos «Escaneado») |
| Libros con diseño | Túpac Yupanqui | Bilingüe a dos columnas, láminas a toda página, portadillas grises, banda gris, brújula, pestaña semicircular en el borde | Caja del libro con las páginas de texto (11–89 % del ancho) |

## Qué engañaba a la medición

- Bandas grises a sangre, marcos y reglas largas (se descartan las columnas/filas casi enteras de tinta).
- Números de página y cabeceras cortas en los bordes de arriba/abajo.
- Texto lateral girado (tira estrecha y pobre en tinta).
- **Pestañas o marcas pegadas al borde** (el semicírculo del lomo del Túpac): en las impares daba 100 % y en las pares 0 %.
- **Láminas y fotos a sangre**: mucha más tinta oscura que una página de texto; no definen el cuerpo.
- Letra capital grande: a 50 ppp el texto pequeño sale tan claro que solo contaba la capital → se mide a 80 ppp.
- Con ~16 páginas por paridad, el percentil 3 es en la práctica el mínimo; se usa 5/95 y 2 % de holgura (un pie de foto llegaba al 90,5 % cuando el texto corrido acababa en el 89 %).

## Límites

- Las láminas a sangre que quedan fuera de la caja pueden perder un borde. KOReader permite una caja por página
  concreta (`bbox[pagina]`), pero medir las 448 páginas llevaría demasiado; queda como mejora.
- Medir un libro con páginas grandes puede tardar hasta ~45 s, pero va página a página en el bucle de KOReader
  (sin bloquear: antes la pantalla se congelaba y Android mostraba «no responde»). Si el tamaño de página varía
  (escaneos) se rechaza al instante, sin pintar páginas.

## Escaneos grandes y «no responde»

El PDF de Fujimori (JPX de 1900×3226 px por página) tarda 2–4 s en pasar de página (4 s con recorte automático, 2 s con
«Página original»); si se pulsa rápido, las teclas se encolan y Android muestra «no responde» a los 5 s. La memoria no
es el problema (la app usa ~135 MB). Para esos libros conviene «Abrir en el lector de Boox» (NeoReader).
