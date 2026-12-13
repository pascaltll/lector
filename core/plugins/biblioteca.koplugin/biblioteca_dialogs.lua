--[[--
Diálogos con el estilo de Biblioteca (sustituyen a los de KOReader).

Misma forma de uso que los originales, para poder cambiarlos sin tocar cada llamada:

    Sheet   = ButtonDialog   { title, buttons = { { {text, callback}, … }, … } }  → hoja que sube desde abajo
    Alert   = InfoMessage    { text, timeout, dismiss_callback }                    → tarjeta centrada
    Toast   = Notification   { text }                                               → aviso breve sobre la barra
    Confirm = ConfirmBox     { text, ok_text, ok_callback, cancel_text, cancel_callback }

Toman el tema del espacio actual (fondo y acento) de `Dialogs.kit`, que rellena
biblioteca_ui al dibujar.
--]]
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Eink = require("biblioteca_eink")
local Screen = Device.screen

local Dialogs = { kit = nil } -- kit: piezas de dibujo de biblioteca_ui (px, txt, box, tap…)

local CLOSE_WORDS = { Cancelar = true, Cerrar = true, Listo = true }

-- Rebote del dedo: en e-ink un toque a veces llega dos veces. El segundo caería en el
-- diálogo recién abierto (p. ej. en «Biblioteca», que cierra el libro). Durante un
-- momento tras abrir un diálogo se ignoran sus toques.
local SETTLE = 0.45
local socket = require("socket")
local shown_at = 0
function Dialogs.settling() return socket.gettime() - shown_at < SETTLE end
local counter = 0

----------------------------------------------------------------- base
local Base = InputContainer:extend{ position = "center", modal = true }

function Base:init()
    local k = Dialogs.kit
    self.k = k
    local SW, SH = Screen:getWidth(), Screen:getHeight()
    self:place()
    if not self.toast then
        counter = counter + 1
        local ev = "TapOutsideBiblioDlg" .. counter
        self.ges_events = { [ev] = { GestureRange:new{ ges = "tap", range = Geom:new{ x = 0, y = 0, w = SW, h = SH } } } }
        self["on" .. ev] = function(_, _, ges)
            if Dialogs.settling() then return true end
            if not (ges and ges.pos and ges.pos:intersectWith(self.dimen)) then self:dismiss() end
            return true
        end
        if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
    end
    if self.timeout then
        self._timer = function() self:dismiss() end
        UIManager:scheduleIn(self.timeout, self._timer)
    end
end

--- Construye el contenido y lo coloca (abajo, arriba, centro…).
function Base:place()
    local k = Dialogs.kit
    local SW, SH = Screen:getWidth(), Screen:getHeight()
    self.content = self:build(k, SW, SH)
    self[1] = self.content
    local s = self.content:getSize()
    local x = math.floor((SW - s.w) / 2)
    local y
    if self.position == "bottom" then y = SH - s.h
    elseif self.position == "top" then y = k.px(52) + k.px(14)
    elseif self.position == "toast" then y = SH - s.h - k.px(64) - k.px(18)
    else y = math.floor((SH - s.h) / 2) end
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
end

--- Volver a dibujar en su sitio (pasar página, cambiar una opción) sin cerrar y abrir:
-- un solo refresco parcial. Si encoge, se repinta también lo que queda al descubierto.
function Base:rebuild()
    if self._gone then return end
    local old = self.dimen
    self:place()
    local new = self.dimen
    if old.y < new.y or old.h > new.h then
        UIManager:setDirty("all", function() return Eink.page(false), old:combine(new) end)
    else
        UIManager:setDirty(self, function() return Eink.page(false), new end)
    end
end

function Base:paintTo(bb)
    self.content:paintTo(bb, self.dimen.x, self.dimen.y)
end

-- El diccionario de KOReader pregunta qué zona tapa su aviso «Buscando…».
function Base:getVisibleArea()
    if not self._gone then return self.dimen end
end

function Base:onShow()
    if not self.toast then shown_at = socket.gettime() end
    if self.fast_refresh and not self._fast then
        -- Opcional (`fast_refresh`): mientras el diálogo está abierto, refresco rápido de Boox (blanco y negro), como con
        -- el teclado. Ningún diálogo lo usa ahora: con texto largo (la tarjeta de Wikipedia) el 1 bit sale áspero y sucio.
        self._fast = true
        require("biblioteca_boox").typing(true)
    end
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    return true
end

-- ¿Otro diálogo ya tapa todo el sitio de `w`? Entonces cerrarlo no cambia nada en pantalla.
local function covered(w)
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        local o = stack[i].widget
        if o ~= w and o.modal and o.dimen then return o.dimen:contains(w.dimen) end
    end
    return false
end

-- `quiet_close`: al cerrarse no hace el refresco con destello de los diálogos grandes, solo uno normal,
-- y ninguno si otro diálogo (la tarjeta del diccionario) ya lo tapa. Así pasar del menú a la tarjeta
-- es una sola actualización de pantalla y no varias seguidas que se ven como ruido.
function Base:onCloseWidget()
    if self._timer then UIManager:unschedule(self._timer) end
    if self._fast then
        self._fast = false
        require("biblioteca_boox").typing(false)
    end
    if self.quiet_close and not self.toast and covered(self) then return end
    UIManager:setDirty(nil, function()
        if self.toast then return "fast", self.dimen end
        return self.quiet_close and "ui" or Eink.close(self.dimen), self.dimen
    end)
end

function Base:dismiss()
    if self._gone then return end
    self._gone = true
    UIManager:close(self)
    local cb = self.dismiss_callback or self.cancel_callback or self.tap_close_callback
    if cb then cb() end
end
function Base:onClose() self:dismiss(); return true end

-- Ejecuta un botón: cierra (si el que llama no lo hizo) y llama a su callback.
local function runner(self, cb, close_first)
    return function()
        if close_first and not self._gone then self._gone = true; UIManager:close(self) end
        if cb then cb() end
    end
end

----------------------------------------------------------------- Sheet
local Sheet = Base:extend{ position = "bottom" }

function Sheet:build(k, SW, SH)
    local M = k.px(28)
    local CW = SW - 2 * M
    local PAPER, ACCENT = k.theme()
    -- El título puede traer un texto explicativo tras una línea en blanco.
    local title, info = self.title or "", self.info
    local a, b = title:match("^(.-)\n\n(.*)$")
    if a then title, info = a, b
    else
        local first, rest = title:match("^([^\n]*)\n(.+)$")
        if first then title, info = first, rest end
    end
    local items = { k.vs(22) }
    local function add(w) if w then items[#items + 1] = w end end
    if title ~= "" then add(k.para(title, "serif", 22, CW, k.px(60), { bold = true, bg = PAPER })); add(k.vs(info and 6 or 14)) end
    if info then add(k.para(info, "sans", 13, CW, math.floor(SH * 0.3), { color = k.MUTED, bg = PAPER })); add(k.vs(14)) end

    local rows, closer, lines = {}, nil, {}
    for _, line in ipairs(self.buttons or {}) do
        local kept = {}
        for _, btn in ipairs(line) do
            local text = btn.text_func and btn.text_func() or btn.text
            if text and text ~= "" then
                local b = setmetatable({ text = text }, { __index = btn })
                if btn.enabled_func then b.enabled = btn.enabled_func() end
                if CLOSE_WORDS[text] and not closer then closer = b
                else rows[#rows + 1] = b; kept[#kept + 1] = b end
            end
        end
        if #kept > 0 then lines[#lines + 1] = kept end
    end
    -- Diálogos de KOReader con botones en filas (p. ej. al subrayar): rejilla compacta.
    local grid = false
    if self.grid then for _, l in ipairs(lines) do if #l > 1 then grid = true end end end
    if grid then return self:buildGrid(k, SW, SH, items, lines, closer, CW, M) end
    local used = 0
    for _, w in ipairs(items) do used = used + w:getSize().h end
    local footer = k.px(closer and 92 or 24)
    local rowH = k.px(54)
    local room = math.floor(SH * 0.88) - used - footer
    if #rows * rowH > room then rowH = math.max(k.px(38), math.floor(room / math.max(1, #rows))) end

    -- En una lista de opciones (alguna marcada con ✓) no se pone "›" en las demás.
    local choice = false
    for _, btn in ipairs(rows) do if btn.text:find("  ✓$") then choice = true end end
    for _, btn in ipairs(rows) do
        local text = btn.text
        local checked = text:find("  ✓$") ~= nil
        if checked then text = text:gsub("  ✓$", "") end
        local on, off = text:match("^●  (.*)$"), text:match("^○  (.*)$")
        local mark
        if on or off then
            text = on or off
            mark = k.txt(on and "●" or "○", "sans", 18, { color = ACCENT })
        elseif checked then
            mark = k.txt("✓", "sansb", 18, { color = ACCENT })
        elseif choice then
            mark = k.hs(1)
        else
            mark = k.txt("›", "sans", 24, { color = k.MUTED })
        end
        local disabled = btn.enabled == false
        local label = k.txt(text, checked and "sansb" or "serif", 18, {
            color = disabled and k.SOFT or (checked and ACCENT or nil), max_width = CW - k.px(40) })
        add(k.rule(CW, k.thin(1)))
        add(k.tap(k.box(CW, rowH, k.row(label, k.gap(CW - label:getSize().w - mark:getSize().w), mark), { bg = PAPER }),
            not disabled and runner(self, btn.callback, true) or function() end,
            btn.hold_callback and not disabled and runner(self, btn.hold_callback, true) or nil))
    end
    if #rows > 0 then add(k.rule(CW, k.thin(1))) end
    if closer then
        add(k.vs(16))
        add(k.button(closer.text, runner(self, closer.callback, true),
            { w = CW, h = k.px(50), primary = closer.text == "Listo" }))
    end
    add(k.vs(22))
    items.align = "left"
    return k.sheet(SW, M, items)
end

function Sheet:buildGrid(k, SW, SH, items, lines, closer, CW, M)
    local PAPER = k.theme()
    local g = k.px(8)
    local h = k.px(48)
    for i, line in ipairs(lines) do
        local n = #line
        local bw = math.floor((CW - (n - 1) * g) / n)
        local cells = {}
        for j, btn in ipairs(line) do
            if j > 1 then cells[#cells + 1] = k.gap(g) end
            local w = (j == n) and (CW - (n - 1) * g - (n - 1) * bw) or bw
            local disabled = btn.enabled == false
            local t = k.txt(btn.text, "sans", 14, { color = disabled and k.SOFT or nil, max_width = w - k.px(12) })
            cells[#cells + 1] = k.tap(k.box(w, h, t, { border = k.thin(1.5), align = "center", bg = PAPER }),
                not disabled and runner(self, btn.callback, true) or function() end,
                btn.hold_callback and not disabled and runner(self, btn.hold_callback, true) or nil)
        end
        if i > 1 then items[#items + 1] = k.vs(8) end
        items[#items + 1] = k.row(unpack(cells))
    end
    if closer then
        items[#items + 1] = k.vs(16)
        items[#items + 1] = k.button(closer.text, runner(self, closer.callback, true), { w = CW, h = k.px(50) })
    end
    items[#items + 1] = k.vs(22)
    items.align = "left"
    return k.sheet(SW, M, items)
end

-- Lo que el código de KOReader espera poder llamar en un ButtonDialog.
local Dummy = setmetatable({}, { __index = function() return function() end end })
function Sheet:getButtonById() return Dummy end
function Sheet:getScrolledOffset() return nil end
function Sheet:setScrolledOffset() end
function Sheet:setTitle(t) self.title = t end
function Sheet:getContentSize() return self.dimen end
function Sheet:onTapClose() self:dismiss(); return true end

----------------------------------------------------------------- tarjetas centradas
local function card(k, SW, inner_items)
    local PAPER = k.theme()
    local pad, b = k.px(26), k.thin(2)
    local w = SW - 2 * k.px(36)
    inner_items.align = "left"
    local body = k.VG(inner_items)
    return k.box(w, body:getSize().h + 2 * (pad + b), body, { border = b, pad = pad, bg = PAPER, valign = "top" })
end

local Alert = Base:extend{}

function Alert:build(k, SW, SH)
    local PAPER = k.theme()
    local IW = SW - 2 * k.px(36) - 2 * (k.px(26) + k.thin(2))
    local text = self.text or ""
    local head, rest = text:match("^([^\n]+)\n\n(.*)$")
    local items = {}
    if head and #head <= 60 then
        items[#items + 1] = k.para(head, "serif", 22, IW, nil, { bold = true, bg = PAPER })
        items[#items + 1] = k.vs(10)
        items[#items + 1] = k.para(rest, "sans", 15, IW, math.floor(SH * 0.55), { bg = PAPER })
    else
        items[#items + 1] = k.para(text, "serif", 18, IW, math.floor(SH * 0.6), { bg = PAPER })
    end
    -- Mensajes de espera ("Conectando…") y avisos con tiempo: sin botón.
    if not (text:match("…$") or self.timeout) then
        items[#items + 1] = k.vs(20)
        local btn = k.button("Entendido", function() self:dismiss() end, { primary = true })
        items[#items + 1] = k.row(k.gap(IW - btn:getSize().w), btn)
    end
    return card(k, SW, items)
end

----------------------------------------------------------------- Wait
-- Aviso de espera («Abriendo…», «Conectando…»): una píldora de acento sobre la barra, como el Toast pero
-- que se queda hasta que quien lo mostró lo cierre (o pasa `timeout`). No es «toast»: no se cierra con
-- cualquier toque ni deja pasar el evento, y no tapa el contenido como una tarjeta en medio.
local Wait = Base:extend{ position = "toast", modal = false }

function Wait:init()
    self.k = Dialogs.kit
    self:place()
    if self.timeout then
        self._timer = function() self:dismiss() end
        UIManager:scheduleIn(self.timeout, self._timer)
    end
end

function Wait:build(k, SW)
    local _, ACCENT = k.theme()
    local t = k.txt(self.text or "", "sansb", 15, { color = k.WHITE, max_width = SW - k.px(96) })
    local h = k.px(54)
    return k.box(t:getSize().w + k.px(52), h, t, { bg = ACCENT, radius = math.floor(h / 2), align = "center" })
end

function Wait:onShow()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    return true
end

function Wait:onCloseWidget()
    if self._timer then UIManager:unschedule(self._timer) end
    UIManager:setDirty(nil, function() return "fast", self.dimen end)
end

local Confirm = Base:extend{}

function Confirm:build(k, SW, SH)
    local PAPER = k.theme()
    local IW = SW - 2 * k.px(36) - 2 * (k.px(26) + k.thin(2))
    local items = { k.para(self.text or "", "serif", 18, IW, math.floor(SH * 0.6), { bg = PAPER }), k.vs(22) }
    local cancel = k.button(self.cancel_text or "Cancelar", function() self:dismiss() end)
    local ok = k.button(self.ok_text or "Aceptar", function()
        self._gone = true
        UIManager:close(self)
        if self.ok_callback then self.ok_callback() end
    end, { primary = true })
    items[#items + 1] = k.row(k.gap(IW - cancel:getSize().w - ok:getSize().w - k.px(12)), cancel, k.hs(12), ok)
    return card(k, SW, items)
end

----------------------------------------------------------------- Toast
local Toast = Base:extend{ position = "toast", toast = true, timeout = 3.5, modal = false }

function Toast:build(k, SW)
    local _, ACCENT = k.theme()
    local t = k.txt(self.text or "", "sansb", 14, { color = k.WHITE, max_width = SW - k.px(120) })
    local h = k.px(46)
    return k.box(t:getSize().w + k.px(44), h, t, { bg = ACCENT, radius = math.floor(h / 2), align = "center" })
end

----------------------------------------------------------------- Entry
-- Sustituye a InputDialog: { title, description, input, input_hint, text_type,
-- buttons = { { {text, callback, is_enter_default}, … } } }. Se coloca arriba para
-- dejar sitio al teclado de KOReader.
local InputText = require("ui/widget/inputtext")
local Entry = Base:extend{ position = "top", is_always_active = true } -- recibe el texto aunque el teclado esté encima

function Entry:build(k, SW, SH)
    local PAPER, ACCENT = k.theme()
    local pad, b = k.px(24), k.thin(2)
    local w = SW - 2 * k.px(20)
    local IW = w - 2 * (pad + b)
    local items = {}
    local function add(x) if x then items[#items + 1] = x end end
    add(k.txt(self.title or "", "serif", 22, { bold = true, max_width = IW }))
    if self.description then add(k.vs(6)); add(k.para(self.description, "sans", 13, IW, k.px(90), { color = k.MUTED, bg = PAPER })) end
    add(k.vs(14))
    local default_btn
    local row_btns = {}
    for _, line in ipairs(self.buttons or {}) do
        for _, btn in ipairs(line) do
            if btn.is_enter_default then default_btn = btn end
            row_btns[#row_btns + 1] = btn
        end
    end
    self._input = InputText:new{
        text = self.input or "", hint = self.input_hint or "", text_type = self.text_type, input_type = self.input_type,
        face = k.face("sans", 18), width = IW - 2 * (k.thin(2) + k.px(10)), bordersize = k.thin(2), padding = k.px(10), margin = 0,
        focused = true, scroll = false, parent = self,
        enter_callback = default_btn and function() if default_btn.callback then default_btn.callback() end end or nil,
    }
    add(self._input)
    add(k.vs(18))
    local ws, used = {}, 0
    for i, btn in ipairs(row_btns) do
        local primary = btn == default_btn
        local bw = k.button(btn.text, function() if btn.callback then btn.callback() end end, { primary = primary })
        if i > 1 then ws[#ws + 1] = k.hs(10); used = used + k.px(10) end
        ws[#ws + 1] = bw; used = used + bw:getSize().w
    end
    table.insert(ws, 1, k.gap(IW - used))
    add(k.row(unpack(ws)))
    items.align = "left"
    local body = k.VG(items)
    return k.box(w, body:getSize().h + 2 * (pad + b), body, { border = b, pad = pad, bg = PAPER, valign = "top" })
end

function Entry:getInputText() return self._input:getText() end
function Entry:onShowKeyboard() self._input:onShowKeyboard(); return true end
function Entry:onCloseWidget()
    if self._input then self._input:onCloseKeyboard() end
    Base.onCloseWidget(self)
end
-- Tocar fuera del cuadro (sobre el teclado no llega aquí): cerrar.
function Entry:onCloseDialog() self:dismiss() end

-- Hoja a medida: `builder(k, SW, SH, self)` devuelve el contenido.
local Custom = Base:extend{ position = "bottom" }
function Custom:build(k, SW, SH) return self.builder(k, SW, SH, self) end

-- Los textos de espera (una línea que acaba en «…», sin botones) van en píldora, no en tarjeta.
local alert_new = Alert.new
function Alert:new(o)
    if type(o) == "table" and not o.dismiss_callback and type(o.text) == "string"
        and o.text:match("…$") and not o.text:find("\n") then
        return Wait:new(o)
    end
    return alert_new(self, o)
end

Dialogs.Sheet, Dialogs.Alert, Dialogs.Confirm, Dialogs.Toast, Dialogs.Custom = Sheet, Alert, Confirm, Toast, Custom
Dialogs.Wait = Wait
Dialogs.Entry = Entry
require("biblioteca_dialogs_form")(Dialogs, Base)
require("biblioteca_dialogs_note")(Dialogs, Base)
require("biblioteca_dialogs_values")(Dialogs, Base)

require("biblioteca_dialogs_restyle")(Dialogs, Sheet, Alert, Confirm, Toast)

return Dialogs
