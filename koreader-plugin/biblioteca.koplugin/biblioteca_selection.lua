--[[--
Lo que aparece al seleccionar texto en el lector, con el estilo de Biblioteca:
el menú de opciones y la ficha del diccionario.

Sustituyen a los de KOReader; si algo falla, sale el original.
--]]
local UIManager = require("ui/uimanager")
local Blitbuffer = require("ffi/blitbuffer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local ffiUtil = require("ffi/util")
local util = require("util")
local logger = require("logger")
local Device = require("device")
local Dialogs = require("biblioteca_dialogs")

local S = {}

-- Un color por intención. Los mismos nombres usa la laptop para etiquetar las notas.
local COLORS = {
    { "orange", "Importante", 0xFF, 0xB7, 0x4D },
    { "red", "Duda", 0xFF, 0x9A, 0x90 },
    { "green", "Idea", 0x9C, 0xE5, 0x9C },
    { "blue", "Vocabulario", 0x9E, 0xCB, 0xFF },
}

-- Los botones principales: id de KOReader → texto nuestro, en el orden en que salen.
local MAIN = {
    { { "02_highlight", "Subrayar", primary = true }, { "07_translate", "Traducir" }, { "06_dictionary", "Diccionario" } },
    { { "04_add_note", "Nota" }, { "03_copy", "Copiar" }, { "12_search", "Buscar" } },
}

local function clean(text)
    return (util.cleanupSelectedText(text or ""):gsub("%s+", " "))
end

--- Botones que KOReader (y otros plugins) pondrían ahora, por id y en orden.
local function collect(hl, index)
    local by_id, order = {}, {}
    for id, make in ffiUtil.orderedPairs(hl._highlight_buttons) do
        local b = make(hl, index)
        if b and (not b.show_in_highlight_dialog_func or b.show_in_highlight_dialog_func()) then
            local enabled = b.enabled
            if b.enabled_func then enabled = b.enabled_func() end
            local text = b.text_func and b.text_func() or b.text
            if text then
                by_id[id] = { text = text, callback = b.callback, enabled = enabled ~= false }
                order[#order + 1] = id
            end
        end
    end
    return by_id, order
end

local function clearSelection(hl)
    if hl and hl.hold_pos then hl:clear() end
end

local function showMore(hl, rest)
    local dlg
    local rows = {}
    for _, b in ipairs(rest) do
        rows[#rows + 1] = { { text = b.text, enabled = b.enabled, callback = function() b.callback() end } }
    end
    rows[#rows + 1] = { { text = "Cerrar", callback = function() clearSelection(hl) end } }
    dlg = Dialogs.Sheet:new{ title = "Más opciones", buttons = rows, tap_close_callback = function() clearSelection(hl) end }
    hl.highlight_dialog = dlg
    UIManager:show(dlg)
end

local function menu(hl, index)
    local by_id, order = collect(hl, index)
    local used = {}
    for _, line in ipairs(MAIN) do
        for _, m in ipairs(line) do used[m[1]] = true end
    end
    local rest = {}
    for _, id in ipairs(order) do
        if not used[id] then rest[#rest + 1] = by_id[id] end
    end
    -- si lo seleccionado está abajo, el menú sale arriba para no taparlo
    local position = "bottom"
    local boxes = hl.selected_text and hl.selected_text.sboxes
    if boxes and boxes[#boxes] and boxes[#boxes].y > Device.screen:getHeight() * 0.6 then position = "top" end

    local dlg
    local function run(callback)
        return function()
            if Dialogs.settling() then return end
            dlg._gone = true
            UIManager:close(dlg)
            callback()
        end
    end
    dlg = Dialogs.Custom:new{
        position = position,
        tap_close_callback = function() clearSelection(hl) end,
        builder = function(k, SW)
            local PAPER, ACCENT = k.theme()
            local M = k.px(position == "top" and 18 or 28)
            local W = position == "top" and SW - 2 * k.px(16) or SW
            local CW = W - 2 * M
            local items = { k.vs(16) }
            local text = clean(hl.selected_text and hl.selected_text.text)
            if text ~= "" then
                items[#items + 1] = k.para("«" .. text .. "»", "serif", 19, CW, k.px(58), { bg = PAPER })
                items[#items + 1] = k.vs(12)
            end
            local g = k.px(10)
            local highlight = by_id["02_highlight"]
            if highlight and highlight.enabled and hl.selected_text then
                local cw = math.floor((CW - 3 * g) / 4)
                local chips = {}
                for i, c in ipairs(COLORS) do
                    if i > 1 then chips[#chips + 1] = k.gap(g) end
                    local label = k.txt(c[2], "sansb", 13, { color = k.BLACK, max_width = cw - k.px(8) })
                    chips[#chips + 1] = k.tap(k.box(cw, k.px(42), label, {
                        bg = Blitbuffer.ColorRGB32(c[3], c[4], c[5], 0xFF), border = k.thin(1), align = "center",
                    }), run(function()
                        hl.selected_text.color = c[1]
                        hl:saveHighlight(true)
                        hl:clear()
                    end))
                end
                items[#items + 1] = k.row(unpack(chips))
                items[#items + 1] = k.vs(10)
            end
            local bw = math.floor((CW - 2 * g) / 3)
            for i, line in ipairs(MAIN) do
                local cells = {}
                for j, m in ipairs(line) do
                    local b = by_id[m[1]]
                    local on = b and b.enabled
                    local primary = m.primary and on
                    local h = k.px(i == 1 and 58 or 48)
                    local label = k.txt(m[2], i == 1 and "sansb" or "sans", i == 1 and 16 or 15,
                        { color = primary and k.WHITE or (on and k.BLACK or k.SOFT), max_width = bw - k.px(10) })
                    if j > 1 then cells[#cells + 1] = k.gap(g) end
                    cells[#cells + 1] = k.tap(k.box(bw, h, label, {
                        bg = primary and ACCENT or PAPER, border = primary and 0 or k.thin(1.5),
                        align = "center",
                    }), on and run(b.callback) or function() end)
                end
                if i > 1 then items[#items + 1] = k.vs(10) end
                items[#items + 1] = k.row(unpack(cells))
            end
            if #rest > 0 then
                local more = k.txt("Más opciones  ›", "sans", 14, { color = k.MUTED })
                items[#items + 1] = k.vs(4)
                items[#items + 1] = k.tap(k.box(CW, k.px(40), more, { align = "center", bg = PAPER }),
                    run(function() showMore(hl, rest) end))
                items[#items + 1] = k.vs(6)
            else
                items[#items + 1] = k.vs(16)
            end
            items.align = "left"
            local h = k.measure(items)
            if position == "top" then
                return k.box(W, h + 2 * k.thin(2), k.row(k.gap(M - k.thin(2)), k.VG(items)),
                    { bg = PAPER, border = k.thin(2), valign = "top" })
            end
            return k.box(SW, h + k.thin(3), k.col(k.rule(SW, k.thin(3)), k.row(k.gap(M), k.VG(items))),
                { bg = PAPER, valign = "top" })
        end,
    }
    hl.highlight_dialog = dlg
    UIManager:show(dlg)
end

----------------------------------------------------------------- diccionario

--- Dirección que abre el traductor de la app Biblioteca. El idioma del libro
-- sirve de pista cuando el texto es muy corto para adivinarlo.
function S.translateUrl(ui, text, study)
    local props = ui and ui.doc_props
    local language = props and props.language and props.language:lower():sub(1, 2) or ""
    return "biblioteca://traducir?texto=" .. util.urlEncode(text)
        .. (language:match("^%a%a$") and ("&idioma=" .. language) or "")
        .. (study and "&tema=estudio" or "")
end

local translating = false

--- Abre el traductor. Al volver hay que limpiar la tinta (ver `cameBack`).
function S.translate(ui, text, study)
    translating = true
    return Device:openLink(S.translateUrl(ui, text, study))
end

--- La hoja del traductor es de Android y al cerrarse deja su huella en la tinta:
-- se pide un refresco completo. Llamar al volver a KOReader.
function S.cameBack()
    if not translating then return end
    translating = false
    UIManager:scheduleIn(0.3, function()
        logger.info("Biblioteca: limpiando la pantalla tras traducir")
        if not require("biblioteca_boox").clean() then UIManager:setDirty("all", "full") end
    end)
end

--- La definición como texto corrido (muchos diccionarios vienen en HTML).
function S.plain(definition, is_html)
    local s = definition or ""
    if is_html then
        s = s:gsub("<[bB][rR]%s*/?>", "\n"):gsub("<[lL][iI][^>]*>", "\n• ")
            :gsub("</[pP]>", "\n"):gsub("</[dD][iI][vV]>", "\n"):gsub("%b<>", "")
        s = util.htmlEntitiesToUtf8(s)
    end
    s = ("\n" .. s):gsub("[ \t]+\n", "\n"):gsub("\n•%f[\n]", ""):gsub("\n•%f[\n]", "")
    s = s:gsub("[ \t]+\n", "\n"):gsub("\n%s*\n%s*\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Códigos con que los diccionarios dicen de qué idioma traducen, en su nombre.
local CODES = { es = { "%(es%-", "^spanish", "^español", "spa%-" }, en = { "%(en%-", "^english", "eng%-" },
    ru = { "%(ru%-", "^russian", "^русский", "rus%-" } }

--- Primero la palabra exacta y, entre iguales, el diccionario del idioma del libro.
-- KOReader también devuelve palabras "parecidas" (poder → pod).
function S.order(results, word, language)
    local codes = CODES[(language or ""):lower():sub(1, 2)] or {}
    local wanted = (word or ""):lower()
    local scored = {}
    for i, r in ipairs(results) do
        local score = (r.word or ""):lower() == wanted and 2 or 0
        local name = (r.dict or ""):lower()
        for _, code in ipairs(codes) do
            if name:find(code) then score = score + 1; break end
        end
        scored[i] = { r = r, score = score, at = i }
    end
    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.at < b.at
    end)
    local out = {}
    for i, x in ipairs(scored) do out[i] = x.r end
    return out
end

local function dictionary(rd, word, results, close_callback)
    local hl = rd.highlight
    local props = rd.ui and rd.ui.doc_props
    results = S.order(results, word, props and props.language)
    local entry, page = 1, 1
    local dlg
    local function finished()
        if hl then hl:clear() end
        if close_callback then close_callback() end
    end
    local function closing(then_do)
        return function()
            if Dialogs.settling() then return end
            dlg._gone = true
            UIManager:close(dlg)
            if then_do then then_do() end
        end
    end
    dlg = Dialogs.Custom:new{
        position = "bottom",
        tap_close_callback = finished,
        builder = function(k, SW, SH)
            local PAPER = k.theme()
            local M = k.px(28)
            local CW = SW - 2 * M
            local r = results[entry]
            local items = { k.vs(18) }
            local function add(w) items[#items + 1] = w end
            add(k.para(r.word or word, "serif", 26, CW, k.px(70), { bold = true, bg = PAPER }))
            local source = r.dict or "Diccionario"
            if #results > 1 then source = source .. "  ·  " .. entry .. " de " .. #results end
            add(k.txt(source, "sans", 12, { color = k.MUTED, max_width = CW }))
            add(k.vs(10))
            add(k.rule(CW, k.thin(1)))
            add(k.vs(10))

            local text = S.plain(r.definition, r.is_html)
            local function body(extra)
                local o = { text = text, face = k.face("serif", 18), width = CW, bgcolor = PAPER, line_height = 0.2 }
                for key, v in pairs(extra) do o[key] = v end
                return TextBoxWidget:new(o)
            end
            local whole = body({})
            local line_h, total = whole.line_height_px, #whole.vertical_string_list
            whole:free()
            local per = math.max(4, math.floor(SH * 0.36 / line_h))
            local pages = math.max(1, math.ceil(total / per))
            page = math.max(1, math.min(page, pages))
            if pages == 1 then
                add(body({}))
            else
                add(body({ height = per * line_h, top_line_num = (page - 1) * per + 1 }))
            end
            add(k.vs(12))

            local g = k.px(10)
            local function strip(buttons)
                local bw = math.floor((CW - (#buttons - 1) * g) / #buttons)
                local cells = {}
                for i, b in ipairs(buttons) do
                    if i > 1 then cells[#cells + 1] = k.gap(g) end
                    cells[#cells + 1] = k.button(b[1], b[2], { w = bw, h = k.px(46), primary = b.primary })
                end
                add(k.row(unpack(cells)))
            end
            local function turn(e, p)
                return function() entry, page = e, p; dlg:rebuild() end
            end
            local nav = {}
            if pages > 1 then
                if page > 1 then nav[#nav + 1] = { "‹ Subir", turn(entry, page - 1) } end
                nav[#nav + 1] = { page < pages and ("Seguir leyendo ›  " .. page .. "/" .. pages) or "Volver al inicio",
                    turn(entry, page < pages and page + 1 or 1) }
            end
            if #results > 1 then
                nav[#nav + 1] = { "Otro diccionario", turn(entry % #results + 1, 1) }
            end
            if #nav > 0 then strip(nav); add(k.vs(10)) end

            local actions = {}
            local selected = hl and hl.selected_text
            if selected and hl.hold_pos then
                actions[#actions + 1] = { "Subrayar", closing(function()
                    hl:saveHighlight(true)
                    hl:clear()
                end) }
            end
            if Device:isAndroid() then
                actions[#actions + 1] = { "Traducir", closing(function()
                    S.translate(rd.ui, word)
                    finished()
                end) }
            end
            actions[#actions + 1] = { "Cerrar", closing(finished), primary = true }
            strip(actions)
            add(k.vs(18))
            items.align = "left"
            return k.box(SW, k.measure(items) + k.thin(3), k.col(k.rule(SW, k.thin(3)), k.row(k.gap(M), k.VG(items))),
                { bg = PAPER, valign = "top" })
        end,
    }
    dlg.onPageButton = function(_, d) -- botones laterales: seguir leyendo la definición
        page = page + d
        dlg:rebuild()
    end
    UIManager:show(dlg)
end

----------------------------------------------------------------- instalación

--- `prepare()` fija medidas y tema; `enabled()` dice si usar nuestro estilo.
function S.install(ui, prepare, enabled)
    local hl = ui.highlight
    if hl and not hl._biblioteca_menu then
        hl._biblioteca_menu = true
        local orig = hl.onShowHighlightMenu
        hl.onShowHighlightMenu = function(self, index)
            if self.selected_text and enabled() then
                local ok, err = pcall(function() prepare(); menu(self, index) end)
                if ok then return end
                logger.warn("Biblioteca: menú de selección:", err)
            end
            return orig(self, index)
        end
    end
    local rd = ui.dictionary
    if rd and not rd._biblioteca_card then
        rd._biblioteca_card = true
        local orig = rd.showDict
        rd.showDict = function(self, word, results, boxes, link, close_callback)
            -- sin resultados o desde un enlace del diccionario: la ventana de KOReader
            if enabled() and results and results[1] and not results[1].no_result and not self.is_wiki and not link then
                local ok, err = pcall(function()
                    prepare()
                    self:dismissLookupInfo()
                    dictionary(self, word, results, close_callback)
                end)
                if ok then return end
                logger.warn("Biblioteca: ficha del diccionario:", err)
            end
            return orig(self, word, results, boxes, link, close_callback)
        end
    end
end

return S
