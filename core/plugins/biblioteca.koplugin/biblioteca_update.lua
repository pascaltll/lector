--[[--
Actualizaciones de nuestra app.

Lector (producción) mira la última versión publicada en GitHub: `app/publicar.sh`
sube allí  prod.json  y el APK. Aquí se compara con la instalada, se descarga, se
comprueba que llegó entero y se le pide a Android que lo instale. Android solo
acepta un APK firmado con la misma clave que el instalado.

Lector dev no busca nada: se instala desde la laptop por ADB.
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

--- Dirección de un archivo de la última versión publicada.
function Update.link(repo, file)
    return "https://github.com/" .. repo .. "/releases/latest/download/" .. file
end

--- Bloqueante (va en un proceso hijo): el manifiesto publicado.
function Update.fetch(repo)
    local manifest, err, code = require("biblioteca_http").getJSON(Update.link(repo, "prod.json"))
    if code == 404 then error("todavía no hay ninguna versión publicada", 0) end
    if not manifest then error(err, 0) end
    return { manifest = manifest }
end

--- Bloqueante: descarga el APK y comprueba su huella.
function Update.download(repo, manifest, dir)
    require("util").makePath(dir)
    local path = dir .. "/" .. manifest.file
    local ok, err = require("biblioteca_http").download(Update.link(repo, manifest.file), path)
    if not ok then error(err, 0) end
    if sha256(path) ~= manifest.sha256:lower() then
        os.remove(path)
        error("la descarga llegó incompleta; vuelve a intentarlo", 0)
    end
    return { path = path }
end

--- Pregunta si instalar, descarga y lanza el instalador de Android.
local function offer(repo, manifest)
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
            Jobs.run(function() return Update.download(repo, manifest, dir) end, function(res, err)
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
function Update.check(quiet)
    local UIManager = require("ui/uimanager")
    local Dialogs = require("biblioteca_dialogs")
    local function say(text)
        if not quiet then UIManager:show(Dialogs.Alert:new{ text = text }) end
    end
    local current = Update.current()
    if not current then return say("Esta copia no es nuestra app compilada.") end
    if current.channel ~= "prod" then
        return say("Lector dev (" .. current.version .. ") se actualiza desde la laptop, por Wi-Fi.")
    end
    if not current.repo then return say("Esta versión no sabe de qué repositorio actualizarse.") end
    require("biblioteca_jobs").run(function() return Update.fetch(current.repo) end, function(res, err)
        if not res then return say("No pude consultar GitHub.\n\n" .. tostring(err)) end
        if Update.newer(current, res.manifest) then
            offer(current.repo, res.manifest)
        else
            say("Ya tienes la última versión (" .. current.version .. ").")
        end
    end)
end

--- Una vez al día, sin molestar si no hay nada.
function Update.daily(store)
    local current = Update.current()
    if not current or current.channel ~= "prod" then return end
    local today = os.date("%Y-%m-%d")
    if store:get("update_checked") == today then return end
    store:set("update_checked", today)
    Update.check(true)
end

return Update
