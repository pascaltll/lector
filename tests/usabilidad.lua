-- Revisiones de usabilidad que se pueden hacer leyendo el código (no sustituyen probar la app con una persona):
--   · los mensajes de error que ve la persona están en español y sin jerga técnica;
--   · textos de botones demasiado largos para una pantalla e-ink;
--   · estilo uniforme (puntos suspensivos, comillas).
-- Salida: JSON { metrics = [...], findings = [...] }. uso: BOOX_RAIZ=<repo> luajit tests/usabilidad.lua
local root = os.getenv("BOOX_RAIZ") or "."
local dir = root .. "/core/plugins/biblioteca.koplugin"
local json = dofile(root .. "/tests/sync/json.lua")
local p = io.popen("ls '" .. dir .. "'/*.lua")
local files = {}
for f in p:lines() do files[#files + 1] = f end
p:close()

local findings, metrics = {}, {}
local function finding(kind, file, line, text) findings[#findings + 1] = { kind = kind, file = file:match("[^/]+$"), line = line, text = text } end

local ENGLISH = { "failed", "cannot", "unable", "invalid", "timeout", "not found", "denied", "unexpected", "could not" }
local JARGON = { "nil", "traceback", "stack", "lua", "exception" }
local errors, english, jargon, buttons, long_buttons, ellipsis3, ellipsisU = 0, 0, 0, 0, 0, 0, 0
for _, f in ipairs(files) do
    local n = 0
    for line in io.lines(f) do
        n = n + 1
        for msg in line:gmatch('error%("([^"]+)"') do
            errors = errors + 1
            local low = msg:lower()
            for _, w in ipairs(ENGLISH) do if low:find(w, 1, true) then english = english + 1; finding("mensaje en inglés", f, n, msg); break end end
            for _, w in ipairs(JARGON) do if low:find("%f[%w]" .. w .. "%f[%W]") then jargon = jargon + 1; finding("jerga técnica", f, n, msg); break end end
        end
        for text in line:gmatch('text%s*=%s*"([^"]+)"') do
            if not text:find("%%") and not text:find("^%s*$") then
                buttons = buttons + 1
                if #text > 40 then long_buttons = long_buttons + 1; finding("texto largo (>40)", f, n, text) end
                if text:find("...", 1, true) then ellipsis3 = ellipsis3 + 1 end
                if text:find("…", 1, true) then ellipsisU = ellipsisU + 1 end
            end
        end
    end
end
local function put(id, value, unit, label, lower) metrics[#metrics + 1] = { id = id, value = value, unit = unit, label = label, lower = lower ~= false } end
put("mensajes_error", errors, "mensajes", "Mensajes de error escritos a mano que puede ver la persona", false)
put("mensajes_en_ingles", english, "mensajes", "…de ellos en inglés")
put("mensajes_con_jerga", jargon, "mensajes", "…de ellos con jerga técnica (nil, traceback…)")
put("textos_ui", buttons, "textos", "Textos de interfaz revisados", false)
put("textos_largos", long_buttons, "textos", "Textos de más de 40 caracteres (difíciles en e-ink)")
put("suspensivos_mezclados", (ellipsis3 > 0 and ellipsisU > 0) and math.min(ellipsis3, ellipsisU) or 0, "textos", "Textos con el estilo de «...» minoritario (mezcla con «…»)")
io.write(json.encode({ metrics = metrics, findings = findings }), "\n")
