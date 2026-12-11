--[[--
Pone en la Boox los subrayados hechos en la laptop («Biblioteca/marcas.json»).
Cada uno lleva `lector_id`, así no se vuelve a enviar a la laptop.
--]]
local Marks = {}

local function find(annotations, id)
    for _, a in ipairs(annotations) do
        if a.lector_id == id then return a end
    end
end

--- Añade a `annotations` lo nuevo de `list`. `seen` = { id = nota ya traída }:
-- lo que borres en la Boox no vuelve. Devuelve cuántos cambiaron.
function Marks.merge(annotations, list, seen, pages)
    local changed = 0
    for _, m in ipairs(list) do
        local note = type(m.note) == "string" and m.note or ""
        if type(m.id) == "string" and type(m.page) == "number" and m.boxes and m.boxes[1]
            and (not pages or m.page <= pages) then
            local old = find(annotations, m.id)
            if seen[m.id] == nil and not old then
                local first, last = m.boxes[1], m.boxes[#m.boxes]
                annotations[#annotations + 1] = {
                    lector_id = m.id, page = m.page, pageno = m.page,
                    drawer = "lighten", color = m.color or "yellow", datetime = m.datetime,
                    text = m.text or "", note = note ~= "" and note or nil, pboxes = m.boxes,
                    pos0 = { page = m.page, x = first.x + 1, y = first.y + first.h / 2, zoom = 1, rotation = 0,
                        lector_boxes = m.boxes },
                    pos1 = { page = m.page, x = last.x + last.w - 1, y = last.y + last.h / 2, zoom = 1, rotation = 0 },
                }
                changed = changed + 1
            elseif old and seen[m.id] ~= nil and seen[m.id] ~= note then
                old.note = note ~= "" and note or nil
                changed = changed + 1
            end
            seen[m.id] = note
        end
    end
    if changed > 0 then -- KOReader las espera en orden de lectura
        table.sort(annotations, function(a, b)
            if type(a.page) ~= "number" or type(b.page) ~= "number" then return false end
            if a.page ~= b.page then return a.page < b.page end
            local p, q = a.pos0 or {}, b.pos0 or {}
            if (p.y or 0) ~= (q.y or 0) then return (p.y or 0) < (q.y or 0) end
            return (p.x or 0) < (q.x or 0)
        end)
    end
    return changed
end

-- Identifica un subrayado hecho en la Boox: momento, página y dónde empieza.
local function signature(datetime, page, x, y)
    return string.format("%s|%d|%d|%d", datetime, page, math.floor(x + 0.5), math.floor(y + 0.5))
end

local function ownSignature(a)
    local box = type(a.pboxes) == "table" and a.pboxes[1]
    if a.drawer and not a.lector_id and a.datetime and type(a.page) == "number" and box then
        return signature(a.datetime, a.page, box.x, box.y)
    end
end

local function remove(annotations, test)
    local n = 0
    for i = #annotations, 1, -1 do
        if test(annotations[i]) then
            table.remove(annotations, i)
            n = n + 1
        end
    end
    return n
end

--- Pone al día un documento. Modifica `annotations` y `state`.
-- tracked = estos datos del documento ya se seguían. Si son nuevos (archivo bajado otra vez,
--           datos reiniciados), que falte algo NO significa que lo borraras.
-- list    = subrayados de la laptop (nil si no ha dicho nada de este documento)
-- erased  = subrayados de la Boox que borraste en la laptop
-- Devuelve cuántos cambiaron aquí, y lo borrado aquí para avisar a la laptop.
function Marks.update(annotations, state, tracked, list, erased, pages)
    if not tracked then state.seen, state.sent, state.gone = {}, {}, {} end
    state.seen, state.sent, state.gone = state.seen or {}, state.sent or {}, state.gone or {}
    local here, ids = {}, {}
    for _, a in ipairs(annotations) do
        local sig = ownSignature(a)
        if sig then here[sig] = true end
        if a.lector_id then ids[a.lector_id] = true end
    end

    -- 1. lo que borraste en la Boox desde la última vez
    for sig, info in pairs(state.sent) do
        if not here[sig] then state.gone[sig] = info end
    end
    for sig in pairs(state.gone) do
        if here[sig] then state.gone[sig] = nil end
    end
    local deleted = { ids = {}, boox = {} }
    local listed = {}
    for _, m in ipairs(list or {}) do
        listed[m.id] = true
        if state.seen[m.id] ~= nil and not ids[m.id] then deleted.ids[#deleted.ids + 1] = m.id end
    end

    -- 2. lo que borraste en la laptop
    local changed = 0
    if list then
        for id in pairs(state.seen) do
            if not listed[id] then
                changed = changed + remove(annotations, function(a) return a.lector_id == id end)
                state.seen[id] = nil
            end
        end
    end
    for _, e in ipairs(erased or {}) do
        local sig = signature(e.datetime, e.page, e.x, e.y)
        changed = changed + remove(annotations, function(a) return ownSignature(a) == sig end)
        state.gone[sig] = nil
    end

    -- (subrayados traídos por una versión anterior: guardar sus recuadros)
    for _, a in ipairs(annotations) do
        if a.lector_id and a.pos0 and a.pboxes and not a.pos0.lector_boxes then
            a.pos0.lector_boxes = a.pboxes
            changed = changed + 1
        end
    end

    -- 3. lo nuevo de la laptop
    changed = changed + Marks.merge(annotations, list or {}, state.seen, pages)

    state.sent = {}
    for _, a in ipairs(annotations) do
        local sig = ownSignature(a)
        if sig then
            state.sent[sig] = { datetime = a.datetime, page = a.page,
                boxes = { { x = a.pboxes[1].x, y = a.pboxes[1].y } } }
        end
    end
    for _, info in pairs(state.gone) do deleted.boox[#deleted.boox + 1] = info end
    return changed, deleted
end

--- KOReader pinta un subrayado de PDF con todo el texto entre su inicio y su final.
-- Los de la laptop se pintan con sus recuadros exactos (dos columnas, figuras, escaneos).
function Marks.install(document)
    if not document or document.biblioteca_boxes or not document.getPageBoxesFromPositions then return end
    document.biblioteca_boxes = true
    local original = document.getPageBoxesFromPositions
    document.getPageBoxesFromPositions = function(doc, page, pos0, pos1)
        local boxes = pos0 and pos0.lector_boxes
        if boxes and not (doc.configurable and doc.configurable.text_wrap == 1) then
            local Geom = require("ui/geometry")
            local out = {}
            for _, b in ipairs(boxes) do out[#out + 1] = Geom:new{ x = b.x, y = b.y, w = b.w, h = b.h } end
            return out
        end
        return original(doc, page, pos0, pos1)
    end
end

local function stateFile()
    return require("datastorage"):getSettingsDir() .. "/biblioteca_marcas.json"
end

function Marks.loadStates()
    local f = io.open(stateFile(), "r")
    if not f then return {} end
    local ok, data = pcall(require("rapidjson").decode, f:read("*a"))
    f:close()
    return ok and type(data) == "table" and data or {}
end

function Marks.saveStates(states)
    local out = io.open(stateFile(), "w")
    if out then
        out:write(require("rapidjson").encode(states))
        out:close()
    end
end

--- `marks` y `erased` vienen de la laptop, por documento. Lo borrado aquí se anota en
-- `catalog.deleted`. Devuelve cuántos subrayados cambiaron en la Boox.
function Marks.run(catalog, marks, erased, section, local_books)
    local DocSettings = require("docsettings")
    local states = Marks.loadStates()
    if type(catalog.deleted) ~= "table" then catalog.deleted = {} end

    local total = 0
    for _, b in ipairs(local_books) do
        local key = section .. "/" .. b.name
        local list = type(marks[key]) == "table" and marks[key] or nil
        if b.name:lower():match("%.pdf$") and (DocSettings:hasSidecarFile(b.path) or (list and #list > 0)) then
            local ds = DocSettings:open(b.path)
            local annotations = ds:readSetting("annotations") or {}
            local tracked = ds:readSetting("biblioteca_seguimiento") == true
            local state = type(states[key]) == "table" and states[key] or {}
            local n, deleted = Marks.update(annotations, state, tracked, list,
                type(erased[key]) == "table" and erased[key] or nil, ds:readSetting("doc_pages"))
            if n > 0 or not tracked then
                ds:saveSetting("annotations", annotations)
                ds:saveSetting("biblioteca_seguimiento", true)
                ds:flush()
                total = total + n
            end
            states[key] = state
            catalog.deleted[key] = (#deleted.ids + #deleted.boox > 0) and deleted or nil
        end
    end

    Marks.saveStates(states)
    return total
end

return Marks
