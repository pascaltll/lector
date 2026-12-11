--[[--
Actualizaciones de nuestra app, desde tu laptop.

`app/publicar.sh` deja en la bóveda  Biblioteca/actualizaciones/<canal>.json  y el
APK. Aquí se compara con la versión instalada, se descarga, se comprueba que
llegó entero y se le pide a Android que lo instale. Android solo acepta un APK
firmado con la misma clave que el instalado.
--]]
local Update = {}

--- La versión de esta app: la escribe la compilación (biblioteca_version.lua).
function Update.current()
    local ok, v = pcall(require, "biblioteca_version")
    return ok and v or nil
end

--- ¿El manifiesto trae algo más nuevo, completo y del mismo canal?
function Update.newer(current, manifest)
    if not current or type(manifest) ~= "table" then return false end
    local name = manifest.file
    return manifest.channel == current.channel
        and tonumber(manifest.code) ~= nil and tonumber(manifest.code) > current.code
        and type(manifest.sha256) == "string" and #manifest.sha256 == 64
        -- solo un nombre de archivo, nunca una ruta
        and type(name) == "string" and name:match("^[%w._-]+%.apk$") ~= nil
end

--- Carpeta privada de la app donde Android espera el APK a instalar.
local function downloadDir()
    local android = require("android")
    local package_name = android.dir:match("/([^/]+)/files")
    return android.getExternalStoragePath() .. "/Android/data/" .. package_name .. "/files"
end

local function sha256(path)
    local sha2 = require("ffi/sha2")
    local update = sha2.sha256()
    local f = assert(io.open(path, "rb"))
    while true do
        local chunk = f:read(262144)
        if not chunk then break end
        update(chunk)
    end
    f:close()
    return update()
end

--- Bloqueante (va en un proceso hijo): el manifiesto publicado y la dirección usada.
function Update.fetch(conf, channel)
    local Cloud = require("biblioteca_cloud")
    local manifest = Cloud.fetchUpdate(conf, channel)
    return { manifest = manifest, url = conf.url }
end

--- Bloqueante: descarga el APK y comprueba su huella.
function Update.download(conf, manifest, dir)
    require("util").makePath(dir)
    local path = dir .. "/" .. manifest.file
    require("biblioteca_cloud").downloadUpdate(conf, manifest.file, path)
    if sha256(path) ~= manifest.sha256:lower() then
        os.remove(path)
        error("la descarga llegó incompleta; vuelve a intentarlo", 0)
    end
    return { path = path }
end

--- Pregunta si instalar, descarga y lanza el instalador de Android.
local function offer(conf, manifest)
    local UIManager = require("ui/uimanager")
    local Dialogs = require("biblioteca_dialogs")
    local Jobs = require("biblioteca_jobs")
    UIManager:show(Dialogs.Confirm:new{
        text = "Hay una versión nueva: " .. tostring(manifest.version)
            .. (manifest.notes and manifest.notes ~= "" and ("\n\n" .. manifest.notes) or ""),
        ok_text = "Actualizar",
        ok_callback = function()
            local waiting = Dialogs.Alert:new{ text = "Descargando la actualización…" }
            UIManager:show(waiting)
            local dir = downloadDir()
            Jobs.run(function() return Update.download(conf, manifest, dir) end, function(res, err)
                UIManager:close(waiting)
                if not res then
                    UIManager:show(Dialogs.Alert:new{ text = "No se pudo actualizar: " .. tostring(err) })
                    return
                end
                local android = require("android")
                -- el archivo ya está: Android solo lo registra para instalarlo
                android.download("file://" .. res.path, manifest.file)
                android.ota.install()
            end)
        end,
    })
end

--- Buscar actualizaciones. Con `quiet`, solo avisa si hay una.
function Update.check(store, quiet)
    local UIManager = require("ui/uimanager")
    local Dialogs = require("biblioteca_dialogs")
    local function say(text)
        if not quiet then UIManager:show(Dialogs.Alert:new{ text = text }) end
    end
    local current, conf = Update.current(), store:get("cloud")
    if not current then return say("Esta copia no es nuestra app compilada.") end
    if not conf or not conf.lector_id then return say("Primero vincula tu laptop en «Nube».") end
    local Jobs = require("biblioteca_jobs")
    Jobs.run(function() return Update.fetch(conf, current.channel) end, function(res, err)
        if not res then return say("No pude consultar tu laptop.\n\n" .. tostring(err)) end
        if Update.newer(current, res.manifest) then
            conf.url = res.url
            offer(conf, res.manifest)
        else
            say("Ya tienes la última versión (" .. current.version .. ").")
        end
    end)
end

--- Una vez al día, sin molestar si no hay nada.
function Update.daily(store)
    if not Update.current() then return end
    local today = os.date("%Y-%m-%d")
    if store:get("update_checked") == today then return end
    store:set("update_checked", today)
    Update.check(store, true)
end

return Update
