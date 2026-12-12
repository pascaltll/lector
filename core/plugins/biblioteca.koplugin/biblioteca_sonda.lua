--[[--
Sonda de desarrollo para el refresco de la tinta (solo en la app «dev»).

Si existe /sdcard/koreader/sonda.lua, se ejecuta una vez al abrir Biblioteca con acceso a `Boox`
(llamadas JNI a las clases de refresco de Onyx) y lo que imprima con `out(...)` se guarda en
/sdcard/koreader/sonda.out. Sirve para leer en el aparato real los valores y modos que Boox
ofrece, y medir tiempos, sin recompilar. En la app de producción no hace nada: el nombre del
paquete (de /proc/self/cmdline) tiene que terminar en «.dev».
--]]
local Sonda = {}

local SCRIPT, SALIDA = "/sdcard/koreader/sonda.lua", "/sdcard/koreader/sonda.out"

local function isDev()
    local f = io.open("/proc/self/cmdline", "r")
    if not f then return false end
    local name = f:read("*l") or ""
    f:close()
    return name:match("%.dev$") ~= nil
end

function Sonda.run()
    if not isDev() then return end
    local f = io.open(SCRIPT, "r")
    if not f then return end
    f:close()
    local log = {}
    local env = setmetatable({
        Boox = require("biblioteca_boox"),
        out = function(...)
            local t = {}
            for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
            log[#log + 1] = table.concat(t, "\t")
        end,
    }, { __index = _G })
    local chunk, err = loadfile(SCRIPT)
    if not chunk then log[#log + 1] = "ERROR de sintaxis: " .. tostring(err)
    else
        setfenv(chunk, env)
        local ok, e = xpcall(chunk, debug.traceback)
        if not ok then log[#log + 1] = "ERROR: " .. tostring(e) end
    end
    os.remove(SCRIPT) -- una sola vez
    local o = io.open(SALIDA, "w")
    if o then o:write(table.concat(log, "\n"), "\n"); o:close() end
end

return Sonda
