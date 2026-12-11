--[[--
Subrayados de la laptop en libros sin páginas fijas (EPUB, FB2…), tomados de
«Biblioteca/marcas-libros.json». No traen coordenadas: se busca la frase en el
libro abierto. Cada uno lleva `lector_id`, así no se vuelve a enviar a la laptop.
--]]
local BookMarks = {}

local function look(m)
    return table.concat({ m.note or "", m.color or "", m.drawer or "" }, "|")
end

--- Pone al día las anotaciones del libro abierto.
-- state.seen = { id = aspecto ya traído }. `tracked` como en biblioteca_marks.
-- add(m) crea el subrayado y devuelve true si encontró la frase.
-- Devuelve cuántos cambiaron aquí y los ids que borraste en la Boox.
function BookMarks.update(annotations, state, tracked, list, add)
    if not tracked then state.seen = {} end
    state.seen = state.seen or {}
    local deleted, changed = {}, 0
    if not list then return changed, deleted end

    local here, listed = {}, {}
    for _, a in ipairs(annotations) do
        if a.lector_id then here[a.lector_id] = a end
    end
    for _, m in ipairs(list) do listed[m.id] = true end

    -- lo que borraste en la laptop
    for i = #annotations, 1, -1 do
        local id = annotations[i].lector_id
        if id and state.seen[id] and not listed[id] then
            table.remove(annotations, i)
            changed = changed + 1
        end
    end
    for id in pairs(state.seen) do
        if not listed[id] then state.seen[id] = nil end
    end

    for _, m in ipairs(list) do
        if type(m.id) == "string" and type(m.text) == "string" then
            local old = here[m.id]
            if old then
                if state.seen[m.id] ~= look(m) then
                    old.note = m.note ~= "" and m.note or nil
                    old.color, old.drawer = m.color, m.drawer
                    changed = changed + 1
                end
                state.seen[m.id] = look(m)
            elseif state.seen[m.id] then
                deleted[#deleted + 1] = m.id -- lo tenías y lo borraste aquí
            elseif add(m) then
                state.seen[m.id] = look(m)
                changed = changed + 1
            end
        end
    end
    return changed, deleted
end

local function words(text)
    local out = {}
    for w in text:gmatch("%S+") do out[#out + 1] = w end
    return out
end

local function squeeze(text)
    return (text:gsub("%s+", ""))
end

--- Dónde está la frase. Si aparece varias veces, la más cercana a `percent`.
-- El buscador de KOReader no cruza cursivas ni párrafos: si no la encuentra
-- entera, busca por separado cómo empieza y cómo termina, con trozos cada vez
-- más cortos, y comprueba que lo que queda en medio sea la frase.
-- Devuelve inicio y final (xpointers), o nil.
function BookMarks.find(document, text, percent)
    local list = words(text)
    if #list == 0 then return end
    local pages = document:getPageCount()
    local function search(phrase)
        return document:findAllText(phrase, false, 0, 500, false) or {}
    end
    local function nearestFirst(hits)
        local function distance(h)
            return math.abs(document:getPageFromXPointer(h.start) / pages * 100 - (percent or 0))
        end
        table.sort(hits, function(x, y) return distance(x) < distance(y) end)
        return hits
    end
    local whole = nearestFirst(search(table.concat(list, " ")))[1]
    if whole then return whole.start, whole["end"] end

    local longest = math.min(4, #list - 1)
    local wanted = #squeeze(text)
    for h = longest, 1, -1 do
        local heads = nearestFirst(search(table.concat(list, " ", 1, h)))
        if heads[1] then
            for t = longest, 1, -1 do
                local tails = search(table.concat(list, " ", #list - t + 1, #list))
                for _, head in ipairs(heads) do
                    for _, tail in ipairs(tails) do
                        if document:compareXPointers(head.start, tail["end"]) == 1 then
                            -- el primer final que sigue: o es el bueno o no lo es
                            local between = document:getTextFromXPointers(head.start, tail["end"]) or ""
                            if math.abs(#squeeze(between) - wanted) <= wanted * 0.05 + 2 then
                                return head.start, tail["end"]
                            end
                            break
                        end
                    end
                end
            end
        end
    end
end

--- La función `add` para el libro abierto en `ui`.
function BookMarks.adder(ui, missing)
    return function(m)
        if missing[m.id] then return false end
        local pos0, pos1 = BookMarks.find(ui.document, m.text, m.percent)
        if not pos0 then
            missing[m.id] = true -- no se vuelve a buscar mientras siga abierto
            return false
        end
        local page = ui.document:getPageFromXPointer(pos0)
        ui.annotation:addItem({
            lector_id = m.id, page = pos0, pos0 = pos0, pos1 = pos1, text = m.text,
            note = m.note ~= "" and m.note or nil, datetime = m.datetime,
            drawer = m.drawer or "lighten", color = m.color or "yellow",
            chapter = ui.toc:getTocTitleByPage(page),
        })
        return true
    end
end

return BookMarks
