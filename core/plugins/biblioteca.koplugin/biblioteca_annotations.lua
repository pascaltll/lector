--[[--
Publica en biblioteca.json (clave `annotations`) los subrayados y notas de cada
PDF, para que la laptop los ponga en su copia. Solo lee: no cambia nada aquí.
--]]
local Files = require("biblioteca_files")
local Neo = require("biblioteca_neo")
local Annotations = {}

-- formatos sin páginas fijas: de ellos solo se envía el texto subrayado
local REFLOW = { epub = true, fb2 = true, txt = true, mobi = true, azw3 = true }

--- De las anotaciones de KOReader a lo que necesita la laptop.
-- Las cajas van en puntos de la página, con el origen arriba a la izquierda.
function Annotations.convert(list)
    local out = {}
    for _, a in ipairs(list or {}) do
        if a.drawer and not a.lector_id and type(a.page) == "number" and type(a.pboxes) == "table" and a.datetime then
            local boxes = {}
            for _, b in ipairs(a.pboxes) do
                boxes[#boxes + 1] = { x = b.x, y = b.y, w = b.w, h = b.h }
            end
            if #boxes > 0 then
                out[#out + 1] = {
                    page = a.page, boxes = boxes, datetime = a.datetime,
                    color = a.color, text = a.text, note = a.note,
                }
            end
        end
    end
    return out
end

--- En un EPUB (o FB2, MOBI…) no hay cajas: para la nota de la laptop bastan el texto y la página.
function Annotations.textOnly(list)
    local out = {}
    for _, a in ipairs(list or {}) do
        if a.drawer and a.text and not a.lector_id then -- los de la laptop ya los tiene
            out[#out + 1] = { page = tonumber(a.pageno), text = a.text, note = a.note, datetime = a.datetime, color = a.color }
        end
    end
    return out
end

--- Subrayados de un libro sin páginas fijas: los de KOReader y los de NeoReader.
function Annotations.bookMarks(path, list, neo)
    local out = Annotations.textOnly(list)
    for _, m in ipairs(Neo.textMarks(path, neo)) do out[#out + 1] = m end
    return out
end

--- Lo que ya publicaron otras Boox de este documento. Cada elemento lleva `by` (el id de quien lo
-- publicó): así una Boox que no subrayó nada no borra lo de otra, ni dos que sí lo hicieron se pisan.
-- Lo que no trae `by` es de una versión anterior: se descarta y su dueña lo vuelve a publicar.
local function others(list, by)
    local kept = {}
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if type(e) == "table" and e.by and e.by ~= by then kept[#kept + 1] = e end
    end
    return kept
end

function Annotations.publish(previous, mine, by)
    local out = others(previous, by)
    for _, e in ipairs(mine) do
        e.by = by
        out[#out + 1] = e
    end
    return out
end

--- Modifica `catalog.annotations` (PDF) y `catalog.epub_marks`. `by` = id de esta Boox. Devuelve
-- cuántos subrayados de PDF se enviaron.
function Annotations.run(catalog, section, local_books, by)
    by = by or "boox"
    local DocSettings = require("docsettings")
    if type(catalog.annotations) ~= "table" then catalog.annotations = {} end
    if type(catalog.epub_marks) ~= "table" then catalog.epub_marks = {} end
    local total = 0
    local neo = Neo.load() or {}
    for _, b in ipairs(local_books) do
        local sidecar = DocSettings:hasSidecarFile(b.path)
        local key = section .. "/" .. b.name
        if b.name:lower():match("%.pdf$") and sidecar then
            local mine = Annotations.convert(DocSettings:open(b.path):readSetting("annotations"))
            local list = Annotations.publish(catalog.annotations[key], mine, by)
            catalog.annotations[key] = #list > 0 and list or nil
            total = total + #mine
        elseif REFLOW[b.name:lower():match("%.(%w+)$") or ""]
            and (sidecar or neo[Files.canon(b.path)]) then
            -- vacía también se envía: así la laptop sabe que se borraron
            local own = sidecar and DocSettings:open(b.path):readSetting("annotations") or nil
            catalog.epub_marks[key] = Annotations.publish(catalog.epub_marks[key], Annotations.bookMarks(b.path, own, neo), by)
        end
    end
    return total
end

return Annotations
