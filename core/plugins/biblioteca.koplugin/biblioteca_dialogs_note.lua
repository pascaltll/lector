--[[--
Cuadro para escribir la nota de un subrayado (y para editar el texto subrayado), con el estilo de Biblioteca.
Sustituye al InputDialog de varias líneas de KOReader (el de «Editar nota»):

    Note:new{ title, description, quote, input,
              buttons = { { {text, callback, is_enter_default, id}, … } } }

    dlg:getInputText()        → lo escrito
    dlg:addTextToInput(texto) → lo inserta donde está el cursor (el botón «Pegar»)
    dlg:onShowKeyboard()

Diseño: título, fecha y página en gris, el texto subrayado citado (para ver sobre qué se escribe), una caja que ocupa
todo el alto libre sobre el teclado y los botones debajo: «Pegar» a la izquierda; «Cancelar» y «Guardar» a la derecha.
Se coloca arriba para dejar sitio al teclado de KOReader.

Un toque fuera del cuadro no lo cierra si hay texto escrito (se perdería la nota); con la caja vacía o sin cambios, sí.
La tecla Atrás cancela, igual que el botón «Cancelar» (que en KOReader también quita el subrayado recién creado).
--]]
local InputText = require("ui/widget/inputtext")
local Screen = require("device").screen

return function(Dialogs, Base)

local Note = Base:extend{ position = "top", is_always_active = true } -- recibe el texto aunque el teclado esté encima

--- Alto que ocupa el teclado de KOReader (se mide con un campo de usar y tirar, como hace el InputDialog original).
local function keyboardHeight(SH)
    local ok, h = pcall(function()
        local probe = InputText:new{ text = "-", width = 100, for_measurement_only = true }
        local height = probe:getKeyboardDimen().h
        probe:onCloseKeyboard()
        probe:onCloseWidget()
        return height
    end)
    if ok and type(h) == "number" and h > 0 then return h end
    return math.floor(SH * 0.42) -- si no se puede medir: lo que ocupa en la Boox
end

function Note:build(k, SW, SH)
    local PAPER = k.theme()
    local pad, b = k.px(24), k.thin(2)
    local w = SW - 2 * k.px(20)
    local IW = w - 2 * (pad + b)
    local items = {}
    local function add(x) if x then items[#items + 1] = x end end

    add(k.txt(self.title or "", "serif", 22, { bold = true, max_width = IW }))
    if self.description then
        add(k.vs(4))
        add(k.para((self.description:gsub("^%s+", "")), "sans", 13, IW, k.px(40), { color = k.MUTED, bg = PAPER }))
    end
    if self.quote and self.quote ~= "" then
        add(k.vs(10))
        add(k.para("«" .. self.quote:gsub("%s+", " ") .. "»", "serif", 15, IW, k.px(84), { color = k.MUTED, bg = PAPER }))
    end
    add(k.vs(12))

    -- botones: lo que no es «Cancelar» ni el principal (Pegar) a la izquierda; Cancelar y el principal a la derecha
    local left, right, default_btn = {}, {}, nil
    for _, line in ipairs(self.buttons or {}) do
        for _, btn in ipairs(line) do
            if btn.is_enter_default then default_btn = btn end
            if btn.id == "close" then self._cancel = btn end
        end
    end
    for _, line in ipairs(self.buttons or {}) do
        for _, btn in ipairs(line) do
            if btn == default_btn or btn == self._cancel then right[#right + 1] = btn else left[#left + 1] = btn end
        end
    end
    -- «Cancelar» antes que el principal
    table.sort(right, function(a, c) return (a == default_btn and 1 or 0) < (c == default_btn and 1 or 0) end)

    local function buttonRow()
        local function make(btn)
            return k.button(btn.text, function() if btn.callback then btn.callback() end end, { primary = btn == default_btn })
        end
        local lw, rw, used_l, used_r = {}, {}, 0, 0
        for i, btn in ipairs(left) do
            local bw = make(btn)
            if i > 1 then lw[#lw + 1] = k.hs(10); used_l = used_l + k.px(10) end
            lw[#lw + 1] = bw; used_l = used_l + bw:getSize().w
        end
        for i, btn in ipairs(right) do
            local bw = make(btn)
            if i > 1 then rw[#rw + 1] = k.hs(10); used_r = used_r + k.px(10) end
            rw[#rw + 1] = bw; used_r = used_r + bw:getSize().w
        end
        local row = {}
        for _, x in ipairs(lw) do row[#row + 1] = x end
        row[#row + 1] = k.gap(math.max(0, IW - used_l - used_r))
        for _, x in ipairs(rw) do row[#row + 1] = x end
        return k.row(unpack(row))
    end
    local buttons = buttonRow()

    -- la caja ocupa el alto que queda entre lo de arriba, los botones y el teclado
    -- (se mide con una copia: un grupo guarda en caché su tamaño y sus posiciones, y aún faltan elementos por añadir)
    local sofar = {}
    for i, x in ipairs(items) do sofar[i] = x end
    sofar.align = "left"
    local above = k.VG(sofar):getSize().h
    local pad_in = k.px(10)
    local box_h = SH - keyboardHeight(SH) - k.px(52) - k.px(14) - 2 * (pad + b) - above - buttons:getSize().h - k.px(18) - k.px(16)
    box_h = math.max(k.px(120), box_h)
    self._input = InputText:new{
        text = self.input or "", hint = "Escribe tu nota…", face = k.face("sans", 18),
        width = IW - 2 * (k.thin(2) + pad_in), height = box_h - 2 * (k.thin(2) + pad_in),
        bordersize = k.thin(2), padding = pad_in, margin = 0,
        allow_newline = true, scroll = true, focused = true, parent = self, cursor_at_end = true,
    }
    add(self._input)
    add(k.vs(18))
    add(buttons)

    items.align = "left"
    local body = k.VG(items)
    return k.box(w, body:getSize().h + 2 * (pad + b), body, { border = b, pad = pad, bg = PAPER, valign = "top" })
end

function Note:getInputText() return self._input:getText() end
function Note:addTextToInput(text) self._input:addChars(text) end
function Note:onShowKeyboard() self._input:onShowKeyboard(); return true end
function Note:onCloseWidget()
    if self._input then self._input:onCloseKeyboard() end
    Base.onCloseWidget(self)
end

--- Toque fuera: solo cierra si no hay nada que perder.
function Note:dismiss()
    if self._input and self._input:getText() ~= (self.input or "") then return end
    if self._cancel and self._cancel.callback then return self._cancel.callback() end
    Base.dismiss(self)
end
--- Atrás: cancelar siempre, como el botón.
function Note:onClose()
    if self._cancel and self._cancel.callback then self._cancel.callback() else Base.dismiss(self) end
    return true
end

--[[--
Ventana que se abre al tocar un subrayado con nota (sustituye al TextViewer «Nota» de KOReader):

    NoteView:new{ title, text, quote, buttons_table = { { {text, callback}, … }, … } }

Hoja inferior: título, el texto subrayado citado en gris, la nota bien visible y los cuatro botones en rejilla
(Eliminar nota · Editar nota / Eliminar subrayado · Menú subrayar). Las notas largas se cortan con «…»; «Editar nota»
las muestra enteras y con desplazamiento. Solo notas en texto plano (KOReader también admite HTML y Markdown: esas se dejan).
--]]
local NoteView = Dialogs.Sheet:extend{}

function NoteView:build(k, SW, SH)
    local M = k.px(28)
    local CW = SW - 2 * M
    local PAPER = k.theme()
    local items = { k.vs(22) }
    local function add(x) if x then items[#items + 1] = x end end
    add(k.txt(self.title or "", "serif", 22, { bold = true, max_width = CW }))
    if self.quote and self.quote ~= "" then
        add(k.vs(8))
        add(k.para("«" .. self.quote:gsub("%s+", " ") .. "»", "serif", 15, CW, k.px(96), { color = k.MUTED, bg = PAPER }))
    end
    add(k.vs(14))
    add(k.rule(CW, k.thin(1.5)))
    add(k.vs(14))
    add(k.para(self.text or "", "sans", 19, CW, math.floor(SH * 0.34), { bg = PAPER }))
    add(k.vs(22))
    local lines = {}
    for _, row in ipairs(self.buttons_table or {}) do
        local line = {}
        for _, btn in ipairs(row) do if btn.text then line[#line + 1] = btn end end
        if #line > 0 then lines[#lines + 1] = line end
    end
    return self:buildGrid(k, SW, SH, items, lines, nil, CW, M)
end

Dialogs.NoteView = NoteView
Dialogs.Note = Note

end
