-- Detecta nombres sin definir en el plugin: una variable que se usa sin ser local ni importada
-- (un `require` olvidado, un nombre mal escrito) solo falla cuando se ejecuta esa línea.
-- luajit -bl lista cada acceso a una global; aquí se comparan con las que sí existen.
local root = os.getenv("BOOX_RAIZ") or "."
local dir = root .. "/core/plugins/biblioteca.koplugin"
local OK = {}
for name in ([[require ipairs pairs type tostring tonumber pcall xpcall loadfile setfenv error assert select next unpack rawget rawset
    rawequal setmetatable getmetatable math table string os io package coroutine debug utf8 bit loadstring load
    dofile print collectgarbage _G jit arg G_reader_settings G_defaults]]):gmatch("%S+") do OK[name] = true end

local bad, files = {}, 0
local ls = io.popen('ls "' .. dir .. '"/*.lua')
for file in ls:lines() do
    files = files + 1
    local p = io.popen('luajit -bl "' .. file .. '" 2>&1')
    for line in p:lines() do
        local op, name = line:match("(G[GS]ET)%s.-; \"([^\"]+)\"")
        if name and not OK[name] then bad[#bad + 1] = file:match("[^/]+$") .. ": " .. name .. " (" .. op .. ")" end
    end
    p:close()
end
ls:close()
if #bad > 0 then
    table.sort(bad)
    print("Nombres globales sin definir:")
    for _, b in ipairs(bad) do print("  " .. b) end
    os.exit(1)
end
print("globales: " .. files .. " archivos, todos los nombres definidos")
