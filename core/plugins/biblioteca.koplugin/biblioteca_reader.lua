--[[--
Pantallas de Biblioteca dentro del lector de KOReader.

Sustituyen a las de KOReader en lo que más se usa al leer, con el estilo de
Biblioteca: Contenidos, Notas del libro, Ir a página, Buscar y Letra.
Lo demás sigue a un toque («Más opciones»: el menú completo de KOReader).
--]]
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

local R = {}

----------------------------------------------------------------- lista a pantalla completa
-- items = { { text, sub, right, depth, current, callback } }. Se pagina; al abrirse
-- muestra la página del elemento marcado como `current`.
function R.list(o, page)
    local dlg
    local per -- filas por página (se calcula al dibujar)
    local function reopen(p) page = p; dlg:rebuild() end -- un solo refresco, sin cerrar
    dlg = Dialogs.Custom:new{ position = "bottom", builder = function(k, SW, SH)
        local PAPER, ACCENT = k.theme()
        local M = k.px(28)
        local CW = SW - 2 * M
        local rowH = k.px(o.compact and 50 or 64)
        local headH, footH = k.px(64), k.px(70)
        per = math.max(3, math.floor((SH - headH - footH - k.px(10)) / rowH))
        local pages = math.max(1, math.ceil(#o.items / per))
        if not page then
            page = 1
            for i, it in ipairs(o.items) do if it.current then page = math.ceil(i / per) end end
        end
        page = math.max(1, math.min(pages, page))

        -- cabecera: ‹ Volver · título
        local back = k.txt("‹  Volver", "sansb", 15, { color = k.WHITE })
        local title = k.txt(o.title, "sansb", 13, { color = k.WHITE, max_width = CW - back:getSize().w - k.px(30) })
        local head = k.box(SW, headH, k.row(k.gap(M),
            k.tap(k.box(back:getSize().w + k.px(10), headH, back), function() UIManager:close(dlg); if o.on_back then o.on_back() end end),
            k.gap(CW - back:getSize().w - k.px(10) - title:getSize().w), title), { bg = ACCENT })

        local items = {}
        if #o.items == 0 then
            items[#items + 1] = k.vs(40)
            items[#items + 1] = k.para(o.empty or "No hay nada aquí.", "serif", 17, CW, nil, { color = k.MUTED, bg = PAPER })
        end
        for i = (page - 1) * per + 1, math.min(#o.items, page * per) do
            local it = o.items[i]
            local indent = k.px(18) * math.min(4, it.depth or 0)
            local right = it.right and k.txt(it.right, "sans", 13, { color = k.MUTED }) or nil
            local rw = right and right:getSize().w + k.px(12) or 0
            local tw = CW - indent - rw
            local main = k.txt(it.text, it.current and "sansb" or "serif", it.depth and it.depth > 0 and 16 or 17,
                { color = it.current and ACCENT or nil, max_width = tw })
            local body = main
            if it.sub then
                body = k.col(main, k.vs(2), k.txt(it.sub, "sans", 12, { color = k.MUTED, max_width = tw }))
            end
            local line = k.row(k.gap(indent), body, k.gap(tw - body:getSize().w + k.px(12)), right)
            items[#items + 1] = k.tap(k.box(CW, rowH, line, { bg = PAPER }), function()
                UIManager:close(dlg)
                if it.callback then UIManager:nextTick(it.callback) end
            end, it.hold and function() UIManager:close(dlg); UIManager:nextTick(it.hold) end or nil)
            items[#items + 1] = k.rule(CW, k.thin(1))
        end
        items.align = "left"
        local list = k.box(SW, SH - headH - footH, k.row(k.gap(M), k.VG(items)), { bg = PAPER, valign = "top" })

        -- pie: paginador
        local foot
        if pages > 1 then
            local prev = k.button("‹", function() reopen(page - 1) end, { w = k.px(70), h = k.px(44) })
            local nxt = k.button("›", function() reopen(page + 1) end, { w = k.px(70), h = k.px(44) })
            local mid = k.txt("Página " .. page .. " de " .. pages, "sans", 14, { color = k.MUTED })
            local free = CW - 2 * k.px(70) - mid:getSize().w
            foot = k.row(prev, k.gap(free / 2), mid, k.gap(free - math.floor(free / 2)), nxt)
        else
            foot = k.txt(o.footer or "", "sans", 13, { color = k.MUTED, max_width = CW })
        end
        local footer = k.box(SW, footH, k.col(k.rule(SW, k.thin(2)), k.box(SW, footH - k.thin(2), k.row(k.gap(M), foot), { bg = PAPER })),
            { bg = PAPER, valign = "top" })
        return k.box(SW, SH, k.col(head, list, footer), { bg = PAPER, valign = "top" })
    end }
    -- pasar página con los botones físicos o deslizando
    dlg.onNextPage = function() if page then reopen(page + 1) end; return true end
    dlg.onPrevPage = function() if page then reopen(page - 1) end; return true end
    local Device = require("device")
    if Device:hasKeys() then
        dlg.key_events = dlg.key_events or {}
        dlg.key_events.NextPage = { { Device.input.group.PgFwd } }
        dlg.key_events.PrevPage = { { Device.input.group.PgBack } }
    end
    local GestureRange = require("ui/gesturerange")
    dlg.ges_events.SwipeList = { GestureRange:new{ ges = "swipe", range = dlg.dimen } }
    dlg.onSwipeList = function(_, _, ges)
        if ges.direction == "west" then dlg.onNextPage()
        elseif ges.direction == "east" then dlg.onPrevPage() end
        return true
    end
    UIManager:show(dlg, "flashui")
    return dlg
end

----------------------------------------------------------------- utilidades
local function curPage(ui) return ui:getCurrentPage() or 1 end

local function gotoPage(ui, page, xp)
    if ui.link and ui.link.addCurrentLocationToStack then pcall(ui.link.addCurrentLocationToStack, ui.link) end
    if xp and ui.rolling then
        ui:handleEvent(Event:new("GotoXPointer", xp, xp))
    else
        ui:handleEvent(Event:new("GotoPage", page))
    end
end

----------------------------------------------------------------- Contenidos
function R.toc(ui, back)
    local toc = ui.toc
    pcall(toc.fillToc, toc)
    local entries = toc.toc or {}
    local cur = curPage(ui)
    local cur_idx
    pcall(function() cur_idx = toc:getTocIndexByPage(ui.paging and cur or ui.document:getXPointer()) end)
    local items = {}
    for i, e in ipairs(entries) do
        local title = (e.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
        items[#items + 1] = {
            text = title ~= "" and title or ("Sección " .. i), depth = math.max(0, (e.depth or 1) - 1),
            right = e.page and tostring(e.page) or nil, current = i == cur_idx,
            callback = function() gotoPage(ui, e.page, e.xpointer) end,
        }
    end
    R.list({ title = "CONTENIDOS", items = items, on_back = back,
        empty = "Este documento no tiene índice. Usa «Ir a página» o «Buscar».",
        footer = #items .. " entradas" }, nil)
end

----------------------------------------------------------------- Notas de este libro
function R.notes(ui, back)
    local list = ui.annotation and ui.annotation.annotations or {}
    local cur = curPage(ui)
    local items = {}
    for _, a in ipairs(list) do
        local pageno = a.pageno
        if not pageno then
            pageno = ui.rolling and type(a.page) == "string" and ui.document:getPageFromXPointer(a.page) or a.page
        end
        local text = (a.text or ""):gsub("%s+", " ")
        local sub = {}
        if a.note and a.note ~= "" then sub[#sub + 1] = "✎ " .. a.note:gsub("%s+", " ") end
        if a.chapter and a.chapter ~= "" then sub[#sub + 1] = a.chapter end
        items[#items + 1] = {
            text = text ~= "" and ("«" .. text .. "»") or "Marcador", sub = table.concat(sub, "  ·  "),
            right = "p. " .. tostring(pageno or "?"),
            current = tonumber(pageno) == cur,
            callback = function() gotoPage(ui, tonumber(pageno), a.page ~= pageno and type(a.page) == "string" and a.page or nil) end,
        }
    end
    R.list({ title = "NOTAS Y SUBRAYADOS", items = items, on_back = back,
        empty = "Aún no hay notas en este libro.\n\nMantén pulsada una palabra y arrastra para subrayar; "
            .. "toca la esquina de arriba a la derecha para poner un marcador.",
        footer = #items .. (#items == 1 and " nota" or " notas") }, nil)
end

----------------------------------------------------------------- Ir a página
function R.gotoDialog(ui)
    local total = ui.document:getPageCount() or 1
    local dlg
    local function go()
        local n = tonumber(dlg:getInputText())
        if not n then return end
        UIManager:close(dlg)
        gotoPage(ui, math.max(1, math.min(total, math.floor(n))))
    end
    dlg = Dialogs.Entry:new{
        title = "Ir a página",
        description = "Estás en la " .. curPage(ui) .. " de " .. total .. ".",
        input_hint = "1 – " .. total, input_type = "number",
        buttons = { {
            { text = "Cancelar", callback = function() UIManager:close(dlg) end },
            { text = "Ir", is_enter_default = true, callback = go },
        } },
    }
    dlg.onPageButton = function(_, d) reopen((page or 1) + d) end -- botones laterales
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

----------------------------------------------------------------- Buscar en el libro
function R.searchDialog(ui)
    local dlg
    local last = ui.doc_settings and ui.doc_settings:readSetting("fulltext_search_last_search_text") or ""
    local function go()
        local text = dlg:getInputText()
        if not text or text == "" then return end
        UIManager:close(dlg)
        UIManager:nextTick(function() ui.search:searchCallback(nil, text) end)
    end
    dlg = Dialogs.Entry:new{
        title = "Buscar en el libro",
        description = "Encuentra todas las veces que aparece una palabra o frase.",
        input = last, input_hint = "Palabra o frase",
        buttons = { {
            { text = "Cancelar", callback = function() UIManager:close(dlg) end },
            { text = "Buscar", is_enter_default = true, callback = go },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

----------------------------------------------------------------- Resultados de búsqueda
-- KOReader busca (en un proceso aparte) y guarda los resultados en ui.search; aquí solo
-- cambia cómo se muestran. `enabled()` permite volver a la lista original.
local function context(it, n_before)
    local before = (it.prev_text or ""):gsub("%s+", " ")
    if #before > n_before then before = "…" .. before:sub(-n_before):gsub("^[\128-\191]+", "") end
    local word = (it.matched_word_prefix or "") .. (it.matched_text or "") .. (it.matched_word_suffix or "")
    local after = (it.next_text or ""):gsub("%s+", " ")
    return before .. word .. after
end

--- Lleva al resultado `i` y lo marca, como hace KOReader (gotoResultsItem), sin su barra.
local function showResult(self, item)
    if self.ui.rolling then
        self.ui.link:addCurrentLocationToStack()
        self.ui.rolling:onGotoXPointer(item.start, item.start) -- marca la línea
        self.ui.document:getTextFromXPointers(item.start, item["end"], true) -- subraya
    else
        if not self.skim_mode then
            self.skim_mode = true
            self.ui.paging:enterSkimMode() -- página entera
        end
        local page = item.start
        local boxes = {}
        for i, b in ipairs(item.boxes or {}) do boxes[i] = self.ui.document:nativeToPageRectTransform(page, b) end
        self.ui.link:onGotoLink({ page = page - 1 })
        self.view.highlight.temp[page] = boxes
    end
end

--- Barra de abajo para ir de un resultado a otro:  ↺ Volver · ‹ · 3 de 12 · › · ✕
local function resultBar(self, index)
    local results = self.result_menu.item_table
    local item = results[index]
    local pageno = self.ui.rolling and self.ui.document:getPageFromXPointer(item.start) or item.start
    local dlg
    local function go(i) UIManager:close(dlg); UIManager:nextTick(function() self:gotoResultsItem(i) end) end
    dlg = Dialogs.Custom:new{
        tap_close_callback = function() self:restorePageView() end,
        builder = function(k, SW)
            local PAPER, ACCENT = k.theme()
            local M = k.px(20)
            local CW = SW - 2 * M
            local h, g = k.px(48), k.px(8)
            local function btn(label, w, cb, hold, o)
                o = o or {}
                local t = k.txt(label, o.bold and "sansb" or "sans", o.size or 15,
                    { color = o.off and k.SOFT or (o.primary and k.WHITE or nil), max_width = w - k.px(8) })
                return k.tap(k.box(w, h, t, { border = o.primary and 0 or k.thin(1.5), align = "center",
                    bg = o.primary and ACCENT or PAPER }), not o.off and cb or function() end, not o.off and hold or nil)
            end
            local side, arrow = k.px(104), k.px(64)
            local mid = CW - 2 * side - 2 * arrow - 4 * g
            local row = k.row(
                btn("↺ Volver", side, function()
                    UIManager:close(dlg); self:restorePageView(); self:onGoToStartPage()
                end),
                k.gap(g),
                btn("‹", arrow, function() go(index - 1) end, function() go(1) end, { size = 24, off = index <= 1 }),
                k.gap(g),
                btn(index .. " de " .. #results .. "  ·  p. " .. pageno, mid, function()
                    UIManager:close(dlg)
                    self.findall_results_item_index = index
                    UIManager:nextTick(function() self:onShowFindAllResults() end)
                end, nil, { bold = true, primary = true }),
                k.gap(g),
                btn("›", arrow, function() go(index + 1) end, function() go(#results) end, { size = 24, off = index >= #results }),
                k.gap(g),
                btn("✕", side, function() dlg:dismiss() end))
            local items = {
                k.vs(12),
                k.txt("«" .. (self.last_search_text or "") .. "»  ·  " .. context(item, 40), "serif", 14,
                    { color = k.MUTED, max_width = CW }),
                k.vs(10), row, k.vs(14),
            }
            items.align = "left"
            return k.box(SW, k.measure(items) + k.thin(3), k.col(k.rule(SW, k.thin(3)), k.row(k.gap(M), k.VG(items))),
                { bg = PAPER, valign = "top" })
        end,
    }
    UIManager:show(dlg)
end

function R.hookSearch(ui, enabled)
    local s = ui.search
    if not s or s._biblioteca then return end
    s._biblioteca = true
    local orig = s.onShowFindAllResults
    s.onShowFindAllResults = function(self, not_cached)
        if not enabled() or not self.last_search_hash or not self.findall_results then
            return orig(self, not_cached)
        end
        local results = self.findall_results
        local cur = self.ui:getCurrentPage()
        local pages = {}
        for i, it in ipairs(results) do
            pages[i] = self.ui.rolling and self.ui.document:getPageFromXPointer(it.start) or it.start
        end
        -- Se abre en el resultado del que se viene, o en el primero desde la página actual.
        local want = self.findall_results_item_index
        if not want then
            for i, p in ipairs(pages) do if p >= cur then want = i; break end end
            want = want or #pages
        end
        local items = {}
        for i, it in ipairs(results) do
            local pageno = pages[i]
            items[i] = {
                text = context(it, 28), right = tostring(pageno),
                current = i == want,
                callback = function()
                    self.result_menu = { item_table = results } -- lo que gotoResultsItem espera
                    self:gotoResultsItem(i)
                end,
            }
        end
        R.list({ title = "«" .. (self.last_search_text or "") .. "» · " .. #items, items = items, compact = true,
            footer = #items == 1 and "1 resultado" or (#items .. " resultados") }, nil)
        self:showErrorNotification(#results)
    end
    -- Ir a un resultado: la misma navegación que KOReader, con nuestra barra.
    local orig_goto = s.gotoResultsItem
    s.gotoResultsItem = function(self, index)
        if not enabled() or not self.result_menu or not self.result_menu.item_table then
            return orig_goto(self, index)
        end
        local item = self.result_menu.item_table[index]
        if not item then return end
        local ok, err = pcall(showResult, self, item)
        if not ok then
            require("logger").warn("Biblioteca: resultado de búsqueda sin adaptar:", err)
            return orig_goto(self, index)
        end
        resultBar(self, index)
    end
end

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
        return k.box(SW, k.measure(items) + k.thin(3), k.col(k.rule(SW, k.thin(3)), k.row(k.gap(M), k.VG(items))),
            { bg = PAPER, valign = "top" })
    end }
    UIManager:show(dlg)
end

----------------------------------------------------------------- Más opciones
function R.moreSheet(ui)
    local dlg
    local function ev(name) return function() UIManager:nextTick(function() ui:handleEvent(Event:new(name)) end) end end
    local buttons = {
        { { text = "Menú completo de KOReader", callback = ev("ShowMenu") } },
        { { text = ui.paging and "Ajustes avanzados de página" or "Ajustes avanzados de texto", callback = function()
            UIManager:nextTick(function() require("biblioteca_options").show(ui) end)
        end } },
        { { text = "Poner o quitar marcador aquí", callback = ev("ToggleBookmark") } },
        { { text = "Información del libro", callback = ev("ShowBookInfo") } },
        { { text = "Cerrar", callback = function() end } },
    }
    dlg = Dialogs.Sheet:new{ title = "Más opciones\n\nLo que Biblioteca no cubre sigue en los menús de KOReader.", buttons = buttons }
    UIManager:show(dlg)
end

return R
