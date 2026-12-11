--[[--
Publica en biblioteca.json (clave `annotations`) los subrayados y notas de cada
PDF, para que la laptop los ponga en su copia. Solo lee: no cambia nada aquí.
--]]
local Annotations = {}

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

--- Modifica `catalog.annotations`. Devuelve cuántos subrayados se enviaron.
function Annotations.run(catalog, section, local_books)
    local DocSettings = require("docsettings")
    if type(catalog.annotations) ~= "table" then catalog.annotations = {} end
    local total = 0
    for _, b in ipairs(local_books) do
        if b.name:lower():match("%.pdf$") and DocSettings:hasSidecarFile(b.path) then
            local list = Annotations.convert(DocSettings:open(b.path):readSetting("annotations"))
            if #list > 0 then
                catalog.annotations[section .. "/" .. b.name] = list
                total = total + #list
            end
        end
    end
    return total
end

return Annotations
