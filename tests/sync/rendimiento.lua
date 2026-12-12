-- Rendimiento de la sincronización, medido en el simulador (sin red real): lo que importa de verdad son las
-- PETICIONES y los BYTES por sincronización, que son deterministas y comparables entre versiones.
-- Los tiempos de CPU son orientativos (dependen de la máquina). Salida: una línea JSON con las métricas.
-- uso: luajit rendimiento.lua > metricas.json
local HERE = (arg[0]:match("^(.*)/[^/]*$") or ".")
package.path = HERE .. "/sim/?.lua;" .. package.path
local World = require("mundo")
local json = World.json
local out = {}
local function put(id, value, unit, label, lower) out[#out + 1] = { id = id, value = value, unit = unit, label = label, lower = lower ~= false } end
local function cpu(f) local t = os.clock(); f(); return (os.clock() - t) * 1000 end

local function world(n_books, n_study)
    local w = World.new{ mode = "laptop" }
    local A, B = w:device("A"), w:device("B")
    for i = 1, n_books do A:add(string.format("libros/libro%03d.epub", i), string.rep("x", 200)) end
    for i = 1, n_study do A:add(string.format("estudio/Materia%d/doc%03d.pdf", i % 5, i), string.rep("y", 200)) end
    return w, A, B
end

for _, n in ipairs({ 10, 50, 200 }) do
    local w, A, B = world(n, math.floor(n / 2))
    local before = w.requests
    local ms = cpu(function() A:sync() end)
    put("primera_sync_peticiones_" .. n, w.requests - before, "peticiones", "Primera sincronización con " .. n .. " libros y " .. math.floor(n / 2) .. " de estudio")
    put("primera_sync_ms_" .. n, math.floor(ms), "ms CPU", "CPU de la primera sincronización con " .. n .. " libros (orientativo)")
    before = w.requests
    B:sync()
    put("bajada_peticiones_" .. n, w.requests - before, "peticiones", "Otra Boox baja todo (" .. n + math.floor(n / 2) .. " archivos)")
    before = w.requests
    A:sync()
    put("reposo_peticiones_" .. n, w.requests - before, "peticiones", "Sincronización sin cambios con " .. n + math.floor(n / 2) .. " archivos")
    A:read(string.format("libros/libro%03d.epub", 1), 0.5)
    before = w.requests
    A:sync()
    put("un_cambio_peticiones_" .. n, w.requests - before, "peticiones", "Sincronización tras leer un libro (" .. n + math.floor(n / 2) .. " archivos)")
    if n == 200 then
        local f = w.server.files["dav/Biblioteca/biblioteca.json"]
        put("catalogo_bytes_200", #f.data, "bytes", "Tamaño del catálogo con 300 archivos")
        local Catalog = require("biblioteca_catalog")
        local c = json.decode(f.data)
        put("fusion_ms_200", math.floor(cpu(function() for _ = 1, 20 do Catalog.merge(c, c, c) end end)), "ms CPU (20 fusiones)", "Fusionar dos catálogos de 300 archivos (orientativo)")
        local txt = f.data
        put("json_ms_200", math.floor(cpu(function() for _ = 1, 20 do json.encode(json.decode(txt)) end end)), "ms CPU (20 vueltas)", "Leer y escribir ese catálogo (JSON de pruebas; orientativo)")
        local total = 0
        for path, file in pairs(w.server.files) do if not path:match("/libros/") and not path:match("/estudio/") then total = total + #file.data end end
        put("metadatos_bytes_200", total, "bytes", "Archivos de control en la nube (sin libros)")
    end
    w:close()
end

-- varias Boox: coste de que cada una sincronice cuando hay cambios de otra
do
    local w, A, B = world(20, 10)
    local C = w:device("C")
    A:sync(); B:sync(); C:sync()
    local before = w.requests
    for i = 1, 5 do A:read(string.format("libros/libro%03d.epub", i), i / 10); w:tick(60); A:sync(); B:sync(); C:sync() end
    put("ronda_3_boox_peticiones", (w.requests - before) / 5, "peticiones", "Ronda de 3 Boox tras un cambio (media de 5)")
    w:close()
end

-- cargar los módulos de sincronización
do
    local t = os.clock()
    for _, m in ipairs({ "biblioteca_cloud", "biblioteca_catalog", "biblioteca_removed", "biblioteca_progress", "biblioteca_queue" }) do package.loaded[m] = nil; require(m) end
    put("carga_modulos_ms", math.floor((os.clock() - t) * 1000), "ms CPU", "Cargar los módulos de sincronización (orientativo)")
end

io.write(json.encode(out), "\n")
