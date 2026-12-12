# Refresco de la pantalla (tinta) en la Boox Go Color 7

Qué hace la app con los modos de refresco, qué ofrece el sistema de Boox, qué se midió y qué se decidió.
Todo lo de aquí está medido en el aparato real (Go Color 7, Android 12, firmware 4.2) con las
herramientas de `tests/refresco/`, salvo lo marcado como **no medido**.

## 1. Cómo funciona (lo que descubrimos)

1. **KOReader no ve la tinta.** En este modelo `android.isEink()` es falso: los modos de refresco de
   KOReader (`ui`, `partial`, `fast`, `full`, `flashui`…) acaban todos en `_updateWindow()` (volcar la
   ventana a Android) y **no llegan al panel**. Da igual qué tipo pida un widget.
2. **Quien decide la onda es el sistema de Boox**, por app: la capa `SDM` de SurfaceFlinger recibe cada
   volcado y lo manda al panel con una onda (*waveform*) elegida según la configuración de la app y el
   modo transitorio activo. Hoy nuestra app corre con el modo «automático» (`UI_DEFAULT_MODE = 5`).
3. **Lo único que forzábamos** era la limpieza completa (`applyGCOnce` + `repaintEverything`).
4. Boox esconde (`hidden API`) dos clases con mucho más control. Se llaman por JNI desde Lua
   (ver `biblioteca_boox.lua`; ART las permite porque la llamada viene de un hilo nativo):

| Clase (`android/onyx/…`) | Qué da |
|---|---|
| `ViewUpdateHelper` | Modo **transitorio** al momento: `applyTransientUpdate(modo)` / `clearTransientUpdate(bool)`; `applyAppScopeUpdate`, `applySysScopeUpdate`; `switchToA2Mode`, `toggleA2Mode`, `enableRegal`, `enableDither`, `setGrayscaleMode`, `setUpdateScheme(esquema)`, `setEpdTurbo`, `setGcRefreshInterval`, `waitForUpdateFinished`, `applyGCOnce`, `repaintEverything`, consultas `isInFastMode`… |
| `optimization/EInkHelper` | Configuración **persistente por app**: `getAppScopeRefreshMode`, `getScrollingRefreshMode`, `getTurbo`, `getGcInterval`, `getAntiFlicker`, `getDitherThreshold`, `getBwMode`, `getMonoLevel`, `getUserMode`, `getEnhance`… (y sus `set…`) |

Valores reales leídos del aparato (los fija `tests/refresco/dispositivo.sh`):

| Modo (`ViewUpdateHelper.UI_*`) | Valor | | Esquema (`SCHEME_*`) | Valor |
|---|---|---|---|---|
| `DU` | 1 | | `NORMAL` | 1 |
| `GU` | 2 | | `KEYBOARD` | 2 |
| `GC4` | 3 | | `SCRIBBLE` | 3 |
| `A2_PERFORMANCE` | 4 | | `APPLICATION_ANIMATION` | 4 |
| `DEFAULT` (automático) | 5 | | `SYSTEM_ANIMATION` | 5 |
| `REGAL` / `REGAL_PLUS` | 6 / 9 | | | |
| `GC` / `GCC` / `DEEP_GC` | 98 / 107 / 108 | | | |
| `DU_QUALITY` / `A2_QUALITY` / `DU4` | 2305 / 2308 / 2312 | | | |

Estado de la app al medir: modo de la app = 5, modo al desplazar = 2, intervalo de GC = 20, antiparpadeo = 10,
`supportRegal` = sí, `isInFastMode` = no.

## 2. Cómo se mide (y qué NO se puede medir)

**Fuente de verdad:** el registro del sistema. Cada actualización que llega al panel deja una línea
`SDM: update_to_display … waveform_mode = N, update_mode = M, Rect[…], flags = F`. Eso dice **qué onda** se
usó, si fue parcial (`update_mode 0`) o completa (`1`) y las banderas (`0x20` = completa, `0x1000` =
Regal-D, `0x100000` = completa con limpieza). Con la hora de cada toque se saca la latencia.

Ondas observadas: **16** = automática/Regal a color (la de siempre), **1** = DU (rápida, 1 bit),
**2** = GC16 (limpieza completa).

Herramientas (en `tests/refresco/`):

| Archivo | Para qué |
|---|---|
| `medir_teclado.sh <modo\|base\|lua:…> [teclas]` | Abre un cuadro de texto estándar, escribe N teclas y mide latencia y onda por tecla. `lua:` ejecuta código antes (para forzar mandos). `VERBOSO=1` muestra cada actualización |
| `escenarios.sh` (`FORZAR=N`) | Recorre pestañas, listas, abrir libro, pasar página y panel; anota onda y 1ª respuesta. `FORZAR` fija un modo en todo el recorrido para comparar |
| `dispositivo.sh` | Las pruebas de dispositivo: contrato con el sistema + comparación A/B del teclado |
| `modos.lua` | Pruebas sin dispositivo de la lógica del modo rápido (entran en `tests/correr.sh`) |
| sonda (`biblioteca_sonda.lua`) | Solo en la app «dev»: ejecuta `/sdcard/koreader/sonda.lua` una vez al arrancar, con `Boox` y `out()`; la salida va a `/sdcard/koreader/sonda.out` |

**Lo que NO se puede medir desde el portátil:** la calidad de imagen (fantasmas, contraste, color) y la
duración real de la onda en el panel. `waitForUpdateFinished` no sirve de cronómetro (devuelve en ~2 ms
si Boox ya fusionó la actualización con otra, o en 300–650 ms en otras; sin patrón por modo). Las capturas
(`screencap`) muestran el búfer, no el panel. La calidad hay que juzgarla a ojo.

Las latencias incluyen ~100 ms constantes de la inyección del toque por `adb`; sirven para **comparar**, no
como valor absoluto.

## 3. Resultados

### 3.1 Teclado (cada tecla), mismo escenario, 3 rondas

| | Primera respuesta | Última respuesta | Onda | Actualizaciones/tecla |
|---|---|---|---|---|
| Modo normal (antes) | 202–220 ms | 202–220 ms | 16 | 1 |
| **DU mientras hay teclado** | **118–125 ms (−43 %)** | 182–190 ms (−13 %) | **1** | 3 (rápidas, ~30 ms entre sí) |

Con DU el panel marca la tecla enseguida (la primera respuesta es mucho más rápida); el carácter ya escrito
llega algo antes que antes. Son 3 actualizaciones por tecla porque KOReader repinta tres veces (tecla,
campo, resalte); en modo normal Boox las fusiona en una.

### 3.2 Mandos probados con el teclado (ninguno salvo DU cambia nada)

| Mando | Resultado |
|---|---|
| `applyTransientUpdate(1)` DU, y `X_DU` (16777217) | **onda 1, ~130 ms** |
| `UI_GU` (2), `GC4` (3), `DEFAULT` (5), `REGAL` (6), `REGAL_PLUS` (9) | igual que el normal: onda 16, ~230 ms. El sistema los trata como «automático» |
| `setUpdateScheme(KEYBOARD)` | sin efecto solo; junto con DU, igual que DU |
| `enableRegal(false)`, `setEpdTurbo(3)`, `setDebouncerTransientUpdateMode(1)`, `enableBWMode(true)` | sin efecto (onda 16, ~230 ms) |
| `A2_PERFORMANCE` (4), `A2_QUALITY`, `DU_QUALITY`, `DU4`, `MONO_A2`, `X_A2` | tras una actualización inicial, **no aparecen más líneas `SDM` por tecla**: van por otra vía que este registro no muestra. **No medido**; no se usa |

### 3.3 Otras acciones (normal frente a DU forzado en todo; incluye ~100 ms de adb)

| Acción | Normal | DU forzado |
|---|---|---|
| Pestaña Mis libros / Ajustes / Inicio | 270–281 ms | 184–196 ms |
| Lista: página siguiente | 247 ms | 170 ms |
| Abrir libro | 227 ms | 188 ms |
| Pasar página leyendo | 476–492 ms | 273–365 ms |
| Abrir el panel de lectura | 307 ms | 161 ms |

DU gana 40–150 ms en todo, pero **no se aplica fuera del teclado** por lo que cuesta:
- Después de DU el sistema hace una limpieza **completa con destello** (onda 2, banderas `100020`); sin DU la
  limpieza que hace es la suave (`1000`). En el teclado es una sola al terminar de escribir; en pestañas
  y listas sería continua.
- DU es 1 bit: las **portadas pierden el color** y el texto de lectura pierde el suavizado.

## 4. Qué se aplicó a la app

- **Teclado rápido** (`Boox.typing`, gancho `VirtualKeyboard.on_visible` en el núcleo): al abrirse el
  primer teclado se aplica DU (`applyTransientUpdate(UI_DU_MODE)`) y al cerrarse el último se quita
  (`clearTransientUpdate(true)`). Se lleva la cuenta de teclados abiertos; solo cambia de 0 a 1 y de 1 a 0.
  El valor sale del sistema (`UI_DU_MODE`), con 1 si no se pudiera leer. Si Boox no ofrece la clase, el módulo
  se desactiva solo y la app sigue como antes.
- **Ajuste «Teclado rápido»** (Ajustes → KOReader; por defecto, sí): se consulta al abrir el primer teclado;
  apagarlo con un teclado abierto no impide quitar el modo que sí se aplicó.
- Pruebas: 7 654 comprobaciones sin dispositivo (cuenta de teclados anidados, cierre de más, valor por
  defecto, ajuste apagado, 300 secuencias al azar) y 3 mutaciones del código detectadas; en el aparato,
  contrato con el sistema (19 comprobaciones) y la comparación A/B del teclado.

## 5. Ideas pendientes (con la medida que las respaldaría)

1. **Menos repintados por tecla.** Con DU salen 3 actualizaciones por tecla; si KOReader repintara una vez
   (sin resaltar la tecla o fusionando campo y tecla) bajaría la última respuesta, que es la que mejora poco.
2. **Pasar página leyendo.** DU baja ~200 ms pero destruye la calidad del texto. Opción posible: un
   «modo lectura rápida» como ajuste, no por defecto. Falta decidir con la vista cuánta calidad se pierde.
3. **Listas largas sin portadas** (Ajustes, menús de KOReader, resultados de búsqueda): candidatas a DU o al
   modo de desplazamiento, con la limpieza suave al terminar. Hay que probar si evitamos el destello `100020`.
4. **A2 / DU4 en animaciones y barras de progreso:** no medible con este registro; se necesitaría otra
   señal (p. ej. cámara) antes de adoptarlo.
5. **Configuración persistente por app** (`EInkHelper.set…`, p. ej. `setScrollingRefreshMode`, `setGcInterval`):
   cambia el ajuste del usuario en Boox de forma permanente; solo con su permiso y devolviéndolo.

## 6. Cómo investigar algo nuevo

1. Escribe en `/sdcard/koreader/sonda.lua` lo que quieras probar (usa `Boox.call(clase, método, firma, args…)`
   y `Boox.constant(clase, campo)`; firmas `()V`, `(I)V`, `(Z)V`, `()I`, `()Z`).
2. Reinicia la app «dev» (`tests/refresco/medir_teclado.sh "lua:…"` lo hace por ti) y lee
   `/sdcard/koreader/sonda.out` y las líneas `SDM` del `logcat`.
3. Los métodos existentes salen de `framework.jar` de la propia Boox
   (`adb exec-out cat /system/framework/framework.jar`, `classes2.dex`/`classes3.dex`).
4. Si algo mejora y es seguro, añade su prueba a `tests/refresco/` y apúntalo aquí.
