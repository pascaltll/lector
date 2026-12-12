--[[--
Refresco de la tinta a través del sistema de Boox.

En la Go Color 7, KOReader no reconoce la tinta (android.isEink() = false): sus
modos de refresco no llegan al panel. Boox sí ofrece, dentro de Android, la clase
`android.onyx.ViewUpdateHelper` (la usa su propio sistema), que habla directamente
con SurfaceFlinger:

    applyGCOnce()          el próximo refresco será completo (GC: limpia fantasmas)
    repaintEverything()    vuelve a pintar toda la pantalla

El sistema hace las dos seguidas para limpiar la pantalla. Se llaman por JNI desde
Lua (el puente `android.jni` de KOReader). Son métodos que Android oculta a las
apps, pero desde un hilo nativo sin código Java debajo ART no puede saber quién
llama y lo permite. Todo va protegido: si algo falla (otro modelo, otra versión
del sistema), se desactiva y no se vuelve a intentar.
--]]
local ffi = require("ffi")
local logger = require("logger")

local Boox = {}

local ok_android, android = pcall(require, "android")
local CLASS = "android/onyx/ViewUpdateHelper"
local broken = not (ok_android and android and android.jni and android.app)

-- Clases de Android de Boox (en framework.jar). Todos los métodos que usamos son estáticos.
local VIEW_UPDATE = "android/onyx/ViewUpdateHelper"   -- modos de refresco al momento
local EINK_HELPER = "android/onyx/optimization/EInkHelper" -- configuración de refresco por app

--- Llama a un método estático. `sig` es la firma JNI, p. ej. "()V", "(I)V", "(Z)V", "()I".
-- Argumentos: enteros o booleanos. Devuelve `true, valor` si funcionó (valor solo para I/Z)
-- o `false, motivo`. Un fallo desactiva todo el módulo (otro modelo, otra versión del sistema).
local function call(class, method, sig, ...)
    if broken then return false, "no disponible" end
    local args = { ... }
    local ok, res, val = pcall(function()
        return android.jni:context(android.app.activity.vm, function(jni)
            local env = jni.env
            local function failed()
                if env[0].ExceptionCheck(env) ~= 0 then
                    env[0].ExceptionClear(env) -- si no se limpia, la siguiente llamada JNI cierra la app
                    return true
                end
                return false
            end
            local cls = env[0].FindClass(env, class)
            if failed() or cls == nil then return false, "no existe " .. class end
            local mid = env[0].GetStaticMethodID(env, cls, method, sig)
            if failed() or mid == nil then
                env[0].DeleteLocalRef(env, cls)
                return false, "no existe " .. method .. sig
            end
            -- JNI espera `int`: en una llamada variádica LuaJIT pasaría un número de Lua como
            -- `double`, así que hay que envolverlo (y los booleanos van como 0/1).
            for i, v in ipairs(args) do
                if type(v) == "boolean" then v = v and 1 or 0 end
                args[i] = ffi.new("int", v)
            end
            local ret = sig:sub(-1)
            local out
            if ret == "V" then env[0].CallStaticVoidMethod(env, cls, mid, unpack(args))
            elseif ret == "I" then out = tonumber(env[0].CallStaticIntMethod(env, cls, mid, unpack(args)))
            elseif ret == "Z" then out = env[0].CallStaticBooleanMethod(env, cls, mid, unpack(args)) ~= 0
            else env[0].DeleteLocalRef(env, cls); return false, "retorno no soportado: " .. ret end
            local err = failed()
            env[0].DeleteLocalRef(env, cls)
            if err then return false, method .. " lanzó una excepción" end
            return true, out
        end)
    end)
    if ok and res then return true, val end
    broken = true
    logger.warn("Biblioteca: refresco de Boox no disponible:", ok and val or res)
    return false, ok and val or res
end

--- Lee una constante entera estática (p. ej. ViewUpdateHelper.UI_REGAL_MODE). nil si no existe.
local function constant(class, field)
    if broken then return nil end
    local ok, res = pcall(function()
        return android.jni:context(android.app.activity.vm, function(jni)
            local env = jni.env
            local cls = env[0].FindClass(env, class)
            if cls == nil or env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env); return nil end
            local id = env[0].GetStaticFieldID(env, cls, field, "I")
            if id == nil or env[0].ExceptionCheck(env) ~= 0 then
                env[0].ExceptionClear(env); env[0].DeleteLocalRef(env, cls); return nil
            end
            local v = tonumber(env[0].GetStaticIntField(env, cls, id))
            env[0].DeleteLocalRef(env, cls)
            return v
        end)
    end)
    return ok and res or nil
end

Boox.call, Boox.constant = call, constant
local backend = { call = call, constant = constant } -- las pruebas lo cambian (Boox._backend)
Boox._backend = backend
Boox.VIEW_UPDATE, Boox.EINK_HELPER = VIEW_UPDATE, EINK_HELPER

local function callStatic(method) return call(VIEW_UPDATE, method, "()V") end

--- Refresco rápido mientras se escribe (teclado en pantalla).
-- Medido en la Go Color 7 (docs/REFRESCO.md): con el modo normal cada tecla llega al panel con la
-- onda 16 (~220 ms); con DU (UI_DU_MODE) llega con la onda 1 (~130 ms). DU es blanco y negro de
-- baja calidad: solo se usa con el teclado, nunca al leer ni con portadas. `applyTransientUpdate`
-- afecta a toda la app hasta `clearTransientUpdate`, así que se lleva la cuenta de cuántos
-- teclados hay abiertos y solo se cambia al pasar de 0 a 1 y de 1 a 0.
local typing, applied = 0, false
local function typingMode()
    return backend.constant(VIEW_UPDATE, "UI_DU_MODE") or 1 -- 1 es el valor de Onyx; por si no se pudiera leer
end

--- ¿Está permitido el modo rápido? (ajuste del usuario). main.lua lo sustituye. Se consulta solo
-- al abrirse el primer teclado: si luego se cambia el ajuste, ese teclado sigue como empezó.
Boox.typingAllowed = function() return true end

--- `true` al abrirse un teclado, `false` al cerrarse. Devuelve si el modo rápido está activo.
function Boox.typing(visible)
    local before = typing
    typing = math.max(0, typing + (visible and 1 or -1))
    if before == 0 and typing == 1 then
        if Boox.typingAllowed() then
            backend.call(VIEW_UPDATE, "applyTransientUpdate", "(I)V", typingMode())
            applied = true
        end
    elseif before == 1 and typing == 0 and applied then
        backend.call(VIEW_UPDATE, "clearTransientUpdate", "(Z)V", true)
        applied = false
    end
    return applied
end

function Boox.typingActive() return applied end

--- Solo para pruebas: vuelve al estado inicial (ningún teclado abierto, modo sin aplicar).
function Boox._reset() typing, applied = 0, false end

--- Limpia la pantalla entera (refresco completo de Boox). Devuelve true si se pudo.
function Boox.clean()
    if not callStatic("applyGCOnce") then return false end
    return callStatic("repaintEverything")
end

--- Solo marca que el próximo refresco sea completo (lo dispara lo siguiente que se pinte).
function Boox.cleanNext()
    return callStatic("applyGCOnce")
end

--- Hace que los refrescos con limpieza de KOReader ("full", "flashui", "flashpartial")
-- lleguen de verdad a la tinta: antes de volcar la ventana se pide a Boox que ese
-- volcado sea completo (GC). Solo si la zona es grande (≥ 35 % de la pantalla): un menú
-- pequeño que se cierra no debe hacer destellar todo. Así funcionan también la limpieza
-- cada N páginas al leer y «Limpiar pantalla».
local MIN_AREA = 0.35
function Boox.install()
    if Boox._installed or broken then return end
    local Screen = require("device").screen
    if not Screen then return end
    Boox._installed = true
    for _, name in ipairs({ "refreshFullImp", "refreshFlashPartialImp", "refreshFlashUIImp" }) do
        local orig = Screen[name]
        Screen[name] = function(self, x, y, w, h, d)
            local area = (w or 0) * (h or 0)
            local total = self:getWidth() * self:getHeight()
            if name == "refreshFullImp" or (total > 0 and area >= total * MIN_AREA) then
                Boox.cleanNext()
            end
            return orig(self, x, y, w, h, d)
        end
    end
end

return Boox
