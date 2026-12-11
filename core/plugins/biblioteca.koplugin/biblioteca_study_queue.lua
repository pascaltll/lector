--[[--
Estudio: la lista «Por leer».
--]]
local lfs = require("libs/libkoreader-lfs")
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog = Dialogs.Sheet -- con nuestro estilo
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local Kit = require("biblioteca_kit")
local MUTED, px, thin, tap = Kit.MUTED, Kit.px, Kit.thin, Kit.tap
local col, row, vs, hs, gap = Kit.col, Kit.row, Kit.vs, Kit.hs, Kit.gap
local rule, box, txt, para, label, pill, button = Kit.rule, Kit.box, Kit.txt, Kit.para, Kit.label, Kit.pill, Kit.button
local flow, shortAuthor, sourceName = Kit.flow, Kit.shortAuthor, Kit.sourceName
local UI = require("biblioteca_ui")

----------------------------------------------------------------- Estudio: Por leer
function UI:page_queue(bodyH)
    local CW, items = self.CW, {}
    local add = Kit.adder(items)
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
