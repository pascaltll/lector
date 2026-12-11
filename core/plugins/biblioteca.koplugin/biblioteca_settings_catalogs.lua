--[[--
Ajustes: «Mis catálogos». Catálogos OPDS (textos.info, Calibre, Kavita, Komga…) que se
suman al buscador como una fuente más.
--]]
local Dialogs = require("biblioteca_dialogs")
local ButtonDialog, InfoMessage, ConfirmBox, Notification = Dialogs.Sheet, Dialogs.Alert, Dialogs.Confirm, Dialogs.Toast
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local Jobs = require("biblioteca_jobs")
local Http = require("biblioteca_http")
local Opds = require("biblioteca_opds")
local Sources = require("biblioteca_sources")
local UI = require("biblioteca_ui")

--- Catálogos guardados. La primera vez trae textos.info, de libros en español.
function UI:catalogs()
    return self.store:get("opds") or { { id = "textos", name = "textos.info", url = "https://www.textos.info/catalogo.atom" } }
end

function UI:saveCatalogs(list)
    self.store:set("opds", list)
    Sources.setCatalogs(list)
end

function UI:catalogsSummary()
    local names = {}
    for _, cat in ipairs(self:catalogs()) do names[#names + 1] = cat.name end
    return #names > 0 and table.concat(names, ", ") or "Ninguno: añade Calibre, Kavita, Komga…"
end

local function host(url)
    return (url or ""):match("^https?://([^/]+)") or url or ""
end

--- Con «192.168.1.5:8080» o «localhost» se usa http; con un nombre de dominio, https.
local function normalize(url)
    url = (url or ""):gsub("%s", "")
    if url == "" or url:match("^https?://") then return url end
    local plain = url:match("^[%d%.]+[:/]?") or url:match("^localhost") or url:match("^[^/]+:%d+")
    return (plain and "http://" or "https://") .. url
end

function UI:chooseCatalogs()
    local dlg
    local buttons = {}
    for _, cat in ipairs(self:catalogs()) do
        buttons[#buttons + 1] = { { text = cat.name .. "   ·   " .. host(cat.url), callback = function()
            UIManager:close(dlg)
            self:editCatalog(cat)
        end } }
    end
    buttons[#buttons + 1] = { { text = "＋  Añadir catálogo", callback = function()
        UIManager:close(dlg)
        self:editCatalog(nil)
    end } }
    buttons[#buttons + 1] = { { text = "Listo", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{
        title = "Mis catálogos\nServidores OPDS (Calibre, Kavita, Komga, textos.info…). Se buscan junto a las demás fuentes.",
        buttons = buttons,
    }
    UIManager:show(dlg)
end

--- Añade (cat == nil) o edita un catálogo.
function UI:editCatalog(cat)
    local dlg
    local buttons = { { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end } }
    if cat then
        buttons[#buttons + 1] = { text = "Borrar", callback = function()
            UIManager:close(dlg)
            local rest = {}
            for _, c in ipairs(self:catalogs()) do if c.id ~= cat.id then rest[#rest + 1] = c end end
            self:saveCatalogs(rest)
            self:refresh("ui")
            self:chooseCatalogs()
        end }
    end
    buttons[#buttons + 1] = { text = "Probar y guardar", is_enter_default = true, callback = function()
        local f = dlg:getFields()
        UIManager:close(dlg)
        local conf = {
            id = cat and cat.id or (os.time() .. ""),
            name = f[1]:gsub("^%s+", ""):gsub("%s+$", ""),
            url = normalize(f[2]),
            user = f[3]:gsub("^%s+", ""):gsub("%s+$", ""),
            pass = f[4],
        }
        if conf.url == "" then
            UIManager:show(InfoMessage:new{ text = "Falta la dirección del catálogo." })
            return self:editCatalog(cat)
        end
        self:testCatalog(conf, cat)
    end }
    dlg = Dialogs.Form:new{
        title = cat and "Editar catálogo" or "Añadir catálogo",
        fields = {
            { description = "Nombre", text = cat and cat.name or "", hint = "Mi Calibre" },
            { description = "Dirección del catálogo", text = cat and cat.url or "", hint = "http://192.168.1.5:8080/opds" },
            { description = "Usuario (si lo pide)", text = cat and cat.user or "", hint = "usuario" },
            { description = "Contraseña", text = cat and cat.pass or "", hint = "contraseña", text_type = "password" },
        },
        buttons = { buttons },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:storeCatalog(conf, old)
    local list, found = {}, false
    for _, c in ipairs(self:catalogs()) do
        if old and c.id == old.id then list[#list + 1] = conf; found = true else list[#list + 1] = c end
    end
    if not found then list[#list + 1] = conf end
    self:saveCatalogs(list)
    self:refresh("ui")
end

function UI:testCatalog(conf, old)
    local msg = InfoMessage:new{ text = "Conectando con " .. host(conf.url) .. "…" }
    UIManager:show(msg)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function()
            Http.setCredentials({ conf }) -- en este proceso aparte: solo para la prueba
            local info, problem = Opds.test(conf)
            if not info then error(problem, 0) end -- el proceso aparte solo devuelve un valor
            return info
        end, function(info, err)
            UIManager:close(msg)
            if info then
                if conf.name == "" then conf.name = info.title ~= "" and info.title or host(conf.url) end
                self:storeCatalog(conf, old)
                UIManager:show(InfoMessage:new{
                    text = "Catálogo «" .. conf.name .. "» guardado."
                        .. (info.search and "" or "\n\nOjo: no tiene búsqueda, así que no saldrá en los resultados."),
                    timeout = 4,
                })
                return
            end
            UIManager:show(ConfirmBox:new{
                text = "No se pudo conectar:\n" .. tostring(err) .. "\n\n¿Guardarlo de todos modos?",
                ok_text = "Guardar",
                cancel_text = "Corregir",
                ok_callback = function()
                    if conf.name == "" then conf.name = host(conf.url) end
                    self:storeCatalog(conf, old)
                end,
                cancel_callback = function() self:editCatalog(conf) end,
            })
        end)
    end)
end
