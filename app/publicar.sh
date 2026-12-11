#!/usr/bin/env bash
# Publica una versión de Lector en GitHub; la Boox se actualiza desde ahí.
# Uso: app/publicar.sh "qué cambió"      (desde main, con app/VERSION ya subido)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
NOTAS="${1:?uso: app/publicar.sh \"qué cambió\"}"
VERSION="$(cat app/VERSION)"
TAG="v$VERSION"

command -v gh >/dev/null || { echo "Falta GitHub CLI: sudo dnf install gh && gh auth login" >&2; exit 1; }
[[ -s app/REPO ]] || { echo "Falta app/REPO (usuario/repositorio)." >&2; exit 1; }
REPO="$(cat app/REPO)"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "La versión $VERSION ya existe: sube el número en app/VERSION." >&2; exit 1
fi

app/compilar.sh prod
python3 -I - dist/prod.json "$NOTAS" <<'PY'
import hashlib, json, pathlib, sys
f = pathlib.Path(sys.argv[1])
manifest = json.loads(f.read_text())
manifest["sha256"] = hashlib.sha256((f.parent / manifest["file"]).read_bytes()).hexdigest()
manifest["notes"] = sys.argv[2]
f.write_text(json.dumps(manifest, ensure_ascii=False))
PY

git tag "$TAG"
git push origin main "$TAG"
gh release create "$TAG" "dist/lector-$VERSION.apk" dist/prod.json \
  --repo "$REPO" --title "Lector $VERSION" --notes "$NOTAS"
echo "Publicada $VERSION en https://github.com/$REPO/releases"
