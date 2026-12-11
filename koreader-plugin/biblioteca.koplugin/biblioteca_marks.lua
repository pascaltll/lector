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
                    pos0 = { page = m.page, x = first.x + 1, y = first.y + first.h / 2, zoom = 1, rotation = 0 },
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

--- `marks` = { ["estudio/Materia/x.pdf"] = lista }. Devuelve cuántos llegaron.
function Marks.run(marks, section, local_books)
    local DocSettings = require("docsettings")
    local DataStorage = require("datastorage")
    local rapidjson = require("rapidjson")
    local state_file = DataStorage:getSettingsDir() .. "/biblioteca_marcas.json"
    local states = {}
    local f = io.open(state_file, "r")
    if f then
        local ok, data = pcall(rapidjson.decode, f:read("*a"))
        if ok and type(data) == "table" then states = data end
        f:close()
    end

    local total = 0
    for _, b in ipairs(local_books) do
        local key = section .. "/" .. b.name
        if type(marks[key]) == "table" and #marks[key] > 0 then
            local ds = DocSettings:open(b.path)
            local annotations = ds:readSetting("annotations") or {}
            local seen = states[key] or {}
            local n = Marks.merge(annotations, marks[key], seen, ds:readSetting("doc_pages"))
            if n > 0 then
                ds:saveSetting("annotations", annotations)
                ds:flush()
                total = total + n
            end
            states[key] = seen
        end
    end

    if next(states) then
        local out = io.open(state_file, "w")
        if out then
            out:write(rapidjson.encode(states))
            out:close()
        end
    end
    return total
end

return Marks
