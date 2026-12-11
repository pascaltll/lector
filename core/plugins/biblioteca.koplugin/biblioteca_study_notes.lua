--[[--
Estudio: los subrayados y notas de todas las materias.
--]]
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog = Dialogs.Sheet -- con nuestro estilo
local InfoMessage = Dialogs.Alert
local UIManager = require("ui/uimanager")
local Kit = require("biblioteca_kit")
local MUTED, px, thin, tap = Kit.MUTED, Kit.px, Kit.thin, Kit.tap
local col, row, rowTop, vs, hs, gap = Kit.col, Kit.row, Kit.rowTop, Kit.vs, Kit.hs, Kit.gap
local rule, box, txt, para, pill, button = Kit.rule, Kit.box, Kit.txt, Kit.para, Kit.pill, Kit.button
local upper, shortAuthor, plural = Kit.upper, Kit.shortAuthor, Kit.plural
local UI = require("biblioteca_ui")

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
    local add = Kit.adder(items)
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
