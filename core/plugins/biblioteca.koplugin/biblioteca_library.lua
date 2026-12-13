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
local MUTED, px, thin, tap, col, row = Kit.MUTED, Kit.px, Kit.thin, Kit.tap, Kit.col, Kit.row
local vs, hs, gap, vgap, rule, box, txt = Kit.vs, Kit.hs, Kit.gap, Kit.vgap, Kit.rule, Kit.box, Kit.txt
local para, pill, button, bar, flow, measure, percent = Kit.para, Kit.pill, Kit.button, Kit.bar, Kit.flow, Kit.measure, Kit.percent
local shortAuthor, norm, surname = Kit.shortAuthor, Kit.norm, Kit.surname
local UI = require("biblioteca_ui")
local Geom = require("ui/geometry")
local LineWidget = require("ui/widget/linewidget")
local label, TRACK = Kit.label, Kit.TRACK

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
    local keys = {} -- normalizar cuesta: una vez por texto, no en cada comparación
    local function key(s)
        s = s or ""
        keys[s] = keys[s] or norm(s)
        return keys[s]
    end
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

--- Lectura: tus libros por estado, en lista de texto. Tocar abre; mantener, más opciones.
function UI:page_shelf(bodyH)
    local CW, items = self.CW, {}
    local add = Kit.adder(items)
    add(vs(16))
    if self.store:get("cloud") then
        local syncing = self.st.syncing
        add(button(syncing and "Sincronizando…" or "Sincronizar", function()
            if not self.st.syncing then self:syncCloud() end
        end, { w = CW, h = px(44) }), vs(14))
    end
    if self.st.dl then add(self:dlCard(self.st.dl, CW, true), vs(14)) end

    local lib = self:lib()
    if #lib == 0 then
        add(vs(20), para(self:M().empty .. self.store:downloadDir() .. ".", "sans", 15, CW, nil, { color = MUTED }))
        self.lib_pages = 1
        return items
    end
    local reading, new, done = {}, {}, {}
    for _, it in ipairs(lib) do
        -- menos de un 1 % es haberlo ojeado
        local to = it.state == "done" and done or (it.state == "reading" and it.pct >= 0.01) and reading or new
        to[#to + 1] = it
    end
    table.sort(reading, function(x, y) return x.read_at > y.read_at end)
    self:sortList(new)
    self:sortList(done)

    local rowH = px(56)
    local function entry(it)
        local right = txt(it.state == "done" and "✓" or (it.state == "reading" and it.pct >= 0.01) and percent(it.pct) or "›", "sansb", 14)
        local tw = CW - right:getSize().w - px(16)
        local info = col(txt(it.title, "serif", 18, { max_width = tw }), vs(2),
            txt(shortAuthor(it) ~= "" and shortAuthor(it) or it.format, "sans", 12, { color = MUTED, max_width = tw }))
        return col(tap(box(CW, rowH - thin(1), row(info, gap(CW - info:getSize().w - right:getSize().w), right)),
            function() self:openBook(it.path) end, function() self:libActions(it) end),
            LineWidget:new{ dimen = Geom:new{ w = CW, h = thin(1) }, background = TRACK })
    end
    local blocks, sortShown = {}, false
    for _, g in ipairs({ { "LEYENDO", reading }, { "POR EMPEZAR", new }, { "TERMINADOS", done } }) do
        for i, it in ipairs(g[2]) do
            if i == 1 then -- el rótulo va pegado a su primer libro para no quedar solo al final de una página
                local head = label(g[1] .. "  ·  " .. #g[2])
                if not sortShown then
                    sortShown = true
                    local order = txt("Orden: " .. self:sortName() .. " ▾", "sansb", 12)
                    head = row(head, gap(CW - head:getSize().w - order:getSize().w), tap(order, function() self:chooseSort() end))
                end
                blocks[#blocks + 1] = col(vs(#blocks > 0 and 16 or 0), head, vs(4), entry(it))
            else
                blocks[#blocks + 1] = entry(it)
            end
        end
    end
    self:pagedBlocks(blocks, bodyH, items)
    return items
end

function UI:page_library(bodyH)
    if not self.store:isStudy() then return self:page_shelf(bodyH) end
    local CW, items = self.CW, {}
    local add = Kit.adder(items)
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
    local sort_pill = pill("Orden: " .. self:sortName() .. " ▾",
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
        local mode = Reading.mode(Reading.current(it.path))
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
        { { text = "Abrir en " .. (other == "neo" and "el lector de Boox" or "Lector"), callback = function()
            UIManager:close(dlg); self:openBook(it.path, nil, other)
        end } },
    }
    if self.store:isStudy() then
        buttons[#buttons + 1] = { { text = "Mover a otra materia…", callback = function()
            UIManager:close(dlg)
            self:chooseSubject(function(subject)
                local old_key = require("biblioteca_autosync").key(self.store, it)
                local dest, err = self.store:moveToSubject(it.path, subject)
                if err then
                    UIManager:show(InfoMessage:new{ text = "No se pudo mover: " .. err })
                elseif dest and dest ~= it.path and self.store:get("cloud") then
                    -- mover es renombrar: el nombre viejo se oculta en la nube y el nuevo se sube
                    require("biblioteca_removed").removeEverywhere(self.store, old_key)
                end
                self._lib = nil
                self:refresh("ui")
            end, true)
        end } }
    end
    if Reading.isPaged(it.path) and (self.store:isStudy() or Reading.isScanned(it.path, self.store:records()[it.path])) then
        local cur = Reading.mode(Reading.current(it.path))
        buttons[#buttons + 1] = { { text = "Modo de lectura…" .. (cur and ("  (" .. cur.name .. ")") or ""), callback = function()
            UIManager:close(dlg)
            self:chooseView(it.path)
        end } }
    end
    local function erase(also)
        os.remove(it.path)
        self.store:removeRecord(it.path)
        if also then also() end
        self._lib = nil
        self:refresh("ui")
    end
    local Removed = require("biblioteca_removed")
    local key = require("biblioteca_autosync").key(self.store, it)
    local folder = it.path:match("^(.*)/")
    if self.store:get("cloud") then
        -- con nube hay dos formas de borrar y se explican: nada se pierde por error
        buttons[#buttons + 1] = { { text = "Quitar de este dispositivo", callback = function()
            UIManager:close(dlg)
            UIManager:show(ConfirmBox:new{
                text = "¿Quitar «" .. it.title .. "» de este dispositivo?\n\nSe elimina el archivo de " .. folder
                    .. ". En la nube y en tus otros dispositivos sigue, y aquí no se volverá a bajar.",
                ok_text = "Quitar",
                ok_callback = function() erase(function() Removed.removeHere(self.store, key) end) end,
            })
        end } }
        buttons[#buttons + 1] = { { text = "Borrar de todos", callback = function()
            UIManager:close(dlg)
            UIManager:show(ConfirmBox:new{
                text = "¿Borrar «" .. it.title .. "» de todos tus dispositivos?\n\nSe quita de aquí y de los demás en su próxima"
                    .. " sincronización. El archivo se conserva en la nube y puedes restaurarlo desde Ajustes › Nube › Papelera.",
                ok_text = "Borrar de todos",
                ok_callback = function()
                    erase(function() Removed.removeEverywhere(self.store, key) end)
                    require("biblioteca_autosync").start(self.store, self.st, true)
                end,
            })
        end } }
    else
        buttons[#buttons + 1] = { { text = "Borrar del dispositivo", callback = function()
            UIManager:close(dlg)
            UIManager:show(ConfirmBox:new{
                text = "¿Borrar «" .. it.title .. "»?\n\nSe elimina el archivo de " .. folder .. ".",
                ok_text = "Borrar",
                ok_callback = function() erase() end,
            })
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cerrar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = it.title, buttons = buttons }
    UIManager:show(dlg)
end

