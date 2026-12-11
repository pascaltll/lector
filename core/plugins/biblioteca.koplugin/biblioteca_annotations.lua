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

--- Modifica `catalog.annotations` (PDF) y `catalog.epub_marks`. Devuelve cuántos
-- subrayados de PDF se enviaron.
function Annotations.run(catalog, section, local_books)
    local DocSettings = require("docsettings")
    if type(catalog.annotations) ~= "table" then catalog.annotations = {} end
    if type(catalog.epub_marks) ~= "table" then catalog.epub_marks = {} end
    local total = 0
    local neo = Neo.load() or {}
    for _, b in ipairs(local_books) do
        local sidecar = DocSettings:hasSidecarFile(b.path)
        if b.name:lower():match("%.pdf$") and sidecar then
            local list = Annotations.convert(DocSettings:open(b.path):readSetting("annotations"))
            catalog.annotations[section .. "/" .. b.name] = #list > 0 and list or nil
            total = total + #list
        elseif REFLOW[b.name:lower():match("%.(%w+)$") or ""]
            and (sidecar or neo[Files.canon(b.path)]) then
            -- vacía también se envía: así la laptop sabe que se borraron
            local own = sidecar and DocSettings:open(b.path):readSetting("annotations") or nil
            catalog.epub_marks[section .. "/" .. b.name] = Annotations.bookMarks(b.path, own, neo)
        end
    end
    return total
end

return Annotations
