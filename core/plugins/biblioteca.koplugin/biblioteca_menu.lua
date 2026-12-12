--[[--
El menú completo del lector, con el estilo de Biblioteca.

No se rehace cada opción: se lee la misma tabla con la que KOReader dibuja su menú de
pestañas (`ui.menu.tab_item_table`) y cada fila se comporta como en su TouchMenu. La
ventana ofrece los métodos que esas opciones esperan (updateItems, closeMenu…).
--]]
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

local Menu = {}

-- Nombre de cada pestaña según su icono.
local TABS = {
    ["appbar.navigation"] = "Navegación", ["appbar.typeset"] = "Documento",
    ["appbar.settings"] = "Ajustes", ["appbar.tools"] = "Herramientas",
    ["appbar.search"] = "Buscar", ["appbar.filebrowser"] = "Salir del libro", ["appbar.menu"] = "General",
}

--- Las pestañas como primer nivel del menú.
function Menu.root(tabs)
    local out = {}
    for _, tab in ipairs(tabs) do
        local name = TABS[tab.icon] or "Más"
        if #tab > 0 then out[#out + 1] = { text = name, sub_item_table = tab }
        elseif tab.callback then out[#out + 1] = { text = name, callback = tab.callback } end
    end
    return out
end

-- Mayúsculas con acentos (string.upper de Lua no toca á, é, ñ…).
local ACCENTS = { ["á"] = "Á", ["é"] = "É", ["í"] = "Í", ["ó"] = "Ó", ["ú"] = "Ú", ["ñ"] = "Ñ", ["ü"] = "Ü" }
function Menu.upper(text)
    return (text:upper():gsub("[\195][\128-\191]", function(ch) return ACCENTS[ch] or ch end))
end

function Menu.text(item)
    local text = item.text_func and item.text_func() or item.text or ""
    return (text:gsub("%s*\n%s*", " "))
end

function Menu.enabled(item)
    if item.enabled_func then return item.enabled_func() and true or false end
    return item.enabled ~= false
end

--- Lo que va a la derecha: «hay más dentro» (›) y, si es casilla u opción única, su estado.
-- Devuelve el texto de la derecha y el control ({ on, radio }) o nil.
function Menu.mark(item)
    local more = (item.sub_item_table or item.sub_item_table_func) and "›" or nil
    if not item.checked_func and item.checked == nil then return more end
    local on = item.checked
    if item.checked_func then on = item.checked_func() end
    return more, { on = on and true or false, radio = item.radio and true or false }
end

--- Tocar una opción (`m` es la ventana).
function Menu.select(m, item)
    if item.tap_input or item.tap_input_func then
        if not item.keep_menu_open then m:closeMenu() end
        return m:onInput(item.tap_input or item.tap_input_func())
    end
    local inside = item.sub_item_table_func and item.sub_item_table_func() or item.sub_item_table
    if inside then
        if #inside > 0 then
            table.insert(m.item_table_stack, { items = m.item_table, title = m.title_text, page = m.current_page() })
            m.item_table, m.title_text = inside, Menu.text(item)
            m:updateItems(1)
        end
        return
    end
    local callback = item.callback_func and item.callback_func() or item.callback
    if not callback then return end
    callback(m)
    if item.checked ~= nil or item.checked_func then
        if not (item.check_callback_updates_menu or item.check_callback_closes_menu) then m:updateItems() end
    elseif item.keep_menu_open then
        m:updateItems()
    else
        m:closeMenu()
    end
end

--- Mantener pulsada una opción: su acción secundaria o su explicación.
function Menu.hold(m, item)
    if item.hold_input or item.hold_input_func then
        if item.hold_keep_menu_open == false then m:closeMenu() end
        return m:onInput(item.hold_input or item.hold_input_func())
    end
    local hold = item.hold_callback_func and item.hold_callback_func() or item.hold_callback
    if hold then
        if item.hold_keep_menu_open == false then m:closeMenu() end
        return hold(m, item)
    end
    local help = item.help_text_func and item.help_text_func(m) or item.help_text
    UIManager:show(Dialogs.Alert:new{ text = help or Menu.text(item) })
end

function Menu.show(ui)
    local reader_menu = ui.menu
    if not reader_menu.tab_item_table then reader_menu:setUpdateItemTable() end
    local top = Menu.root(reader_menu.tab_item_table)
    local m
    m = require("biblioteca_reader").list({
        keep_open = true,
        title = function() return Menu.upper((m and m.title_text) or "Todos los ajustes") end,
        items = function()
            local rows = {}
            for _, item in ipairs(m and m.item_table or top) do
                rows[#rows + 1] = {
                    text = Menu.text(item), disabled = not Menu.enabled(item),
                    callback = function() Menu.select(m, item) end,
                    hold = function() Menu.hold(m, item) end,
                }
                rows[#rows].right, rows[#rows].control = Menu.mark(item)
            end
            -- Opciones excluyentes que KOReader no marca como `radio` (2, 5, 10 minutos…): tres o más casillas
            -- seguidas cuyo texto lleva un número se dibujan como círculos. Las demás son interruptores sueltos.
            local i = 1
            while i <= #rows do
                if rows[i].control and rows[i].text:find("%d") then
                    local j = i
                    while rows[j + 1] and rows[j + 1].control and rows[j + 1].text:find("%d") do j = j + 1 end
                    if j - i + 1 >= 3 then for n = i, j do rows[n].control.radio = true end end
                    i = j + 1
                else
                    i = i + 1
                end
            end
            return rows
        end,
        on_back = function() m:backToUpperMenu() end,
    }, 1)
    m.item_table, m.item_table_stack, m.title_text, m.page = top, {}, nil, 1

    -- lo que las opciones de KOReader llaman en su menú
    function m:updateItems(page)
        self.page = page or self.current_page()
        self.goto_page(self.page)
    end
    function m:backToUpperMenu(no_close)
        local up = table.remove(self.item_table_stack)
        if up then
            self.item_table, self.title_text = up.items, up.title
            if self.item_table.needs_refresh and self.item_table.refresh_func then
                self.item_table = self.item_table.refresh_func()
            end
            self:updateItems(up.page)
        elseif not no_close then
            self:closeMenu()
        end
    end
    function m:closeMenu()
        if self._gone then return end
        self._gone = true
        UIManager:close(self)
        if reader_menu.menu_container == self then reader_menu.menu_container = nil end
        reader_menu:onSaveSettings()
    end
    m.onClose = function(self) self:closeMenu(); return true end
    -- el botón «atrás» sube un nivel
    local Device = require("device")
    if Device:hasKeys() then
        m.key_events.Close = nil
        m.key_events.MenuBack = { { Device.input.group.Back } }
        m.onMenuBack = function(self) self:backToUpperMenu(); return true end
    end
    local closed = m.onCloseWidget
    m.onCloseWidget = function(self) self._gone = true; return closed(self) end
    reader_menu.menu_container = m -- así «cerrar el menú» desde KOReader cierra este
    return m
end

return Menu
