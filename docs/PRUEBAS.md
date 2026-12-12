# Pruebas, métricas e informe de calidad

Todo se lanza desde la raíz del repositorio. Necesita `luajit` y `python3` (y `adb` solo para medir en la Boox).

| Quiero… | Orden | Tarda |
|---|---|---|
| Saber si algo se rompió (antes de cada commit) | `tests/correr.sh` | ~30 s |
| El informe completo de esta versión, con panel | `tests/informe.sh` | ~1 min |
| Lo mismo con más azar y pruebas de mutantes | `tests/informe.sh --completo` | ~10 min |
| Además medir en la Boox conectada | `tests/informe.sh --dispositivo` | +1 min |
| Solo el panel de la simulación | `tests/sync/panel.sh` | ~40 s |

`tests/informe.sh` guarda el resultado en `tests/historial/<versión>-<commit>.json` (estos archivos **sí** se guardan
en git: son las métricas de cada versión) y genera `tests/historial/informe.html` (no se guarda; se abre solo).
Un `-sucio` en el nombre significa que se midió con cambios sin guardar: no lo subas, vuelve a medir tras el commit.

## Qué se mide

| Grupo | Cómo | Qué dice |
|---|---|---|
| **Pruebas** | `tests/globales.lua`, `cargar.lua`, `opds/opds.lua`, `sync/correr.sh` | Nombres sin definir, módulos que cargan, OPDS, lápidas, progreso, carreras, fallos, fusión, sin ETag contra un WebDAV real |
| **Simulación** | `tests/sync/simulacion.lua` | Varias Boox con relojes distintos, laptop y nube genérica; fallos de red; escenarios con nombre y recorridos al azar. Ver [SYNC.md](SYNC.md) |
| **Contrato** (`--completo`) | `tests/sync/contrato.sh` | La Boox simulada habla con el servidor **real** del plugin de Obsidian (node + curl) y la laptop ejecuta su `removed.js` real: comprueba que Boox y laptop se entienden de verdad (ETag, `If-Match`, copias de conflicto, copias de seguridad, lápidas, altas). Necesita el repo privado `obsidian-lector` (`$OBSIDIAN_LECTOR`); si no está, se omite |
| **Mutantes** (`--completo`) | `tests/sync/mutantes.py` | Rompe a propósito 15 piezas del plugin y exige que alguna prueba lo note: mide la calidad de las pruebas |
| **Rendimiento** | `tests/sync/rendimiento.lua` | Peticiones por sincronización (primera, sin cambios, un cambio, 3 Boox), bytes del catálogo, CPU orientativa. Las peticiones y los bytes son **exactos**: si suben entre versiones, algo se volvió más caro |
| **Usabilidad** | `tests/usabilidad.lua` | Revisa el código: mensajes de error en español y sin jerga, textos largos, estilo. **No** sustituye probar con una persona |
| **Código** | `informe.py` | Líneas, archivo más grande, proporción de pruebas por línea de código, tamaño del APK |
| **Dispositivo** (`--dispositivo`) | `adb` | Arranque en frío (mediana de 3) y memoria (PSS) de la app en la Boox |

Las pruebas contra servidores reales (Komga, Kavita, Calibre) están en `tests/servidores/` y se hacen a mano.
Las del plugin de Obsidian viven en el repositorio privado `obsidian-lector` (`npm test`).

## Leer el panel

Pestañas: **Resumen**, **Pruebas**, **Simulación** (escenarios, cuadrícula de semillas y reproducción paso a paso),
**Rendimiento**, **Usabilidad**, **Código**, **Dispositivo**, **Versiones** (tabla comparativa de todas las
mediciones guardadas) y **Cómo leerlo**. En cada métrica la flecha compara con la medición anterior: verde = mejor,
roja = peor (para casi todas, menos es mejor; las excepciones están marcadas con `lower=false`).

## Añadir una métrica

- **Rendimiento:** en `tests/sync/rendimiento.lua` llama a `put(id, valor, unidad, texto)`; el `id` identifica la
  métrica a lo largo de las versiones, no lo cambies.
- **Usabilidad:** en `tests/usabilidad.lua`, igual (`put`) y, si encuentras algo concreto, `finding(tipo, archivo, línea, texto)`.
- **Código / dispositivo:** `code_stats()` y `device_metrics()` en `tests/informe/informe.py`.
- **Una suite nueva:** añade una llamada a `suite_simple` en `suites()` (o un bloque más en `tests/sync/correr.sh`).

## Ganchos de git (una vez por clon)

`tools/instalar-ganchos.sh` activa dos ganchos versionados en `tools/ganchos/`:

- **pre-push:** si lo que subes toca `core/`, `tests/` o `app/`, corre `tests/correr.sh` (~30 s, 30 semillas) y
  cancela el push si algo falla. Cambios solo de documentación no lo disparan. Saltarlo una vez: `git push --no-verify`
  o `SALTAR_PRUEBAS=1 git push`.
- **commit-msg:** rechaza mensajes con `Co-Authored-By: Claude…` o «Generated with Claude Code» (regla fija del proyecto).

## Antes de publicar una versión

1. `tests/informe.sh --completo --dispositivo` con todo guardado en git (sin `-sucio`).
2. Revisa que no haya rojos ni mutantes que sobrevivan y mira la pestaña Versiones: ¿subieron las peticiones?
3. Guarda `tests/historial/<versión>-<commit>.json` en git junto con el cambio de versión.

## Límites

- La simulación usa relojes simulados y, por defecto, un servidor y una laptop **modelados** en `sim/mundo.lua`. Con `BACKEND=real` (prueba de contrato) la Boox habla con el servidor REAL de Obsidian y las reglas de la laptop (lápidas, `altas.json`, libros desaparecidos al abrir) las ejecuta el `removed.js` REAL (`tests/sync/real/laptop.mjs`). Lo único copiado de `main.js` son `trackBook` y `reconcileBooks` (unas 15 líneas): si cambian allí, actualizar `laptop.mjs`. Los eventos de Obsidian (crear/borrar/renombrar) los dispara el simulador a mano.
- El rendimiento se mide en peticiones y bytes, no en segundos de pantalla; el tiempo real depende de la Wi-Fi y de la Boox.
- Usabilidad automática ≠ usabilidad real. Sigue siendo necesario probar la app a mano; un guion está en [MANUAL.md](MANUAL.md).
