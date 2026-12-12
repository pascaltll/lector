# Cómo trabajamos

**Lector** es nuestra app para la Boox. Nació de KOReader v2026.07.2 y desde ahí es
código propio: se edita directamente.

## Ramas

| Rama   | Para qué                      | App en la Boox                         | Cómo se actualiza          |
|--------|-------------------------------|----------------------------------------|----------------------------|
| `main` | Lo que usas a diario          | **Lector** (`dev.boox.lector`)         | Desde GitHub (Releases)    |
| `dev`  | Cambios nuevos, sin garantías | **Lector dev** (`dev.boox.lector.dev`) | Desde la laptop, por Wi-Fi |

Las dos apps pueden estar instaladas a la vez. Comparten libros, ajustes y
subrayados (la carpeta `koreader/` de la Boox).

## Un cambio, de principio a fin

```bash
git checkout dev
# … editar core/ …
./koplugin.sh                 # probarlo en segundos (solo el plugin)
git commit -am "qué cambió"
# para probar la app entera:
app/compilar.sh dev && app/instalar.sh dev
```

Cuando está probado, pasa a producción:

```bash
git checkout main
git merge dev
# subir el número en app/VERSION (1.1.0 → 1.2.0) y guardarlo en git
app/publicar.sh "qué cambió"       # compila, firma, etiqueta y sube a GitHub
git checkout dev && git merge main
```

La Boox avisa de la versión nueva una vez al día, o al tocar **Ajustes → La app →
Actualizaciones**. Solo necesita Internet.

Antes de publicar: `tests/informe.sh --completo` (ver [PRUEBAS.md](PRUEBAS.md)).

## Si la Boox "congela" la app

Onyx congela apps recién instaladas o cerradas a la fuerza (un copo de nieve en su
icono). En la pantalla de Apps, mantén pulsado el icono de Lector y desactiva la
congelación. Por ADB: `adb shell pm enable dev.boox.lector`.

## Órdenes

| Orden                          | Qué hace                                         |
|--------------------------------|--------------------------------------------------|
| `./boox.sh`                    | Conectar por ADB (encuentra el puerto solo)      |
| `./boox.sh esperar <orden>`    | Esperar a que la Boox vuelva y ejecutar la orden |
| `./koplugin.sh`                | Copiar solo el plugin y reiniciar la app         |
| `app/compilar.sh dev\|prod`    | Compilar y firmar el APK en `dist/`              |
| `app/instalar.sh dev\|prod`    | Instalar ese APK por ADB                         |
| `app/publicar.sh "…"`          | Publicar una versión de producción en GitHub     |

`prod` solo se compila desde `main` y con todo guardado en git.

## Dónde está cada cosa

| Carpeta                              | Qué es                                         |
|--------------------------------------|------------------------------------------------|
| `core/frontend/`                     | Interfaz y menús del lector (Lua)              |
| `core/plugins/biblioteca.koplugin/`  | Biblioteca, estudio, sincronización            |
| `core/platform/android/`             | Parte Android: arranque, permisos (Kotlin)     |
| `core/base/`                         | Motor de PDF y EPUB (C/C++)                    |
| `core/l10n/`                         | Traducciones                                   |
| `app/`                               | Compilar, firmar, instalar y publicar          |
| `lanzador/`                          | La app «Biblioteca» que abre Lector            |

`./koplugin.sh` solo copia el plugin. Un cambio en otra parte de `core/` necesita
`app/compilar.sh dev && app/instalar.sh dev`.

Ya no se reciben cambios de KOReader. Si hace falta una corrección suya, se copia a mano.

## La clave de firma

Está en `~/.config/biblioteca/`, fuera del repositorio. **Haz una copia.** Sin ella
no se pueden publicar actualizaciones: habría que desinstalar e instalar de nuevo.

## Licencia

AGPL-3.0, la misma de KOReader (ver `LICENSE`).
