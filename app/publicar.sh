#!/usr/bin/env bash
# Compila y publica una versión para que la Boox se actualice sola.
# Uso: app/publicar.sh dev|prod "qué cambió"
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
CANAL="${1:?uso: app/publicar.sh dev|prod \"qué cambió\"}"
NOTAS="${2:-}"
BOVEDA="${BIBLIOTECA_BOVEDA:-$HOME/Documents/2027}"
DESTINO="$BOVEDA/Biblioteca/actualizaciones"

app/compilar.sh "$CANAL"
mkdir -p "$DESTINO"
python3 -I - "dist/$CANAL.json" "$DESTINO" "$NOTAS" <<'PY'
import hashlib, json, pathlib, shutil, sys
manifest_file, dest, notes = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
manifest = json.loads(manifest_file.read_text())
apk = manifest_file.parent / manifest["file"]
manifest["sha256"] = hashlib.sha256(apk.read_bytes()).hexdigest()
manifest["notes"] = notes
old = dest / f"{manifest['channel']}.json"
previous = json.loads(old.read_text()).get("file") if old.exists() else None
shutil.copy(apk, dest / apk.name)
# el manifiesto al final: así nunca apunta a un APK a medio copiar
tmp = dest / f".{manifest['channel']}.json"
tmp.write_text(json.dumps(manifest, ensure_ascii=False))
tmp.replace(old)
if previous and previous != apk.name:
    (dest / previous).unlink(missing_ok=True)
print(f"Publicada {manifest['version']} en el canal {manifest['channel']}.")
PY
