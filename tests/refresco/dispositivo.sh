#!/usr/bin/env bash
# Pruebas de refresco en la Boox real (app «dev» instalada y Boox despierta). Dos partes:
#  1. CONTRATO con el sistema de Boox: las constantes y métodos de ViewUpdateHelper/EInkHelper que usamos
#     existen y valen lo esperado. Si una actualización del sistema los cambia, falla aquí y no en uso.
#  2. TECLADO: con el modo rápido la onda que llega al panel es la 1 (DU) y la primera respuesta es al
#     menos un 25 % más rápida que sin él (medido: ~43 %). Sin él, la onda es la 16.
# Uso: tests/refresco/dispositivo.sh      Sale con 0 si todo está bien.
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")/../.."
S="192.168.100.45:$(cat .boox_port)"; A="adb -s $S"; PKG=dev.boox.lector.dev
fallos=0
ok() { echo "ok    $1"; }
mal() { echo "FALLA $1"; fallos=$((fallos + 1)); }

# ---------- 1. contrato ----------
T=$(mktemp)
cat > "$T" <<'LUA'
local V, E = Boox.VIEW_UPDATE, Boox.EINK_HELPER
for _, n in ipairs({ "UI_DU_MODE", "UI_GU_MODE", "UI_GC4_MODE", "UI_A2_PERFORMANCE_MODE", "UI_DEFAULT_MODE",
    "UI_REGAL_MODE", "UI_REGAL_PLUS_MODE", "UI_GC_MODE", "UI_GCC_MODE", "UI_DEEP_GC_MODE", "UI_DU_QUALITY_MODE",
    "UI_A2_QUALITY_MODE", "UI_DU4_MODE", "SCHEME_NORMAL", "SCHEME_KEYBOARD" }) do
    out("const", n, Boox.constant(V, n))
end
for _, m in ipairs({ "isInFastMode", "isInNormalMode", "supportRegal" }) do out("bool", m, select(2, Boox.call(V, m, "()Z"))) end
for _, m in ipairs({ "getAppScopeRefreshMode", "getScrollingRefreshMode", "getGcInterval" }) do out("int", m, select(2, Boox.call(E, m, "()I"))) end
-- métodos que llamamos: que existan (devuelven true) aunque no hagan nada visible
out("existe", "applyGCOnce", (Boox.call(V, "applyGCOnce", "()V")))
out("existe", "clearTransientUpdate", (Boox.call(V, "clearTransientUpdate", "(Z)V", true)))
out("existe", "waitForUpdateFinished", (Boox.call(V, "waitForUpdateFinished", "()V")))
LUA
$A push "$T" /sdcard/koreader/sonda.lua >/dev/null; rm -f "$T"
$A shell rm -f /sdcard/koreader/sonda.out
$A shell am force-stop $PKG; $A shell am start -n $PKG/org.koreader.launcher.MainActivity >/dev/null 2>&1; sleep 20
SAL=$($A shell cat /sdcard/koreader/sonda.out | tr -d '\r')
esperado() { # clase nombre valor
  if grep -qP "^$1\t$2\t$3\$" <<<"$SAL"; then ok "contrato: $2 = $3"; else mal "contrato: $2 debería ser $3 y es «$(grep -P "^$1\t$2\t" <<<"$SAL" | cut -f3)»"; fi
}
esperado const UI_DU_MODE 1; esperado const UI_GU_MODE 2; esperado const UI_GC4_MODE 3
esperado const UI_A2_PERFORMANCE_MODE 4; esperado const UI_DEFAULT_MODE 5; esperado const UI_REGAL_MODE 6
esperado const UI_REGAL_PLUS_MODE 9; esperado const UI_GC_MODE 98; esperado const UI_GCC_MODE 107
esperado const UI_DEEP_GC_MODE 108; esperado const UI_DU_QUALITY_MODE 2305; esperado const UI_A2_QUALITY_MODE 2308
esperado const UI_DU4_MODE 2312; esperado const SCHEME_NORMAL 1; esperado const SCHEME_KEYBOARD 2
esperado bool supportRegal true
esperado existe applyGCOnce true; esperado existe clearTransientUpdate true; esperado existe waitForUpdateFinished true
grep -q "^bool.isInNormalMode" <<<"$SAL" && ok "contrato: se puede consultar el modo actual" || mal "contrato: no se puede consultar el modo actual"

# ---------- 2. teclado ----------
med() { tests/refresco/medir_teclado.sh "$1" 8 2>&1; }
SIN=$(med "lua:require('ui/widget/virtualkeyboard').on_visible=nil"); CON=$(med base)
primera() { sed -n 's/.*primera_respuesta=\([0-9]*\) ms.*/\1/p' <<<"$1"; }
ondas() { grep -o "onda [0-9]*" <<<"$1" | sort | uniq -c | sort -rn | head -3 | tr '\n' ' '; }
P_SIN=$(primera "$SIN"); P_CON=$(primera "$CON")
if [[ -z "$P_SIN" || -z "$P_CON" ]]; then mal "teclado: no se pudo medir (sin=«$SIN» con=«$CON»)"
else
  echo "      primera respuesta: sin modo rápido ${P_SIN} ms, con modo rápido ${P_CON} ms"
  [[ $((P_CON * 100)) -le $((P_SIN * 75)) ]] && ok "teclado: el modo rápido responde al menos un 25 % antes" || mal "teclado: la mejora es menor del 25 % (${P_SIN} → ${P_CON} ms)"
  grep -q "onda 16" <<<"$SIN" && ok "teclado: sin modo rápido la onda es la 16" || mal "teclado: sin modo rápido se esperaba la onda 16 ($(ondas "$SIN"))"
  OTRAS=$(grep -E "^ *[0-9]+ ms" <<<"$CON" | grep -vc "onda 1 ")
  [[ "$OTRAS" -eq 0 ]] && ok "teclado: con modo rápido todas las teclas llegan con la onda 1 (DU)" || mal "teclado: $OTRAS tecla(s) no llegaron con la onda 1"
fi
$A shell rm -f /sdcard/koreader/sonda.lua
echo; [[ $fallos -eq 0 ]] && echo "refresco en dispositivo: todo bien" || { echo "$fallos comprobación(es) fallan"; exit 1; }
