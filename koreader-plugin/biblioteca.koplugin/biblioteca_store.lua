--[[--
Ajustes, biblioteca local y caché de portadas.
--]]
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local Device = require("device")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local Store = {}

function Store:init()
    self.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/biblioteca.lua")
    self.cover_dir = DataStorage:getDataDir() .. "/cache/biblioteca/covers"
    util.makePath(self.cover_dir)
    return self
end

function Store:get(key, default) return self.settings:readSetting(key, default) end
function Store:set(key, value)
    if value == nil then self.settings:delSetting(key) else self.settings:saveSetting(key, value) end
    self.settings:flush()
end

-- Idioma de búsqueda, uno por espacio (los papers suelen estar en inglés: Estudio empieza en "Todos").
function Store:lang()
    if self:isStudy() then return self:get("lang_study", "") end
    return self:get("lang", "es")
end
function Store:setLang(code) self:set(self:isStudy() and "lang_study" or "lang", code) end
----------------------------------------------------------------- espacios
-- Dos espacios separados que no se mezclan:
--   lectura  -> Download/Libros            (novelas, literatura)
--   estudio  -> Download/Estudio/<Materia> (papers, artículos, apuntes, slides)
function Store:mode() return self:get("mode", "lectura") end
function Store:isStudy(mode) return (mode or self:mode()) == "estudio" end

function Store:readingDir()
    return self:get("download_dir") or ((Device.home_dir or "/sdcard") .. "/Download/Libros")
end
function Store:studyDir()
    return self:get("study_dir") or ((Device.home_dir or "/sdcard") .. "/Download/Estudio")
end
--- Carpeta raíz del espacio (actual o el indicado).
function Store:downloadDir(mode)
    return self:isStudy(mode) and self:studyDir() or self:readingDir()
end

--- Materia activa (donde caen las descargas de Estudio).
function Store:subject() return self:get("subject", "General") end

--- Materias = subcarpetas de la carpeta de Estudio.
function Store:subjects()
    local dir, out = self:studyDir(), {}
    util.makePath(dir .. "/" .. self:subject())
    for name in lfs.dir(dir) do
        if name:sub(1, 1) ~= "." and not name:match("%.sdr$")
           and lfs.attributes(dir .. "/" .. name, "mode") == "directory" then
            out[#out + 1] = name
        end
    end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    return out
end

function Store:addSubject(name)
    name = util.getSafeFilename(name:gsub("^%s+", ""):gsub("%s+$", ""), self:studyDir(), 60)
    if name == "" then return nil end
    util.makePath(self:studyDir() .. "/" .. name)
    return name
end

--- Dónde guardar una descarga nueva en el espacio actual.
function Store:targetDir()
    if self:isStudy() then return self:studyDir() .. "/" .. self:subject() end
    return self:readingDir()
end

--- Mueve un documento (y sus notas .sdr de KOReader) a otra materia.
function Store:moveToSubject(path, subject)
    local name = path:match("([^/]+)$")
    local dest_dir = self:studyDir() .. "/" .. subject
    util.makePath(dest_dir)
    local dest = dest_dir .. "/" .. name
    if dest == path then return path end
    if lfs.attributes(dest, "mode") then return nil, "ya existe un archivo con ese nombre en " .. subject end
    local ok, err = os.rename(path, dest)
    if not ok then return nil, err end
    local sdr = path:gsub("%.[%w]+$", "") .. ".sdr"
    if lfs.attributes(sdr, "mode") == "directory" then os.rename(sdr, dest:gsub("%.[%w]+$", "") .. ".sdr") end
    local lib = self:records()
    if lib[path] then lib[dest] = lib[path]; lib[path] = nil; self:set("library", lib) end
    return dest
end
function Store:showCovers() return self:get("real_covers", true) end

----------------------------------------------------------------- portadas
function Store:coverPath(book)
    local key = (book.source_id or "x") .. "_" .. tostring(book.id):gsub("[^%w]", "_")
    return self.cover_dir .. "/" .. key .. ".jpg"
end

--- Ruta de la portada si ya está descargada (o nil).
function Store:cachedCover(book)
    local p = self:coverPath(book)
    local size = lfs.attributes(p, "size")
    if not size or size < 500 then return nil end
    local f = io.open(p, "rb")
    if not f then return nil end
    local magic = f:read(4) or ""
    f:close()
    -- solo JPEG o PNG: una imagen corrupta haría fallar el dibujado
    if magic:sub(1, 2) == "\255\216" or magic == "\137PNG" then return p end
end

--- Borra todas las portadas guardadas. Devuelve cuántas había.
function Store:clearCovers()
    local n = 0
    for name in lfs.dir(self.cover_dir) do
        if name ~= "." and name ~= ".." then os.remove(self.cover_dir .. "/" .. name); n = n + 1 end
    end
    return n
end

function Store:coverCount()
    local n = 0
    for name in lfs.dir(self.cover_dir) do
        if name:match("%.jpg$") then n = n + 1 end
    end
    return n
end

--- ¿Falta portada y vale la pena intentarlo? (".none" = ya falló antes)
function Store:needsCover(book)
    if not book.cover_url or not self:showCovers() then return false end
    local p = self:coverPath(book)
    return not lfs.attributes(p, "mode") and not lfs.attributes(p .. ".none", "mode")
end

----------------------------------------------------------------- biblioteca
-- Registro de lo descargado con el plugin: path -> datos del libro.
function Store:records() return self:get("library", {}) end

function Store:addRecord(path, book, format)
    local lib = self:records()
    lib[path] = {
        title = book.title, authors = book.authors, source_id = book.source_id,
        id = book.id, format = format.label, added = os.time(), cover_url = book.cover_url,
        year = book.year, category = book.category, scanned = book.scanned or nil,
    }
    self:set("library", lib)
end

--- Ruta del archivo si este libro ya se descargó (y sigue ahí).
function Store:findRecord(book)
    for path, rec in pairs(self:records()) do
        if rec.source_id == book.source_id and tostring(rec.id) == tostring(book.id)
           and lfs.attributes(path, "mode") == "file" then
            return path
        end
    end
end

function Store:removeRecord(path)
    local lib = self:records()
    lib[path] = nil
    self:set("library", lib)
end

local BOOK_EXT = { epub = true, pdf = true, mobi = true, azw3 = true, fb2 = true, txt = true, djvu = true, cbz = true }

----------------------------------------------------------------- lector de Boox
-- La app "Biblioteca" (lanzador) deja aquí el progreso de NeoReader al cerrar un libro:
-- { ["/storage/emulated/0/…/libro.epub"] = { p = página, n = páginas, t = ms } }
local neo_cache, neo_mtime = {}, nil
local function canon(path) return (path:gsub("^/sdcard/", "/storage/emulated/0/")) end

function Store:neo()
    local file = DataStorage:getDataDir() .. "/biblioteca_neoreader.json"
    local mtime = lfs.attributes(file, "modification")
    if mtime ~= neo_mtime then
        neo_mtime, neo_cache = mtime, {}
        local f = mtime and io.open(file, "r")
        if f then
            local data = f:read("*a"); f:close()
            local okj, json = pcall(require, "rapidjson")
            if not okj then okj, json = pcall(require, "json") end
            local ok, t = pcall(function() return json.decode(data) end)
            if okj and ok and type(t) == "table" then
                local Neo = require("biblioteca_neo")
                neo_cache = Neo.relocate(t, Neo.moves(), function(x, y) -- queda el más reciente
                    return (tonumber(y.t) or 0) > (tonumber(x.t) or 0) and y or x
                end)
            end
        end
    end
    return neo_cache
end

--- Progreso de un archivo en NeoReader: pct, segundos del último acceso (o nil).
function Store:neoState(path)
    local e = self:neo()[canon(path)]
    if type(e) ~= "table" or not tonumber(e.n) or tonumber(e.n) < 1 then return nil end
    return math.min(1, (tonumber(e.p) or 0) / tonumber(e.n)), math.floor((tonumber(e.t) or 0) / 1000)
end

--- Estado de lectura de un archivo: lo más reciente entre KOReader (sidecar .sdr) y NeoReader.
-- Devuelve pct, estado ("new" | "reading" | "done"), cuándo se leyó (s) y con qué ("koreader" | "neo").
function Store:readingState(path)
    local pct, status, when = 0, nil, 0
    local sidecar = DocSettings:findSidecarFile(path)
    if sidecar then
        local ds = DocSettings:open(path)
        local p = ds:readSetting("percent_finished")
        if p then -- abierto de verdad en KOReader (no solo ajustes nuestros)
            pct = p
            status = (ds:readSetting("summary") or {}).status
            when = lfs.attributes(sidecar, "modification") or 0
        end
    end
    -- Si se leyó en los dos lectores, cuenta lo más avanzado (cada uno guarda su propia
    -- posición: abrir en NeoReader un libro empezado en KOReader empieza de cero allí).
    local by = "koreader"
    local npct, nwhen = self:neoState(path)
    if npct and npct > pct then pct, status, by = npct, nil, "neo" end
    if nwhen and nwhen > when then when = nwhen end
    if status == "complete" or pct >= 0.995 then return 1, "done", when, by end
    if pct > 0 then return pct, "reading", when, by end
    return 0, "new", when, by
end

function Store:scanDir(dir, subject, out)
    local recs = self:records()
    if lfs.attributes(dir, "mode") ~= "directory" then return out end
    for name in lfs.dir(dir) do
        local ext = name:match("%.([%w]+)$")
        if ext and BOOK_EXT[ext:lower()] then
            local path = dir .. "/" .. name
            local rec = recs[path] or {}
            local pct, state, read_at, read_by = self:readingState(path)
            local base = name:gsub("%.[%w]+$", "")
            local t, a = base:match("^(.-) %- (.+)$")
            out[#out + 1] = {
                path = path, subject = subject,
                title = rec.title or t or base,
                authors = rec.authors or a or "",
                format = rec.format or ext:upper(),
                source_id = rec.source_id, id = rec.id or path, cover_url = rec.cover_url,
                year = rec.year, category = rec.category,
                pct = pct, state = state, read_at = read_at, read_by = read_by,
                mtime = lfs.attributes(path, "modification") or 0,
            }
        end
    end
    return out
end

--- Documentos de un espacio, los más recientes primero.
-- En Estudio incluye las materias (subcarpetas); item.subject dice cuál.
function Store:library(mode)
    local out = {}
    if self:isStudy(mode) then
        local root = self:studyDir()
        self:scanDir(root, nil, out)
        for _, sub in ipairs(self:subjects()) do self:scanDir(root .. "/" .. sub, sub, out) end
    else
        self:scanDir(self:readingDir(), nil, out)
    end
    table.sort(out, function(x, y) return x.mtime > y.mtime end)
    return out
end

--- Lo último abierto en KOReader dentro del espacio: en Estudio, solo lo que
-- está en la carpeta de Estudio; en Lectura, todo lo demás.
function Store:lastRead(mode)
    local study_root = self:studyDir() .. "/"
    local want_study = self:isStudy(mode)
    local ok, ReadHistory = pcall(require, "readhistory")
    -- Candidatos: el historial de KOReader y lo abierto en NeoReader; gana lo más reciente.
    local hist = {}
    for _, item in ipairs(ok and ReadHistory.hist or {}) do hist[#hist + 1] = { file = item.file, time = item.time or 0 } end
    for path, e in pairs(self:neo()) do
        if type(e) == "table" then hist[#hist + 1] = { file = path, time = math.floor((tonumber(e.t) or 0) / 1000) } end
    end
    table.sort(hist, function(x, y) return x.time > y.time end)
    local reading_root = self:readingDir() .. "/"
    for _, item in ipairs(hist) do
        local in_study = item.file and item.file:sub(1, #study_root) == study_root
        -- Lectura: lo de su carpeta o lo abierto en KOReader fuera de Estudio (no todo lo de NeoReader)
        local mine = in_study == want_study and (want_study or item.file:sub(1, #reading_root) == reading_root
            or not self:neo()[item.file])
        if item.file and mine and lfs.attributes(item.file, "mode") == "file" then
            local pct, state, _, read_by = self:readingState(item.file)
            if state ~= "done" then
                local rec = self:records()[item.file] or {}
                local props = DocSettings:open(item.file):readSetting("doc_props") or {}
                -- sin registro: "Título - Autor.pdf" -> título y autor
                local base = item.file:match("([^/]+)$"):gsub("%.[%w]+$", "")
                local t, a = base:match("^(.-) %- (.+)$")
                local ptitle = props.title ~= "" and props.title or nil
                return {
                    path = item.file,
                    title = rec.title or ptitle or t or base,
                    authors = rec.authors or (props.authors ~= "" and props.authors) or a or "",
                    source_id = rec.source_id, id = rec.id or item.file, cover_url = rec.cover_url,
                    pct = pct, state = state, read_by = read_by,
                    subject = in_study and item.file:sub(#study_root + 1):match("^([^/]+)/") or nil,
                }
            end
        end
    end
end

----------------------------------------------------------------- Por leer
-- Lista de lectura de Estudio: papers guardados (descargados o no) con su materia
-- y prioridad ("primero" o "luego"). Se guarda el libro tal cual vino de la
-- búsqueda, para poder descargarlo después sin buscarlo otra vez.
local function qkey(book) return (book.source_id or "x") .. ":" .. tostring(book.id) end
Store.queueKey = qkey

function Store:queue() return self:get("queue", {}) end

function Store:inQueue(book)
    local k = qkey(book)
    for i, e in ipairs(self:queue()) do
        if e.key == k then return e, i end
    end
end

function Store:queueAdd(book, subject)
    if self:inQueue(book) then return end
    local keep = {}
    for _, f in ipairs({ "title", "authors", "year", "category", "source_id", "id", "cover_url", "description", "language" }) do
        keep[f] = book[f]
    end
    if book.formats then
        keep.formats = {}
        for _, f in ipairs(book.formats) do
            keep.formats[#keep.formats + 1] = { label = f.label, url = f.url, size = f.size, name = f.name, title = f.title }
        end
    end
    local q = self:queue()
    q[#q + 1] = { key = qkey(book), book = keep, subject = subject, prio = "primero", added = os.time() }
    self:set("queue", q)
end

function Store:queueRemove(key)
    local q, out = self:queue(), {}
    for _, e in ipairs(q) do if e.key ~= key then out[#out + 1] = e end end
    self:set("queue", out)
end

function Store:queueUpdate(key, fields)
    local q = self:queue()
    for _, e in ipairs(q) do
        if e.key == key then for k, v in pairs(fields) do e[k] = v end end
    end
    self:set("queue", q)
end

--- Sube (d = -1) o baja (d = 1) un elemento dentro de su grupo de prioridad.
function Store:queueMove(key, d)
    local q = self:queue()
    local i
    for n, e in ipairs(q) do if e.key == key then i = n end end
    if not i then return end
    local j = i + d
    while q[j] and q[j].prio ~= q[i].prio do j = j + d end
    if not q[j] then return end
    q[i], q[j] = q[j], q[i]
    self:set("queue", q)
end

----------------------------------------------------------------- notas
--- Subrayados y notas que KOReader guardó en el .sdr de un documento,
-- ordenados por página: { text, note, pageno, page }.
function Store:marks(path)
    if not DocSettings:hasSidecarFile(path) then return {} end
    local ann = DocSettings:open(path):readSetting("annotations") or {}
    local out = {}
    for _, a in ipairs(ann) do
        local text = a.text ~= "" and a.text or nil
        local note = a.note ~= "" and a.note or nil
        if text or note then
            out[#out + 1] = { text = text, note = note, page = a.page,
                pageno = a.pageno or (type(a.page) == "number" and a.page) or nil }
        end
    end
    table.sort(out, function(x, y) return (x.pageno or 0) < (y.pageno or 0) end)
    return out
end

return Store
