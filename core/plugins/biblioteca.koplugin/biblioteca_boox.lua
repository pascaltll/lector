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
local logger = require("logger")

local Boox = {}

local ok_android, android = pcall(require, "android")
local CLASS = "android/onyx/ViewUpdateHelper"
local broken = not (ok_android and android and android.jni and android.app)

--- Llama a un método estático sin argumentos (firma "()V"). Devuelve true si funcionó.
local function callStatic(method)
    if broken then return false end
    local ok, res, msg = pcall(function()
        return android.jni:context(android.app.activity.vm, function(jni)
            local env = jni.env
            local function failed()
                if env[0].ExceptionCheck(env) ~= 0 then
                    env[0].ExceptionClear(env) -- si no se limpia, la siguiente llamada JNI cierra la app
                    return true
                end
                return false
            end
            local cls = env[0].FindClass(env, CLASS)
            if failed() or cls == nil then return false, "no existe " .. CLASS end
            local mid = env[0].GetStaticMethodID(env, cls, method, "()V")
            if failed() or mid == nil then
                env[0].DeleteLocalRef(env, cls)
                return false, "no existe " .. method
            end
            env[0].CallStaticVoidMethod(env, cls, mid)
            local err = failed()
            env[0].DeleteLocalRef(env, cls)
            if err then return false, method .. " lanzó una excepción" end
            return true
        end)
    end)
    if ok and res then return true end
    broken = true
    logger.warn("Biblioteca: refresco de Boox no disponible:", ok and msg or res)
    return false
end

--- ¿Se puede limpiar la pantalla con el sistema de Boox?
function Boox.available() return not broken end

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
