-- Simulación de la sincronización: escenarios con nombre y recorridos al azar.
-- uso: luajit simulacion.lua [escenarios|azar|todo] [semillas]       (por defecto: todo, 25 semillas)
local HERE = (arg[0]:match("^(.*)/[^/]*$") or ".")
package.path = HERE .. "/sim/?.lua;" .. package.path
local World = require("mundo")
local Inv = require("invariantes")

local which, seeds = arg[1] or "todo", tonumber(arg[2] or os.getenv("SEMILLAS") or 25)
local failures, total, passed = {}, 0, 0
local results = {}

local filter = os.getenv("FILTRO")
local backend = os.getenv("BACKEND") -- "real": contra el servidor de Obsidian (ver sim/mundo.lua)
local function clock() local h = io.popen("date +%s.%N"); local v = tonumber(h:read("*a")); h:close(); return v end
local verbose = os.getenv("VERBOSO")
local slow = {}
local function run(name, opts, body)
    if filter and not name:find(filter, 1, true) then return end
    if backend == "real" then
        -- contrato con el servidor REAL de Obsidian: solo lo que tiene sentido con él (laptop; no la nube que sobrescribe,
        -- ni lo que manipula el servidor en memoria)
        if opts.mode == "nube" or name:find("descarga que", 1, true) then return end
        opts = setmetatable({ backend = "real" }, { __index = opts })
    end
    total = total + 1
    local w = World.new(opts)
    local extra = {}
    local function expect(cond, text) if not cond then extra[#extra + 1] = text end end
    local t0 = os.time()
    local c0 = clock()
    if verbose then io.stdout:write("  … " .. name .. "\n"); io.stdout:flush() end
    -- vigilante: si una prueba pasa del límite se corta y dice dónde estaba (y las últimas peticiones)
    local limit = tonumber(os.getenv("LIMITE") or 30)
    debug.sethook(function()
        if clock() - c0 > limit then
            debug.sethook()
            error(string.format("TIEMPO AGOTADO (%d s). Últimas peticiones:\n    %s", limit, table.concat(w.trace or {}, "\n    ")), 0)
        end
    end, "", tonumber(os.getenv("CUENTA") or 1000000))
    local ok, err = xpcall(function() body(w, expect); w:settle(opts.rounds or 4) end, debug.traceback)
    debug.sethook()
    local problems = {}
    if not ok then problems[1] = "ERROR: " .. tostring(err) else
        for _, p in ipairs(extra) do problems[#problems + 1] = p end
        local after = Inv.check(w, opts.check or {})
        for _, p in ipairs(after) do problems[#problems + 1] = p end
    end
    local took = clock() - c0
    slow[#slow + 1] = { name = name, t = took, req = w.requests }
    w:close()
    results[#results + 1] = { name = name, ok = #problems == 0, problems = problems, log = w.actionLog, seconds = took, requests = w.requests, trace = w.trace }
    if #problems == 0 then passed = passed + 1; print("  ok    " .. name .. ((os.time() - t0) > 3 and ("  (" .. (os.time() - t0) .. " s)") or ""))
    else
        print("  FALLA " .. name)
        for _, p in ipairs(problems) do print("          - " .. p) end
        if os.getenv("TRAZA") then print("          últimas peticiones:\n            " .. table.concat(w.trace or {}, "\n            ")) end
        failures[#failures + 1] = name
    end
end

if which == "escenarios" or which == "todo" then
    print("== escenarios")
    require("escenarios")(run, World)
end
if which == "azar" or which == "todo" then
    print("== recorridos al azar (" .. seeds .. " semillas)")
    require("azar")(run, World, seeds)
end

local out = os.getenv("PANEL_JSON")
if out then
    local json = require("json")
    local f = io.open(out, "w"); f:write(json.encode(results)); f:close()
end
table.sort(slow, function(a, b) return a.t > b.t end)
print(); print("las más lentas:")
for i = 1, math.min(5, #slow) do print(string.format("  %5.2f s  %4d peticiones  %s", slow[i].t, slow[i].req or 0, slow[i].name)) end
print()
print(string.format("%d de %d pasan, %d fallos", passed, total, #failures))
if #failures > 0 then os.exit(1) end
