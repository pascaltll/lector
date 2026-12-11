--[[--
Pantallas de Biblioteca dentro del lector de KOReader.

Sustituyen a las de KOReader en lo que más se usa al leer, con el estilo de
Biblioteca: Contenidos, Notas del libro, Ir a página, Buscar y Letra.
Lo demás sigue a un toque («Más opciones»: el menú completo de KOReader).
--]]
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

local R = {}

require("biblioteca_reader_list")(R)

----------------------------------------------------------------- utilidades
local function curPage(ui) return ui:getCurrentPage() or 1 end

local function gotoPage(ui, page, xp)
    if ui.link and ui.link.addCurrentLocationToStack then pcall(ui.link.addCurrentLocationToStack, ui.link) end
    if xp and ui.rolling then
        ui:handleEvent(Event:new("GotoXPointer", xp, xp))
    else
        ui:handleEvent(Event:new("GotoPage", page))
    end
end

----------------------------------------------------------------- Contenidos
function R.toc(ui, back)
    local toc = ui.toc
    pcall(toc.fillToc, toc)
    local entries = toc.toc or {}
    local cur = curPage(ui)
    local cur_idx
    pcall(function() cur_idx = toc:getTocIndexByPage(ui.paging and cur or ui.document:getXPointer()) end)
    local items = {}
    for i, e in ipairs(entries) do
        local title = (e.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
        items[#items + 1] = {
            text = title ~= "" and title or ("Sección " .. i), depth = math.max(0, (e.depth or 1) - 1),
            right = e.page and tostring(e.page) or nil, current = i == cur_idx,
            callback = function() gotoPage(ui, e.page, e.xpointer) end,
        }
    end
    R.list({ title = "CONTENIDOS", items = items, on_back = back,
        empty = "Este documento no tiene índice. Usa «Ir a página» o «Buscar».",
        footer = #items .. " entradas" }, nil)
end

----------------------------------------------------------------- Notas de este libro
function R.notes(ui, back)
    local list = ui.annotation and ui.annotation.annotations or {}
    local cur = curPage(ui)
    local items = {}
    for _, a in ipairs(list) do
        local pageno = a.pageno
        if not pageno then
            pageno = ui.rolling and type(a.page) == "string" and ui.document:getPageFromXPointer(a.page) or a.page
        end
        local text = (a.text or ""):gsub("%s+", " ")
        local sub = {}
        if a.note and a.note ~= "" then sub[#sub + 1] = "✎ " .. a.note:gsub("%s+", " ") end
        if a.chapter and a.chapter ~= "" then sub[#sub + 1] = a.chapter end
        items[#items + 1] = {
            text = text ~= "" and ("«" .. text .. "»") or "Marcador", sub = table.concat(sub, "  ·  "),
            right = "p. " .. tostring(pageno or "?"),
            current = tonumber(pageno) == cur,
            callback = function() gotoPage(ui, tonumber(pageno), a.page ~= pageno and type(a.page) == "string" and a.page or nil) end,
        }
    end
    R.list({ title = "NOTAS Y SUBRAYADOS", items = items, on_back = back,
        empty = "Aún no hay notas en este libro.\n\nMantén pulsada una palabra y arrastra para subrayar; "
            .. "toca la esquina de arriba a la derecha para poner un marcador.",
        footer = #items .. (#items == 1 and " nota" or " notas") }, nil)
end

----------------------------------------------------------------- Ir a página
function R.gotoDialog(ui)
    local total = ui.document:getPageCount() or 1
    local dlg
    local function go()
        local n = tonumber(dlg:getInputText())
        if not n then return end
        UIManager:close(dlg)
        gotoPage(ui, math.max(1, math.min(total, math.floor(n))))
    end
    dlg = Dialogs.Entry:new{
        title = "Ir a página",
        description = "Estás en la " .. curPage(ui) .. " de " .. total .. ".",
        input_hint = "1 – " .. total, input_type = "number",
        buttons = { {
            { text = "Cancelar", callback = function() UIManager:close(dlg) end },
            { text = "Ir", is_enter_default = true, callback = go },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

require("biblioteca_reader_search")(R)
require("biblioteca_reader_text")(R)

----------------------------------------------------------------- Más opciones
function R.moreSheet(ui)
    local dlg
    local function ev(name) return function() UIManager:nextTick(function() ui:handleEvent(Event:new(name)) end) end end
    local buttons = {
        { { text = "Todos los ajustes", callback = function()
            UIManager:nextTick(function() require("biblioteca_menu").show(ui) end)
        end } },
        { { text = ui.paging and "Ajustes avanzados de página" or "Ajustes avanzados de texto", callback = function()
            UIManager:nextTick(function() require("biblioteca_options").show(ui) end)
        end } },
        { { text = "Poner o quitar marcador aquí", callback = ev("ToggleBookmark") } },
        { { text = "Información del libro", callback = ev("ShowBookInfo") } },
        { { text = "Cerrar", callback = function() end } },
    }
    dlg = Dialogs.Sheet:new{ title = "Más opciones", buttons = buttons }
    UIManager:show(dlg)
end

return R
