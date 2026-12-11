--[[--
Trabajos en segundo plano.

KOReader es de un solo hilo: una petición de red congela la pantalla. Para
evitarlo ejecutamos el trabajo en un proceso hijo (fork, igual que hace
KOReader para re-renderizar libros) y vamos preguntando cada medio segundo si
terminó. El hijo devuelve su resultado escribiendo un JSON en un archivo.
--]]
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
local logger = require("logger")
local rapidjson = require("rapidjson")
local util = require("util")

local Jobs = {}

local dir = DataStorage:getDataDir() .. "/cache/biblioteca"
util.makePath(dir)
Jobs.dir = dir

local counter = 0

local function readResult(path)
    local f = io.open(path, "r")
    if not f then return nil, "el proceso terminó sin resultado" end
    local body = f:read("*a")
    f:close()
    os.remove(path)
    local ok, data = pcall(rapidjson.decode, body)
    if not ok or type(data) ~= "table" then return nil, "resultado ilegible" end
    if not data.ok then return nil, data.err end
    return data.res
end

--- Ejecuta fn() en un proceso hijo. fn debe devolver una tabla serializable.
-- on_done(resultado | nil, error) se llama en el proceso principal.
-- on_tick() (opcional) se llama en cada sondeo, para actualizar progreso.
-- Devuelve un objeto con :cancel().
function Jobs.run(fn, on_done, on_tick)
    counter = counter + 1
    local out = string.format("%s/job_%d_%d.json", dir, os.time(), counter)
    local job = { cancelled = false }

    local pid = ffiutil.runInSubProcess(function()
        local ok, res = pcall(fn)
        local payload = ok and { ok = true, res = res } or { ok = false, err = tostring(res) }
        local encoded_ok, body = pcall(rapidjson.encode, payload)
        if not encoded_ok then body = rapidjson.encode({ ok = false, err = "no serializable" }) end
        local f = io.open(out .. ".tmp", "w")
        if f then f:write(body); f:close(); os.rename(out .. ".tmp", out) end
    end)

    if not pid then
        -- Sin fork (no debería pasar en Android): ejecutar aquí mismo.
        logger.warn("Biblioteca: fork no disponible, ejecutando en primer plano")
        local ok, res = pcall(fn)
        on_done(ok and res or nil, not ok and tostring(res) or nil)
        return job
    end

    local function check()
        if job.cancelled then return end
        if ffiutil.isSubProcessDone(pid) then
            local res, err = readResult(out)
            on_done(res, err)
        else
            if on_tick then on_tick() end
            UIManager:scheduleIn(0.5, check)
        end
    end
    UIManager:scheduleIn(0.3, check)

    function job:cancel()
        self.cancelled = true
        ffiutil.terminateSubProcess(pid)
        UIManager:scheduleIn(1, function() ffiutil.isSubProcessDone(pid) end) -- recoger el proceso
        os.remove(out); os.remove(out .. ".tmp")
    end
    return job
end

return Jobs
