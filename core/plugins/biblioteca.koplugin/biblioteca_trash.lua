--[[--
Papelera de la nube: libros borrados «de todos» que se pueden restaurar, borrados
que otro dispositivo pidió y esperan aprobación aquí, y libros quitados solo de
este dispositivo. Ver biblioteca_removed.lua.
--]]
local Dialogs = require("biblioteca_dialogs")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local Cloud = require("biblioteca_cloud")
local Jobs = require("biblioteca_jobs")
local Removed = require("biblioteca_removed")
local UI = require("biblioteca_ui")

local MAX_ROWS = 12 -- por lista; la papelera no es un explorador

local function nameOf(key) return (key:match("([^/]+)$") or key):gsub("%.%w+$", "") end

local function ago(at)
    local d = os.time() - at
    if d < 3600 then return "hace un momento" end
    if d < 86400 then return string.format("hace %d h", math.floor(d / 3600)) end
    return string.format("hace %d días", math.floor(d / 86400))
end

function UI:openTrash()
    local conf = self.store:get("cloud")
    if not conf then return end
    local msg = Dialogs.Alert:new{ text = "Leyendo la papelera…" }
    UIManager:show(msg)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Cloud.trash(conf) end, function(res, err)
            UIManager:close(msg)
            if not res then
                UIManager:show(Dialogs.Alert:new{ text = "No se pudo leer la papelera:\n" .. tostring(err) })
                return
            end
            self:showTrash(res.items)
        end)
    end)
end

function UI:showTrash(items)
    local dlg
    local buttons = {}
    local function section(title, rows)
        if #rows == 0 then return end
        buttons[#buttons + 1] = { { text = title, enabled = false } }
        for i, row in ipairs(rows) do
            if i > MAX_ROWS then
                buttons[#buttons + 1] = { { text = string.format("… y %d más", #rows - MAX_ROWS), enabled = false } }
                break
            end
            buttons[#buttons + 1] = { row }
        end
    end

    local restorable, laptop, held, here = {}, {}, {}, {}
    for _, it in ipairs(items) do
        local label = string.format("%s · %s", it.title, ago(it.at))
        if it.source == "laptop" then
            laptop[#laptop + 1] = { text = label .. " · en la papelera de Obsidian", enabled = false }
        else
            restorable[#restorable + 1] = { text = "Restaurar: " .. label, callback = function()
                UIManager:close(dlg)
                Removed.restore(self.store, it.key)
                UIManager:show(Dialogs.Toast:new{ text = "Se restaurará en la próxima sincronización" })
                self:syncCloud()
            end }
        end
    end
    for _, key in ipairs(Removed.held(self.store)) do
        held[#held + 1] = { text = "Quitar de aquí: " .. nameOf(key), callback = function()
            UIManager:close(dlg)
            Removed.confirm(self.store, key)
            self:syncCloud()
        end }
    end
    for _, key in ipairs(Removed.skipped(self.store)) do
        here[#here + 1] = { text = "Volver a bajar: " .. nameOf(key), callback = function()
            UIManager:close(dlg)
            Removed.bringBack(self.store, key)
            self:syncCloud()
        end }
    end
    section("Borrados en otro dispositivo, esperan tu aprobación aquí", held)
    section("Borrados de todos (se pueden restaurar)", restorable)
    section("Borrados en la laptop (se recuperan desde la papelera de Obsidian)", laptop)
    section("Quitados solo de este dispositivo", here)
    if #buttons == 0 then buttons[#buttons + 1] = { { text = "La papelera está vacía", enabled = false } } end
    buttons[#buttons + 1] = { { text = "Cerrar", callback = function() UIManager:close(dlg) end } }
    dlg = Dialogs.Sheet:new{
        title = "Papelera\nBorrar de todos no destruye el archivo: queda en la nube hasta que lo elimines en la laptop.",
        buttons = buttons,
    }
    UIManager:show(dlg)
end

return UI
