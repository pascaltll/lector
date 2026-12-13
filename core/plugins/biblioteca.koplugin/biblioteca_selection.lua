--[[--
Lo que aparece al seleccionar texto en el lector, con el estilo de Biblioteca:
el menú de opciones y la ficha del diccionario.

Sustituyen a los de KOReader; si algo falla, sale el original.
--]]
local UIManager = require("ui/uimanager")
local Blitbuffer = require("ffi/blitbuffer")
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

-- Estilos de subrayado: id de KOReader, muestra, y la muestra tachada (con la marca de tachar encima de cada letra).
local STYLES = {
    { "lighten", "Abc" }, { "underscore", "Abc" }, { "wavy", "Abc" }, { "strikeout", "Abc", "A̶b̶c̶" },
}

-- Los botones principales: id de KOReader → texto nuestro, en el orden en que salen.
local MAIN = {
    { { "02_highlight", "Subrayar", primary = true }, { "07_translate", "Traducir" }, { "06_dictionary", "Diccionario" } },
    { { "04_add_note", "Subrayar y anotar" }, { "03_copy", "Copiar" }, { "12_search", "Buscar" } },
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
    dlg = Dialogs.Sheet:new{ title = "Más opciones", buttons = rows, quiet_close = true, tap_close_callback = function() clearSelection(hl) end }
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
    -- El sitio del menú (abajo o arriba) se decide al final, midiendo, para no tapar lo seleccionado.
    local position = "bottom"
    local boxes = hl.selected_text and hl.selected_text.sboxes

    local dlg
    -- `keep_open`: el menú sigue hasta que la acción abre su propia ventana (el diccionario), que lo cierra al
    -- terminar su consulta; así no se ve el menú desaparecer, un hueco, y luego la tarjeta.
    local function run(callback, keep_open)
        return function()
            if Dialogs.settling() or dlg._busy then return end
            if keep_open then
                dlg._busy = true
                UIManager:scheduleIn(4, function() -- por si la consulta no abre nada
                    if not dlg._gone then dlg._gone = true; UIManager:close(dlg) end
                end)
            else
                dlg._gone = true
                UIManager:close(dlg)
            end
            callback()
        end
    end
    dlg = Dialogs.Custom:new{
        position = position, quiet_close = true,
        tap_close_callback = function() clearSelection(hl) end,
        builder = function(k, SW, _, me)
            local position = me.position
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
                -- Estilo (como NeoReader): resaltado, subrayado, ondulado, tachado. El elegido se recuerda.
                local current = hl.view.highlight.saved_drawer or "lighten"
                local sw = math.floor((CW - 3 * g) / 4)
                local styles = {}
                for i, st in ipairs(STYLES) do
                    local on = st[1] == current
                    local word = k.txt(st[2], "sansb", 17, { color = k.BLACK })
                    local sample
                    if st[1] == "lighten" then
                        sample = k.box(word:getSize().w + k.px(10), word:getSize().h, word, { bg = Blitbuffer.COLOR_GRAY_E, align = "center" })
                    elseif st[1] == "underscore" then
                        sample = k.VG{ word, k.rule(word:getSize().w, k.thin(2)), align = "center" }
                    elseif st[1] == "wavy" then
                        sample = k.VG{ word, k.txt("~~~~", "sansb", 12, { color = k.BLACK }), align = "center" }
                    else
                        sample = k.txt(st[3], "sansb", 17, { color = k.BLACK })
                    end
                    if i > 1 then styles[#styles + 1] = k.gap(g) end
                    styles[#styles + 1] = k.tap(k.box(sw, k.px(52), sample, {
                        bg = PAPER, border = k.thin(on and 3 or 1), border_color = k.BLACK, align = "center", valign = "center",
                    }), function()
                        if Dialogs.settling() then return end
                        hl.view.highlight.saved_drawer = st[1]
                        dlg:rebuild()
                    end)
                end
                items[#items + 1] = k.row(unpack(styles))
                items[#items + 1] = k.vs(10)
                -- Colores: solo el círculo, sin nombre.
                local cells = {}
                local d = k.px(54)
                local slot = math.floor(CW / #COLORS)
                for i, c in ipairs(COLORS) do
                    local dot = k.box(d, d, nil, {
                        bg = Blitbuffer.ColorRGB32(c[3], c[4], c[5], 0xFF), border = k.thin(2), border_color = k.BLACK,
                        radius = math.floor(d / 2),
                    })
                    cells[#cells + 1] = k.tap(k.box(slot, d + k.px(8), dot, { bg = PAPER, align = "center", valign = "center" }),
                        run(function()
                            hl.selected_text.color = c[1]
                            hl.selected_text.drawer = current
                            hl:saveHighlight(true)
                            hl:clear()
                        end))
                end
                items[#items + 1] = k.row(unpack(cells))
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
                    }), on and run(b.callback, m[1] == "06_dictionary") or function() end)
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
            return k.sheet(SW, M, items, h)
        end,
    }
    -- Abajo si no tapa lo seleccionado; si lo tapa, arriba; si tampoco, donde tape menos.
    if boxes and boxes[1] then
        local top, bottom = math.huge, 0
        for _, b in ipairs(boxes) do
            top, bottom = math.min(top, b.y), math.max(bottom, b.y + b.h)
        end
        local gap = Dialogs.kit.px(12) -- un respiro entre la palabra y el menú
        local function covered(d) return math.max(0, math.min(d.y + d.h, bottom + gap) - math.max(d.y, top - gap)) end
        local below = covered(dlg.dimen)
        if below > 0 then
            dlg.position = "top"
            dlg:place()
            if covered(dlg.dimen) >= below then dlg.position = "bottom"; dlg:place() end
        end
    end
    hl.highlight_dialog = dlg
    UIManager:show(dlg)
end

require("biblioteca_selection_dictionary")(S)

----------------------------------------------------------------- instalación

--- `prepare()` fija medidas y tema; `enabled()` dice si usar nuestro estilo.
function S.install(ui, prepare, enabled)
    local hl = ui.highlight
    if hl and not hl._biblioteca_menu then
        hl._biblioteca_menu = true
        -- El núcleo (readerhighlight.lua) consulta `skin.menu`; false = menú de KOReader.
        hl.skin = hl.skin or {}
        hl.skin.menu = function(self, index)
            if not (self.selected_text and enabled()) then return false end
            local ok, err = pcall(function() prepare(); menu(self, index) end)
            if ok then return true end
            logger.warn("Biblioteca: menú de selección:", err)
            return false
        end
    end
    -- Diccionario y Wikipedia en nuestra tarjeta. Los enlaces dentro de una definición
    -- siguen usando la ventana de KOReader.
    for _, rd in pairs({ ui.dictionary, ui.wikipedia }) do
        if not rd._biblioteca_card then
            rd._biblioteca_card = true
            rd.skin = rd.skin or {}
            rd.skin.card = function(self, word, results, boxes, link, close_callback)
                if not (enabled() and results and results[1] and not link) then return false end
                local ok, err = pcall(function()
                    prepare()
                    self:dismissLookupInfo()
                    S.dictionary(self, word, results, close_callback)
                end)
                if ok then return true end
                logger.warn("Biblioteca: ficha del diccionario:", err)
                return false
            end
        end
    end
end

return S
