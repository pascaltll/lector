--[[--
Inicio: «Seguir leyendo», estantería y descubrir (Lectura) o el escritorio de materias (Estudio).

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local HorizontalGroup = require("ui/widget/horizontalgroup")
local Kit = require("biblioteca_kit")
local BLACK, WHITE, MUTED, SOFT, px, thin, tap = Kit.BLACK, Kit.WHITE, Kit.MUTED, Kit.SOFT, Kit.px, Kit.thin, Kit.tap
local pack, col, row, rowTop, vs, hs, gap = Kit.pack, Kit.col, Kit.row, Kit.rowTop, Kit.vs, Kit.hs, Kit.gap
local vgap, rule, box, txt, para, label, pill = Kit.vgap, Kit.rule, Kit.box, Kit.txt, Kit.para, Kit.label, Kit.pill
local button, bar, flow, measure, percent, upper, langName = Kit.button, Kit.bar, Kit.flow, Kit.measure, Kit.percent, Kit.upper, Kit.langName
local shortAuthor, DISCOVER, plural = Kit.shortAuthor, Kit.DISCOVER, Kit.plural
local UI = require("biblioteca_ui")

----------------------------------------------------------------- Inicio
function UI:page_home(bodyH)
    if self.store:isStudy() then return self:home_study(bodyH) end
    return self:home_reading(bodyH)
end

--- Buscador: toca para escribir; a la derecha, el idioma (toca para cambiarlo).
-- boxed=false: línea subrayada (Lectura); true: caja (Estudio).
function UI:searchLine(boxed)
    local CW = self.CW
    local b = boxed and thin(2) or 0
    local h = boxed and px(52) or px(48)
    local innerW, innerH = CW - 2 * b, h - 2 * b
    local lt = txt(upper(langName(self.store:lang())) .. " ▾", "sansb", 12, { color = Kit.ACCENT })
    local lang = tap(box(lt:getSize().w + px(28), innerH, lt, { align = "center" }), function() self:chooseLang() end)
    local hint = txt(self:M().hint, boxed and "sans" or "serif", boxed and 16 or 18,
        { color = SOFT, max_width = innerW - lang:getSize().w - px(20) })
    local field = tap(box(innerW - lang:getSize().w, innerH, row(hs(boxed and 14 or 0), hint)), function() self:askSearch() end)
    if boxed then return box(CW, h, row(field, lang), { border = b, bg = WHITE }) end
    return col(row(field, lang), rule(CW, thin(2)))
end

----------------------------------------------------------------- Inicio · Lectura (librería)
function UI:home_reading(bodyH)
    local CW, items, m = self.CW, {}, self:M()
    local function add(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end

    add(vs(22), para(m.greeting, "serif", 32, CW, nil, { bold = true }), vs(10))
    add(self:searchLine(false))

    -- El libro que estás leyendo, en grande
    local last = self.store:lastRead()
    if last then
        local open = function() self:openBook(last.path) end
        local cW = px(150)
        local cH = math.floor(cW * 1.5)
        local rW = CW - cW - px(22)
        local top = col(label(m.continue), vs(8),
            para(last.title, "serif", 24, rW, math.floor(px(24) * 1.3) * 3, { bold = true, lh = 0.1 }), vs(6),
            txt(shortAuthor(last), "sans", 14, { color = MUTED, max_width = rW }))
        local bottom = col(
            last.pct > 0 and row(bar(rW - px(64), px(6), last.pct), hs(10), txt(percent(last.pct), "sansb", 13))
                or txt("Sin empezar", "sansb", 13, { color = MUTED }),
            vs(12),
            button(last.pct > 0 and "Seguir leyendo" or "Empezar a leer", open, { primary = true, w = rW, h = px(48), size = 16 }))
        add(vs(22), rowTop(tap(self:cover(last, cW, cH), open), hs(22),
            col(top, vgap(cH - top:getSize().h - bottom:getSize().h), bottom)))
    end

    -- Tu estantería: portadas grandes sobre una balda
    local lib, shelf = self:lib(), {}
    for _, it in ipairs(lib) do
        if not last or it.path ~= last.path then shelf[#shelf + 1] = it end
    end
    local discover = self:discoverBlock()
    add(vs(22), self:labelRow("TU ESTANTERÍA  ·  " .. #lib, #lib > 0 and "Ver todos →" or nil, function() self:go("library") end), vs(10))
    if #lib == 0 then
        add(para(m.empty .. self.store:downloadDir(), "sans", 14, CW, nil, { color = MUTED }))
    elseif #shelf > 0 then
        local g = px(14)
        local cw = math.floor((CW - 3 * g) / 4)
        local room = bodyH - measure(items) - px(8) - px(22) - discover:getSize().h
        local ch = math.max(px(60), math.min(math.floor(cw * 1.5), room))
        local cells = { align = "bottom" }
        for i = 1, math.min(4, #shelf) do
            local it = shelf[i]
            if i > 1 then cells[#cells + 1] = gap(g) end
            cells[#cells + 1] = tap(self:cover(it, cw, ch), function() self:openBook(it.path) end, function() self:libActions(it) end)
        end
        add(HorizontalGroup:new(cells), box(CW, px(8), nil, { bg = BLACK }))
    end
    add(vs(22), discover)
    return items
end

----------------------------------------------------------------- Inicio · Estudio (escritorio)
--- Cuántos documentos, pendientes y notas tiene cada materia.
function UI:subjectStats()
    if self._stats and self._stats_for == self:lib() then return self._stats end
    local stats = {}
    local function get(name)
        stats[name] = stats[name] or { docs = 0, queue = 0, notes = 0 }
        return stats[name]
    end
    for _, it in ipairs(self:lib()) do
        if it.subject then
            local s = get(it.subject)
            s.docs = s.docs + 1
            s.notes = s.notes + #self.store:marks(it.path)
        end
    end
    for _, e in ipairs(self.store:queue()) do
        if e.subject then local s = get(e.subject); s.queue = s.queue + 1 end
    end
    self._stats, self._stats_for = stats, self:lib()
    return stats
end


function UI:subjectInfo(name)
    local s = self:subjectStats()[name] or { docs = 0, queue = 0, notes = 0 }
    local parts = { plural(s.docs, "doc", "docs") }
    if s.queue > 0 then parts[#parts + 1] = s.queue .. " por leer" end
    if s.notes > 0 then parts[#parts + 1] = plural(s.notes, "nota", "notas") end
    return table.concat(parts, " · ")
end

--- Fila de materia: el círculo marca dónde van las descargas (tócalo para cambiarlo);
-- el resto de la fila abre la materia.
function UI:subjectRow(name, w)
    local rh = px(54) - thin(1)
    local target = name == self.store:subject()
    local dot = box(px(16), px(16), nil, { border = thin(2), border_color = Kit.ACCENT, radius = px(8), bg = target and Kit.ACCENT or Kit.PAPER })
    local dotTap = tap(box(px(40), rh, dot), function() self.store:set("subject", name); self:refresh("ui") end)
    local rest = w - px(40)
    local info = txt(self:subjectInfo(name), "sans", 13, { color = MUTED, max_width = math.floor(rest * 0.45) })
    local chev = txt("›", "sans", 24)
    local nm = txt(name, "serif", 18, { bold = true, max_width = rest - info:getSize().w - chev:getSize().w - px(24) })
    local body = tap(box(rest, rh, row(nm, gap(rest - nm:getSize().w - info:getSize().w - chev:getSize().w - px(12)), info, hs(12), chev)),
        function() self:openSubject(name) end)
    return col(rule(w, thin(1)), row(dotTap, body))
end

function UI:openSubject(name)
    self.subject_view, self.sub_tab = name, "docs"
    self:go("subject")
end

--- Tarjeta "seguir estudiando".
function UI:continueCard(it)
    local CW = self.CW
    local open = function() self:openBook(it.path) end
    local pad, b = px(12), thin(1.5)
    local inner = CW - 2 * (pad + b)
    local btn = button("Seguir", open, { primary = true })
    local infoW = inner - px(52) - px(14) - btn:getSize().w - px(14)
    local meta = {}
    if it.subject then meta[#meta + 1] = it.subject end
    local a = shortAuthor(it)
    if a ~= "" then meta[#meta + 1] = a end
    local info = col(
        txt(it.title, "serif", 18, { bold = true, max_width = infoW }), vs(4),
        txt(table.concat(meta, " · "), "sans", 13, { color = MUTED, max_width = infoW }), vs(8),
        it.pct > 0 and row(bar(math.min(px(200), infoW - px(50)), px(5), it.pct), hs(8), txt(percent(it.pct), "sansb", 12))
            or txt("Sin empezar", "sansb", 12, { color = MUTED }))
    return tap(box(CW, px(68) + 2 * (pad + b), row(self:cover(it, px(52), px(68)), hs(14), info,
        gap(inner - px(66) - info:getSize().w - btn:getSize().w), btn), { border = b, pad = pad, bg = WHITE }), open)
end

function UI:home_study(bodyH)
    local CW, items, m = self.CW, {}, self:M()
    local function add(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end

    add(vs(20), self:searchLine(true))
    local last = self.store:lastRead()
    if last then add(vs(18), label(m.continue), vs(8), self:continueCard(last)) end

    -- Por leer (abajo): se prepara antes para saber cuánto sitio queda para las materias
    local q = self.store:queue()
    local qblock
    if #q > 0 then
        local rows = { self:labelRow("POR LEER  ·  " .. #q, "Ver lista →", function() self:go("queue") end), vs(8) }
        for i = 1, math.min(2, #q) do
            local e = q[i]
            local n = txt(tostring(i), "sansb", 12, { color = Kit.ACCENT })
            local meta = txt((e.subject or "") .. (e.book.year and (" · " .. e.book.year) or ""), "sans", 12, { color = MUTED })
            local t = txt(e.book.title, "serif", 16, { max_width = CW - px(24) - meta:getSize().w - px(12) })
            rows[#rows + 1] = tap(box(CW, px(30), row(box(px(24), px(30), n), t, gap(CW - px(24) - t:getSize().w - meta:getSize().w), meta)),
                function() self:openDetail(e.book, "queue") end)
        end
        qblock = col(unpack(rows))
    end

    -- Materias
    local subs = self.store:subjects()
    add(vs(18), self:labelRow("MATERIAS", "Todos los documentos →", function() self:go("library") end), vs(6))
    local rowH, newH = px(54), px(48)
    local room = bodyH - measure(items) - newH - (qblock and (qblock:getSize().h + px(18)) or 0)
    local fit = math.max(1, math.floor(room / rowH))
    -- la materia marcada primero, para que siempre se vea
    table.sort(subs, function(a, b)
        local ta, tb = a == self.store:subject(), b == self.store:subject()
        if ta ~= tb then return ta end
        return a:lower() < b:lower()
    end)
    local shown = #subs > fit and fit - 1 or #subs
    for i = 1, shown do add(self:subjectRow(subs[i], CW)) end
    if shown < #subs then
        local t = txt("Ver las " .. #subs .. " materias  ›", "sansb", 15, { color = Kit.ACCENT })
        add(rule(CW, thin(1)), tap(box(CW, rowH - thin(1), t), function()
            self:chooseSubject(function(name) self:openSubject(name) end, true)
        end))
    end
    local nt = txt("+ Nueva materia", "sansb", 15, { color = Kit.ACCENT })
    add(rule(CW, thin(1)), tap(box(CW, newH - 2 * thin(1), nt), function() self:newSubject() end), rule(CW, thin(1)))
    if qblock then add(vs(18), qblock) end
    return items
end

function UI:discoverBlock()
    local list = self.store:isStudy() and DISCOVER.estudio or (self.store:lang() == "es" and DISCOVER.es or DISCOVER.other)
    local ps = {}
    for _, d in ipairs(list) do
        ps[#ps + 1] = pill(d[1], false, function() self:search(d[2]) end)
    end
    return col(label("DESCUBRIR"), vs(8), flow(ps, self.CW))
end

