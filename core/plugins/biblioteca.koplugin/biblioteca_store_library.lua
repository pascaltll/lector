--[[--
Los libros del dispositivo: progreso, último leído y notas.
Añade sus métodos a biblioteca_store.
--]]
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local lfs = require("libs/libkoreader-lfs")
local Files = require("biblioteca_files")
local canon = Files.canon

return function(Store)

local BOOK_EXT = { epub = true, pdf = true, mobi = true, azw3 = true, fb2 = true, txt = true, djvu = true, cbz = true }

----------------------------------------------------------------- lector de Boox
-- La app "Biblioteca" (lanzador) deja aquí el progreso de NeoReader al cerrar un libro:
-- { ["/storage/emulated/0/…/libro.epub"] = { p = página, n = páginas, t = ms } }
local neo_cache, neo_mtime = {}, nil
local canon = Files.canon

function Store:neo()
    local file = DataStorage:getDataDir() .. "/biblioteca_neoreader.json"
    local mtime = lfs.attributes(file, "modification")
    if mtime ~= neo_mtime then
        neo_mtime, neo_cache = mtime, {}
        local t = mtime and Files.readJson(file)
        if t then
            local Neo = require("biblioteca_neo")
            neo_cache = Neo.relocate(t, Neo.moves(), function(x, y) -- queda el más reciente
                return (tonumber(y.t) or 0) > (tonumber(x.t) or 0) and y or x
            end)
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
            out[#out + 1] = { text = text, note = note, page = a.page, datetime = a.datetime,
                pageno = a.pageno or (type(a.page) == "number" and a.page) or nil }
        end
    end
    table.sort(out, function(x, y) return (x.pageno or 0) < (y.pageno or 0) end)
    return out
end

end
