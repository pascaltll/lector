--[[--
Ficha de un libro (copias, formatos) y descargas.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = Dialogs.Alert
local NetworkMgr = require("ui/network/manager")
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local Http = require("biblioteca_http")
local Jobs = require("biblioteca_jobs")
local Sources = require("biblioteca_sources")
local Kit = require("biblioteca_kit")
local MUTED, px, thin, tap, col, row = Kit.MUTED, Kit.px, Kit.thin, Kit.tap, Kit.col, Kit.row
local rowTop, vs, hs, gap, box, txt, para = Kit.rowTop, Kit.vs, Kit.hs, Kit.gap, Kit.box, Kit.txt, Kit.para
local label, pill, button, bar, flow, measure, mb = Kit.label, Kit.pill, Kit.button, Kit.bar, Kit.flow, Kit.measure, Kit.mb
local upper, shortAuthor, surname, sameBook, sourceName, LANG_ES, EXT = Kit.upper, Kit.shortAuthor, Kit.surname, Kit.sameBook, Kit.sourceName, Kit.LANG_ES, Kit.EXT
local UI = require("biblioteca_ui")

----------------------------------------------------------------- Ficha
function UI:openDetail(book, from, subject)
    self.detail = { book = book, from = from or "results", subject = subject }
    self:go("detail")
    local src = Sources.byId[book.source_id or ""]
    if not src then return end
    local detail = self.detail
    if not book.formats and src.details then
        Jobs.run(function()
            src.details(book)
            return { formats = book.formats, description = book.description, scanned = book.scanned }
        end, function(res, err)
            book.formats = res and res.formats or {}
            book.description = book.description or (res and res.description)
            book.scanned = res and res.scanned or nil
            if not res then book.error = err end
            local w = self:live()
            if w and w.screen == "detail" and w.detail and w.detail.book == book then w:refresh("ui") end
        end)
    end
    self:findCopies(book, detail)
    local who = src.moreQuery and src.moreQuery(book) or shortAuthor(book)
    if who and who ~= "" then
        local lang = self.store:lang()
        lang = lang ~= "" and lang or nil
        Jobs.run(function()
            local res = src.search(who, lang) or {}
            local out, seen = {}, { [book.title or ""] = true }
            for _, b in ipairs(res) do
                if tostring(b.id) ~= tostring(book.id) and not seen[b.title] and #out < 5 then
                    seen[b.title] = true
                    out[#out + 1] = b
                end
            end
            return { books = out }
        end, function(res)
            detail.more = res and res.books or {}
            local w = self:live()
            if w and w.screen == "detail" and w.detail == detail then w:refresh("ui") end
        end)
    end
end

--- Busca el mismo libro en las demás fuentes legales (copias de respaldo).
function UI:findCopies(book, detail)
    local others = {}
    for _, s in ipairs(self:enabledSources()) do
        if s.id ~= book.source_id and s.id ~= "github" then others[#others + 1] = s.id end
    end
    local sn = surname(book)
    if #others == 0 or sn == "" then detail.copies = {}; return end
    local q = (book.title or ""):gsub("[:;%(%[].*$", "") .. " " .. sn
    local lang = self.store:lang()
    lang = lang ~= "" and lang or nil
    Jobs.run(function()
        local out = {}
        for _, id in ipairs(others) do
            local ok, res = pcall(Sources.byId[id].search, q, lang)
            if ok and res then
                for _, c in ipairs(res) do
                    if sameBook(book, c) then out[#out + 1] = c; break end -- una copia por fuente
                end
            end
        end
        return { books = out }
    end, function(res)
        detail.copies = res and res.books or {}
        local w = self:live()
        if w and w.screen == "detail" and w.detail == detail and #detail.copies > 0 then w:refresh("ui") end
    end)
end

function UI:page_detail(bodyH)
    local CW, items = self.CW, {}
    local add = Kit.adder(items)
    local d = self.detail
    local b = d.book

    local cW, cH = px(180), px(270)
    local rW = CW - cW - px(22)
    local meta = {}
    if b.language and b.language ~= "" then meta[#meta + 1] = (b.language:gsub("%a+", function(w) return LANG_ES[w] end)) end
    if b.year then meta[#meta + 1] = b.year end
    if b.stars then meta[#meta + 1] = "★ " .. b.stars end
    local fmts, nfmt = {}, {}
    for _, f in ipairs(b.formats or {}) do
        if not nfmt[f.label] then fmts[#fmts + 1] = f.label end
        nfmt[f.label] = (nfmt[f.label] or 0) + 1
    end
    for i, l in ipairs(fmts) do if nfmt[l] > 1 then fmts[i] = l .. " ×" .. nfmt[l] end end
    local function fact(k, v)
        return col(txt(k, "sansb", 10, { color = MUTED }), vs(2), txt(v, "sans", 14, { max_width = rW }))
    end
    add(vs(20), rowTop(self:cover(b, cW, cH), hs(22), col(
        #meta > 0 and txt(upper(table.concat(meta, " · ")), "sansb", 11, { color = MUTED, max_width = rW }),
        #meta > 0 and vs(8),
        para(b.title, "serif", 28, rW, math.floor(px(28) * 1.25) * 4, { bold = true, lh = 0.12 }), vs(8),
        para(shortAuthor(b), "sans", 16, rW, px(16) * 3, { color = MUTED }), vs(18),
        fact("FUENTE", sourceName(b.source_id)), vs(12),
        fact("FORMATOS", b.formats and (#fmts > 0 and table.concat(fmts, " · ") or "ninguno") or "consultando…")
    )), vs(24))

    -- acción principal
    local dir -- carpeta de destino (Estudio: la materia de la ficha)
    local dl = self.st.dl
    local have = self.store:findRecord(b)
    if have then
        add(button("Leer ahora", function() self:openBook(have) end, { primary = true, w = CW, h = px(56), size = 17 }),
            vs(8), txt("Ya está en tu biblioteca.", "sans", 13, { color = MUTED }))
    elseif dl and dl.book.source_id == b.source_id and dl.book.id == b.id then
        add(self:dlCard(dl, CW, false))
    elseif not b.formats then
        add(box(CW, px(56), txt("Buscando archivos disponibles…", "sans", 15, { color = MUTED }), { border = thin(1.5), align = "center" }))
    elseif #b.formats == 0 and b.stream then
        -- solo se puede leer por streaming
    elseif #b.formats == 0 then
        add(para(b.error and ("No se pudo consultar: " .. b.error)
            or "Este libro no tiene archivos descargables (puede estar solo en préstamo).", "sans", 15, CW, nil, { color = MUTED }))
    else
        local best = b.formats[1]
        local study = self.store:isStudy()
        local subject = d.subject or self.store:subject()
        dir = study and (self.store:studyDir() .. "/" .. subject) or nil
        add(button(study and ("Descargar en «" .. subject .. "» y abrir") or "Descargar y leer",
            function() self:download(b, best, true, dir) end, { primary = true, w = CW, h = px(56), size = 17 }), vs(10))
        if study then
            local queued = self.store:inQueue(b)
            add(row(txt("Materia:", "sansb", 13), hs(8), pill(subject .. "  ·  cambiar", false,
                function() self:chooseSubject(function(name) d.subject = name; self:refresh("ui") end) end),
                hs(10), pill(queued and "✓ En Por leer" or "+ Por leer", queued and true or false,
                function() self:toggleQueue(b, subject) end)), vs(10))
        end
        local line = { txt((best.title or best.label) .. (best.size and (" · " .. mb(best.size)) or "")
            .. (best.label == "EPUB" and ", el mejor para tu Boox" or ""), "sans", 13, { color = MUTED }) }
        if #b.formats > 1 then line[#line + 1] = txt("·  Otros:", "sans", 13, { color = MUTED }) end
        for i = 2, #b.formats do
            local f = b.formats[i]
            line[#line + 1] = pill(f.title and (f.title:len() > 34 and (f.title:sub(1, 32) .. "…") or f.title) or f.label,
                false, function() self:download(b, f, false, dir) end)
        end
        add(flow(line, CW))
        if b.scanned then
            add(vs(12), para("Libro escaneado (fotos de las páginas). El PDF es el libro tal cual; "
                .. "se abre en KOReader, que limpia el fondo, recorta márgenes y puede agrandar la letra. "
                .. "Sus versiones EPUB o TXT son texto reconocido por ordenador y suelen tener errores.", "sans", 13, CW, nil, { color = MUTED }))
        end
    end

    -- cómics en streaming (Kavita, Komga): se leen sin descargar
    if b.stream and not have then
        local page = self:streamPage(b)
        local label = page > 1 and ("Continuar en la página " .. page .. " de " .. b.stream.count)
            or ("Leer en streaming · " .. b.stream.count .. " páginas")
        add(vs(10), button(label, function() self:openStream(b) end,
            { primary = #(b.formats or {}) == 0, w = CW, h = px(56), size = 17 }))
        if #(b.formats or {}) == 0 then add(vs(8), txt("Se lee desde el servidor y no ocupa espacio.", "sans", 13, { color = MUTED })) end
    end

    -- copias del mismo libro en otras fuentes: respaldo si una falla
    if d.copies and #d.copies > 0 then
        local ps = { txt("También en:", "sansb", 13) }
        for _, c in ipairs(d.copies) do
            ps[#ps + 1] = pill(sourceName(c.source_id) .. "  ›", false, function() self:openDetail(c, d.from) end)
        end
        add(vs(14), flow(ps, CW))
    end

    -- sinopsis y más del autor, según el espacio que quede
    local g = px(14)
    local mw = math.floor((CW - 4 * g) / 5)
    local mh = math.floor(mw * 1.5)
    local labelH = px(22) + label("M"):getSize().h + px(10) + px(8)
    local free = bodyH - measure(items) - labelH
    if mh > free then mh = free; mw = math.floor(mh / 1.5) end -- pantalla apaisada: portadas más pequeñas
    local moreH = (d.more and #d.more > 0 and mh >= px(80)) and (labelH + mh) or 0
    if b.description and b.description:match("%S") then
        -- en Estudio el resumen manda: "Más de este autor" solo si sobra sitio
        local room = bodyH - measure(items) - (self.store:isStudy() and 0 or moreH) - px(22 + 19)
        local p = para(b.description, "serif", 15, CW, room, { lh = 0.3 })
        if p then add(vs(22), label("SINOPSIS"), vs(8), p) end
    end
    if moreH > 0 and bodyH - measure(items) >= moreH then
        local cells = { align = "top" }
        for i, m in ipairs(d.more) do
            if i > 1 then cells[#cells + 1] = gap(g) end
            cells[#cells + 1] = tap(self:cover(m, mw, mh), function() self:openDetail(m, d.from) end)
        end
        add(vs(22), label("MÁS DE ESTE AUTOR"), vs(10), HorizontalGroup:new(cells))
    end
    return items
end

----------------------------------------------------------------- descargas
function UI:dlCard(dl, w, with_title)
    local b, pad = thin(2), px(14)
    local btn = button("Cancelar", function() self:cancelDownload() end)
    local inner = w - 2 * (b + pad)
    local infoW = inner - btn:getSize().w - px(16)
    local status
    if dl.done == 0 then status = "Conectando…"
    elseif dl.total then status = mb(dl.done) .. " de " .. mb(dl.total) .. " · puedes seguir navegando"
    else status = mb(dl.done) .. " · puedes seguir navegando" end
    local info = col(
        label("DESCARGANDO"), vs(6),
        with_title and txt(dl.book.title .. " · " .. dl.fmt.label, "serif", 18, { bold = true, max_width = infoW }),
        with_title and vs(8),
        bar(infoW, px(8), dl.total and dl.total > 0 and dl.done / dl.total or 0), vs(6),
        txt(status, "sans", 13, { color = MUTED, max_width = infoW }))
    return box(w, info:getSize().h + 2 * (b + pad), row(info, gap(inner - infoW - btn:getSize().w), btn), { border = b, pad = pad })
end

function UI:download(book, fmt, open_when_done, target_dir)
    local st = self.st
    if st.dl then
        UIManager:show(Notification:new{ text = "Espera a que termine la descarga en curso." })
        return
    end
    local dir = target_dir or self.store:targetDir()
    util.makePath(dir)
    local base = book.title or "libro"
    local who = shortAuthor(book)
    if who ~= "" then base = base .. " - " .. who end
    if fmt.name and #(book.formats or {}) > 1 then -- varios archivos (GitHub): usar su nombre
        base = fmt.name:gsub("%.[%w]+$", "") .. " - " .. who
    end
    local path = dir .. "/" .. util.getSafeFilename(base, dir, 150) .. "." .. (EXT[fmt.label] or fmt.label:lower())
    if lfs.attributes(path, "mode") == "file" then -- ya estaba (descargado antes)
        self.store:addRecord(path, book, fmt)
        if open_when_done then self:openBook(path) else self:refresh("ui") end
        return
    end
    local dl = { book = book, fmt = fmt, path = path, tmp = path .. ".part", total = fmt.size, done = 0, open = open_when_done }
    st.dl = dl
    self:refresh("ui")
    NetworkMgr:runWhenOnline(function()
        if st.dl ~= dl then return end
        local last_paint = 0
        dl.job = Jobs.run(function()
            if not dl.total then
                local size = Http.size(fmt.url)
                if size then
                    local f = io.open(dl.tmp .. ".len", "w")
                    if f then f:write(tostring(size)); f:close() end
                end
            end
            local ok, err = Http.download(fmt.url, dl.tmp)
            if not ok then error(err, 0) end
            if not os.rename(dl.tmp, path) then error("no se pudo guardar en " .. dir, 0) end
            return { ok = true }
        end, function(res, err)
            os.remove(dl.tmp .. ".len")
            if st.dl == dl then st.dl = nil end
            local w = self:live()
            if not res then
                os.remove(dl.tmp)
                UIManager:show(InfoMessage:new{ text = "No se pudo descargar «" .. book.title .. "»:\n" .. tostring(err) })
                if w then w:refresh("ui") end
                return
            end
            self.store:addRecord(path, book, fmt)
            if w then w._lib = nil end
            if w and dl.open and w.screen == "detail" and w.detail.book == book then
                w:openBook(path)
            else
                UIManager:show(Notification:new{ text = "Descargado: " .. book.title })
                if w then w:refresh("ui") end
            end
        end, function()
            dl.done = lfs.attributes(dl.tmp, "size") or 0
            if not dl.total then
                local f = io.open(dl.tmp .. ".len", "r")
                if f then dl.total = tonumber(f:read("*a")); f:close() end
            end
            local now = os.time()
            local w = self:live()
            if w and now - last_paint >= 2 and (w.screen == "library" or w.screen == "queue" or w.screen == "subject"
                or (w.screen == "detail" and w.detail.book == book)) then
                last_paint = now
                w:refresh("fast")
            end
        end)
    end)
end

function UI:cancelDownload()
    local dl = self.st.dl
    if not dl then return end
    if dl.job then dl.job:cancel() end
    os.remove(dl.tmp); os.remove(dl.tmp .. ".len")
    self.st.dl = nil
    self:refresh("ui")
end

