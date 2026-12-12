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
local Catalog = require("biblioteca_catalog")

local Dav = require("biblioteca_cloud_dav")
local joinUrl, dav, ok, locate = Dav.joinUrl, Dav.dav, Dav.ok, Dav.locate
local mkcol, list, put, get = Dav.mkcol, Dav.list, Dav.put, Dav.get

local Cloud = {}

--- «libro (conflicto 2026-12-12-03-43-29).epub»: la laptop la guarda cuando dos lados escribieron
-- el mismo nombre. Se queda en la laptop para que la revises; no es un libro más.
function Cloud.isConflictCopy(name)
    return name:match(" %(conflicto %d%d%d%d%-%d%d%-%d%d%-%d%d%-%d%d%-%d%d%)%.%w+$") ~= nil
end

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

--- Un JSON de la carpeta Biblioteca del servidor: tabla vacía solo si no existe (404).
-- Un fallo al leerlo (500, 429, JSON cortado) lanza un error: tomarlo por «vacío» haría, por
-- ejemplo, volver a subir un libro que la laptop ya quitó.
local function readJson(conf, name)
    local code, _, body = dav(conf, "GET", joinUrl(conf.url, "Biblioteca") .. "/" .. name)
    if code == 404 then return {} end
    if not ok(code) then error("no se pudo leer " .. name .. " (" .. code .. ")", 0) end
    local okj, data = pcall(rapidjson.decode, body)
    if not okj or type(data) ~= "table" then error(name .. " de la laptop no se puede leer; se reintentará", 0) end
    return data
end

--- Igual, pero si la última dirección conocida no contesta, la busca en la red.
local function readOrLocate(conf, name)
    local answered, data = pcall(readJson, conf, name)
    if answered then return data end
    locate(conf)
    return readJson(conf, name)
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

--- Los archivos que hay en la nube en una sección: { nombre = tamaño }.
-- En «estudio» están dentro de cada materia y el nombre va como «Materia/archivo.pdf».
local function listRemote(conf, base, section)
    local files, folders = list(conf, base)
    if section == "libros" then return files end
    local remote = {}
    for _, folder in ipairs(folders) do
        for name, size in pairs((list(conf, base .. "/" .. Http.enc(folder)))) do
            remote[folder .. "/" .. name] = size
        end
    end
    return remote
end

--- Sube lo que solo está en la Boox y apunta sus datos en las fichas. Un archivo que falla no
-- detiene a los demás: se cuenta y se reintenta la próxima vez.
local function uploadLocal(ctx, local_books)
    local made = {}
    for _, b in ipairs(local_books) do
        if not ctx.gone[b.name] then
            if not ctx.remote[b.name] and not ctx.plan.skipUp[b.name] then
                local folder = b.name:match("^(.+)/[^/]+$")
                if folder and not made[folder] then mkcol(ctx.conf, ctx.url(folder)); made[folder] = true end
                local sent, err = pcall(put, ctx.conf, ctx.url(b.name), b.path)
                if sent then
                    ctx.result.up[#ctx.result.up + 1] = b.name
                else
                    ctx.result.failed[#ctx.result.failed + 1] = { name = b.name, error = tostring(err) }
                end
            end
            local entry = ctx.books[b.name] or {}
            for k, v in pairs(b.meta) do
                -- el progreso tiene su propia regla (biblioteca_progress)
                if v ~= nil and k ~= "progress" and k ~= "status" and k ~= "read_at" then entry[k] = v end
            end
            ctx.books[b.name] = entry
        end
    end
end

--- Baja lo que solo está en la nube.
local function downloadRemote(ctx, dir, here)
    for name in pairs(ctx.remote) do
        if not here[name] and not ctx.plan.skipDown[name] and name:match("%.%w+$") and not Cloud.isConflictCopy(name) then
            local path = dir .. "/" .. name
            local folder = path:match("^(.+)/[^/]+$")
            if folder then lfs.mkdir(folder) end
            local got, err = pcall(get, ctx.conf, ctx.url(name), path, tonumber(ctx.remote[name]))
            if got then
                ctx.result.down[#ctx.result.down + 1] = { path = path, meta = ctx.books[name] or {} }
            else
                ctx.result.failed[#ctx.result.failed + 1] = { name = name, error = tostring(err) }
            end
        end
    end
end

--- Lo que solo existe con la laptop vinculada: PDF reconocidos, página donde te quedaste,
-- subrayados y la lista «Por leer».
local function laptopSteps(ctx, catalog, root, section, local_books, queue, skew, by)
    local conf, result = ctx.conf, ctx.result
    local function fromLaptop(name) return readJson(conf, name) end
    result.updated = replaceChanged(conf, root, catalog, fromLaptop("versiones.json"), section, local_books, result.down)
    result.positions = Position.run(catalog, fromLaptop("laptop.json"), section, local_books, skew)
    Neo.run(local_books) -- antes: así se envían con los demás
    result.marks = Marks.run(catalog, fromLaptop("marcas.json"), fromLaptop("borrados.json"), section, local_books)
    result.annotations = Annotations.run(catalog, section, local_books, by)
    if section == "estudio" and queue then
        local ops = fromLaptop("porleer.json").ops
        ops = type(ops) == "table" and ops or {}
        local list, done = Queue.apply(queue.list, ops, queue.applied)
        catalog.queue = Queue.publish(list)
        catalog.queue_applied = done
        result.queue_ops = ops
    end
end

--- Sincroniza. `local_books`: lista de { name, path, size, meta } de la Boox.
-- `section`: "libros" (Lectura, carpeta plana) o "estudio" (una subcarpeta por materia;
-- los nombres van como "Materia/archivo.pdf").
-- `rm`: estado de lápidas de esta Boox (ver biblioteca_removed); `prog`: el del progreso
-- (biblioteca_progress). `result.removal` y `result.progress` lo devuelven actualizado.
-- Devuelve { up = {...nombres}, down = { {path, meta}... }, failed = {...}, total = n }.
function Cloud.sync(conf, dir, local_books, device, section, queue, rm, prog)
    locate(conf)
    section = section or "libros"
    local root = joinUrl(conf.url, "Biblioteca")
    local base = root .. "/" .. section
    mkcol(conf, root)
    mkcol(conf, base)

    -- el catálogo se guarda al final con fusión: si otro escribió mientras tanto, no se pisa
    local read = Catalog.read(conf)
    local catalog = read.found and read.data or { version = 1 }
    local before = Catalog.copy(catalog)
    local skew = Dav.skew(read.date)
    local field = section == "libros" and "books" or "study"
    if type(catalog[field]) ~= "table" then catalog[field] = {} end

    local ctx = { conf = conf, books = catalog[field], remote = listRemote(conf, base, section),
        result = { up = {}, down = {}, failed = {}, skew = skew } }
    ctx.url = function(rel)
        local parts = {}
        for seg in rel:gmatch("[^/]+") do parts[#parts + 1] = Http.enc(seg) end
        return base .. "/" .. table.concat(parts, "/")
    end

    -- lápidas: lo que se borró «de todos» no se sube, no se baja y se quita de aquí
    local quitados = conf.lector_id and readJson(conf, "quitados.json") or {}
    local altas = conf.lector_id and readJson(conf, "altas.json") or {}
    ctx.plan, ctx.gone, ctx.result.removal = Removed.run(rm, catalog, section, local_books, ctx.remote, device, quitados, altas)

    uploadLocal(ctx, local_books)
    -- progreso: gana lo leído más recientemente; lo que otro leyó después queda como oferta
    local alive, here = {}, {}
    for _, b in ipairs(local_books) do
        here[b.name] = true
        if not ctx.gone[b.name] then alive[#alive + 1] = b end
    end
    ctx.result.progress = Progress.run(prog or { state = {} }, alive, ctx.books, section, device, skew)
    downloadRemote(ctx, dir, here)

    if conf.lector_id then laptopSteps(ctx, catalog, root, section, local_books, queue, skew, prog and prog.device_id or device) end

    catalog.updated = os.time()
    catalog.updated_by = device
    Catalog.commit(conf, before, catalog, read.etag)

    local total = 0
    for _ in pairs(ctx.remote) do total = total + 1 end
    ctx.result.total = total + #ctx.result.up
    return ctx.result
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
function Cloud.pushMarks(conf, key, annotations, deleted, field, by)
    field = field or "annotations"
    local read = Catalog.read(conf)
    local catalog = read.data
    if not catalog.version then error("no se pudo leer el catálogo", 0) end
    local before = Catalog.copy(catalog)
    if type(catalog[field]) ~= "table" then catalog[field] = {} end
    if type(catalog.deleted) ~= "table" then catalog.deleted = {} end
    -- en los libros, la lista vacía también se guarda: dice que ya no hay ninguno
    -- lo de otras Boox en este documento se conserva; solo se reemplaza lo de esta
    local list = Annotations.publish(catalog[field][key], annotations, by or "boox")
    catalog[field][key] = (#list > 0 or field == "epub_marks") and list or nil
    catalog.deleted[key] = (#deleted.ids + #deleted.boox > 0) and deleted or nil
    Catalog.commit(conf, before, catalog, read.etag)
    return { sent = true }
end

--- Solo la lista «Por leer»: recoge los cambios de la laptop y publica la de aquí.
function Cloud.syncQueue(conf, queue)
    local wanted = readOrLocate(conf, "porleer.json")
    local ops = type(wanted.ops) == "table" and wanted.ops or {}
    local read = Catalog.read(conf)
    local catalog = read.data
    if not catalog.version then error("no se pudo leer el catálogo", 0) end
    local before = Catalog.copy(catalog)
    local list, done = Queue.apply(queue.list, ops, queue.applied)
    local published = Queue.publish(list)
    local function text(q, a)
        return rapidjson.encode({ next(q) and q or false, next(a) and a or false }, { sort_keys = true })
    end
    if text(published, done) ~= text(catalog.queue or {}, catalog.queue_applied or {}) then
        catalog.queue, catalog.queue_applied = published, done
        Catalog.commit(conf, before, catalog, read.etag)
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
