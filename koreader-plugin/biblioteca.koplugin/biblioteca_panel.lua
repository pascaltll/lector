--[[--
Panel de lectura de Biblioteca, al estilo del lector de Boox.

Sustituye al menú inferior de KOReader (tocar abajo en la página): muestra el libro,
el capítulo y el progreso, y accesos grandes a lo más usado. Los ajustes completos
de KOReader siguen a un toque ("Texto y página").
--]]
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")
local Reading = require("biblioteca_reading")

local Panel = {}

local function pageInfo(ui)
    local doc = ui.document
    local cur = ui:getCurrentPage() or 1
    local total = doc:getPageCount() or 1
    local chapter
    pcall(function() chapter = ui.toc:getTocTitleByPage(ui.paging and cur or doc:getXPointer()) end)
    if chapter == "" then chapter = nil end
    return cur, total, chapter
end

--- Muestra el panel. `actions` = funciones del plugin (biblioteca, modo…).
function Panel.show(ui, actions)
    if Panel.current then return true end -- ya abierto (arrastrar manda muchos eventos)
    local props = ui.doc_props or {}
    local title = (props.display_title or props.title or ""):gsub("^%s+", "")
    if title == "" then title = ui.document.file:match("([^/]+)%.%w+$") or "" end
    local author = props.authors and props.authors:gsub("\n", ", ") or ""
    local cur, total, chapter = pageInfo(ui)
    local paged = ui.paging ~= nil
    local view = paged and Reading.current(ui.document.file)
    local mode = view and (Reading.byId[view] or (view == "diapositivas" and Reading.SLIDES))

    local dlg
    local function run(fn) return function() UIManager:close(dlg); UIManager:nextTick(fn) end end
    local Screens = require("biblioteca_reader")
    local function reopen() Panel.show(ui, actions) end -- «‹ Volver» de las listas
    local tiles = {
        { "≡", "Contenidos", run(function() Screens.toc(ui, reopen) end) },
        { "#", "Ir a página", run(function() Screens.gotoDialog(ui) end) },
        { "✎", "Notas", run(function() Screens.notes(ui, reopen) end) },
        { "⌕", "Buscar", run(function() Screens.searchDialog(ui) end) },
        paged and { "▣", "Modo de lectura", run(function() actions.chooseMode() end) }
            or { "Aa", "Letra", run(function() Screens.textSheet(ui) end) },
        { "◐", "Limpiar pantalla", run(function() actions.cleanScreen() end) },
        { "⋯", "Más opciones", run(function() Screens.moreSheet(ui) end) },
        { "←", "Biblioteca", run(function() actions.library() end) },
    }

    dlg = Dialogs.Custom:new{ builder = function(k, SW, SH)
        local PAPER, ACCENT = k.theme()
        local M = k.px(28)
        local CW = SW - 2 * M
        local items = { k.vs(20) }
        local function add(...) for _, w in ipairs({ ... }) do if w then items[#items + 1] = w end end end
        add(k.para(title, "serif", 21, CW, k.px(58), { bold = true, bg = PAPER }))
        if author ~= "" then add(k.vs(2), k.txt(author, "sans", 13, { color = k.MUTED, max_width = CW })) end
        add(k.vs(14))
        local pct = total > 0 and cur / total or 0
        local where = (paged and "Página " or "Pág. ") .. cur .. " de " .. total
            .. "  ·  " .. math.floor(pct * 100 + 0.5) .. " %"
        local left = k.txt(chapter or "", "sansb", 12, { color = ACCENT, max_width = CW - k.px(170) })
        local right = k.txt(where, "sans", 12, { color = k.MUTED })
        add(k.row(left, k.gap(CW - left:getSize().w - right:getSize().w), right), k.vs(6),
            k.bar(CW, k.px(6), pct))
        local extra = {}
        if mode then extra[#extra + 1] = "Modo: " .. mode.name end
        local ri = actions.refreshInfo and actions.refreshInfo()
        if ri then extra[#extra + 1] = ri end
        if #extra > 0 then add(k.vs(6), k.txt(table.concat(extra, "  ·  "), "sans", 12, { color = k.MUTED, max_width = CW })) end
        add(k.vs(18))
        -- cuadrícula de accesos (4 por fila)
        local list = {}
        for _, t in ipairs(tiles) do if t then list[#list + 1] = t end end
        local per, g = 4, k.px(10)
        local tw = math.floor((CW - (per - 1) * g) / per)
        local th = k.px(86)
        for i = 1, #list, per do
            local cells = {}
            for j = i, math.min(#list, i + per - 1) do
                local t = list[j]
                if j > i then cells[#cells + 1] = k.gap(g) end
                local inner = k.col(
                    k.box(tw - 2 * k.thin(1.5), k.px(40), k.txt(t[1], "sansb", 24, { color = ACCENT }), { align = "center", bg = PAPER }),
                    k.box(tw - 2 * k.thin(1.5), k.px(26), k.txt(t[2], "sans", 12, { max_width = tw - k.px(8) }), { align = "center", bg = PAPER }))
                cells[#cells + 1] = k.tap(k.box(tw, th, inner, { border = k.thin(1.5), align = "center", bg = PAPER }), t[3])
            end
            add(k.row(unpack(cells)))
            add(k.vs(g))
        end
        add(k.vs(14))
        items.align = "left"
        return k.box(SW, k.measure(items) + k.thin(3), k.col(k.rule(SW, k.thin(3)), k.row(k.gap(M), k.VG(items))),
            { bg = PAPER, valign = "top" })
    end }
    local base_close = dlg.onCloseWidget
    dlg.onCloseWidget = function(w)
        if Panel.current == w then Panel.current = nil end
        return base_close(w)
    end
    Panel.current = dlg
    UIManager:show(dlg)
    return true
end

return Panel
