--[[--
Estudio: listas paginadas, una materia, «Por leer», Notas y materias.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog = Dialogs.Sheet -- con nuestro estilo
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputDialog = Dialogs.Entry
local LineWidget = require("ui/widget/linewidget")
local UIManager = require("ui/uimanager")
local Kit = require("biblioteca_kit")
local BLACK, WHITE, MUTED, px, thin, tap = Kit.BLACK, Kit.WHITE, Kit.MUTED, Kit.px, Kit.thin, Kit.tap
local row, rowTop, vs, gap, vgap = Kit.row, Kit.rowTop, Kit.vs, Kit.gap, Kit.vgap
local box, txt, para, pill = Kit.box, Kit.txt, Kit.para, Kit.pill
local flow, measure, plural = Kit.flow, Kit.measure, Kit.plural
local UI = require("biblioteca_ui")

----------------------------------------------------------------- Estudio: listas paginadas
--- Añade `blocks` (widgets de alto variable) a `items` repartidos en páginas.
function UI:pagedBlocks(blocks, bodyH, items)
    local room = bodyH - measure(items)
    local total = 0
    for _, b in ipairs(blocks) do total = total + b:getSize().h end
    if total <= room then
        for _, b in ipairs(blocks) do items[#items + 1] = b end
        self.lib_pages = 1
        return
    end
    local avail, pages, cur, used = room - px(52), {}, {}, 0
    for _, b in ipairs(blocks) do
        local h = b:getSize().h
        if #cur > 0 and used + h > avail then pages[#pages + 1] = cur; cur, used = {}, 0 end
        cur[#cur + 1] = b; used = used + h
    end
    if #cur > 0 then pages[#pages + 1] = cur end
    self.lib_pages = #pages
    self.lib_page = math.max(1, math.min(#pages, self.lib_page or 1))
    for _, b in ipairs(pages[self.lib_page]) do items[#items + 1] = b end
    items[#items + 1] = vgap(bodyH - measure(items) - px(52))
    items[#items + 1] = self:pager(self.lib_page, #pages)
end

--- Pestañas tipo interruptor: tabs = { {id, texto}, … }.
function UI:segmented(tabs, active, on_pick)
    local CW, b = self.CW, thin(2)
    local n = #tabs
    local cw = math.floor((CW - 2 * b - (n - 1) * b) / n)
    local cells = { align = "center" }
    for i, t in ipairs(tabs) do
        local on = t[1] == active
        if i > 1 then cells[#cells + 1] = LineWidget:new{ dimen = Geom:new{ w = b, h = px(44) }, background = BLACK } end
        local w = (i == n) and (CW - 2 * b - (n - 1) * b - (n - 1) * cw) or cw
        cells[#cells + 1] = tap(box(w, px(44), txt(t[2], on and "sansb" or "sans", 14, { color = on and WHITE or BLACK }),
            { bg = on and Kit.ACCENT or Kit.PAPER, align = "center" }), function() on_pick(t[1]) end)
    end
    return box(CW, px(44) + 2 * b, HorizontalGroup:new(cells), { border = b })
end

----------------------------------------------------------------- Estudio: una materia
function UI:page_subject(bodyH)
    local CW, items = self.CW, {}
    local add = Kit.adder(items)
    local name = self.subject_view or self.store:subject()

    local back = txt("‹ Materias", "sansb", 14, { color = Kit.ACCENT })
    add(vs(10), tap(box(back:getSize().w + px(16), px(34), back), function() self:go("home") end), vs(4))
    local target = name == self.store:subject()
    local bt = txt(target and "● DESCARGAS AQUÍ" or "○ Descargar aquí", "sansb", 11, { color = target and Kit.ACCENT or BLACK })
    local badge = tap(box(bt:getSize().w + px(20), px(30), bt, { border = thin(1.5), border_color = target and Kit.ACCENT or BLACK, align = "center" }),
        function() self.store:set("subject", name); self:refresh("ui") end)
    local title = para(name, "serif", 30, CW - badge:getSize().w - px(12), math.floor(px(30) * 1.3) * 2, { bold = true, lh = 0.05 })
    add(rowTop(title, gap(CW - title:getSize().w - badge:getSize().w), badge), vs(12))

    local docs = {}
    for _, it in ipairs(self:lib()) do if it.subject == name then docs[#docs + 1] = it end end
    local queue = {}
    for _, e in ipairs(self.store:queue()) do if e.subject == name then queue[#queue + 1] = e end end
    local notes = self:notesFor(name)
    local nmarks = 0
    for _, d in ipairs(notes) do nmarks = nmarks + #d.marks end

    local tab = self.sub_tab or "docs"
    add(self:segmented({ { "docs", "Documentos · " .. #docs }, { "queue", "Por leer · " .. #queue }, { "notes", "Notas · " .. nmarks } },
        tab, function(id) self.sub_tab, self.lib_page = id, 1; self:refresh("ui") end), vs(12))

    if tab == "queue" then return self:queueList(queue, bodyH, items) end
    if tab == "notes" then return self:notesList(notes, bodyH, items, false) end

    -- documentos
    if #docs == 0 then
        add(vs(10), para("Esta materia está vacía. Márcala con «Descargar aquí» y busca papers, o copia tus PDF en "
            .. self.store:studyDir() .. "/" .. name .. ".", "sans", 15, CW, nil, { color = MUTED }))
        return items
    end
    local started = 0
    for _, it in ipairs(docs) do if it.state == "reading" then started = started + 1 end end
    local sp = pill("Orden: " .. self:sortName() .. " ▾", false, function() self:chooseSort() end)
    local cnt = txt(plural(#docs, "documento", "documentos") .. " · " .. started .. " empezados", "sans", 13, { color = MUTED })
    add(row(cnt, gap(CW - cnt:getSize().w - sp:getSize().w), sp), vs(8))
    self:sortList(docs)
    local blocks = {}
    for _, it in ipairs(docs) do blocks[#blocks + 1] = self:libRow(it, CW, px(98), true) end
    self:pagedBlocks(blocks, bodyH, items)
    return items
end

----------------------------------------------------------------- materias
--- Pastillas de materias. as_target=true: marcan dónde se descarga (Inicio);
-- false: filtran la lista (Mis estudios).
function UI:subjectPills(as_target)
    local counts, total = {}, 0
    for _, it in ipairs(self:lib()) do
        total = total + 1
        if it.subject then counts[it.subject] = (counts[it.subject] or 0) + 1 end
    end
    local ps = {}
    if not as_target then
        ps[1] = pill("Todas · " .. total, self.lib_filter == nil, function() self.lib_filter, self.lib_page = nil, 1; self:refresh("ui") end)
    end
    for _, name in ipairs(self.store:subjects()) do
        local active = as_target and name == self.store:subject() or (not as_target and self.lib_filter == name)
        ps[#ps + 1] = pill(name .. " · " .. (counts[name] or 0), active, function()
            if as_target then self.store:set("subject", name)
            else self.lib_filter, self.lib_page = name, 1 end
            self:refresh("ui")
        end)
    end
    ps[#ps + 1] = pill("+ Nueva", false, function() self:newSubject() end)
    return flow(ps, self.CW)
end

function UI:newSubject(after)
    local dlg
    dlg = InputDialog:new{
        title = "Nueva materia",
        input_hint = "Ej.: Cálculo, Redes neuronales, Historia del arte",
        description = "Se crea una carpeta en " .. self.store:studyDir(),
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Crear", is_enter_default = true, callback = function()
                local name = self.store:addSubject(dlg:getInputText())
                UIManager:close(dlg)
                if name then
                    self.store:set("subject", name)
                    self._lib = nil
                    if after then after(name) end
                end
                self:refresh("ui")
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

--- Elegir materia. on_pick(nombre); por defecto también la marca como activa.
function UI:chooseSubject(on_pick, keep_active)
    local dlg
    local buttons = {}
    for _, name in ipairs(self.store:subjects()) do
        buttons[#buttons + 1] = { { text = name .. (name == self.store:subject() and "  ✓" or ""), callback = function()
            UIManager:close(dlg)
            if not keep_active then self.store:set("subject", name) end
            on_pick(name)
        end } }
    end
    buttons[#buttons + 1] = { { text = "+ Nueva materia", callback = function()
        UIManager:close(dlg)
        self:newSubject(on_pick)
    end } }
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = "Materia", buttons = buttons }
    UIManager:show(dlg)
end

