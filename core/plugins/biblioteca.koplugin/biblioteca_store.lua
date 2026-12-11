--[[--
Ajustes, biblioteca local y caché de portadas.
--]]
local DataStorage = require("datastorage")
local Device = require("device")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local Store = {}

function Store:init()
    self.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/biblioteca.lua")
    self.cover_dir = DataStorage:getDataDir() .. "/cache/biblioteca/covers"
    util.makePath(self.cover_dir)
    self:pruneCovers(1200)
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
    local key = ((book.source_id or "x") .. "_" .. tostring(book.id)):gsub("[^%w]", "_")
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

--- Conserva solo las `max` portadas más recientes: explorar catálogos grandes las acumularía sin fin.
function Store:pruneCovers(max)
    local files = {}
    for name in lfs.dir(self.cover_dir) do
        if name ~= "." and name ~= ".." then
            local path = self.cover_dir .. "/" .. name
            files[#files + 1] = { path = path, time = lfs.attributes(path, "modification") or 0 }
        end
    end
    if #files <= max then return 0 end
    table.sort(files, function(a, b) return a.time < b.time end)
    local drop = #files - max
    for i = 1, drop do os.remove(files[i].path) end
    return drop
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

require("biblioteca_store_library")(Store)
require("biblioteca_store_queue")(Store)

return Store
