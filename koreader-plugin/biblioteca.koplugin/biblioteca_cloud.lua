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
local http = require("socket.http")
local ltn12 = require("ltn12")
local rapidjson = require("rapidjson")
local socket = require("socket")
local socketutil = require("socketutil")
local lfs = require("libs/libkoreader-lfs")
local Http = require("biblioteca_http")
local Lector = require("biblioteca_lector")
local Position = require("biblioteca_position")
local Annotations = require("biblioteca_annotations")
local Marks = require("biblioteca_marks")
local Neo = require("biblioteca_neo")
local Queue = require("biblioteca_queue")

local Cloud = {}

local function joinUrl(base, ...)
    local url = base:gsub("/+$", "")
    for _, seg in ipairs({ ... }) do url = url .. "/" .. Http.enc(seg) end
    return url
end

--- Petición WebDAV. Devuelve código, cabeceras, cuerpo.
local function dav(conf, method, url, opts)
    opts = opts or {}
    local chunks = {}
    local headers = opts.headers or {}
    headers["User-Agent"] = socketutil.USER_AGENT
    socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
    local code, resp_headers, status = socket.skip(1, http.request{
        url = url, method = method, headers = headers,
        user = conf.user ~= "" and conf.user or nil, password = conf.password,
        source = opts.source, sink = opts.sink or ltn12.sink.table(chunks),
    })
    socketutil:reset_timeout()
    if type(code) ~= "number" then
        error("sin conexión con " .. conf.url .. " (" .. tostring(status or code) .. ")", 0)
    end
    if code == 401 then error("usuario o contraseña incorrectos", 0) end
    return code, resp_headers, table.concat(chunks)
end

local function ok(code) return code >= 200 and code < 300 end

-- Si es la laptop vinculada, su dirección puede haber cambiado: se busca de nuevo.
local function locate(conf)
    if not conf.lector_id then return end
    local url = Lector.find(conf)
    if not url then
        error("no encuentro tu laptop. Abre Obsidian, activa la sincronización y usa la misma Wi-Fi.", 0)
    end
    conf.url = url
end

local function mkcol(conf, url)
    local code = dav(conf, "MKCOL", url)
    -- 405: ya existe
    if not ok(code) and code ~= 405 then error("no se pudo crear la carpeta " .. url .. " (" .. code .. ")", 0) end
end

--- Contenido de una carpeta: archivos { [nombre] = tamaño } y subcarpetas { nombre, … }.
local function list(conf, url)
    local body = [[<?xml version="1.0"?><a:propfind xmlns:a="DAV:"><a:prop><a:resourcetype/><a:getcontentlength/></a:prop></a:propfind>]]
    local code, _, res = dav(conf, "PROPFIND", url .. "/", {
        headers = { ["Content-Type"] = "application/xml", ["Depth"] = "1", ["Content-Length"] = #body },
        source = ltn12.source.string(body),
    })
    if not ok(code) then error("no se pudo listar " .. url .. " (" .. code .. ")", 0) end
    local files, folders = {}, {}
    local function decode(x)
        x = x:gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
        x = x:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
        x = (x:match("^https?://[^/]+(.*)$") or x):gsub("/+$", "") -- solo la ruta, sin "/" final
        return x
    end
    local self_path = decode(url)
    for item in res:gmatch("<[^:>]*:?response[^>]*>(.-)</[^:>]*:?response>") do
        local path = decode(item:match("<[^:>]*:?href[^>]*>(.-)</[^:>]*:?href>") or "")
        local name = path:match("([^/]+)$") or ""
        local is_file = item:find("<[^:>]*:?resourcetype%s*/>") or item:find("<[^:>]*:?resourcetype>%s*</[^:>]*:?resourcetype>")
        if is_file then
            files[name] = tonumber(item:match("getcontentlength[^>]*>(%d+)<")) or 0
        elseif path ~= self_path and name ~= "" then -- la propia carpeta también aparece: se descarta
            folders[#folders + 1] = name
        end
    end
    return files, folders
end

local function put(conf, url, path)
    local f = assert(io.open(path, "rb"))
    local code = dav(conf, "PUT", url, {
        headers = { ["Content-Length"] = lfs.attributes(path, "size") },
        source = ltn12.source.file(f),
    })
    if not ok(code) then error("no se pudo subir " .. path:match("[^/]+$") .. " (" .. code .. ")", 0) end
end

local function get(conf, url, path)
    local f = assert(io.open(path .. ".part", "wb"))
    local code = dav(conf, "GET", url, { sink = ltn12.sink.file(f) })
    if not ok(code) then
        os.remove(path .. ".part")
        error("no se pudo bajar " .. path:match("[^/]+$") .. " (" .. code .. ")", 0)
    end
    os.rename(path .. ".part", path)
end

-- PDF que cambiaron en la laptop (p. ej. tras reconocer su texto): se reemplaza el
-- de aquí. Los subrayados de KOReader viven aparte y no se tocan.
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
-- Devuelve { up = {...nombres}, down = { {path, meta}... }, total = n }.
function Cloud.sync(conf, dir, local_books, device, section, queue)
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
    local result = { up = {}, down = {} }
    local here = {}

    -- subir lo que solo está en la Boox
    for _, b in ipairs(local_books) do
        here[b.name] = true
        if not remote[b.name] then
            local folder = b.name:match("^(.+)/[^/]+$")
            if folder and not made[folder] then mkcol(conf, remoteUrl(folder)); made[folder] = true end
            put(conf, remoteUrl(b.name), b.path)
            result.up[#result.up + 1] = b.name
        end
        local entry = books[b.name] or {}
        for k, v in pairs(b.meta) do
            if v ~= nil and k ~= "progress" then entry[k] = v end
        end
        -- progreso: se queda el más avanzado
        if (b.meta.progress or 0) >= (entry.progress or 0) then
            entry.progress = b.meta.progress
            entry.status = b.meta.status
            entry.read_on = device
        end
        books[b.name] = entry
    end

    -- bajar lo que solo está en la nube
    for name in pairs(remote) do
        if not here[name] and name:match("%.%w+$") then
            local path = dir .. "/" .. name
            local folder = path:match("^(.+)/[^/]+$")
            if folder then lfs.mkdir(folder) end
            get(conf, remoteUrl(name), path)
            result.down[#result.down + 1] = { path = path, meta = books[name] or {} }
        end
    end

    -- página donde te quedaste y subrayados (solo con la laptop)
    if conf.lector_id then
        local function fromLaptop(name)
            local lcode, _, lbody = dav(conf, "GET", root .. "/" .. name)
            if ok(lcode) then
                local okj, data = pcall(rapidjson.decode, lbody)
                if okj and type(data) == "table" then return data end
            end
            return {}
        end
        result.updated = replaceChanged(conf, root, catalog, fromLaptop("versiones.json"), section, local_books, result.down)
        result.positions = Position.run(catalog, fromLaptop("laptop.json"), section, local_books)
        result.neo = Neo.run(local_books) -- antes: así se envían con los demás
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
    local json = rapidjson.encode(catalog, { pretty = true, sort_keys = true })
    code = dav(conf, "PUT", root .. "/biblioteca.json", {
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = #json },
        source = ltn12.source.string(json),
    })
    if not ok(code) then error("no se pudo guardar el catálogo (" .. code .. ")", 0) end

    local total = 0
    for _ in pairs(remote) do total = total + 1 end
    result.total = total + #result.up
    return result
end

---------------------------------------------------- un solo documento (mientras se lee)
local function readJson(conf, name)
    local code, _, body = dav(conf, "GET", joinUrl(conf.url, "Biblioteca") .. "/" .. name)
    if ok(code) then
        local okj, data = pcall(rapidjson.decode, body)
        if okj and type(data) == "table" then return data end
    end
    return {}
end

--- Los subrayados y borrados de la laptop. Usa la última dirección conocida y, si
-- no contesta, la busca en la red.
function Cloud.fetchMarks(conf)
    local okm, marks = pcall(readJson, conf, "marcas.json")
    if not okm then
        locate(conf)
        marks = readJson(conf, "marcas.json")
    end
    return { url = conf.url, marks = marks, erased = readJson(conf, "borrados.json"),
        books = readJson(conf, "marcas-libros.json") }
end

--- La actualización publicada para un canal (tabla vacía si no hay ninguna).
function Cloud.fetchUpdate(conf, channel)
    locate(conf)
    return readJson(conf, "actualizaciones/" .. channel .. ".json")
end

function Cloud.downloadUpdate(conf, name, path)
    locate(conf)
    get(conf, joinUrl(conf.url, "Biblioteca", "actualizaciones", name), path)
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
    local json = rapidjson.encode(catalog, { pretty = true, sort_keys = true })
    local code = dav(conf, "PUT", joinUrl(conf.url, "Biblioteca") .. "/biblioteca.json", {
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = #json },
        source = ltn12.source.string(json),
    })
    if not ok(code) then error("no se pudo guardar el catálogo (" .. code .. ")", 0) end
    return { sent = true }
end

--- Solo la lista «Por leer»: recoge los cambios de la laptop y publica la de aquí.
function Cloud.syncQueue(conf, queue)
    local okr, wanted = pcall(readJson, conf, "porleer.json")
    if not okr then
        locate(conf)
        wanted = readJson(conf, "porleer.json")
    end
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
        local json = rapidjson.encode(catalog, { pretty = true, sort_keys = true })
        local code = dav(conf, "PUT", joinUrl(conf.url, "Biblioteca") .. "/biblioteca.json", {
            headers = { ["Content-Type"] = "application/json", ["Content-Length"] = #json },
            source = ltn12.source.string(json),
        })
        if not ok(code) then error("no se pudo guardar el catálogo (" .. code .. ")", 0) end
    end
    return { url = conf.url, ops = ops }
end

--- Plantillas de dirección para los servicios más comunes.
Cloud.PRESETS = {
    { "Yandex Disk", "https://webdav.yandex.ru", "Usuario de Yandex y una contraseña de aplicación (id.yandex.ru → Seguridad)." },
    { "Nextcloud", "https://SERVIDOR/remote.php/dav/files/USUARIO", "Usuario y contraseña de aplicación de Nextcloud." },
    { "Koofr", "https://app.koofr.net/dav/Koofr", "Correo y contraseña de aplicación (Koofr → Ajustes → Contraseñas)." },
    { "Otro WebDAV", "https://", "Cualquier servidor WebDAV: NAS, ownCloud, rclone serve webdav…" },
}

return Cloud
