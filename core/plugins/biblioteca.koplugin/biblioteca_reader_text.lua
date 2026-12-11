--[[--
La letra de los libros sin páginas fijas: tamaño, fuente, márgenes.
Añade sus funciones a biblioteca_reader.
--]]
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

return function(R)

----------------------------------------------------------------- Letra (EPUB, FB2, MOBI…)
local LINE = { { "Junto", 90 }, { "Normal", 100 }, { "Amplio", 120 } }
local MARGINS = { { "Estrecho", 8 }, { "Normal", 15 }, { "Ancho", 30 } }
local FONTS = { "Literata", "Noto Serif", "Noto Sans", "Bitter", "Source Serif 4" }

--- La letra y los márgenes del libro abierto.
function R.styleOf(ui)
    local conf = ui.document.configurable or {}
    return {
        size = conf.font_size, line = conf.line_spacing,
        margin = conf.h_page_margins and conf.h_page_margins[1],
        face = ui.font and ui.font.font_face,
    }
end

--- Pone al libro abierto la letra elegida para todos (solo libros de texto).
function R.applyStyle(ui, style)
    if not ui.rolling or not style then return end
    local now = R.styleOf(ui)
    if style.face and style.face ~= now.face then ui:handleEvent(Event:new("SetFont", style.face)) end
    if style.size and style.size ~= now.size then ui:handleEvent(Event:new("SetFontSize", style.size)) end
    if style.line and style.line ~= now.line then ui:handleEvent(Event:new("SetLineSpace", style.line)) end
    if style.margin and style.margin ~= now.margin then
        ui.document.configurable.h_page_margins = { style.margin, style.margin }
        ui:handleEvent(Event:new("SetPageHorizMargins", { style.margin, style.margin }))
    end
end

function R.textSheet(ui, back)
    local conf = ui.document.configurable or {}
    local size, line, margin, face
    local function read() -- valores actuales (cambian con cada toque)
        size = conf.font_size or 22
        line = conf.line_spacing or 100
        margin = conf.h_page_margins and conf.h_page_margins[1] or 15
        face = ui.font and ui.font.font_face
    end
    local available = {}
    local ok, list = pcall(function() return require("document/credocument"):engineInit().getFontFaces() end)
    if ok and type(list) == "table" then for _, f in ipairs(list) do available[f] = true end end

    local dlg
    local function again() dlg:rebuild() end
    local function apply(fn) return function() fn(); again() end end

    dlg = Dialogs.Custom:new{ builder = function(k, SW)
        read()
        local PAPER, ACCENT = k.theme()
        local M = k.px(28)
        local CW = SW - 2 * M
        local items = { k.vs(20), k.txt("Letra y márgenes", "serif", 22, { bold = true }), k.vs(16) }
        local function add(w) items[#items + 1] = w end
        local function choice(labelText, opts, cur, on)
            add(k.label(labelText)); add(k.vs(8))
            local n, g = #opts, k.px(8)
            local bw = math.floor((CW - (n - 1) * g) / n)
            local cells = {}
            for i, opt in ipairs(opts) do
                if i > 1 then cells[#cells + 1] = k.gap(g) end
                local sel = opt[2] == cur
                local t = k.txt(opt[1], sel and "sansb" or "sans", 14, { color = sel and k.WHITE or nil, max_width = bw - k.px(10) })
                cells[#cells + 1] = k.tap(k.box(bw, k.px(46), t, { bg = sel and ACCENT or PAPER, border = sel and 0 or k.thin(1.5), align = "center" }),
                    apply(function() on(opt[2]) end))
            end
            add(k.row(unpack(cells))); add(k.vs(18))
        end
        -- tamaño: A−  22  A+
        add(k.label("TAMAÑO")); add(k.vs(8))
        local minus = k.button("A−", apply(function() ui:handleEvent(Event:new("SetFontSize", size - 1)) end), { w = k.px(110), h = k.px(50), size = 16 })
        local plus = k.button("A+", apply(function() ui:handleEvent(Event:new("SetFontSize", size + 1)) end), { w = k.px(110), h = k.px(50), size = 20 })
        local val = k.txt(tostring(size), "serif", 24, { bold = true })
        local free = CW - 2 * k.px(110) - val:getSize().w
        add(k.row(minus, k.gap(free / 2), val, k.gap(free - math.floor(free / 2)), plus)); add(k.vs(18))
        choice("INTERLINEADO", LINE, line, function(v) ui:handleEvent(Event:new("SetLineSpace", v)) end)
        local near = MARGINS[1][2] -- el más parecido al actual
        for _, m in ipairs(MARGINS) do if math.abs(m[2] - margin) < math.abs(near - margin) then near = m[2] end end
        choice("MÁRGENES", MARGINS, near, function(v)
            conf.h_page_margins = { v, v }
            ui:handleEvent(Event:new("SetPageHorizMargins", { v, v }))
        end)
        local fonts = {}
        for _, f in ipairs(FONTS) do
            if available[f] or not next(available) then fonts[#fonts + 1] = { f, f } end
            if #fonts == 3 then break end
        end
        if #fonts > 0 then
            choice("TIPOGRAFÍA", fonts, face, function(v) ui:handleEvent(Event:new("SetFont", v)) end)
        end
        local more = k.button("Ajustes avanzados de texto", function()
            UIManager:close(dlg)
            UIManager:nextTick(function() require("biblioteca_options").show(ui, function() R.textSheet(ui, back) end) end)
        end, { w = CW, h = k.px(46) })
        local done = k.button("Listo", function()
            if R.style and R.style.get() then R.style.set(R.styleOf(ui)) end -- lo último que elegiste
            UIManager:close(dlg)
        end, { w = CW, h = k.px(50), primary = true })
        if R.style then
            local fixed = R.style.get() ~= nil
            add(k.button(fixed and "✓ Misma letra en todos mis libros" or "Usar esta letra en todos mis libros",
                apply(function() R.style.set(not fixed and R.styleOf(ui) or nil) end), { w = CW, h = k.px(46) }))
            add(k.vs(10))
        end
        add(more); add(k.vs(10)); add(done); add(k.vs(22))
        items.align = "left"
        return k.sheet(SW, M, items)
    end }
    UIManager:show(dlg)
end

end
