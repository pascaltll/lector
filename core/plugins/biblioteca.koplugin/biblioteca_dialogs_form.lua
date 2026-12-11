--[[--
Formulario con varios campos, con el estilo de Biblioteca (sustituye a MultiInputDialog):

    Form:new{ title, description,
        fields = { { description = "Nombre", text = "", hint = "…", text_type = "password" }, … },
        buttons = { { {text, callback, is_enter_default}, … } } }

    dlg:getFields()   → los textos escritos, en el orden de los campos
    dlg:onShowKeyboard()

Un campo con text_type = "password" lleva un «Mostrar» para ver lo que se escribe.
Se coloca arriba para dejar sitio al teclado de KOReader.
--]]
local InputText = require("ui/widget/inputtext")
local UIManager = require("ui/uimanager")

return function(Dialogs, Base)

local Form = Base:extend{ position = "top", is_always_active = true } -- recibe el texto aunque el teclado esté encima

function Form:build(k, SW)
    local PAPER, ACCENT = k.theme()
    local pad, b = k.px(24), k.thin(2)
    local w = SW - 2 * k.px(20)
    local IW = w - 2 * (pad + b)
    local items = {}
    local function add(x) if x then items[#items + 1] = x end end

    add(k.txt(self.title or "", "serif", 22, { bold = true, max_width = IW }))
    if self.description then
        add(k.vs(6))
        add(k.para(self.description, "sans", 13, IW, k.px(90), { color = k.MUTED, bg = PAPER }))
    end

    local buttons = {}
    local default_btn
    for _, line in ipairs(self.buttons or {}) do
        for _, btn in ipairs(line) do
            if btn.is_enter_default then default_btn = btn end
            buttons[#buttons + 1] = btn
        end
    end

    self._inputs = {}
    local fields = self.fields or {}
    for i, field in ipairs(fields) do
        add(k.vs(6))
        local label = k.txt(field.description or "", "sans", 13, { color = k.MUTED, max_width = IW })
        local input = InputText:new{
            text = field.text or "", hint = field.hint or "", text_type = field.text_type, input_type = field.input_type,
            show_password_toggle = false, -- el «Mostrar» es el nuestro
            face = k.face("sans", 18), width = IW - 2 * (k.thin(2) + k.px(10)), bordersize = k.thin(2), padding = k.px(6), margin = 0,
            focused = i == 1, scroll = false, parent = self, idx = i,
            enter_callback = function()
                if self._inputs[i + 1] then self:onSwitchFocus(self._inputs[i + 1])
                elseif default_btn and default_btn.callback then default_btn.callback() end
            end,
        }
        self._inputs[i] = input
        if field.text_type == "password" then
            local show = k.txt("Mostrar", "sansb", 13, { color = ACCENT })
            add(k.row(label, k.gap(IW - label:getSize().w - show:getSize().w - k.px(20)),
                k.tap(k.box(show:getSize().w + k.px(20), show:getSize().h + k.px(14), show, { align = "right" }), function()
                    input.text_type = input.text_type == "password" and "text" or "password"
                    input:setText(input:getText(), true)
                end)))
        else
            add(label)
        end
        add(k.vs(2))
        add(input)
    end
    self._active = self._inputs[1]

    add(k.vs(12))
    local row, used = {}, 0
    for i, btn in ipairs(buttons) do
        local button = k.button(btn.text, function() if btn.callback then btn.callback() end end, { primary = btn == default_btn })
        if i > 1 then row[#row + 1] = k.hs(10); used = used + k.px(10) end
        row[#row + 1] = button
        used = used + button:getSize().w
    end
    table.insert(row, 1, k.gap(IW - used))
    add(k.row(unpack(row)))

    items.align = "left"
    local body = k.VG(items)
    return k.box(w, body:getSize().h + 2 * (pad + b), body, { border = b, pad = pad, bg = PAPER, valign = "top" })
end

function Form:getFields()
    local out = {}
    for i, input in ipairs(self._inputs) do out[i] = input:getText() end
    return out
end

--- Al tocar otro campo: el teclado pasa a él.
function Form:onSwitchFocus(input)
    if input == self._active then return end
    self._active:unfocus()
    self._active:onCloseKeyboard()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    self._active = input
    input:focus()
    input:onShowKeyboard()
end

function Form:onShowKeyboard() self._active:onShowKeyboard(); return true end

function Form:onCloseWidget()
    if self._active then self._active:onCloseKeyboard() end
    Base.onCloseWidget(self)
end
-- Tocar fuera del cuadro (sobre el teclado no llega aquí): cerrar.
function Form:onCloseDialog() self:dismiss() end

Dialogs.Form = Form

end
