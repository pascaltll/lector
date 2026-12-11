--[[--
La lista «Por leer» guardada. Añade sus métodos a biblioteca_store.
--]]

return function(Store)

----------------------------------------------------------------- Por leer
-- Lista de lectura de Estudio: papers guardados (descargados o no) con su materia
-- y prioridad ("primero" o "luego"). Se guarda el libro tal cual vino de la
-- búsqueda, para poder descargarlo después sin buscarlo otra vez.
local function qkey(book) return (book.source_id or "x") .. ":" .. tostring(book.id) end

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

end
