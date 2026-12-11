#!/usr/bin/env bash
# Firma un APK con nuestra clave (la crea la primera vez).   Uso: app/firmar.sh entrada salida
# La clave vive fuera del repositorio. SI SE PIERDE, la app instalada no se puede actualizar.
set -euo pipefail
DIR="${BIBLIOTECA_CLAVES:-$HOME/.config/biblioteca}"
BT="$(ls -d "$HOME"/Android/Sdk/build-tools/* | sort -V | tail -1)"
export JAVA_HOME="${JAVA_HOME:-$HOME/Android/jdk21}"
export PATH="$JAVA_HOME/bin:$PATH"
if [[ ! -f "$DIR/firma.keystore" ]]; then
  mkdir -p "$DIR" && chmod 700 "$DIR"
  (umask 077; head -c 24 /dev/urandom | base64 | tr -d '/+=\n' > "$DIR/firma.clave")
  keytool -genkeypair -keystore "$DIR/firma.keystore" -storetype PKCS12 -alias lector \
    -keyalg RSA -keysize 3072 -validity 20000 -dname "CN=Lector" \
    -storepass:file "$DIR/firma.clave" >/dev/null
  chmod 600 "$DIR/firma.keystore"
  echo "Clave de firma creada en $DIR (haz una copia de esa carpeta)."
fi
"$BT/apksigner" sign --ks "$DIR/firma.keystore" --ks-pass "file:$DIR/firma.clave" --out "$2" "$1"
rm -f "$2.idsig"
