--[[--
Los avisos y menús del propio KOReader, con nuestro estilo.
Añade Dialogs.install.
--]]
local logger = require("logger")

return function(Dialogs, Sheet, Alert, Confirm, Toast)

----------------------------------------------------------------- todo KOReader con nuestro estilo
-- Sustituye los avisos, confirmaciones, notificaciones y menús de botones del propio
-- KOReader (los del lector, al subrayar, al terminar un libro…) por los nuestros.
-- Solo cuando el uso es compatible; si no, o si algo falla, sale el original.
-- `prepare()` fija medidas y tema antes de dibujar; `enabled()` dice si está activo.
local logger = require("logger")

local function plainText(t) return type(t) == "string" end

local RULES = {
    { "ui/widget/infomessage", Alert, function(o)
        -- invisible: es el «Abriendo archivo» que se pide oculto (ya mostramos el nuestro)
        return plainText(o.text) and not o.is_infomessage and not o.image and not o.invisible end }, -- is_infomessage: Trapper
    { "ui/widget/confirmbox", Confirm, function(o)
        return plainText(o.text) and not o.other_buttons and not o.keep_dialog_open end },
    { "ui/widget/notification", Toast, function(o) return plainText(o.text) end },
    -- Cuadros de valor: solo la forma de uso que soportan (ver biblioteca_dialogs_values.lua).
    { "ui/widget/spinwidget", Dialogs.Spin, function(o)
        return o.callback ~= nil and (o.value_table ~= nil or type(o.value) == "number") end },
    { "ui/widget/doublespinwidget", Dialogs.DoubleSpin, function(o) return o.callback ~= nil end },
    { "ui/widget/multiconfirmbox", Dialogs.Multi, function(o) return plainText(o.text) end },
    { "ui/widget/radiobuttonwidget", Dialogs.Radio, function(o)
        return type(o.radio_buttons) == "table" and o.callback ~= nil end },
    -- El cuadro de nota de un subrayado (y el de editar el texto subrayado): varias líneas a todo el alto libre.
    -- Solo esos dos lo piden con `use_available_height`; el resto de InputDialog se queda como está.
    { "ui/widget/inputdialog", Dialogs.Note, function(o)
        return o.allow_newline and o.use_available_height and type(o.buttons) == "table" end },
    -- La ventana «Nota» al tocar un subrayado: solo la que marca el núcleo (`note_view`) y en texto plano.
    { "ui/widget/textviewer", Dialogs.NoteView, function(o)
        return o.note_view and not o.text_format and plainText(o.text) and type(o.buttons_table) == "table" end },
    { "ui/widget/keyboardlayoutdialog", Dialogs.Layouts, function(o)
        return type(o.parent) == "table" and o.parent.keyboard ~= nil and o.keyboard_state ~= nil end },
    { "ui/widget/buttondialog", Sheet, function(o)
        if type(o.buttons) ~= "table" or o.rows_per_page then return false end
        for _, line in ipairs(o.buttons) do
            for _, b in ipairs(line) do
                if not (b.text or b.text_func) then return false end -- solo icono
            end
        end
        return true
    end, { grid = true } },
}

function Dialogs.install(prepare, enabled)
    if Dialogs.installed then return end
    Dialogs.installed = true
    for _, r in ipairs(RULES) do
        local Class = require(r[1])
        local ours, fits, extra = r[2], r[3], r[4]
        local orig = Class.new
        Class.new = function(cls, o)
            if cls == Class and type(o) == "table" and Dialogs.kit and enabled() then
                local ok, res = pcall(function()
                    if not fits(o) then return nil end
                    prepare()
                    local c = {}
                    for key, v in pairs(o) do c[key] = v end
                    for key, v in pairs(extra or {}) do c[key] = v end
                    return ours:new(c)
                end)
                if ok and res then return res end
                if not ok then logger.warn("Biblioteca: diálogo de Lector sin adaptar:", res) end
            end
            return orig(cls, o)
        end
    end
end

end
