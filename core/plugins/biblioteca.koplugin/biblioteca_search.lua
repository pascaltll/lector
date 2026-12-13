--[[--
Buscar: pedir la búsqueda, lanzarla en segundo plano y la lista de resultados.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputDialog = Dialogs.Entry
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local Jobs = require("biblioteca_jobs")
local Sources = require("biblioteca_sources")
local Kit = require("biblioteca_kit")
local BLACK, MUTED, SOFT, px, thin, tap = Kit.BLACK, Kit.MUTED, Kit.SOFT, Kit.px, Kit.thin, Kit.tap
local col, row, vs, hs, gap, vgap, rule, box, label = Kit.col, Kit.row, Kit.vs, Kit.hs, Kit.gap, Kit.vgap, Kit.rule, Kit.box, Kit.label
local txt, para, pill, flow, measure, langName, shortAuthor, button = Kit.txt, Kit.para, Kit.pill, Kit.flow, Kit.measure, Kit.langName, Kit.shortAuthor, Kit.button
local UI = require("biblioteca_ui")

----------------------------------------------------------------- Buscar
--- Pide qué buscar. Con `only` (id de una fuente) busca solo en ella.
function UI:askSearch(only, title)
    local dlg
    dlg = InputDialog:new{
        title = title or self:M().search_title,
        input = not only and self.st.query or "", -- dentro de un catálogo se empieza de cero
        input_hint = self:M().search_hint,
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Buscar", is_enter_default = true, callback = function()
                local q = dlg:getInputText()
                UIManager:close(dlg)
                if q:match("%S") then self:search(q, only) end
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:modeSources()
    local mode, out = self.store:mode(), {}
    for _, s in ipairs(Sources.list) do
        if s.modes and s.modes[mode] then out[#out + 1] = s end
    end
    return out
end

function UI:enabledSources()
    local disabled, out = self.store:get("disabled", {}), {}
    for _, s in ipairs(self:modeSources()) do
        if not disabled[s.id] then out[#out + 1] = s end
    end
    return out
end

function UI:search(query, only)
    local st = self.st
    if st.search_job then st.search_job:cancel() end
    st.query, st.results, st.errors, st.page, st.filter = query, nil, {}, 1, nil
    st.searching = true
    self.screen = "results"
    self:refresh("flashui")
    NetworkMgr:runWhenOnline(function()
        local lang = self.store:lang()
        lang = lang ~= "" and lang or nil
        local ids = {}
        if only then ids[1] = only end
        for _, s in ipairs(only and {} or self:enabledSources()) do ids[#ids + 1] = s.id end
        local mode = self.store:mode()
        st.search_job = Jobs.run(function()
            local per, errs = {}, {}
            for _, id in ipairs(ids) do
                local src = Sources.byId[id]
                local ok, res, err = pcall(src.search, query, lang)
                if ok and res then per[#per + 1] = res
                else errs[#errs + 1] = src.name .. ": " .. tostring(ok and err or res) end
            end
            -- intercalar: 1º de cada fuente, 2º de cada fuente…
            local out, i, any = {}, 1, true
            while any do
                any = false
                for _, list in ipairs(per) do
                    if list[i] then out[#out + 1] = list[i]; any = true end
                end
                i = i + 1
            end
            return { books = out, errors = errs }
        end, function(res, err)
            local target = st
            if self.store:mode() ~= mode then
                st.modes = st.modes or {}
                st.modes[mode] = st.modes[mode] or {}
                target = st.modes[mode]
            end
            target.search_job, target.searching = nil, false
            target.results = res and res.books or {}
            target.errors = res and res.errors or { tostring(err) }
            local w = self:live()
            if w and w.screen == "results" then w:refresh("flashui") end
        end)
    end)
end

function UI:visibleResults()
    local st = self.st
    if not st.filter then return st.results or {} end
    local out = {}
    for _, b in ipairs(st.results or {}) do
        if b.source_id == st.filter then out[#out + 1] = b end
    end
    return out
end

--- Filtrar los resultados por fuente.
function UI:chooseResultFilter()
    local st, dlg = self.st, nil
    local counts = {}
    for _, b in ipairs(st.results) do counts[b.source_id] = (counts[b.source_id] or 0) + 1 end
    local function pick(id)
        UIManager:close(dlg); st.filter, st.page = id, 1; self:refresh("ui")
    end
    local buttons = { { { text = "Todas · " .. #st.results .. (st.filter == nil and "  ✓" or ""), callback = function() pick(nil) end } } }
    for _, src in ipairs(Sources.list) do
        if counts[src.id] then
            buttons[#buttons + 1] = { { text = src.name .. " · " .. counts[src.id] .. (st.filter == src.id and "  ✓" or ""),
                callback = function() pick(src.id) end } }
        end
    end
    buttons[#buttons + 1] = { { text = "Explorar catálogos ›", callback = function() UIManager:close(dlg); self:exploreCatalogs() end } }
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = Dialogs.Sheet:new{ title = "Fuentes", buttons = buttons }
    UIManager:show(dlg)
end

function UI:page_results(bodyH)
    local CW, st, items = self.CW, self.st, {}
    local add = Kit.adder(items)
    self.res_pages = 1

    local function link(text, cb)
        local t = txt(text .. " ▾", "sansb", 13)
        return tap(box(t:getSize().w + px(8), px(36), t), cb)
    end
    local source = "todas"
    if st.filter and Sources.byId[st.filter] then source = Sources.byId[st.filter].name end
    add(vs(20), self:searchField(st.query), vs(6), row(
        link("en " .. langName(self.store:lang()), function() self:chooseLang() end), hs(20),
        link("Fuentes: " .. source, function() if st.results then self:chooseResultFilter() else self:chooseSources() end end)))

    if st.searching then
        local names = {}
        for _, s in ipairs(self:enabledSources()) do names[#names + 1] = s.name end
        add(vs(90), para("Buscando «" .. st.query .. "»…", "serif", 24, CW, nil, { align = "center", bold = true }), vs(10),
            para("en " .. (#names > 1 and (table.concat(names, ", ", 1, #names - 1) .. " y " .. names[#names]) or names[1]) ..
                "\nPuedes seguir navegando mientras tanto.", "sans", 14, CW, nil, { align = "center", color = MUTED }))
        return items
    end
    if not st.results then
        add(vs(70), para("Escribe arriba qué quieres leer.", "serif", 22, CW, nil, { align = "center" }))
        local tail = col(para("O recorre tus catálogos (Komga, Kavita, Calibre…) carpeta por carpeta.", "sans", 14, CW, nil, { align = "center", color = MUTED }),
            vs(12), button("Explorar catálogos", function() self:exploreCatalogs() end, { w = CW, h = px(50), size = 16 }))
        add(vgap(bodyH - measure(items) - tail:getSize().h - px(24)), tail)
        return items
    end
    if #st.errors > 0 then
        add(para("No respondió " .. table.concat(st.errors, "; "), "sans", 12, CW, px(32), { color = MUTED }))
    end

    local list = self:visibleResults()
    if #list == 0 then
        add(vs(50), para("Sin resultados para «" .. st.query .. "» en " .. langName(self.store:lang()) .. ".",
            "serif", 22, CW, nil, { align = "center" }), vs(8),
            para("Prueba con otras palabras o cambia el idioma.", "sans", 14, CW, nil, { align = "center", color = MUTED }))
        return items
    end

    add(vs(14), label("RESULTADOS PARA «" .. st.query:upper() .. "»  ·  " .. #list), vs(4))
    local study, rowH = self.store:isStudy(), px(68)
    local room = bodyH - measure(items)
    local per = math.max(1, math.floor(room / rowH))
    local pages = 1
    if #list > per then
        per = math.max(1, math.floor((room - px(52)) / rowH))
        pages = math.ceil(#list / per)
    end
    self.res_pages = pages
    st.page = math.max(1, math.min(pages, st.page or 1))
    for i = (st.page - 1) * per + 1, math.min(#list, st.page * per) do
        local b = list[i]
        local meta = {}
        if shortAuthor(b) ~= "" then meta[#meta + 1] = shortAuthor(b) end
        if b.format then meta[#meta + 1] = b.format end
        if self.store:findRecord(b) then meta[#meta + 1] = "ya lo tienes"
        elseif study and self.store:inQueue(b) then meta[#meta + 1] = "en Por leer"
        elseif b.year then meta[#meta + 1] = tostring(b.year) end
        add(tap(box(CW, rowH - thin(1), col(
                txt(b.title, "serif", 19, { bold = true, max_width = CW }), vs(4),
                txt(table.concat(meta, " · "), "sans", 13, { color = MUTED, max_width = CW }))),
                function() self:openDetail(b, "results") end,
                study and function() self:toggleQueue(b) end or nil), rule(CW, thin(1)))
    end
    if pages > 1 then add(vgap(bodyH - measure(items) - px(52)), self:pager(st.page, pages)) end
    return items
end

--- Cuadrícula de 4 × 2 portadas con la página `page` de `list`. `from`: pantalla a la que
-- vuelve la ficha del libro. Añade las filas a `items` (con `add`).
function UI:bookGrid(add, items, list, page, bodyH, from)
    local CW = self.CW
    local study = self.store:isStudy()
    local pagerH = px(52)
    local g, rg = px(16), px(18)
    local cw = math.floor((CW - 3 * g) / 4)
    local tH = math.floor(px(14) * 1.2) * 2 + px(6) + px(12) * 1.3 + px(4)
    local cellH = math.floor((bodyH - measure(items) - pagerH - rg - px(8)) / 2)
    local ch = math.min(math.floor(cw * 1.5), cellH - tH)
    for r = 0, 1 do
        local cells = { align = "top" }
        for c = 1, 4 do
            local b = list[(page - 1) * 8 + r * 4 + c]
            if c > 1 then cells[#cells + 1] = gap(g) end
            if b then
                local have = self.store:findRecord(b)
                cells[#cells + 1] = tap(box(cw, cellH, col(
                    self:cover(b, cw, ch), vs(6),
                    para(b.title, "serif", 14, cw, math.floor(px(14) * 1.2) * 2 + 2, { bold = true, lh = 0.1 }), vs(2),
                    have and txt("✓ En tu biblioteca", "sansb", 12, { max_width = cw })
                        or (study and self.store:inQueue(b)) and txt("✓ En Por leer", "sansb", 12, { color = Kit.ACCENT, max_width = cw })
                        or txt(shortAuthor(b), "sans", 12, { color = MUTED, max_width = cw })
                ), { valign = "top" }), function() self:openDetail(b, from) end,
                    study and function() self:toggleQueue(b) end or nil)
            else
                cells[#cells + 1] = gap(cw)
            end
        end
        if r == 1 then add(vgap(rg)) end
        add(HorizontalGroup:new(cells))
    end
end

function UI:pager(page, pages, more)
    local CW, bw, h = self.CW, px(140), px(50)
    local function side(text, enabled, d, align)
        local b = box(bw, h, txt(text, enabled and "sansb" or "sans", 14, { color = enabled and BLACK or SOFT }), { align = align })
        return enabled and tap(b, function() self:turn(d) end) or b
    end
    local mid = txt(page .. " / " .. pages .. (more and "+" or "") .. "  ·  botones de página", "sans", 13, { color = MUTED })
    return col(rule(CW, thin(1)), row(side("‹ Anterior", page > 1, -1, "left"),
        box(CW - 2 * bw, h, mid, { align = "center" }), side("Siguiente ›", page < pages, 1, "right")))
end

