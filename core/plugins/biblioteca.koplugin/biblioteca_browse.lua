--[[--
Explorar un catálogo OPDS (Komga, Kavita, Calibre…): carpetas, series y libros.

Las carpetas se ven como lista y los libros como cuadrícula de portadas. Se baja
una página del catálogo cada vez; si el servidor tiene más (rel="next"), se piden
al llegar a la última. «‹ Subir» vuelve a la carpeta anterior sin pedirla otra vez.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local Eink = require("biblioteca_eink")
local Jobs = require("biblioteca_jobs")
local Kit = require("biblioteca_kit")
local NetworkMgr = require("ui/network/manager")
local Opds = require("biblioteca_opds")
local UIManager = require("ui/uimanager")
local MUTED, px, thin, tap = Kit.MUTED, Kit.px, Kit.thin, Kit.tap
local row, vs, hs, gap, vgap, rule, box, txt, para, pill, button, measure =
    Kit.row, Kit.vs, Kit.hs, Kit.gap, Kit.vgap, Kit.rule, Kit.box, Kit.txt, Kit.para, Kit.pill, Kit.button, Kit.measure
local lfs = require("libs/libkoreader-lfs")
local UI = require("biblioteca_ui")

local GRID = 8 -- libros por página

--- Abre el explorador de un catálogo (tabla de `catalogs()`).
function UI:browseCatalog(cat)
    local root = { url = cat.url, title = cat.name }
    self.st.browse = { cat = cat, stack = {}, cur = root, from = self.screen ~= "browse" and self.screen or "results" }
    self:browseLoad(root)
    self:go("browse")
end

--- Elige un catálogo (si hay uno solo, entra directamente).
function UI:exploreCatalogs()
    local cats = self:catalogs()
    if #cats == 0 then
        UIManager:show(Dialogs.Toast:new{ text = "Añade un catálogo en Ajustes › Mis catálogos." })
    elseif #cats == 1 then
        self:browseCatalog(cats[1])
    else
        local buttons, sheet = {}, nil
        for _, cat in ipairs(cats) do
            buttons[#buttons + 1] = { { text = cat.name, callback = function() UIManager:close(sheet); self:browseCatalog(cat) end } }
        end
        buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(sheet) end } }
        sheet = Dialogs.Sheet:new{ title = "Explorar catálogo", buttons = buttons }
        UIManager:show(sheet)
    end
end

-- Pide la carpeta `entry` ({ url, title }) en un proceso aparte y deja su contenido en entry.view.
function UI:browseLoad(entry)
    local b = self.st.browse
    entry.err, entry.loading = nil, true
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function()
            local view, err = Opds.browse(b.cat, entry.url)
            if not view then error(err, 0) end
            return view
        end, function(view, err)
            entry.loading = false
            if view then entry.view, entry.page = view, 1 else entry.err = err or "no respondió" end
            local w = self:live()
            if w then
                w:refresh("ui")
                if view and view.next and #view.folders + #view.books < GRID then w:browseMore(entry) end
            end
        end)
    end)
    self:refresh("ui")
end

--- Pide la página siguiente del servidor y la añade a la carpeta.
function UI:browseMore(entry)
    local view, b = entry.view, self.st.browse
    if not (view and view.next) or entry.more then return end
    entry.more = true
    local url = view.next
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function()
            local page, err = Opds.browse(b.cat, url)
            if not page then error(err, 0) end
            return page
        end, function(page)
            entry.more = false
            if page then
                for _, f in ipairs(page.folders) do view.folders[#view.folders + 1] = f end
                for _, book in ipairs(page.books) do view.books[#view.books + 1] = book end
                view.next = page.next
            else
                view.next = nil -- no se insiste: lo que hay ya se puede explorar
            end
            local w = self:live()
            if w and w.screen == "browse" then w:refresh("ui") end
        end)
    end)
end

function UI:browseInto(folder)
    local b = self.st.browse
    b.stack[#b.stack + 1] = b.cur
    b.cur = { url = folder.url, title = folder.title ~= "" and folder.title or "Carpeta" }
    self:browseLoad(b.cur)
end

--- Sube una carpeta; desde la raíz del catálogo vuelve de donde se entró.
function UI:browseUp()
    local b = self.st.browse
    if #b.stack > 0 then
        b.cur = table.remove(b.stack)
        self:refresh(Eink.page(true))
    else
        self:go(b.from or "results")
    end
end

--- Pasa de página dentro de la carpeta abierta.
function UI:browseTurn(d)
    local e = self.st.browse.cur
    local total = e.total or 1
    local p = math.max(1, math.min(total, (e.page or 1) + d))
    if p == e.page then return end
    e.page = p
    self:refresh(Eink.page(true))
    if p >= total - 1 then self:browseMore(e) end -- se prepara la siguiente tanda antes de llegar al final
end

function UI:page_browse(bodyH)
    local CW, b, items = self.CW, self.st.browse, {}
    local add = Kit.adder(items)
    local e = b.cur
    local v = e.view

    local names = { b.cat.name }
    for i, s in ipairs(b.stack) do if i > 1 then names[#names + 1] = s.title end end
    if #b.stack > 0 then names[#names + 1] = e.title end
    local up = pill(#b.stack > 0 and "‹ Subir" or "‹ Salir", false, function() self:browseUp() end)
    local find = pill("Buscar", false, function() self:askSearch("opds-" .. b.cat.id, "Buscar en " .. b.cat.name) end)
    local crumb = txt(table.concat(names, "  ›  "), "sansb", 14,
        { color = MUTED, max_width = CW - up:getSize().w - find:getSize().w - px(28) })
    add(vs(16), row(up, hs(14), crumb, gap(CW - up:getSize().w - px(14) - crumb:getSize().w - find:getSize().w), find),
        vs(14), rule(CW, thin(1)))

    if not v then
        add(vs(80))
        if e.err then
            add(para("No se pudo abrir.", "serif", 22, CW, nil, { align = "center", bold = true }), vs(8),
                para(tostring(e.err), "sans", 14, CW, nil, { align = "center", color = MUTED }), vs(20),
                button("Reintentar", function() self:browseLoad(e) end, { primary = true, w = CW, h = px(52), size = 16 }))
        else
            add(para("Cargando…", "serif", 24, CW, nil, { align = "center", bold = true }))
        end
        return items
    end

    -- con portadas (Komga, Kavita…) las filas son más altas; sin ellas (Calibre, autores…) como siempre
    -- (si solo unas pocas las tienen, como en la raíz de Komga, la lista quedaría despareja)
    local function cover_of(f) -- la ficha de portada de una carpeta (nil si no tiene o si ya falló al bajarla)
        if not f.cover_url then return nil end
        local book = { source_id = "opds-" .. b.cat.id, id = f.url, title = f.title, cover_url = f.cover_url }
        if lfs.attributes(self.store:coverPath(book) .. ".none", "mode") then return nil end
        return book
    end
    local covered = 0
    for _, f in ipairs(v.folders) do if cover_of(f) then covered = covered + 1 end end
    local withCovers = covered > 0 and covered * 2 >= #v.folders
    local rowH = withCovers and px(86) or px(64)
    local pagerH = px(52)
    local per = math.max(3, math.floor((bodyH - measure(items) - pagerH - px(8)) / (rowH + thin(1))))
    local nf, nb = #v.folders, #v.books
    local pf, pb = math.ceil(nf / per), math.ceil(nb / GRID)
    local total = math.max(1, pf + pb)
    e.total = total
    e.page = math.max(1, math.min(total, e.page or 1))

    if nf + nb == 0 then
        add(vs(60), para("No hay nada en esta carpeta.", "serif", 22, CW, nil, { align = "center" }))
        return items
    end
    if e.page <= pf then
        for i = (e.page - 1) * per + 1, math.min(nf, e.page * per) do
            local f = v.folders[i]
            local chev = txt("›", "sans", 24)
            local cover = withCovers and cover_of(f)
            local thumb = cover and self:cover(cover, px(48), px(70))
            local lead = thumb and row(thumb, hs(16)) or nil
            local room = CW - chev:getSize().w - px(24) - (lead and lead:getSize().w or 0)
            local name = txt(f.title ~= "" and f.title or "Carpeta", "serif", 18, { bold = true, max_width = room })
            local line = lead and row(lead, name, gap(CW - lead:getSize().w - name:getSize().w - chev:getSize().w), chev)
                or row(name, gap(CW - name:getSize().w - chev:getSize().w), chev)
            add(tap(box(CW, rowH, line), function() self:browseInto(f) end), rule(CW, thin(1)))
        end
    else
        add(vs(10))
        self:bookGrid(add, items, v.books, e.page - pf, bodyH - px(10), "browse")
    end
    local note = v.next and e.page == total
    add(vgap(bodyH - measure(items) - pagerH - (note and px(24) or 0)))
    if note then add(txt("Cargando más…", "sans", 12, { color = MUTED }), vs(6)) end
    add(self:pager(e.page, total, v.next ~= nil))
    return items
end
