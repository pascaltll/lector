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
            return k.sheet(SW, M, items, h)
        end,
    }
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
    -- Diccionario y Wikipedia en nuestra tarjeta. Los enlaces dentro de una definición
    -- siguen usando la ventana de KOReader.
    for _, rd in pairs({ ui.dictionary, ui.wikipedia }) do
        if not rd._biblioteca_card then
            rd._biblioteca_card = true
            local orig = rd.showDict
            rd.showDict = function(self, word, results, boxes, link, close_callback)
                if enabled() and results and results[1] and not link then
                    local ok, err = pcall(function()
                        prepare()
                        self:dismissLookupInfo()
                        S.dictionary(self, word, results, close_callback)
                    end)
                    if ok then return end
                    logger.warn("Biblioteca: ficha del diccionario:", err)
                end
                return orig(self, word, results, boxes, link, close_callback)
            end
        end
    end
end

return S
