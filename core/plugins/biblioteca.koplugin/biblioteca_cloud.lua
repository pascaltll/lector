--[[--
Sincronización de la biblioteca con una carpeta en la nube por WebDAV.

WebDAV es el estándar que hablan Yandex Disk, Nextcloud, Koofr, Box, pCloud
(de pago), un NAS Synology/QNAP, etc. Estructura en la nube:

    <carpeta>/Biblioteca/
        biblioteca.json   catálogo: metadatos y progreso de lectura de cada libro
        libros/           los archivos (EPUB, PDF…), con el mismo nombre que en la Boox

La sincronización es en los dos sentidos y nunca borra: sube lo que solo está
en la Boox, baja lo que solo está en la nube y fusiona el catálogo.

Todas las funciones son bloqueantes: se llaman desde un proceso hijo (Jobs).
--]]
local ltn12 = require("ltn12")
local rapidjson = require("rapidjson")
local lfs = require("libs/libkoreader-lfs")
local Http = require("biblioteca_http")
local Position = require("biblioteca_position")
local Annotations = require("biblioteca_annotations")
local Marks = require("biblioteca_marks")
local Neo = require("biblioteca_neo")
local Queue = require("biblioteca_queue")
local Removed = require("biblioteca_removed")
local Progress = require("biblioteca_progress")

local Dav = require("biblioteca_cloud_dav")
local joinUrl, dav, ok, locate = Dav.joinUrl, Dav.dav, Dav.ok, Dav.locate
local mkcol, list, put, get = Dav.mkcol, Dav.list, Dav.put, Dav.get

local Cloud = {}

local function replaceChanged(conf, root, catalog, versions, section, local_books, downloaded)
    if type(catalog.versions_applied) ~= "table" then catalog.versions_applied = {} end
    local applied, count = catalog.versions_applied, 0
    for _, b in ipairs(local_books) do
        local key = section .. "/" .. b.name
        local v = versions[key]
        if type(v) == "table" and v.id and applied[key] ~= v.id then
            local url = root .. "/versiones"
            for seg in key:gmatch("[^/]+") do url = url .. "/" .. Http.enc(seg) end
            local tmp = b.path .. ".nuevo"
            -- si algo falla se queda el archivo de antes y se reintenta otra vez
            if pcall(get, conf, url, tmp) and lfs.attributes(tmp, "size") == v.size and os.rename(tmp, b.path) then
                applied[key] = v.id
                count = count + 1
            else
                os.remove(tmp)
            end
        end
    end
    -- lo que se acaba de bajar ya es la versión nueva
    for _, d in ipairs(downloaded) do
        for key, v in pairs(versions) do
            if type(v) == "table" and key:sub(1, #section + 1) == section .. "/"
               and d.path:sub(-(#key - #section)) == key:sub(#section + 1) then
                applied[key] = v.id
            end
        end
    end
    return count
end

--- Un JSON de la carpeta Biblioteca del servidor (tabla vacía si no está).
local function readJson(conf, name)
    local code, _, body = dav(conf, "GET", joinUrl(conf.url, "Biblioteca") .. "/" .. name)
    if ok(code) then
        local okj, data = pcall(rapidjson.decode, body)
        if okj and type(data) == "table" then return data end
    end
    return {}
end

--- Igual, pero si la última dirección conocida no contesta, la busca en la red.
local function readOrLocate(conf, name)
    local answered, data = pcall(readJson, conf, name)
    if answered then return data end
    locate(conf)
    return readJson(conf, name)
end

local function saveCatalog(conf, catalog)
    local json = rapidjson.encode(catalog, { pretty = true, sort_keys = true })
    local code = dav(conf, "PUT", joinUrl(conf.url, "Biblioteca") .. "/biblioteca.json", {
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = #json },
        source = ltn12.source.string(json),
    })
    if not ok(code) then error("no se pudo guardar el catálogo (" .. code .. ")", 0) end
end

--- Comprueba la conexión (y crea las carpetas). Devuelve cuántos libros hay en la nube.
function Cloud.test(conf)
    locate(conf)
    local root = joinUrl(conf.url, "Biblioteca")
    mkcol(conf, root)
    mkcol(conf, root .. "/libros")
    mkcol(conf, root .. "/estudio")
    local n = 0
    for _ in pairs(list(conf, root .. "/libros")) do n = n + 1 end
    return { books = n }
end

--- Sincroniza. `local_books`: lista de { name, path, size, meta } de la Boox.
-- `section`: "libros" (Lectura, carpeta plana) o "estudio" (una subcarpeta por materia;
-- los nombres van como "Materia/archivo.pdf").
-- `rm`: estado de lápidas de esta Boox (ver biblioteca_removed). `result.removal` lo devuelve actualizado.
-- Devuelve { up = {...nombres}, down = { {path, meta}... }, total = n }.
function Cloud.sync(conf, dir, local_books, device, section, queue, rm, prog)
    locate(conf)
    section = section or "libros"
    local key = section == "libros" and "books" or "study"
    local root = joinUrl(conf.url, "Biblioteca")
    local base = root .. "/" .. section
    mkcol(conf, root)
    mkcol(conf, base)

    -- catálogo remoto
    local catalog = { version = 1 }
    local code, _, body = dav(conf, "GET", root .. "/biblioteca.json")
    if ok(code) then
        local okj, data = pcall(rapidjson.decode, body)
        if okj and type(data) == "table" then catalog = data end
    end
    if type(catalog[key]) ~= "table" then catalog[key] = {} end
    local books = catalog[key]

    local remote, folders = list(conf, base)
    if section ~= "libros" then
        -- estudio: los archivos están dentro de cada materia
        remote = {}
        for _, folder in ipairs(folders) do
            for name, size in pairs((list(conf, base .. "/" .. Http.enc(folder)))) do
                remote[folder .. "/" .. name] = size
            end
        end
    end
    local function remoteUrl(rel)
        local parts = {}
        for seg in rel:gmatch("[^/]+") do parts[#parts + 1] = Http.enc(seg) end
        return base .. "/" .. table.concat(parts, "/")
    end
    local made = {}
    local result = { up = {}, down = {}, failed = {} }
    local here = {}

    -- lápidas: lo que se borró «de todos» no se sube, no se baja y se quita de aquí
    local quitados = conf.lector_id and readJson(conf, "quitados.json") or {}
    local ops = Removed.applyOps(rm, catalog, section, remote, device, quitados)
    local present, paths = {}, {}
    for _, b in ipairs(local_books) do present[b.name] = true; paths[b.name] = b.path end
    local tombs = Removed.tombstones(catalog, quitados, section)
    local plan = Removed.plan(tombs, present, remote, Removed.empty(rm), section)
    local gone = {}
    for _, name in ipairs(plan.delete) do
        if os.remove(paths[name]) then gone[name] = paths[name] end
    end
    for _, name in ipairs(plan.readd) do catalog.removed[section .. "/" .. name] = nil end
    local applied = ops.applied
    for key, at in pairs(plan.applied) do applied[key] = at end
    for _, name in ipairs(plan.delete) do
        if not gone[name] then applied[section .. "/" .. name] = nil end -- no se pudo borrar: se reintenta
    end
    result.removal = { done = ops.done, applied = applied, forget = ops.forget, unskip = plan.unskip,
        deleted = {}, held = plan.hold, readded = plan.readd, unrestorable = ops.unrestorable }
    for _, path in pairs(gone) do result.removal.deleted[#result.removal.deleted + 1] = path end
    for _, key in ipairs(plan.forget) do result.removal.forget[#result.removal.forget + 1] = key end

    -- subir lo que solo está en la Boox
    for _, b in ipairs(local_books) do
        here[b.name] = true
        if gone[b.name] then goto continue end
        if not remote[b.name] and not plan.skipUp[b.name] then
            local folder = b.name:match("^(.+)/[^/]+$")
            if folder and not made[folder] then mkcol(conf, remoteUrl(folder)); made[folder] = true end
            -- un archivo que falla no detiene a los demás: se cuenta y se reintenta la próxima vez
            local sent, err = pcall(put, conf, remoteUrl(b.name), b.path)
            if sent then
                result.up[#result.up + 1] = b.name
            else
                result.failed[#result.failed + 1] = { name = b.name, error = tostring(err) }
            end
        end
        local entry = books[b.name] or {}
        for k, v in pairs(b.meta) do
            -- el progreso tiene su propia regla (biblioteca_progress)
            if v ~= nil and k ~= "progress" and k ~= "status" and k ~= "read_at" then entry[k] = v end
        end
        books[b.name] = entry
        ::continue::
    end
    -- progreso: gana lo leído más recientemente; lo que otro leyó después queda como oferta
    local alive = {}
    for _, b in ipairs(local_books) do
        if not gone[b.name] then alive[#alive + 1] = b end
    end
    result.progress = Progress.run(prog or { state = {} }, alive, books, section, device)

    -- bajar lo que solo está en la nube
    for name in pairs(remote) do
        if not here[name] and not plan.skipDown[name] and name:match("%.%w+$") then
            local path = dir .. "/" .. name
            local folder = path:match("^(.+)/[^/]+$")
            if folder then lfs.mkdir(folder) end
            local got, err = pcall(get, conf, remoteUrl(name), path)
            if got then
                result.down[#result.down + 1] = { path = path, meta = books[name] or {} }
            else
                result.failed[#result.failed + 1] = { name = name, error = tostring(err) }
            end
        end
    end

    -- página donde te quedaste y subrayados (solo con la laptop)
    if conf.lector_id then
        local function fromLaptop(name) return readJson(conf, name) end
        result.updated = replaceChanged(conf, root, catalog, fromLaptop("versiones.json"), section, local_books, result.down)
        result.positions = Position.run(catalog, fromLaptop("laptop.json"), section, local_books)
        Neo.run(local_books) -- antes: así se envían con los demás
        result.marks = Marks.run(catalog, fromLaptop("marcas.json"), fromLaptop("borrados.json"), section, local_books)
        result.annotations = Annotations.run(catalog, section, local_books)
        if section == "estudio" and queue then
            local ops = fromLaptop("porleer.json").ops
            ops = type(ops) == "table" and ops or {}
            local list, done = Queue.apply(queue.list, ops, queue.applied)
            catalog.queue = Queue.publish(list)
            catalog.queue_applied = done
            result.queue_ops = ops
        end
    end

    catalog.updated = os.time()
    catalog.updated_by = device
    saveCatalog(conf, catalog)

    local total = 0
    for _ in pairs(remote) do total = total + 1 end
    result.total = total + #result.up
    return result
end

---------------------------------------------------- un solo documento (mientras se lee)
--- Los subrayados y borrados de la laptop. Usa la última dirección conocida y, si
-- no contesta, la busca en la red.
function Cloud.fetchMarks(conf)
    local marks = readOrLocate(conf, "marcas.json")
    return { url = conf.url, marks = marks, erased = readJson(conf, "borrados.json"),
        books = readJson(conf, "marcas-libros.json") }
end

--- Guarda en el catálogo los subrayados de un documento. `field` es
-- "annotations" (PDF) o "epub_marks" (libros sin páginas fijas).
function Cloud.pushMarks(conf, key, annotations, deleted, field)
    field = field or "annotations"
    local catalog = readJson(conf, "biblioteca.json")
    if not catalog.version then error("no se pudo leer el catálogo", 0) end
    if type(catalog[field]) ~= "table" then catalog[field] = {} end
    if type(catalog.deleted) ~= "table" then catalog.deleted = {} end
    -- en los libros, la lista vacía también se guarda: dice que ya no hay ninguno
    catalog[field][key] = (#annotations > 0 or field == "epub_marks") and annotations or nil
    catalog.deleted[key] = (#deleted.ids + #deleted.boox > 0) and deleted or nil
    saveCatalog(conf, catalog)
    return { sent = true }
end

--- Solo la lista «Por leer»: recoge los cambios de la laptop y publica la de aquí.
function Cloud.syncQueue(conf, queue)
    local wanted = readOrLocate(conf, "porleer.json")
    local ops = type(wanted.ops) == "table" and wanted.ops or {}
    local catalog = readJson(conf, "biblioteca.json")
    if not catalog.version then error("no se pudo leer el catálogo", 0) end
    local list, done = Queue.apply(queue.list, ops, queue.applied)
    local published = Queue.publish(list)
    local function text(q, a)
        return rapidjson.encode({ next(q) and q or false, next(a) and a or false }, { sort_keys = true })
    end
    if text(published, done) ~= text(catalog.queue or {}, catalog.queue_applied or {}) then
        catalog.queue, catalog.queue_applied = published, done
        saveCatalog(conf, catalog)
    end
    return { url = conf.url, ops = ops }
end

--- Lo que hay en la papelera de la nube: lápidas de las Boox y de la laptop.
-- Devuelve { items = { {key, title, at, by, source} } } con lo más reciente primero.
function Cloud.trash(conf)
    local catalog = readOrLocate(conf, "biblioteca.json")
    local laptop = conf.lector_id and readJson(conf, "quitados.json") or {}
    local items = {}
    local function add(map, source)
        for key, t in pairs(type(map) == "table" and map or {}) do
            if type(t) == "table" then
                local section, name = key:match("^(%w+)/(.+)$")
                local entry = section and type(catalog[section == "estudio" and "study" or "books"]) == "table"
                    and catalog[section == "estudio" and "study" or "books"][name] or {}
                items[#items + 1] = { key = key, title = entry.title or (name or key):gsub("%.%w+$", ""),
                    at = tonumber(t.at) or 0, by = t.by, source = source }
            end
        end
    end
    add(catalog.removed, "catalog")
    add(laptop, "laptop")
    table.sort(items, function(a, b) return a.at > b.at end)
    return { items = items, url = conf.url }
end

--- Plantillas de dirección para los servicios más comunes.
Cloud.PRESETS = {
    { "Yandex Disk", "https://webdav.yandex.ru", "Usuario de Yandex y una contraseña de aplicación (id.yandex.ru → Seguridad)." },
    { "Nextcloud", "https://SERVIDOR/remote.php/dav/files/USUARIO", "Usuario y contraseña de aplicación de Nextcloud." },
    { "Koofr", "https://app.koofr.net/dav/Koofr", "Correo y contraseña de aplicación (Koofr → Ajustes → Contraseñas)." },
    { "Otro WebDAV", "https://", "Cualquier servidor WebDAV: NAS, ownCloud, rclone serve webdav…" },
}

return Cloud
