-- Lo que debe cumplirse cuando todo se ha asentado (todas las Boox en línea sincronizaron varias
-- veces con la laptop encendida). Devuelve una lista de textos; vacía = todo bien.
local World = require("mundo")
local M = {}

local function has(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end
local function set(list) local s = {} for _, v in ipairs(list) do s[v] = true end return s end

function M.check(w, opts)
    opts = opts or {}
    local bad = {}
    local function fail(fmt, ...) bad[#bad + 1] = string.format(fmt, ...) end
    local model = w.model
    local laptop = (w.mode == "laptop")

    -- el catálogo se lee y tiene la forma esperada
    local f = w.server.files["dav/Biblioteca/biblioteca.json"]
    local catalog = {}
    if f then
        local ok, c = pcall(World.json.decode, f.data)
        if not ok or type(c) ~= "table" then fail("el catálogo no es JSON") else catalog = c end
    end

    local serverKeys = set(w:srvKeys())
    local participating = {}
    for _, name in ipairs(w.order) do if w.devices[name].net ~= "off" then participating[#participating + 1] = w.devices[name] end end

    -- archivos: lo vivo está en la nube y en cada Boox; lo muerto no está en ninguna Boox
    for key in pairs(model.alive) do
        if not serverKeys[key] then fail("PERDIDO: «%s» debería estar en la nube y no está", key) end
        local want = model.content and model.content[key]
        local sf = w.server.files["dav/Biblioteca/" .. key]
        if sf and want and sf.data ~= want then fail("«%s» cambió de contenido en la nube", key) end
        for _, d in ipairs(participating) do
            local should = not model.skip[d.name .. "|" .. key]
            local content = d:content(key)
            if should and not content then fail("«%s» no llegó a la Boox %s", key, d.name) end
            if not should and content then fail("«%s» volvió a la Boox %s aunque se quitó solo de ahí", key, d.name) end
            if content and want and content ~= want then fail("«%s» llegó dañado a %s", key, d.name) end
        end
    end
    for key, why in pairs(model.dead) do
        for _, d in ipairs(participating) do
            if d:has(key) then fail("RESUCITÓ: «%s» (borrado %s) sigue o volvió a la Boox %s", key, why == "laptop" and "en la laptop" or "de todos", d.name) end
        end
        if why == "laptop" and serverKeys[key] then fail("RESUCITÓ: «%s» (borrado en la laptop) volvió a la nube", key) end
    end
    -- nada que no se conozca: ni en la nube, ni en las Boox, ni a medias
    for key in pairs(serverKeys) do
        if not model.alive[key] and model.dead[key] ~= "boox" and not (opts.allowConflicts and key:find("(conflicto", 1, true)) then fail("en la nube hay «%s», que nadie añadió o que se borró", key) end
    end
    for path in pairs(w.server.files) do
        if path:match("%(conflicto") and not opts.allowConflicts then fail("copia de conflicto inesperada: %s", path) end
    end
    for _, d in ipairs(participating) do
        for _, key in ipairs(d:keys()) do
            if not model.alive[key] then fail("la Boox %s tiene «%s», que no debería existir", d.name, key) end
        end
        local parts = io.popen("find '" .. d.dir .. "' -name '*.part' 2>/dev/null"); local left = parts:read("*a"); parts:close()
        if left ~= "" then fail("quedaron .part en %s: %s", d.name, left:gsub("\n", " ")) end
    end

    -- progreso: en el catálogo queda lo leído más recientemente (a la hora verdadera, con relojes desfasados)
    if opts.progress ~= false then
        for key, byDevice in pairs(model.reads) do
            if model.alive[key] and not model.dead[key] then
                local latest, who
                for name, r in pairs(byDevice) do
                    local d = w.devices[name]
                    if d and d:has(key) and d.net ~= "off" and (not latest or r.at > latest.at) then latest, who = r, name end
                end
                local section = key:match("^libros/") and "books" or "study"
                local name = key:gsub("^libros/", ""):gsub("^estudio/", "")
                local entry = catalog[section] and catalog[section][name]
                -- relojes con menos de 2 min de desfase no se corrigen (adrede): lecturas así de cercanas pueden empatar
                local close = false
                for name, r in pairs(byDevice) do
                    local d = w.devices[name]
                    if d and d:has(key) and d.net ~= "off" and latest and latest.at - r.at <= 130 and math.abs((entry and entry.progress or -1) - r.pct) <= 0.0006 then close = true end
                end
                if latest and entry and entry.progress ~= nil and not close and math.abs((entry.progress or 0) - latest.pct) > 0.0006 then
                    fail("progreso de «%s»: el catálogo dice %.3f y lo último que se leyó (en %s) fue %.3f", key, entry.progress, who, latest.pct)
                end
            end
        end
    end

    if laptop then
        -- «Por leer»
        local queued = {}
        local checkQueue = opts.queue ~= false
        for _, e in ipairs(catalog.queue or {}) do queued[e.key] = true end
        for key, on in pairs(model.queue or {}) do
            if checkQueue and on and model.alive[key] and not queued[key] then fail("«Por leer»: falta «%s» en el catálogo", key) end
        end
        for key in pairs(queued) do
            if checkQueue and not (model.queue or {})[key] and model.alive[key] then fail("«Por leer»: «%s» no debería estar", key) end
        end
        local seenKey = {}
        for _, e in ipairs(catalog.queue or {}) do
            if seenKey[e.key] then fail("«Por leer»: «%s» repetido", e.key) end
            seenKey[e.key] = true
        end
        -- subrayados de la laptop en cada Boox
        for key, ids in pairs(model.marks) do
            if model.alive[key] then
                for _, d in ipairs(participating) do
                    if d:has(key) then
                        local present = {}
                        for _, a in ipairs(d:annotations(key)) do if a.lector_id then present[a.lector_id] = true end end
                        for id in pairs(ids) do if not present[id] then fail("el subrayado «%s» de la laptop no llegó a %s (%s)", id, d.name, key) end end
                        for id in pairs(present) do if not ids[id] and w.model.everMarked and w.model.everMarked[key .. "|" .. id] then fail("el subrayado «%s» que la laptop quitó sigue en %s", id, d.name) end end
                    end
                end
            end
        end
        -- subrayados de las Boox en el catálogo: la suma de lo que tiene cada Boox con el documento
        local docs = {}
        for _, d in ipairs(participating) do
            for _, key in ipairs(d:keys()) do
                if model.alive[key] and key:match("%.pdf$") then
                    docs[key] = docs[key] or 0
                    for _, a in ipairs(d:annotations(key)) do if not a.lector_id then docs[key] = docs[key] + 1 end end
                end
            end
        end
        for key in pairs((catalog.annotations or {})) do if model.alive[key] then docs[key] = docs[key] or 0 end end
        for key, own in pairs(docs) do
            if not model.skip_any or true then
                local published = (catalog.annotations or {})[key] or {}
                local removedHere = false -- quien quitó el libro de su Boox deja publicados sus subrayados
                for k in pairs(model.skip) do if k:match("|" .. key:gsub("%p", "%%%0") .. "$") then removedHere = true end end
                if #published < own or (#published > own and not removedHere) then
                    fail("subrayados de «%s»: las Boox suman %d y el catálogo %d", key, own, #published)
                end
            end
        end
    end
    -- reposo: con todo asentado, otra ronda no debe cambiar nada en la nube (el catálogo sí se reescribe en cada
    -- sincronización para anotar `updated`/`updated_by`; eso no cuenta como cambio)
    if opts.idempotent ~= false then
        local function view()
            local out = {}
            for path, f in pairs(w.server.files) do
                local data = f.data
                if path:match("biblioteca%.json$") then
                    local ok, c = pcall(World.json.decode, data)
                    if ok and type(c) == "table" then c.updated, c.updated_by = nil, nil; data = World.json.encode(c) end
                end
                if not path:match("%.anterior$") and not path:match("/%.catalogo/") then out[path] = data end
            end
            return out
        end
        local before = view()
        for _, d in ipairs(participating) do d:sync(laptop and "auto" or "manual:libros"); if not laptop then d:sync("manual:estudio") end end
        local after, changed = view(), {}
        for path, data in pairs(after) do if before[path] ~= data then changed[#changed + 1] = path end end
        for path in pairs(before) do if after[path] == nil then changed[#changed + 1] = path end end
        table.sort(changed)
        if #changed > 0 then fail("no hay reposo: otra ronda cambió la nube (%s)", table.concat(changed, ", ")) end
    end
    return bad
end

return M
