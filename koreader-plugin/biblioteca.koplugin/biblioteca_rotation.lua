--[[--
Giro de la pantalla: lo decide la Boox (ajuste del sistema, manual o automático).
KOReader por su cuenta fija la orientación de cada documento; aquí se le devuelve
el control a Android.
--]]
local Device = require("device")

local Rotation = {}

function Rotation.follow()
    if Device:isAndroid() then
        pcall(function() require("android").orientation.set(-1) end) -- sin preferencia
    end
end

return Rotation
