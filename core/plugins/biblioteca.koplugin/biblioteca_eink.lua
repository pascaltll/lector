--[[--
Refresco de la pantalla e-ink según la situación.

La tinta electrónica tiene tres formas de refrescar (KOReader las llama así):

    "fast"     rápido, en blanco y negro, deja restos  → respuesta al toque, barras de progreso
    "ui"       parcial, sin destello                   → cambios dentro de una pantalla
    "flashui"  con destello: limpia los restos         → cambios grandes, portadas en color

Aquí se decide cuál usar. Cada cambio sin destello deja algo de "fantasma"; se
cuentan y, al llegar al límite del nivel elegido, el siguiente cambio grande limpia.
Las portadas en color (pantalla Kaleido) dejan más restos: se limpian antes.

Niveles (Ajustes → «Pantalla en Biblioteca»):
    limpia       destello en cada cambio de pantalla
    equilibrada  (por defecto) destello cada 3 cambios de sección; dentro de una, cada 5
    rapida       casi sin destellos (cada 10 cambios)
--]]
local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local Screen = Device.screen

local Eink = {}

Eink.LEVELS = {
    { id = "limpia", name = "Más limpia", desc = "Destello en cada cambio de pantalla: sin restos, algo más lento" },
    { id = "equilibrada", name = "Equilibrada", desc = "Cambios sin parpadeo; limpia cada pocos cambios" },
    { id = "rapida", name = "Más rápida", desc = "Casi sin destellos; usa «Limpiar pantalla» si quedan restos" },
}
local EVERY = { limpia = 1, equilibrada = 5, rapida = 10 }

local level_fn = function() return "equilibrada" end
--- `fn()` devuelve el nivel elegido (lo fija main.lua con los ajustes).
function Eink.setLevel(fn) level_fn = fn end
function Eink.level() return EVERY[level_fn()] and level_fn() or "equilibrada" end

local dirty = 0 -- cambios sin destello desde la última limpieza

local function clean(force)
    dirty = dirty + 1
    if force or dirty >= EVERY[Eink.level()] then
        dirty = 0
        return "flashui"
    end
    return "ui"
end

--- Cambiar de sección (Inicio → Ajustes…). Destellar siempre se nota como un parpadeo:
-- en «equilibrada» se limpia cada tres cambios (antes si hay portadas en color).
local SCREEN_EVERY = { limpia = 1, equilibrada = 3, rapida = 8 }
function Eink.screen(images)
    dirty = dirty + (images and 1.5 or 1)
    if dirty >= SCREEN_EVERY[Eink.level()] then
        dirty = 0
        return "flashui"
    end
    return "ui"
end

--- Pasar página dentro de una lista o cuadrícula.
function Eink.page(images) return clean(images and Eink.level() == "limpia") end

--- Cambio pequeño en la misma pantalla (marcar un filtro, una casilla…).
function Eink.small() dirty = dirty + 0.25; return "ui" end

--- Cerrar un diálogo: si tapaba mucho, limpiar la zona que ocupaba.
function Eink.close(dimen)
    local big = dimen and dimen.h > Screen:getHeight() * 0.35
    if big and Eink.level() ~= "rapida" then return "flashui" end
    dirty = dirty + (big and 1 or 0.25)
    return "ui"
end

--- Limpieza manual (botón «Limpiar pantalla»).
function Eink.full()
    dirty = 0
    UIManager:setDirty(nil, "full") -- llega a la tinta gracias a biblioteca_boox.install()
end

--- Respuesta al toque: invierte la zona tocada un instante ("fast"), como los botones
-- de KOReader, para que se note que el toque llegó aunque lo que venga tarde.
-- No en zonas muy grandes (sería un destello negro) ni si KOReader lo tiene apagado.
function Eink.feedback(widget)
    local d = widget and widget.dimen
    if not d or not d.w or d.w <= 0 or G_reader_settings:isFalse("flash_ui") then return end
    if d.w * d.h > Screen:getWidth() * Screen:getHeight() * 0.3 then return end
    local r = Geom:new{ x = d.x, y = d.y, w = d.w, h = d.h }
    UIManager:widgetInvert(widget, r.x, r.y, r.w, r.h)
    UIManager:setDirty(nil, "fast", r)
    UIManager:forceRePaint()
    UIManager:yieldToEPDC()
    UIManager:widgetInvert(widget, r.x, r.y, r.w, r.h) -- deshacer (se ve con el siguiente refresco)
    UIManager:setDirty(nil, "fast", r)
end

return Eink
