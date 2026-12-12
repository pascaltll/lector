-- Comprueba que los módulos de Biblioteca cargan (con KOReader simulado). Se corre con tests/correr.sh.
-- carga cada módulo con KOReader simulado y lista las funciones que exporta
local dir = (os.getenv("BOOX_RAIZ") or ".") .. "/core/plugins/biblioteca.koplugin/"
package.path = dir .. "?.lua;" .. package.path
local magic
local mt = {}
mt.__index = function(t, k) local v = setmetatable({}, mt); rawset(t, k, v); return v end
mt.__call = function() return setmetatable({}, mt) end
mt.__concat = function() return "x" end
mt.__add = function() return 1 end
mt.__mul = mt.__add; mt.__sub = mt.__add; mt.__div = mt.__add; mt.__unm = mt.__add
table.insert(package.loaders, function(name)
    if name:match("^biblioteca_") or name == "main" then return nil end
    return function() return setmetatable({}, mt) end
end)
G_reader_settings, G_defaults = setmetatable({}, mt), setmetatable({}, mt)
local names = {}
for f in io.popen("ls " .. dir):lines() do
    local n = f:match("^(.*)%.lua$")
    if n and n ~= "_meta" then names[#names + 1] = n end
end
local bad = 0
require("biblioteca_ui")
for _, n in ipairs(names) do
    local ok, err = pcall(require, n)
    if not ok then bad = bad + 1; print("FALLA", n, tostring(err):sub(1, 300)) end
end
local out = {}
for _, n in ipairs({ "biblioteca_ui", "biblioteca_reader", "biblioteca_store", "biblioteca_cloud", "biblioteca_kit",
    "biblioteca_selection", "biblioteca_dialogs", "main" }) do
    local m = package.loaded[n]
    if type(m) == "table" then
        for k, v in pairs(m) do if type(v) == "function" then out[#out + 1] = n .. "." .. tostring(k) end end
    end
end
table.sort(out)
local f = io.open(arg[1], "w"); f:write(table.concat(out, "\n"), "\n"); f:close()
print("módulos: " .. #names .. "  fallan: " .. bad .. "  funciones exportadas: " .. #out)

if bad > 0 then os.exit(1) end
