--[[--
Estudio: listas paginadas, una materia, «Por leer», Notas y materias.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local lfs = require("libs/libkoreader-lfs")
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog, ConfirmBox = Dialogs.Sheet, Dialogs.Confirm -- con nuestro estilo
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = Dialogs.Alert
local InputDialog = Dialogs.Entry
local LineWidget = require("ui/widget/linewidget")
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local Kit = require("biblioteca_kit")
local BLACK, WHITE, MUTED, px, thin, tap, pack = Kit.BLACK, Kit.WHITE, Kit.MUTED, Kit.px, Kit.thin, Kit.tap, Kit.pack
local col, row, rowTop, vs, hs, gap, vgap = Kit.col, Kit.row, Kit.rowTop, Kit.vs, Kit.hs, Kit.gap, Kit.vgap
local rule, box, txt, para, label, pill, button = Kit.rule, Kit.box, Kit.txt, Kit.para, Kit.label, Kit.pill, Kit.button
local flow, measure, upper, shortAuthor, sourceName, plural = Kit.flow, Kit.measure, Kit.upper, Kit.shortAuthor, Kit.sourceName, Kit.plural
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
    local function add(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end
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

----------------------------------------------------------------- Estudio: Por leer
function UI:page_queue(bodyH)
    local CW, items = self.CW, {}
    local function add(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end
    add(vs(22), txt("Por leer", "serif", 32, { bold = true }), vs(6),
        para("Guarda papers desde la búsqueda con «+ Por leer» (o manteniendo pulsado un resultado), aunque no los descargues todavía.",
            "sans", 13, CW, nil, { color = MUTED }), vs(12))
    local all = self.store:queue()
    local counts = {}
    for _, e in ipairs(all) do if e.subject then counts[e.subject] = (counts[e.subject] or 0) + 1 end end
    local f = self.queue_filter
    local ps = { pill("Todas · " .. #all, f == nil, function() self.queue_filter, self.lib_page = nil, 1; self:refresh("ui") end) }
    for _, name in ipairs(self.store:subjects()) do
        if counts[name] then
            ps[#ps + 1] = pill(name .. " · " .. counts[name], f == name, function() self.queue_filter, self.lib_page = name, 1; self:refresh("ui") end)
        end
    end
    add(flow(ps, CW), vs(10))
    local list = {}
    for _, e in ipairs(all) do if not f or e.subject == f then list[#list + 1] = e end end
    return self:queueList(list, bodyH, items)
end

function UI:queueList(list, bodyH, items)
    local CW = self.CW
    if #list == 0 then
        items[#items + 1] = vs(10)
        items[#items + 1] = para("La lista está vacía. Busca un tema, abre un paper y pulsa «+ Por leer».", "sans", 15, CW, nil, { color = MUTED })
        return items
    end
    local blocks = {}
    for _, group in ipairs({ { "primero", "PRIMERO" }, { "luego", "CUANDO PUEDA" } }) do
        local first = true
        for _, e in ipairs(list) do
            if (e.prio or "primero") == group[1] then
                if first then blocks[#blocks + 1] = col(vs(6), label(group[2]), vs(6)); first = false end
                blocks[#blocks + 1] = self:queueRow(e, CW, px(96))
            end
        end
    end
    self:pagedBlocks(blocks, bodyH, items)
    return items
end

--- El archivo de un pendiente, si ya está en la Boox.
function UI:queuedPath(e)
    local path = self.store:findRecord(e.book)
    if not path and e.doc then
        local file = self.store:studyDir() .. "/" .. e.doc:gsub("^estudio/", "")
        if lfs.attributes(file, "mode") == "file" then path = file end
    end
    return path
end

--- Tocar un pendiente: su ficha; los que vienen de la laptop no tienen, se abren.
function UI:openQueued(e, from)
    if e.book.source_id then return self:openDetail(e.book, from) end
    local path = self:queuedPath(e)
    if path then self:openBook(path)
    else UIManager:show(Notification:new{ text = "Sincroniza para recibir este documento" }) end
end

function UI:queueRow(e, w, h)
    local b = e.book
    local path = self:queuedPath(e)
    local dl = self.st.dl
    local downloading = dl and dl.book.source_id == b.source_id and tostring(dl.book.id) == tostring(b.id)
    local function arrow(sym, d)
        return tap(box(px(38), px(34), txt(sym, "sans", 13), { border = thin(1.5), align = "center" }),
            function() self.store:queueMove(e.key, d); self:refresh("ui") end)
    end
    local arrows = col(arrow("▲", -1), vs(6), arrow("▼", 1))
    local action
    if path then action = button("Abrir", function() self:openBook(path) end)
    elseif downloading then action = button("Bajando…", function() end)
    elseif e.doc and not b.source_id then action = button("Sincronizar", function() self:syncCloud() end)
    else action = button("Descargar", function() self:queueDownload(e) end, { primary = true }) end
    local infoW = w - px(38) - px(14) - action:getSize().w - px(12)
    local meta = {}
    if e.subject and self.screen ~= "subject" then meta[#meta + 1] = e.subject end
    local a = shortAuthor(b)
    if a ~= "" then meta[#meta + 1] = a end
    if b.year then meta[#meta + 1] = b.year end
    meta[#meta + 1] = b.source_id and sourceName(b.source_id) or "Desde la laptop"
    local state = path and "DESCARGADO" or (downloading and "DESCARGANDO…" or "SIN DESCARGAR")
    local info = col(
        para(b.title, "serif", 17, infoW, math.floor(px(17) * 1.3) * 2, { bold = true, lh = 0.05 }), vs(3),
        txt(table.concat(meta, " · "), "sans", 12, { color = MUTED, max_width = infoW }), vs(3),
        txt(state, "sansb", 11, { color = path and Kit.ACCENT or MUTED }))
    return col(rule(w, thin(1)), tap(box(w, h - thin(1), row(arrows, hs(14), info, gap(infoW - info:getSize().w + px(12)), action)),
        function() self:openQueued(e, self.screen) end, function() self:queueActions(e) end))
end

--- Descargar un pendiente en su materia: directo si ya sabemos los archivos (arXiv);
-- si no, se abre su ficha para consultarlos.
function UI:queueDownload(e)
    local b = e.book
    if b.formats and #b.formats > 0 then
        self:download(b, b.formats[1], false, self.store:studyDir() .. "/" .. (e.subject or self.store:subject()))
    else
        self:openDetail(b, self.screen, e.subject)
    end
end

function UI:queueActions(e)
    local dlg
    local other = (e.prio or "primero") == "primero" and { "luego", "Pasar a «Cuando pueda»" } or { "primero", "Pasar a «Primero»" }
    local buttons = {
        { { text = e.book.source_id and "Ver ficha" or "Abrir", callback = function()
            UIManager:close(dlg); self:openQueued(e, self.screen)
        end } },
        { { text = other[2], callback = function()
            UIManager:close(dlg); self.store:queueUpdate(e.key, { prio = other[1] }); self:refresh("ui")
        end } },
        { { text = "Cambiar materia…", callback = function()
            UIManager:close(dlg)
            self:chooseSubject(function(name) self.store:queueUpdate(e.key, { subject = name }); self:refresh("ui") end, true)
        end } },
        { { text = "Quitar de la lista", callback = function()
            UIManager:close(dlg); self.store:queueRemove(e.key); self:refresh("ui")
        end } },
        { { text = "Cerrar", callback = function() UIManager:close(dlg) end } },
    }
    dlg = ButtonDialog:new{ title = e.book.title, buttons = buttons }
    UIManager:show(dlg)
end

--- Añade o quita un libro de Por leer.
function UI:toggleQueue(book, subject)
    local e = self.store:inQueue(book)
    if e then
        self.store:queueRemove(e.key)
        UIManager:show(Notification:new{ text = "Quitado de Por leer" })
    else
        self.store:queueAdd(book, subject or self.store:subject())
        UIManager:show(Notification:new{ text = "En Por leer · " .. (subject or self.store:subject()) })
    end
    self:refresh("ui")
end

----------------------------------------------------------------- Estudio: Notas
--- Subrayados por documento: { {doc = item, marks = {...}}, … } (subject = nil: todas).
function UI:notesFor(subject)
    local out = {}
    for _, it in ipairs(self:lib()) do
        if not subject or it.subject == subject then
            local marks = self.store:marks(it.path)
            if #marks > 0 then out[#out + 1] = { doc = it, marks = marks } end
        end
    end
    return out
end

function UI:page_notes(bodyH)
    local CW, items = self.CW, {}
    local function add(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end
    local f = self.notes_filter
    local notes = self:notesFor(f)
    local exp = button("Exportar a Markdown", function() self:exportNotes(f, notes) end, { primary = true })
    local title = txt("Notas", "serif", 32, { bold = true })
    add(vs(22), row(title, gap(CW - title:getSize().w - exp:getSize().w), exp), vs(10))
    local nh, nn = 0, 0
    for _, d in ipairs(notes) do
        for _, m in ipairs(d.marks) do
            if m.text then nh = nh + 1 end
            if m.note then nn = nn + 1 end
        end
    end
    local fp = pill((f or "Todas las materias") .. " ▾", true, function() self:chooseNotesFilter() end)
    local sum = txt(plural(nh, "subrayado", "subrayados") .. " · " .. plural(nn, "nota", "notas") .. " · de " .. plural(#notes, "documento", "documentos"),
        "sans", 13, { color = MUTED, max_width = CW - fp:getSize().w - px(12) })
    add(row(fp, hs(12), sum), vs(10))
    return self:notesList(notes, bodyH, items, true)
end

function UI:chooseNotesFilter()
    local dlg
    local buttons = { { { text = "Todas las materias" .. (self.notes_filter == nil and "  ✓" or ""), callback = function()
        UIManager:close(dlg); self.notes_filter, self.lib_page = nil, 1; self:refresh("ui")
    end } } }
    for _, name in ipairs(self.store:subjects()) do
        buttons[#buttons + 1] = { { text = name .. (self.notes_filter == name and "  ✓" or ""), callback = function()
            UIManager:close(dlg); self.notes_filter, self.lib_page = name, 1; self:refresh("ui")
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = "Notas de…", buttons = buttons }
    UIManager:show(dlg)
end

function UI:notesList(notes, bodyH, items, show_subject)
    local CW = self.CW
    if #notes == 0 then
        items[#items + 1] = vs(10)
        items[#items + 1] = para("Aún no hay subrayados. Mientras lees un documento, mantén pulsado el texto y elige «Subrayar» "
            .. "o «Añadir nota»: aparecerán aquí, ordenados por materia.", "sans", 15, CW, nil, { color = MUTED })
        return items
    end
    local blocks = {}
    for _, d in ipairs(notes) do
        local open = txt("Abrir ›", "sansb", 13, { color = Kit.ACCENT })
        local sub = show_subject and d.doc.subject and txt(upper(d.doc.subject), "sansb", 10, { color = MUTED }) or nil
        local t = para(d.doc.title, "serif", 17, CW - open:getSize().w - px(16), math.floor(px(17) * 1.3) * 2, { bold = true, lh = 0.05 })
        blocks[#blocks + 1] = col(vs(6), rule(CW, thin(2)), vs(8), sub, sub and vs(2),
            rowTop(t, gap(CW - t:getSize().w - open:getSize().w), tap(open, function() self:openBook(d.doc.path, nil, "koreader") end)), vs(8))
        for _, m in ipairs(d.marks) do
            local tw = CW - px(56)
            local q = m.text and para("“" .. m.text .. "”", "serif", 15, tw, math.floor(px(15) * 1.4) * 6, { lh = 0.25 })
            local n = m.note and para("Tu nota: " .. m.note, "sans", 13, tw, math.floor(px(13) * 1.4) * 4, { lh = 0.2 })
            local pg = txt(m.pageno and ("p. " .. m.pageno) or "", "sansb", 11, { color = Kit.ACCENT })
            blocks[#blocks + 1] = tap(col(rowTop(box(px(56), pg:getSize().h + px(4), pg, { valign = "bottom" }), col(q, q and n and vs(6), n)), vs(12)),
                function() self:openBook(d.doc.path, m.page or m.pageno) end)
        end
    end
    self:pagedBlocks(blocks, bodyH, items)
    return items
end

--- Guarda las notas como Markdown en la carpeta de la materia (o en la de Estudio).
function UI:exportNotes(subject, notes)
    if #notes == 0 then
        UIManager:show(InfoMessage:new{ text = "No hay notas que exportar todavía." })
        return
    end
    local lines = { "# Notas — " .. (subject or "todas las materias"), "",
        "_Exportado desde Biblioteca el " .. os.date("%d/%m/%Y %H:%M") .. "_", "" }
    for _, d in ipairs(notes) do
        lines[#lines + 1] = "## " .. d.doc.title
        local meta = {}
        if shortAuthor(d.doc) ~= "" then meta[#meta + 1] = shortAuthor(d.doc) end
        if not subject and d.doc.subject then meta[#meta + 1] = d.doc.subject end
        if #meta > 0 then lines[#lines + 1] = "*" .. table.concat(meta, " · ") .. "*" end
        lines[#lines + 1] = ""
        for _, m in ipairs(d.marks) do
            if m.text then lines[#lines + 1] = "> " .. m.text:gsub("\n", "\n> ") .. (m.pageno and (" (p. " .. m.pageno .. ")") or "") end
            if m.note then lines[#lines + 1] = (m.text and "\n" or "") .. "**Nota:** " .. m.note end
            lines[#lines + 1] = ""
        end
    end
    local dir = subject and (self.store:studyDir() .. "/" .. subject) or self.store:studyDir()
    local path = dir .. "/Notas - " .. (subject or "todas las materias") .. ".md"
    local fh = io.open(path, "w")
    if not fh then
        UIManager:show(InfoMessage:new{ text = "No se pudo escribir " .. path })
        return
    end
    fh:write(table.concat(lines, "\n"))
    fh:close()
    UIManager:show(InfoMessage:new{ text = "Notas guardadas en:\n" .. path .. "\n\nPuedes abrirlas desde el explorador de KOReader o copiarlas al ordenador." })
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

