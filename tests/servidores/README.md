# Pruebas contra servidores reales (a mano)

Necesitan un servidor corriendo, por eso no van en `tests/correr.sh`. Se corren desde la raíz del repo con `BOOX_RAIZ=$PWD`.

- `rastreo.lua URL USUARIO CLAVE [máx]`: recorre todo un catálogo OPDS (Calibre, Komga, Kavita) con `biblioteca_opds` y `biblioteca_http` reales.
- `progreso_komga.lua URL_STREAM USUARIO CLAVE`: envía progreso a un Komga (`URL_STREAM` = dirección de páginas con `{pageNumber}`).
- `auth.lua`: autenticación Basic y Digest contra un servidor de pruebas local.
