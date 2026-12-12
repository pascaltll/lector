--[[--
Ajustes avanzados de página y texto, con el estilo de Biblioteca.

No se rehace cada opción a mano: se leen las mismas tablas con las que KOReader
dibuja su menú inferior (`ui/data/creoptions.lua` para EPUB/FB2/MOBI y
`ui/data/koptoptions.lua` para PDF/DjVu, en `ui.config.options`) y se aplican igual
que hace su ConfigDialog:

    ConfigChange(nombre, valor)   → guarda el valor en document.configurable
    <evento>(argumento)           → lo aplica (SetFontSize, SetPageMargins…)

Así salen todas, ya traducidas por KOReader, y también las que añadan versiones futuras.
Lo único que no se ofrece es el ajuste fino con números (`more_options`): se elige
entre los pasos de cada opción, como en los botones de KOReader.
--]]
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

local O = {}

-- Nombre de cada pestaña según su icono en las tablas de KOReader.
local TABS = {
    ["appbar.rotation"] = "Girar", ["appbar.crop"] = "Márgenes", ["appbar.pagefit"] = "Zoom",
    ["appbar.pageview"] = "Diseño", ["appbar.textsize"] = "Letra", ["appbar.contrast"] = "Contraste",
    ["appbar.settings"] = "Más",
}

-- Etiquetas que KOReader deja en bruto o en inglés.
local LABELS = { osd = "Orientación (osd)" }

local function same(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 1e-6 end
    if type(a) == "table" and type(b) == "table" then
        if #a ~= #b then return false end
        for i = 1, #a do if not same(a[i], b[i]) then return false end end
        return true
    end
    return a == b
end

local function call(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
end

--- Botones de una opción: { {text, value, arg} }, posición marcada (o nil) y si es de acciones.
local function choices(opt, conf)
    local texts = opt.toggle or opt.item_text or opt.labels
    local values, args = opt.values or {}, opt.args or {}
    local n = math.max(#values, #args, texts and #texts or 0)
    local list = {}
    for i = 1, n do
        local t = texts and texts[i]
        if t == nil then
            local v = values[i]
            if type(v) == "table" and type(v[1]) == "number" then t = tostring(v[1]) -- márgenes {izq, dcha}
            elseif type(v) == "number" then t = tostring(v)
            else t = tostring(i) end
        end
        list[i] = { text = LABELS[tostring(t)] or tostring(t), pos = i }
    end
    if #values == 0 then return list, nil end -- p. ej. «más pequeña / más grande»: acciones
    local cur = opt.current_func and call(opt.current_func)
    if cur == nil then cur = conf[opt.name] end
    local sel
    for i, v in ipairs(values) do if same(v, cur) then sel = i; break end end
    return list, sel
end

local function apply(ui, opt, pos)
    local conf = ui.document.configurable
    if opt.values and opt.values[pos] ~= nil then
        ui:handleEvent(Event:new("ConfigChange", opt.name, opt.values[pos]))
        conf[opt.name] = opt.values[pos] -- por si nadie atiende ConfigChange
    end
    if opt.event then
        local args = opt.args or {}
        ui:handleEvent(Event:new(opt.event, args[pos]))
    end
end

--- Una opción = su nombre (con «?» si tiene ayuda) y una fila de botones con los valores.
-- `choose(pos)` se llama al tocar uno.
local function optionBlock(k, ui, o, CW, choose)
    local PAPER, ACCENT = k.theme()
    local conf, doc = ui.document.configurable, ui.document
    local opt = o.opt
    local enabled = not opt.enabled_func or call(opt.enabled_func, conf, doc) ~= false
    local list, sel = choices(opt, conf)
    local parts = { k.vs(6), k.box(CW, k.thin(1), k.vs(0), { bg = k.SOFT }), k.vs(9) }
    local help = opt.help_text or (opt.help_text_func and call(opt.help_text_func, conf, doc))
    -- nombre a la izquierda; a la derecha el valor actual (o «No disponible») y la ayuda
    local nameW = k.txt(o.name, "serif", 17, { bold = true, color = enabled and k.BLACK or k.SOFT, max_width = math.floor(CW * 0.55) })
    local right = {}
    local status
    if not enabled then status = "No disponible ahora"
    elseif sel and list[sel] and #list > 2 then status = list[sel].text end
    if status then right[#right + 1] = k.txt(status, "sansb", 13, { color = enabled and ACCENT or k.MUTED, max_width = math.floor(CW * 0.35) }) end
    if help then
        local d = k.px(30)
        local q = k.txt("?", "sansb", 13, { color = k.BLACK })
        local btn = k.tap(k.box(d, d, q, { align = "center", border = k.thin(1.5), border_color = k.BLACK, radius = math.floor(d / 2) }),
            function() UIManager:show(Dialogs.Alert:new{ text = o.name .. "\n\n" .. help }) end)
        if #right > 0 then right[#right + 1] = k.hs(12) end
        right[#right + 1] = btn
    end
    local rightW = k.row(unpack(right))
    local rw = #right > 0 and rightW:getSize().w or 0
    parts[#parts + 1] = k.row(nameW, k.gap(CW - nameW:getSize().w - rw), #right > 0 and rightW or k.gap(0))
    parts[#parts + 1] = k.vs(7)
    -- columnas según lo largo de los textos
    local longest = 0
    for _, c in ipairs(list) do longest = math.max(longest, #c.text) end
    local per = longest <= 4 and 6 or (longest <= 9 and 4 or (longest <= 14 and 3 or 2))
    per = math.min(per, #list)
    local g = k.px(8)
    local bw = math.floor((CW - (per - 1) * g) / per)
    for i = 1, #list, per do
        local cells = {}
        for j = i, math.min(#list, i + per - 1) do
            local c = list[j]
            if j > i then cells[#cells + 1] = k.gap(g) end
            local on = sel == c.pos
            local t = k.txt(c.text, on and "sansb" or "sans", 13,
                { color = on and k.WHITE or (not enabled and k.SOFT or nil), max_width = bw - k.px(8) })
            cells[#cells + 1] = k.tap(k.box(bw, k.px(42), t, { align = "center",
                bg = on and (enabled and ACCENT or k.SOFT) or PAPER, border = on and 0 or k.thin(1.5),
                border_color = enabled and k.BLACK or k.SOFT }),
                enabled and function() choose(c.pos) end or function() end)
        end
        if i > 1 then parts[#parts + 1] = k.vs(g) end
        parts[#parts + 1] = k.row(unpack(cells))
    end
    parts.align = "left"
    return k.VG(parts)
end

--- Reparte los bloques en páginas de alto `avail`.
local function paginate(blocks, avail)
    local pages, cur, used = { {} }, 1, 0
    for _, b in ipairs(blocks) do
        local h = b:getSize().h
        if used + h > avail and used > 0 then cur = cur + 1; pages[cur] = {}; used = 0 end
        table.insert(pages[cur], b); used = used + h
    end
    return pages
end

--- Abre la pantalla. `tab` y `page`: dónde estaba (al reabrir tras un cambio).
function O.show(ui, back, tab, page)
    local tables = ui.config and ui.config.options
    if not tables then return end
    local conf = ui.document.configurable
    local doc = ui.document
    -- Pestañas con al menos una opción visible (se recalcula al redibujar: una opción
    -- puede mostrar u ocultar otras). «Pantalla» (girar) va al final: es la que menos se
    -- usa y la que más fácil se toca sin querer.
    local function computeTabs()
        local list, last = {}, nil
        for _, t in ipairs(tables) do
            local opts = {}
            for _, opt in ipairs(t.options or {}) do
                local visible = opt.show ~= false and (not opt.show_func or call(opt.show_func, conf, doc) ~= false)
                local name = opt.name_text or opt.alt_name_text or (opt.name_text_func and call(opt.name_text_func, conf, doc))
                if visible and name and (opt.toggle or opt.item_text or opt.labels or opt.values or opt.args) then
                    opts[#opts + 1] = { opt = opt, name = name }
                end
            end
            if #opts > 0 then
                local entry = { name = TABS[t.icon] or "Otros", opts = opts }
                if t.icon == "appbar.rotation" then last = entry else list[#list + 1] = entry end
            end
        end
        if last then list[#list + 1] = last end
        return list
    end
    local tabs = computeTabs()
    if #tabs == 0 then return end
    tab = math.max(1, math.min(#tabs, tab or 1))

    local dlg
    local function reopen(t, p) tab, page = t, p; dlg:rebuild() end -- un solo refresco, sin cerrar
    dlg = Dialogs.Custom:new{ position = "bottom", builder = function(k, SW, SH)
        local PAPER, ACCENT = k.theme()
        local M = k.px(28)
        local CW = SW - 2 * M
        -- hoja de abajo (el texto se ve encima mientras se cambia)
        local HH = math.floor(SH * 0.62)
        local headH, footH = k.px(56), k.px(64)
        tabs = computeTabs()
        tab = math.max(1, math.min(#tabs, tab or 1))

        -- cabecera
        local backT = k.txt("‹  Volver", "sansb", 15, { color = k.WHITE })
        local title = k.txt(ui.paging and "AJUSTES DE PÁGINA" or "AJUSTES DE TEXTO", "sansb", 13, { color = k.WHITE })
        local head = k.box(SW, headH, k.row(k.gap(M),
            k.tap(k.box(backT:getSize().w + k.px(10), headH, backT), function()
                UIManager:close(dlg); if back then UIManager:nextTick(back) end
            end),
            k.gap(CW - backT:getSize().w - k.px(10) - title:getSize().w), title), { bg = ACCENT })

        -- pestañas
        local pills = {}
        for i, t in ipairs(tabs) do
            local on = i == tab
            local tt = k.txt(t.name, on and "sansb" or "sans", 13, { color = on and k.WHITE or nil })
            local h = k.px(34)
            pills[#pills + 1] = k.tap(k.box(tt:getSize().w + k.px(28), h, tt, { bg = on and ACCENT or PAPER,
                border = k.thin(1.5), border_color = on and ACCENT or k.BLACK, radius = math.floor(h / 2), align = "center" }),
                function() reopen(i, 1) end)
        end
        local tabRow = k.flow(pills, CW, k.px(8))

        local blocks = {}
        for _, o in ipairs(tabs[tab].opts) do
            blocks[#blocks + 1] = optionBlock(k, ui, o, CW, function(pos)
                apply(ui, o.opt, pos)
                reopen(tab, page)
            end)
        end

        local avail = HH - headH - footH - tabRow:getSize().h - k.px(30)
        local pages = paginate(blocks, avail)
        page = math.max(1, math.min(#pages, page or 1))
        local items = { k.vs(16), tabRow, k.vs(6) }
        for _, b in ipairs(pages[page]) do items[#items + 1] = b end
        items.align = "left"
        local body = k.box(SW, HH - headH - footH, k.row(k.gap(M), k.VG(items)), { bg = PAPER, valign = "top" })

        local foot
        if #pages > 1 then
            local prev = k.button("‹", function() reopen(tab, page - 1) end, { w = k.px(70), h = k.px(44) })
            local nxt = k.button("›", function() reopen(tab, page + 1) end, { w = k.px(70), h = k.px(44) })
            local mid = k.txt(page .. " de " .. #pages, "sans", 14, { color = k.MUTED })
            local free = CW - 2 * k.px(70) - mid:getSize().w
            foot = k.row(prev, k.gap(free / 2), mid, k.gap(free - math.floor(free / 2)), nxt)
        else
            foot = k.txt("Los cambios se aplican al momento y se guardan con este libro.", "sans", 12,
                { color = k.MUTED, max_width = CW })
        end
        local footer = k.box(SW, footH, k.col(k.rule(SW, k.thin(2)),
            k.box(SW, footH - k.thin(2), k.row(k.gap(M), foot), { bg = PAPER })), { bg = PAPER, valign = "top" })
        return k.box(SW, HH, k.col(head, body, footer), { bg = PAPER, valign = "top" })
    end }
    UIManager:show(dlg)
end

return O
