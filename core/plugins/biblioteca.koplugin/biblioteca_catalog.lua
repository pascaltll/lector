--[[--
El catálogo compartido (`Biblioteca/biblioteca.json`): leerlo y escribirlo sin pisar
lo que otro haya escrito en medio.

Escribir es condicional (`If-Match` con el ETag que se leyó). Si alguien escribió
antes (412), se vuelve a leer y se **fusiona** lo nuestro sobre lo nuevo con una
fusión de tres vías: base (lo que leímos), lo nuestro y lo de ahora. El formato del
archivo no cambia, así que la laptop lo sigue leyendo igual. Si el servidor no
devuelve ETag, se escribe como antes (sin protección, pero sin romper nada).

La fusión es pura (sin red) y se prueba por separado. Ver docs/SYNC.md.
--]]
local Catalog = {}

-- secciones cuyo contenido es un mapa clave -> valor y se fusiona clave por clave
local MAPS = { books = true, study = true, positions = true, annotations = true, epub_marks = true,
    deleted = true, removed = true, versions_applied = true, queue = true, queue_applied = true }
-- campos de una ficha que viajan juntos: gana el grupo con `read_at` más reciente
local GROUP = { "progress", "status", "read_at", "read_on", "read_by" }

local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end
Catalog.copy = copy

local function same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function keys(...)
    local seen, out = {}, {}
    for _, t in ipairs({ ... }) do
        for k in pairs(type(t) == "table" and t or {}) do
            if not seen[k] then seen[k] = true; out[#out + 1] = k end
        end
    end
    return out
end

local function stamp(v)
    return type(v) == "table" and (tonumber(v.read_at) or tonumber(v.time) or tonumber(v.at)) or nil
end

--- Ficha de un libro: se parte de la de ahora y se le aplican solo los campos que cambiamos.
local function mergeEntry(base, ours, theirs)
    base = type(base) == "table" and base or {}
    local out = copy(theirs)
    local group = {}
    for _, f in ipairs(GROUP) do group[f] = true end
    local ours_group, theirs_group = false, false
    for _, f in ipairs(GROUP) do
        if not same(base[f], ours[f]) then ours_group = true end
        if not same(base[f], theirs[f]) then theirs_group = true end
    end
    for _, f in ipairs(keys(base, ours)) do
        if not group[f] and not same(base[f], ours[f]) then out[f] = copy(ours[f]) end
    end
    if ours_group and (not theirs_group or (tonumber(ours.read_at) or 0) >= (tonumber(theirs.read_at) or 0)) then
        for _, f in ipairs(GROUP) do out[f] = copy(ours[f]) end
    end
    return out
end

--- Una clave que cambiamos nosotros (y quizá también otro).
local function mergeValue(section, base, ours, theirs)
    if same(theirs, base) then return copy(ours) end -- solo la tocamos nosotros
    if same(ours, theirs) then return copy(theirs) end
    if (section == "books" or section == "study") and type(ours) == "table" and type(theirs) == "table" then
        return mergeEntry(base, ours, theirs)
    end
    -- las dos cambiaron lo mismo: gana la más reciente si tiene hora, y si no, lo nuestro
    local a, b = stamp(ours), stamp(theirs)
    if a and b and b > a then return copy(theirs) end
    return copy(ours)
end

--- Fusión de tres vías del catálogo. No modifica ninguno de los tres.
function Catalog.merge(base, ours, theirs)
    base = type(base) == "table" and base or {}
    local out = copy(theirs)
    for _, k in ipairs(keys(base, ours)) do
        if MAPS[k] then
            local b, o, t = base[k] or {}, ours[k] or {}, (theirs[k] ~= nil and theirs[k]) or {}
            local merged = copy(t)
            for _, key in ipairs(keys(b, o)) do
                if not same(b[key], o[key]) then merged[key] = mergeValue(k, b[key], o[key], t[key]) end
            end
            out[k] = merged
        elseif not same(base[k], ours[k]) then
            out[k] = copy(ours[k])
        end
    end
    return out
end

---------------------------------------------------------------- red
local MAX_TRIES = 6

local function url(conf) return require("biblioteca_cloud_dav").joinUrl(conf.url, "Biblioteca") .. "/biblioteca.json" end

--- Lee el catálogo. Devuelve { data = tabla (vacía si no está), etag = texto o nil, found = bool }.
function Catalog.read(conf)
    local Dav = require("biblioteca_cloud_dav")
    local code, headers, body = Dav.dav(conf, "GET", url(conf))
    if Dav.ok(code) then
        local ok, data = pcall(require("rapidjson").decode, body)
        if ok and type(data) == "table" then
            return { data = data, etag = headers and headers.etag, found = true }
        end
    end
    return { data = {}, found = false }
end

--- Escribe `ours` (que salió de `base`). Si otro escribió en medio, fusiona y reintenta.
-- `etag` = el que devolvió Catalog.read al leer `base`. Devuelve el catálogo que quedó escrito.
function Catalog.commit(conf, base, ours, etag)
    local Dav = require("biblioteca_cloud_dav")
    local ltn12 = require("ltn12")
    local current, tag = ours, etag
    for attempt = 1, MAX_TRIES do
        local json = require("rapidjson").encode(current, { pretty = true, sort_keys = true })
        local headers = { ["Content-Type"] = "application/json", ["Content-Length"] = #json }
        if tag then headers["If-Match"] = tag end
        local code = Dav.dav(conf, "PUT", url(conf), { headers = headers, source = ltn12.source.string(json) })
        if Dav.ok(code) then return current end
        if code ~= 412 or attempt == MAX_TRIES then
            error("no se pudo guardar el catálogo (" .. code .. ")", 0)
        end
        -- alguien escribió antes: lo de ahora más lo nuestro
        local fresh = Catalog.read(conf)
        current, tag = Catalog.merge(base, ours, fresh.data), fresh.etag
    end
end

return Catalog
