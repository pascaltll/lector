--[[--
Ajustes de la nube: vincular la laptop o un WebDAV, y sincronizar.
--]]
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog = Dialogs.Sheet -- con nuestro estilo
local Device = require("device")
local InfoMessage = Dialogs.Alert
local InputDialog = Dialogs.Entry
local NetworkMgr = require("ui/network/manager")
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local util = require("util")
local Cloud = require("biblioteca_cloud")
local Lector = require("biblioteca_lector")
local Auto = require("biblioteca_autosync")
local Jobs = require("biblioteca_jobs")
local UI = require("biblioteca_ui")

----------------------------------------------------------------- nube
function UI:chooseCloud()
    local dlg
    local buttons = {
        { { text = "Mi laptop (Obsidian)", callback = function() UIManager:close(dlg); self:findLaptop() end } },
    }
    for _, p in ipairs(Cloud.PRESETS) do
        buttons[#buttons + 1] = { { text = p[1], callback = function() UIManager:close(dlg); self:askCloud(p) end } }
    end
    if self.store:get("cloud") then
        buttons[#buttons + 1] = { { text = "Papelera…", callback = function() UIManager:close(dlg); self:openTrash() end } }
        buttons[#buttons + 1] = { { text = "Desconectar la nube", callback = function()
            UIManager:close(dlg)
            self.store:set("cloud", nil)
            self.store:set("cloud_last_by", nil)
            self:refresh("ui")
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{
        title = "Nube (WebDAV)\nLectura se guarda en «Biblioteca/libros», Estudio en «Biblioteca/estudio/<materia>» y el catálogo en «Biblioteca/biblioteca.json».",
        buttons = buttons,
    }
    UIManager:show(dlg)
end

function UI:findLaptop()
    local msg = InfoMessage:new{ text = "Buscando tu laptop en esta red…" }
    UIManager:show(msg)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Lector.search() end, function(found, err)
            UIManager:close(msg)
            if not found or #found == 0 then
                UIManager:show(InfoMessage:new{ text = "No encontré tu laptop.\n\nAbre Obsidian, activa la sincronización y comprueba que ambos estén en la misma Wi-Fi."
                    .. (err and ("\n" .. tostring(err)) or "") })
                return
            end
            self:askCode(found[1])
        end)
    end)
end

function UI:askCode(laptop)
    local dlg
    dlg = InputDialog:new{
        title = "Código de «" .. laptop.name .. "»",
        input = "",
        input_hint = "6 cifras",
        input_type = "number",
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Vincular", is_enter_default = true, callback = function()
                local code = tostring(dlg:getInputText()):gsub("%D", "")
                if #code ~= 6 then
                    UIManager:show(Notification:new{ text = "El código tiene 6 cifras" })
                    return
                end
                UIManager:close(dlg)
                Jobs.run(function() return Lector.pair(laptop.url, code) end, function(conf, err)
                    if not conf then
                        UIManager:show(InfoMessage:new{ text = "No se pudo vincular:\n" .. tostring(err) })
                        return
                    end
                    self:testCloud(conf)
                end)
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:askCloud(preset)
    local cur = self.store:get("cloud") or {}
    local dlg
    dlg = Dialogs.Form:new{
        title = preset[1],
        fields = {
            { description = "Dirección WebDAV", text = (cur.url and cur.url ~= "") and cur.url or preset[2], hint = "https://…" },
            { description = "Usuario", text = cur.user or "", hint = "usuario" },
            { description = "Contraseña", text = cur.password or "", hint = "contraseña de aplicación", text_type = "password" },
        },
        description = preset[3],
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Probar y guardar", is_enter_default = true, callback = function()
                local f = dlg:getFields()
                local conf = { url = f[1]:gsub("%s", ""):gsub("/+$", ""), user = f[2]:gsub("^%s+", ""):gsub("%s+$", ""), password = f[3] }
                UIManager:close(dlg)
                self:testCloud(conf)
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:testCloud(conf)
    local msg = InfoMessage:new{ text = "Conectando con " .. conf.url .. "…" }
    UIManager:show(msg)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Cloud.test(conf) end, function(res, err)
            UIManager:close(msg)
            if not res then
                UIManager:show(InfoMessage:new{ text = "No se pudo conectar:\n" .. tostring(err) })
                return
            end
            self.store:set("cloud", conf)
            UIManager:show(InfoMessage:new{ text = "Nube conectada.\n\nHay " .. res.books
                .. " libros en «Biblioteca/libros». Sincroniza desde «Mis libros».", timeout = 4 })
            local w = self:live()
            if w then w:refresh("ui") end
        end)
    end)
end

function UI:syncCloud()
    local conf = self.store:get("cloud")
    if not conf then return end
    local dir = self.store:downloadDir()
    util.makePath(dir)
    local section = self.store:isStudy() and "estudio" or "libros"
    local books = Auto.books(self.store, section)
    local queue = section == "estudio" and require("biblioteca_queue").snapshot(self.store) or nil
    self.st.syncing = true
    self:refresh("ui")
    local device = Device.model or "Boox"
    local rm = require("biblioteca_removed").snapshot(self.store)
    local prog = require("biblioteca_progress").snapshot(self.store)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Cloud.sync(conf, dir, books, device, section, queue, rm, prog) end, function(res, err)
            self.st.syncing = false
            local w = self:live()
            if not res then
                UIManager:show(InfoMessage:new{ text = "No se pudo sincronizar:\n" .. tostring(err) })
            else
                Auto.save(self.store, section, res)
                local text = string.format("Nube: %d subidos, %d bajados", #res.up, #res.down)
                if (res.updated or 0) > 0 then
                    text = text .. string.format(" · %d PDF actualizados", res.updated)
                end
                local pos = res.positions
                if pos and pos.received + pos.sent > 0 then
                    text = text .. string.format(" · páginas: %d recibidas, %d enviadas", pos.received, pos.sent)
                end
                if (res.marks or 0) > 0 then
                    text = text .. string.format(" · %d cambios de subrayados", res.marks)
                end
                if (res.annotations or 0) > 0 then
                    text = text .. string.format(" · %d subrayados enviados", res.annotations)
                end
                UIManager:show(Notification:new{ text = text })
                if w then w._lib = nil end
            end
            if w then w:refresh("ui") end
        end)
    end)
end
