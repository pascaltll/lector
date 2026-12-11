# Cómo trabajamos

**Lector** es nuestra app para la Boox: KOReader con nuestro plugin, nombre, logo,
firma y actualizaciones propias.

## Ramas

| Rama   | Para qué                      | App en la Boox                        |
|--------|-------------------------------|---------------------------------------|
| `main` | Lo que usas a diario          | **Lector** (`dev.boox.lector`)        |
| `dev`  | Cambios nuevos, sin garantías | **Lector dev** (`dev.boox.lector.dev`) |

Las dos apps pueden estar instaladas a la vez. Comparten libros, ajustes y
subrayados (la carpeta `koreader/` de la Boox).

## Un cambio, de principio a fin

```bash
git checkout dev
# … editar koreader-plugin/biblioteca.koplugin/ …
./koplugin.sh                 # probarlo en segundos (solo el plugin)
git commit -am "qué cambió"
```

Cuando está probado, pasa a producción:

```bash
git checkout main
git merge dev
# subir el número en app/VERSION (1.0.0 → 1.1.0) y guardarlo en git
app/publicar.sh prod "qué cambió"
git tag v$(cat app/VERSION)
git checkout dev && git merge main
```

La Boox avisa de la versión nueva (una vez al día, o en **Ajustes → La app →
Actualizaciones**). La laptop debe estar con Obsidian abierto y en la misma Wi-Fi.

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
| `app/instalar.sh dev\|prod`    | Instalar ese APK por ADB (la primera vez)        |
| `app/publicar.sh dev\|prod "…"` | Compilar y dejarlo para que la Boox se actualice |

`prod` solo se compila desde `main` y con todo guardado en git.

## Qué cambiamos de KOReader

Todo está en `app/aplicar.py`: identidad, logo, plugin incluido y sin las
actualizaciones oficiales. KOReader se descarga aparte (`../koreader-boox`) en la
versión anotada en `app/UPSTREAM`.

### Pasar a una versión nueva de KOReader

En `dev`: actualizar `../koreader-boox` y sus submódulos, escribir el nuevo commit
en `app/UPSTREAM` y compilar. Si algún cambio ya no encaja, `aplicar.py` dice cuál.

## La clave de firma

Está en `~/.config/biblioteca/`, fuera del repositorio. **Haz una copia.** Sin ella
no se pueden publicar actualizaciones: habría que desinstalar e instalar de nuevo.

## Licencia

KOReader es AGPL-3.0. Para uso propio no hay que hacer nada; si algún día repartes
el APK, hay que publicar también este código.
