--[[--
Cuadros de valor con el estilo de Biblioteca. Sustituyen a los de KOReader con la misma forma de uso,
así sus ~90 llamadas (tiempos, tamaños, tonos…) quedan con nuestro diseño sin tocarlas:

    Spin  = SpinWidget        { title_text, info_text, value, value_min, value_max, value_step, value_hold_step,
                                value_table + value_index, precision, unit, wrap, default_value, default_text,
                                extra_text/extra_callback, option_text/option_callback, ok_text, cancel_text,
                                ok_always_enabled, keep_shown_on_apply, callback(spin), cancel_callback, close_callback }
    Radio = RadioButtonWidget { title_text, info_text, radio_buttons = { { {text, provider, checked} } },
                                default_provider, extra_text/extra_callback, ok_text, cancel_text,
                                callback(radio) con radio.provider, cancel_callback, close_callback }

    DoubleSpin = DoubleSpinWidget { left_/right_ text, min, max, value, step, precision, wrap, *_default, default_text,
                                    is_range, unit, extra_text/extra_callback, callback(izq, der) }
    Multi = MultiConfirmBox   { text, choice1_text/_callback, choice2_text/_callback, cancel_text, dismissable }
Se ofrece también `Dialogs.control`: el interruptor y el círculo de opción que usan las listas.
--]]
local UIManager = require("ui/uimanager")

return function(Dialogs, Base)

----------------------------------------------------------------- interruptor y círculo
-- c = { on = bool, radio = bool }: círculo (opción única) o interruptor (casilla).
function Dialogs.control(k, c)
    local PAPER, ACCENT = k.theme()
    if c.radio then
        local d = k.px(28)
        local dot = c.on and k.box(math.floor(d / 2), math.floor(d / 2), nil, { bg = ACCENT, radius = math.floor(d / 4) }) or nil
        return k.box(d, d, dot, { border = k.thin(2), border_color = c.on and ACCENT or k.BLACK, radius = math.floor(d / 2),
            align = "center", valign = "center" })
    end
    local W, H, m = k.px(54), k.px(30), k.px(4)
    local d = H - 2 * m
    local knob = k.box(d, d, nil, { bg = c.on and k.WHITE or k.BLACK, radius = math.floor(d / 2) })
    local inner = c.on and k.row(k.gap(W - d - m), knob) or k.row(k.gap(m), knob)
    return k.box(W, H, inner, { bg = c.on and ACCENT or PAPER, border = c.on and 0 or k.thin(2),
        radius = math.floor(H / 2), valign = "center" })
end

-- Cierra el cuadro y avisa a `close_callback` (KOReader lo llama siempre que se cierra).
local function finish(self)
    if self._gone then return end
    self._gone = true
    UIManager:close(self)
    if self.close_callback then self.close_callback() end
end

-- Cabecera común: título en serif y texto explicativo.
local function header(self, k, SH, CW, items)
    local PAPER = k.theme()
    items[#items + 1] = k.vs(22)
    if self.title_text and self.title_text ~= "" then
        items[#items + 1] = k.para(self.title_text, "serif", 22, CW, k.px(60), { bold = true, bg = PAPER })
        items[#items + 1] = k.vs(self.info_text and 6 or 14)
    end
    if self.info_text and self.info_text ~= "" then
        items[#items + 1] = k.para(self.info_text, "sans", 13, CW, math.floor(SH * 0.3), { color = k.MUTED, bg = PAPER })
        items[#items + 1] = k.vs(14)
    end
end

-- «Cancelar» y «Aplicar» lado a lado; `ok_enabled` apaga el segundo (valor sin cambios).
local function footerButtons(self, k, CW, ok_enabled, on_ok)
    local g = k.px(12)
    local bw = math.floor((CW - g) / 2)
    local cancel = k.button(self.cancel_text or "Cancelar", function()
        if self.cancel_callback then self.cancel_callback() end
        finish(self)
    end, { w = bw, h = k.px(50) })
    local ok
    if ok_enabled then
        ok = k.button(self.ok_text or "Aplicar", on_ok, { w = CW - g - bw, h = k.px(50), primary = true })
    else
        local t = k.txt(self.ok_text or "Aplicar", "sansb", 14, { color = k.SOFT })
        ok = k.box(CW - g - bw, k.px(50), t, { border = k.thin(1.5), border_color = k.SOFT, align = "center" })
    end
    return k.row(cancel, k.gap(g), ok)
end

-- Botón de texto a todo el ancho (valor por defecto, opciones extra).
local function wide(k, CW, text, cb)
    return k.button(text, cb, { w = CW, h = k.px(46) })
end

----------------------------------------------------------------- Spin (selector numérico)
local Spin = Base:extend{ position = "bottom", value = 1, value_min = 0, value_max = 20, value_step = 1, value_hold_step = 4 }

function Spin:init()
    self.table_mode = self.value_table ~= nil
    if self.table_mode then
        self.idx = self.value_index or 1
        self.cur = self.value_table[self.idx]
        self.original = self.cur
    else
        self.cur = self.value
        self.original = self.value
    end
    Base.init(self)
end

function Spin:text(v)
    local s
    if self.table_mode then s = tostring(v)
    else s = string.format(self.precision or "%d", v) end
    return self.unit and (s .. " " .. self.unit) or s
end

-- Mueve el valor `n` pasos (negativo = bajar). Con `wrap` da la vuelta al llegar al extremo.
function Spin:move(n)
    if self.table_mode then
        local size = #self.value_table
        local i = self.idx + n
        if self.wrap then i = (i - 1) % size + 1 else i = math.max(1, math.min(size, i)) end
        self.idx, self.cur = i, self.value_table[i]
    else
        local v = self.cur + n * self.value_step
        if v > self.value_max then v = self.wrap and self.value_min or self.value_max
        elseif v < self.value_min then v = self.wrap and self.value_max or self.value_min end
        self.cur = v
    end
    self:rebuild()
end

function Spin:set(v)
    if self.table_mode then
        for i, x in ipairs(self.value_table) do if x == v then self.idx, self.cur = i, x end end
    else
        self.cur = v
    end
    self:rebuild()
end

-- Los llamadores leen `spin.value` y `spin.value_index` dentro del callback.
function Spin:publish()
    self.value, self.value_index = self.cur, self.idx
end

function Spin:build(k, SW, SH)
    local M = k.px(28)
    local CW = SW - 2 * M
    local PAPER, ACCENT = k.theme()
    local items = {}
    header(self, k, SH, CW, items)

    -- [ − ]   valor   [ + ]
    local bs = k.px(64)
    local function stepper(label, n)
        local t = k.txt(label, "sansb", 26, { color = ACCENT })
        return k.tap(k.box(bs, bs, t, { border = k.thin(2), border_color = ACCENT, align = "center", radius = math.floor(bs / 2) }),
            function() self:move(n) end)
    end
    local big = k.txt(self:text(self.cur), "serif", 40, { bold = true, max_width = CW - 2 * bs - k.px(40) })
    local mid = CW - 2 * bs
    local left = math.floor((mid - big:getSize().w) / 2)
    items[#items + 1] = k.row(stepper("−", -1), k.gap(left), big, k.gap(mid - left - big:getSize().w), stepper("+", 1))
    -- saltos grandes cuando el rango lo pide
    if not self.table_mode and (self.value_max - self.value_min) > self.value_step * self.value_hold_step * 2 then
        items[#items + 1] = k.vs(14)
        local h = self.value_hold_step
        local function jump(label, n)
            local t = k.txt(label, "sans", 14)
            local w = math.floor((CW - k.px(12)) / 2)
            return k.tap(k.box(w, k.px(40), t, { border = k.thin(1.5), align = "center" }), function() self:move(n) end)
        end
        items[#items + 1] = k.row(jump("− " .. h, -h), k.gap(k.px(12)), jump("+ " .. h, h))
    end
    items[#items + 1] = k.vs(18)

    if self.default_value ~= nil then
        local text = self.default_text or ("Valor por defecto: " .. self:text(self.default_value))
        items[#items + 1] = wide(k, CW, text, function() self:set(self.default_value) end)
        items[#items + 1] = k.vs(8)
    end
    for _, e in ipairs({ { self.option_text, self.option_callback }, { self.extra_text, self.extra_callback } }) do
        if e[1] and e[2] then
            items[#items + 1] = wide(k, CW, e[1], function() self:publish(); e[2](self) end)
            items[#items + 1] = k.vs(8)
        end
    end
    local changed = self.ok_always_enabled or self.cur ~= self.original
    items[#items + 1] = footerButtons(self, k, CW, changed, function()
        self:publish()
        self.original = self.cur
        if self.callback then self.callback(self) end
        if self.keep_shown_on_apply then self:rebuild() else finish(self) end
    end)
    items[#items + 1] = k.vs(22)
    items.align = "left"
    return k.sheet(SW, M, items)
end

function Spin:dismiss() -- toque fuera = cancelar
    if self._gone then return end
    if self.cancel_callback then self.cancel_callback() end
    finish(self)
end

----------------------------------------------------------------- Radio (elección única)
local Radio = Base:extend{ position = "bottom" }

function Radio:init()
    self.options = {}
    for _, row in ipairs(self.radio_buttons or {}) do
        for _, cell in ipairs(row) do
            self.options[#self.options + 1] = cell
            if cell.checked then self.provider = cell.provider end
        end
    end
    self.original = self.provider
    Base.init(self)
end

function Radio:build(k, SW, SH)
    local M = k.px(28)
    local CW = SW - 2 * M
    local PAPER, ACCENT = k.theme()
    local items = {}
    header(self, k, SH, CW, items)
    local rowH = k.px(54)
    local room = math.floor(SH * 0.88) - k.px(260)
    if #self.options * rowH > room then rowH = math.max(k.px(38), math.floor(room / math.max(1, #self.options))) end
    for _, opt in ipairs(self.options) do
        local on = opt.provider == self.provider
        local label = k.txt(opt.text or "", on and "sansb" or "serif", 18,
            { color = on and ACCENT or nil, max_width = CW - k.px(70) })
        local ctl = Dialogs.control(k, { on = on, radio = true })
        items[#items + 1] = k.rule(CW, k.thin(1))
        items[#items + 1] = k.tap(k.box(CW, rowH, k.row(label, k.gap(CW - label:getSize().w - ctl:getSize().w), ctl), { bg = PAPER }),
            function() self.provider = opt.provider; self:rebuild() end)
    end
    items[#items + 1] = k.rule(CW, k.thin(1))
    items[#items + 1] = k.vs(16)
    if self.default_provider ~= nil then
        items[#items + 1] = wide(k, CW, "Valor por defecto", function() self.provider = self.default_provider; self:rebuild() end)
        items[#items + 1] = k.vs(8)
    end
    if self.extra_text and self.extra_callback then
        items[#items + 1] = wide(k, CW, self.extra_text, function() self:pick(); self.extra_callback(self) end)
        items[#items + 1] = k.vs(8)
    end
    items[#items + 1] = footerButtons(self, k, CW, self.provider ~= self.original or self.ok_always_enabled, function()
        self:pick()
        if self.callback then self.callback(self) end
        finish(self)
    end)
    items[#items + 1] = k.vs(22)
    items.align = "left"
    return k.sheet(SW, M, items)
end

-- Rellena fila y columna del elegido, que algunos llamadores leen.
function Radio:pick()
    for i, row in ipairs(self.radio_buttons or {}) do
        for j, cell in ipairs(row) do
            if cell.provider == self.provider then self.row, self.col = i, j end
        end
    end
end

function Radio:dismiss()
    if self._gone then return end
    if self.cancel_callback then self.cancel_callback() end
    finish(self)
end

----------------------------------------------------------------- DoubleSpin (dos valores)
-- Dos selectores lado a lado (p. ej. márgenes izquierdo y derecho, o un rango). Cada lado lleva su
-- etiqueta, mínimo, máximo, paso, precisión y `wrap`, con el prefijo left_/right_ de KOReader.
local DoubleSpin = Base:extend{ position = "bottom", left_text = "Izquierda", right_text = "Derecha",
    left_min = 1, left_max = 20, left_value = 1, right_min = 1, right_max = 20, right_value = 1 }

function DoubleSpin:init()
    self.l, self.r = self.left_value, self.right_value
    self.l0, self.r0 = self.l, self.r
    Base.init(self)
end

-- Mueve un lado: `side` = "left" | "right"; `n` pasos con signo.
function DoubleSpin:move(side, n)
    local step = self[side .. "_step"] or 1
    local lo, hi, wrap = self[side .. "_min"], self[side .. "_max"], self[side .. "_wrap"]
    local key = side == "left" and "l" or "r"
    local v = self[key] + n * step
    if v > hi then v = wrap and lo or hi elseif v < lo then v = wrap and hi or lo end
    self[key] = v
    self:rebuild()
end

function DoubleSpin:fmt(side, v)
    local s = string.format(self[side .. "_precision"] or "%d", v)
    return self.unit and self.unit ~= "" and (s .. " " .. self.unit) or s
end

function DoubleSpin:build(k, SW, SH)
    local M = k.px(28)
    local CW = SW - 2 * M
    local PAPER, ACCENT = k.theme()
    local items = {}
    header(self, k, SH, CW, items)
    local g = k.px(16)
    local colW = math.floor((CW - g) / 2)
    local bs = k.px(56)
    local function column(side)
        local key = side == "left" and "l" or "r"
        local function stepper(label, n)
            local t = k.txt(label, "sansb", 24, { color = ACCENT })
            return k.tap(k.box(bs, bs, t, { border = k.thin(2), border_color = ACCENT, align = "center", radius = math.floor(bs / 2) }),
                function() self:move(side, n) end)
        end
        local name = k.txt(self[side .. "_text"] or "", "sansb", 13, { color = ACCENT, max_width = colW })
        local big = k.txt(self:fmt(side, self[key]), "serif", 34, { bold = true, max_width = colW })
        local buttons = k.box(colW, bs, k.row(stepper("−", -1), k.gap(k.px(24)), stepper("+", 1)), { align = "center" })
        return k.col(
            k.box(colW, name:getSize().h + k.px(6), name, { align = "center" }),
            k.box(colW, big:getSize().h + k.px(10), big, { align = "center" }),
            k.vs(6), buttons)
    end
    items[#items + 1] = k.row(column("left"), k.gap(g), column("right"))
    items[#items + 1] = k.vs(18)
    if self.left_default ~= nil and self.right_default ~= nil then
        local text = self.default_text or ("Valor por defecto: " .. self:fmt("left", self.left_default)
            .. (self.is_range and " – " or " · ") .. self:fmt("right", self.right_default))
        items[#items + 1] = wide(k, CW, text, function() self.l, self.r = self.left_default, self.right_default; self:rebuild() end)
        items[#items + 1] = k.vs(8)
    end
    if self.extra_text and self.extra_callback then
        items[#items + 1] = wide(k, CW, self.extra_text, function() self.extra_callback(self.l, self.r) end)
        items[#items + 1] = k.vs(8)
    end
    local changed = self.ok_always_enabled or self.l ~= self.l0 or self.r ~= self.r0
    items[#items + 1] = footerButtons(self, k, CW, changed, function()
        self.left_value, self.right_value = self.l, self.r
        self.l0, self.r0 = self.l, self.r
        if self.callback then self.callback(self.l, self.r) end
        if self.keep_shown_on_apply then self:rebuild() else finish(self) end
    end)
    items[#items + 1] = k.vs(22)
    items.align = "left"
    return k.sheet(SW, M, items)
end

function DoubleSpin:dismiss()
    if self._gone then return end
    if self.cancel_callback then self.cancel_callback() end
    finish(self)
end

----------------------------------------------------------------- Multi (una pregunta, hasta tres respuestas)
-- Texto + «Cancelar» y dos opciones (choice1/choice2). Las opciones van como botones a todo el ancho;
-- el botón elegido cierra el cuadro y llama a su callback.
local Multi = Base:extend{ position = "center", dismissable = true,
    choice1_enabled = true, choice2_enabled = true }

function Multi:build(k, SW, SH)
    local PAPER = k.theme()
    local pad, b = k.px(26), k.thin(2)
    local w = SW - 2 * k.px(36)
    local IW = w - 2 * (pad + b)
    local items = { k.para(self.text or "", "serif", 18, IW, math.floor(SH * 0.5), { bg = PAPER }), k.vs(20) }
    local function choice(text_func, text, enabled, cb)
        local label = text_func and text_func() or text
        if enabled == false then
            local t = k.txt(label, "sansb", 14, { color = k.SOFT })
            return k.box(IW, k.px(50), t, { border = k.thin(1.5), border_color = k.SOFT, align = "center" })
        end
        return k.button(label, function()
            self._gone = true
            UIManager:close(self)
            if cb then cb() end
        end, { w = IW, h = k.px(50), primary = true })
    end
    items[#items + 1] = choice(self.choice1_text_func, self.choice1_text, self.choice1_enabled, self.choice1_callback)
    items[#items + 1] = k.vs(10)
    items[#items + 1] = choice(self.choice2_text_func, self.choice2_text, self.choice2_enabled, self.choice2_callback)
    items[#items + 1] = k.vs(10)
    items[#items + 1] = k.button(self.cancel_text or "Cancelar", function()
        self._gone = true
        UIManager:close(self)
        if self.cancel_callback then self.cancel_callback() end
    end, { w = IW, h = k.px(46) })
    items.align = "left"
    local body = k.VG(items)
    return k.box(w, body:getSize().h + 2 * (pad + b), body, { border = b, pad = pad, bg = PAPER, valign = "top" })
end

-- Sin botón «cancelar» propio de KOReader: tocar fuera equivale a cancelar, salvo `dismissable = false`.
function Multi:dismiss()
    if self._gone or self.dismissable == false then return end
    self._gone = true
    UIManager:close(self)
    if self.cancel_callback then self.cancel_callback() end
end

----------------------------------------------------------------- Layouts (idioma del teclado)
-- Lista de idiomas de la tecla del mundo (mantenerla pulsada). Sustituye a KeyboardLayoutDialog: mismo uso
-- (`parent` = la tecla, `keyboard_state`), pero sin ventana arrastrable, con el diseño de la app, y tocar un idioma
-- lo aplica al momento. Muestra los idiomas activados en Ajustes (✓ de KOReader); si no hay ninguno, todos.
local Layouts = Base:extend{ position = "bottom" }

function Layouts:init()
    local kb = self.parent.keyboard
    self.keyboard_state.force_current_layout = true -- KOReader pide así el idioma real, no el siguiente
    self.current = kb:getKeyboardLayout()
    self.keyboard_state.force_current_layout = false
    local util = require("util")
    local enabled = G_reader_settings:readSetting("keyboard_layouts") or {}
    local default = G_reader_settings:readSetting("keyboard_layout_default")
    local Language = require("ui/language")
    self.options = {}
    for code in require("ffi/util").orderedPairs(kb.lang_to_keyboard_layout) do
        if #enabled == 0 or util.arrayContains(enabled, code) or code == self.current then
            self.options[#self.options + 1] = {
                code = code,
                text = Language:getLanguageName(code) .. "  (" .. code:sub(1, 2) .. ")" .. (code == default and "  ★" or ""),
            }
        end
    end
    self.title_text = "Idioma del teclado"
    Base.init(self)
end

function Layouts:build(k, SW, SH)
    local M = k.px(28)
    local CW = SW - 2 * M
    local PAPER, ACCENT = k.theme()
    local items = {}
    header(self, k, SH, CW, items)
    local rowH = k.px(62)
    for _, opt in ipairs(self.options) do
        local on = opt.code == self.current
        local label = k.txt(opt.text, on and "sansb" or "serif", 20, { color = on and ACCENT or nil, max_width = CW - k.px(70) })
        local ctl = Dialogs.control(k, { on = on, radio = true })
        items[#items + 1] = k.rule(CW, k.thin(1))
        items[#items + 1] = k.tap(k.box(CW, rowH, k.row(label, k.gap(CW - label:getSize().w - ctl:getSize().w), ctl), { bg = PAPER }),
            function()
                self.parent.keyboard:setKeyboardLayout(opt.code)
                finish(self)
            end)
    end
    items[#items + 1] = k.rule(CW, k.thin(1))
    items[#items + 1] = k.vs(16)
    items[#items + 1] = k.button("Cancelar", function() finish(self) end, { w = CW, h = k.px(50) })
    items[#items + 1] = k.vs(22)
    items.align = "left"
    return k.sheet(SW, M, items)
end

function Layouts:dismiss() finish(self) end

Dialogs.Spin, Dialogs.Radio = Spin, Radio
Dialogs.Layouts = Layouts
Dialogs.DoubleSpin, Dialogs.Multi = DoubleSpin, Multi

end
