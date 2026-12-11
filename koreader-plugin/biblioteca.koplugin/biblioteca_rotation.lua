--[[--
Giro de la pantalla. Por defecto queda fija en vertical: se le pide a Android esa
orientación, así no gira aunque el giro automático del sistema esté encendido.
--]]
local Device = require("device")

local Rotation = {}

Rotation.CHOICES = {
    { id = "vertical", name = "Fija en vertical", mode = 0 },
    { id = "horizontal", name = "Fija en horizontal", mode = 1 },
    { id = "auto", name = "Automática (gira con la Boox)" },
}

function Rotation.current(store)
    local id = store:get("rotation", "vertical")
    for _, c in ipairs(Rotation.CHOICES) do
        if c.id == id then return c end
    end
    return Rotation.CHOICES[1]
end

function Rotation.apply(store)
    local mode = Rotation.current(store).mode
    if mode then Device.screen:setRotationMode(mode) end
end

--- Cambia la elección; en "auto" se devuelve el control a Android.
function Rotation.choose(store, id)
    store:set("rotation", id)
    if id == "auto" and Device:isAndroid() then
        pcall(function() require("android").orientation.set(-1) end) -- sin preferencia
    else
        Rotation.apply(store)
    end
end

return Rotation
