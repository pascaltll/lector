--[[--
Mis libros: filtros, orden, filas y acciones de cada libro.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog, ConfirmBox = Dialogs.Sheet, Dialogs.Confirm -- con nuestro estilo
local InfoMessage = Dialogs.Alert
local UIManager = require("ui/uimanager")
local Reading = require("biblioteca_reading")
local Kit = require("biblioteca_kit")
local MUTED, px, thin, tap, pack, col, row = Kit.MUTED, Kit.px, Kit.thin, Kit.tap, Kit.pack, Kit.col, Kit.row
local vs, hs, gap, vgap, rule, box, txt = Kit.vs, Kit.hs, Kit.gap, Kit.vgap, Kit.rule, Kit.box, Kit.txt
local para, pill, button, bar, flow, measure, percent = Kit.para, Kit.pill, Kit.button, Kit.bar, Kit.flow, Kit.measure, Kit.percent
local shortAuthor, norm, surname = Kit.shortAuthor, Kit.norm, Kit.surname
local UI = require("biblioteca_ui")

----------------------------------------------------------------- Mis libros
local LIB_FILTERS = { { nil, "Todos" }, { "reading", "Leyendo" }, { "new", "Sin empezar" }, { "done", "Terminados" } }

-- Orden de Mis libros / Mis estudios (se guarda aparte para cada espacio).
local SORTS = {
    { "recientes", "Recientes" },
    { "titulo", "Título A–Z" },
    { "autor", "Autor A–Z" },
    { "progreso", "Leyendo primero" },
}
local SORT_NAME = {}
for _, o in ipairs(SORTS) do SORT_NAME[o[1]] = o[2] end
local STATE_RANK = { reading = 1, new = 2, done = 3 }
function UI:sortName() return SORT_NAME[self.store:get(self:sortKey(), "recientes")] end

function UI:sortKey() return self.store:isStudy() and "lib_sort_study" or "lib_sort" end

function UI:sortList(list)
    local how = self.store:get(self:sortKey(), "recientes")
    local function key(s) return norm(s or "") end
    local cmp
    if how == "titulo" then
        cmp = function(a, b) return key(a.title) < key(b.title) end
    elseif how == "autor" then
        cmp = function(a, b)
            local x, y = surname(a), surname(b)
            if x ~= y then
                if x == "" then return false elseif y == "" then return true end
                return x < y
            end
            return key(a.title) < key(b.title)
        end
    elseif how == "progreso" then
        cmp = function(a, b)
            local x, y = STATE_RANK[a.state] or 2, STATE_RANK[b.state] or 2
            if x ~= y then return x < y end
            if (a.pct or 0) ~= (b.pct or 0) then return (a.pct or 0) > (b.pct or 0) end
            return (a.mtime or 0) > (b.mtime or 0)
        end
    else
        cmp = function(a, b) return (a.mtime or 0) > (b.mtime or 0) end
    end
    table.sort(list, cmp)
end

function UI:chooseSort()
    local dlg
    local cur = self.store:get(self:sortKey(), "recientes")
    local buttons = {}
    for _, o in ipairs(SORTS) do
        buttons[#buttons + 1] = { { text = o[2] .. (o[1] == cur and "  ✓" or ""), callback = function()
            UIManager:close(dlg)
            self.store:set(self:sortKey(), o[1])
            self.lib_page = 1
            self:refresh("ui")
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = "Ordenar por", buttons = buttons }
    UIManager:show(dlg)
end

function UI:page_library(bodyH)
    local CW, items = self.CW, {}
    local function add(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end
    local title = txt(self:M().lib_title, "serif", 34, { bold = true })
    local conf = self.store:get("cloud")
    if conf then
        local syncing = self.st.syncing
        local b = button(syncing and "Sincronizando…" or "Sincronizar", function()
            if not self.st.syncing then self:syncCloud() end
        end, { primary = not syncing })
        add(vs(24), row(title, gap(CW - title:getSize().w - b:getSize().w), b), vs(6))
        local last = self.store:get("cloud_last_by", {})[self.store:isStudy() and "estudio" or "libros"]
        local info
        if syncing then info = "Subiendo y bajando libros de la nube… puedes seguir navegando."
        elseif last then
            info = string.format("Nube: %d libros · última vez %s · subidos %d, bajados %d",
                last.total or 0, os.date("%d/%m %H:%M", last.time), last.up or 0, last.down or 0)
        else info = "Nube conectada: pulsa Sincronizar para subir tus libros." end
        add(txt(info, "sans", 13, { color = MUTED, max_width = CW }), vs(14))
    else
        add(vs(24), title, vs(18))
    end
    if self.st.dl then add(self:dlCard(self.st.dl, CW, true), vs(18)) end

    local lib = self:lib()
    local study = self.store:isStudy()
    local sort_pill = pill("Orden: " .. SORT_NAME[self.store:get(self:sortKey(), "recientes")] .. " ▾",
        false, function() self:chooseSort() end)
    if study then
        add(self:subjectPills(false), vs(8), sort_pill, vs(12)) -- filtro por materia
    else
        local counts = { all = #lib }
        for _, it in ipairs(lib) do counts[it.state] = (counts[it.state] or 0) + 1 end
        local ps = {}
        for _, f in ipairs(LIB_FILTERS) do
            ps[#ps + 1] = pill(f[2] .. " · " .. (counts[f[1] or "all"] or 0), self.lib_filter == f[1],
                function() self.lib_filter, self.lib_page = f[1], 1; self:refresh("ui") end)
        end
        ps[#ps + 1] = sort_pill
        add(flow(ps, CW), vs(12))
    end

    local list = {}
    for _, it in ipairs(lib) do
        local match
        if study then match = not self.lib_filter or it.subject == self.lib_filter
        else match = not self.lib_filter or it.state == self.lib_filter end
        if match then list[#list + 1] = it end
    end
    self:sortList(list)
    if #list == 0 then
        add(vs(20), para(#lib == 0 and (self:M().empty .. self.store:downloadDir() .. ".")
            or (study and "Esta materia está vacía. Descarga algo con ella marcada o mueve documentos aquí."
                or "Ningún libro en este grupo."),
            "sans", 15, CW, nil, { color = MUTED }))
        self.lib_pages = 1
        return items
    end

    local rowH = px(98)
    local room = bodyH - measure(items)
    local per = math.max(1, math.floor(room / rowH))
    local pages = 1
    if #list > per then
        per = math.max(1, math.floor((room - px(52)) / rowH))
        pages = math.ceil(#list / per)
    end
    self.lib_pages = pages
    self.lib_page = math.max(1, math.min(pages, self.lib_page))
    for i = (self.lib_page - 1) * per + 1, math.min(#list, self.lib_page * per) do
        add(self:libRow(list[i], CW, rowH))
    end
    if pages > 1 then add(vgap(bodyH - measure(items) - px(52)), self:pager(self.lib_page, pages)) end
    return items
end

function UI:libRow(it, w, h, hide_subject)
    local open = function() self:openBook(it.path) end
    local c = self:cover(it, px(48), px(72))
    local btn = button(it.state == "reading" and "Seguir" or "Abrir", open)
    local infoW = w - px(48) - px(16) - btn:getSize().w - px(16)
    local status
    if it.state == "reading" then
        status = row(bar(px(120), px(5), it.pct), hs(8), txt(percent(it.pct), "sansb", 12))
    else
        status = txt(it.state == "done" and "TERMINADO" or "SIN EMPEZAR", "sansb", 11, { color = MUTED })
    end
    local meta = {}
    if it.subject and not hide_subject then meta[#meta + 1] = it.subject end
    if shortAuthor(it) ~= "" then meta[#meta + 1] = shortAuthor(it) end
    if it.year then meta[#meta + 1] = it.year end
    if it.category then meta[#meta + 1] = it.category end
    meta[#meta + 1] = it.format
    if Reading.isPaged(it.path) and (self.store:isStudy() or Reading.wasOpened(it.path)) then
        local v = Reading.current(it.path)
        local mode = Reading.byId[v or ""] or (v == "diapositivas" and Reading.SLIDES)
        if mode then status = row(status, hs(8), txt("· " .. mode.name, "sans", 11, { color = MUTED })) end
    end
    local info = col(
        txt(it.title, "serif", 18, { bold = true, max_width = infoW }), vs(4),
        txt(table.concat(meta, " · "), "sans", 13, { color = MUTED, max_width = infoW }), vs(8),
        status)
    return col(rule(w, thin(1)), tap(box(w, h - thin(1),
        row(c, hs(16), info, gap(w - px(64) - info:getSize().w - btn:getSize().w), btn)),
        function() self:libActions(it) end))
end

function UI:libActions(it)
    local dlg
    local other = self:readerFor(it.path) == "neo" and "koreader" or "neo"
    local buttons = {
        { { text = "Abrir", callback = function() UIManager:close(dlg); self:openBook(it.path) end } },
        { { text = "Abrir en " .. (other == "neo" and "el lector de Boox" or "KOReader"), callback = function()
            UIManager:close(dlg); self:openBook(it.path, nil, other)
        end } },
    }
    if self.store:isStudy() then
        buttons[#buttons + 1] = { { text = "Mover a otra materia…", callback = function()
            UIManager:close(dlg)
            self:chooseSubject(function(subject)
                local _, err = self.store:moveToSubject(it.path, subject)
                if err then UIManager:show(InfoMessage:new{ text = "No se pudo mover: " .. err }) end
                self._lib = nil
                self:refresh("ui")
            end, true)
        end } }
    end
    if Reading.isPaged(it.path) and (self.store:isStudy() or Reading.isScanned(it.path, self.store:records()[it.path])) then
        local cur = Reading.byId[Reading.current(it.path) or ""] or (Reading.current(it.path) == "diapositivas" and Reading.SLIDES)
        buttons[#buttons + 1] = { { text = "Modo de lectura…" .. (cur and ("  (" .. cur.name .. ")") or ""), callback = function()
            UIManager:close(dlg)
            self:chooseView(it.path)
        end } }
    end
    buttons[#buttons + 1] = { { text = "Borrar del dispositivo", callback = function()
        UIManager:close(dlg)
        UIManager:show(ConfirmBox:new{
            text = "¿Borrar «" .. it.title .. "»?\n\nSe elimina el archivo de " .. it.path:match("^(.*)/") .. ".",
            ok_text = "Borrar",
            ok_callback = function()
                os.remove(it.path)
                self.store:removeRecord(it.path)
                self._lib = nil
                self:refresh("ui")
            end,
        })
    end } }
    buttons[#buttons + 1] = { { text = "Cerrar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = it.title, buttons = buttons }
    UIManager:show(dlg)
end

