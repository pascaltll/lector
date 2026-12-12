-- Pruebas (sin dispositivo) de la lógica de refresco rápido al escribir: biblioteca_boox.lua
-- Boox.typing(true|false) lleva la cuenta de teclados abiertos y solo cambia el modo del panel al
-- pasar de 0 a 1 y de 1 a 0. Se corre con tests/correr.sh.
local raiz = os.getenv("BOOX_RAIZ") or "."
package.path = raiz .. "/core/plugins/biblioteca.koplugin/?.lua;" .. package.path
package.preload["logger"] = function() return { warn = function() end, info = function() end } end
local Boox = require("biblioteca_boox") -- en el portátil no hay Android: el módulo queda «roto» y se usa el sustituto

local fallos, total = 0, 0
local function check(cond, msg) total = total + 1; if not cond then fallos = fallos + 1; print("FALLA: " .. msg) end end

local llamadas
local function sustituto(consts)
    llamadas = {}
    Boox._backend.call = function(clase, metodo, firma, ...)
        llamadas[#llamadas + 1] = { metodo = metodo, firma = firma, arg = (...) }
        return true
    end
    Boox._backend.constant = function(_, nombre) return consts and consts[nombre] end
end
local function vaciar() Boox.typingAllowed = function() return true end; Boox._reset() end

-- 1. Un teclado: al abrir se aplica DU; al cerrar se quita.
sustituto(); vaciar(); llamadas = {}
check(Boox.typing(true) == true, "abrir devuelve activo")
check(#llamadas == 1 and llamadas[1].metodo == "applyTransientUpdate" and llamadas[1].arg == 1, "abrir aplica DU (1 por defecto)")
check(llamadas[1].firma == "(I)V", "firma de applyTransientUpdate")
check(Boox.typing(false) == false, "cerrar devuelve inactivo")
check(#llamadas == 2 and llamadas[2].metodo == "clearTransientUpdate" and llamadas[2].arg == true, "cerrar quita el modo")

-- 2. Dos teclados anidados: el modo solo cambia con el primero y el último.
sustituto(); vaciar(); llamadas = {}
Boox.typing(true); Boox.typing(true)
check(#llamadas == 1, "el segundo teclado no vuelve a aplicar")
Boox.typing(false)
check(#llamadas == 1 and Boox.typingActive(), "cerrar uno de dos mantiene el modo")
Boox.typing(false)
check(#llamadas == 2 and not Boox.typingActive(), "cerrar el último lo quita")

-- 3. Cerrar sin haber abierto no deja la cuenta en negativo ni llama al sistema.
sustituto(); vaciar(); llamadas = {}
Boox.typing(false); Boox.typing(false)
check(#llamadas == 0 and not Boox.typingActive(), "cerrar de más no hace nada")
Boox.typing(true)
check(#llamadas == 1 and Boox.typingActive(), "tras cerrar de más, abrir funciona")
Boox.typing(false)

-- 3b. Con el ajuste apagado no se toca el modo, ni al abrir ni al cerrar; apagarlo con un teclado
-- abierto no impide quitar el modo que sí se aplicó.
sustituto(); vaciar(); llamadas = {}
Boox.typingAllowed = function() return false end
check(Boox.typing(true) == false, "apagado: abrir no activa")
Boox.typing(false)
check(#llamadas == 0, "apagado: no hay llamadas")
Boox.typingAllowed = function() return true end
Boox.typing(true)
Boox.typingAllowed = function() return false end
Boox.typing(false)
check(#llamadas == 2 and llamadas[2].metodo == "clearTransientUpdate", "apagarlo con el teclado abierto igual quita el modo")
Boox.typingAllowed = function() return true end

-- 4. El valor del modo sale del sistema si se puede leer, y si no, 1 (UI_DU_MODE de Onyx).
sustituto({ UI_DU_MODE = 7 }); vaciar(); llamadas = {}
Boox.typing(true); Boox.typing(false)
check(llamadas[1].arg == 7, "usa la constante leída del sistema")
sustituto(nil); vaciar(); llamadas = {}
Boox.typing(true); Boox.typing(false)
check(llamadas[1].arg == 1, "sin constante, usa 1")

-- 5. Invariante con secuencias al azar: apply y clear se alternan, y el estado coincide con la cuenta.
math.randomseed(20261212)
for ronda = 1, 300 do
    sustituto(); vaciar(); llamadas = {}
    local abiertos = 0
    for _ = 1, math.random(1, 40) do
        local abrir = math.random() < 0.5
        abiertos = math.max(0, abiertos + (abrir and 1 or -1))
        local activo = Boox.typing(abrir)
        check(activo == (abiertos > 0), "ronda " .. ronda .. ": activo coincide con la cuenta")
    end
    local esperado = "clearTransientUpdate" -- el último estado dice qué fue la última llamada
    for i, c in ipairs(llamadas) do
        check(c.metodo == (i % 2 == 1 and "applyTransientUpdate" or "clearTransientUpdate"), "ronda " .. ronda .. ": se alternan")
    end
    local ultima = llamadas[#llamadas]
    check((ultima == nil and abiertos == 0) or (ultima ~= nil and (ultima.metodo == "applyTransientUpdate") == (abiertos > 0)),
        "ronda " .. ronda .. ": la última llamada refleja el estado")
end

-- 6. Sin Android (portátil) las llamadas reales no fallan.
local real_ok = pcall(function()
    local m = package.loaded["biblioteca_boox"]
    return m.call("x", "y", "()V")
end)
check(real_ok, "llamar sin Android no lanza error")

print(string.format("refresco: %d comprobaciones, %d fallos", total, fallos))
os.exit(fallos == 0 and 0 or 1)
