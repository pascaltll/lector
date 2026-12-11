--[[--
Los dos botones laterales de la Boox (para Android son los de volumen).

    toque corto            pasar página (se pueden invertir en Ajustes)
    mantener pulsado       lo decide la Boox (su ajuste de botones)

Si se activa en Ajustes, mantener el de abajo abre el panel de lectura y el de
arriba limpia los fantasmas de la pantalla. Por defecto no, para no pisar lo que
la Boox tenga asignado.

En las listas y fichas propias (con `onPageButton`) pasan de página. En el resto
de pantallas hacen lo de siempre.
--]]
local Device = require("device")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")

local Buttons = {}

local HOLD = 0.55 -- segundos
local DOWN = { LPgFwd = true, RPgFwd = true }
local UP = { LPgBack = true, RPgBack = true }

--- Qué hacer con una tecla. `press(key, down, actions)`: down = true si es el botón de abajo.
-- Devuelve el objeto que sigue la pulsación hasta que se suelta.
function Buttons.tracker(schedule, unschedule)
    local pending = {}
    local T = {}
    --- value: 1 al pulsar, 0 al soltar, otro mientras se mantiene.
    function T.key(key, value, short, long)
        local p = pending[key]
        if value == 1 then
            if p then return true end -- Android repite la pulsación mientras se mantiene
            p = {}
            p.timer = function()
                p.held = true
                long()
            end
            pending[key] = p
            schedule(HOLD, p.timer)
            return true
        end
        if not p then return false end -- se pulsó en otra pantalla
        if value == 0 then
            pending[key] = nil
            unschedule(p.timer)
            if not p.held then short() end
        end
        return true
    end
    function T.holding(key) return pending[key] ~= nil end
    return T
end

--- `opts` = { reader() → ReaderUI abierto o nil, menu(), clean(), inverted(), holds() }
function Buttons.install(opts)
    Buttons.opts = opts
    if Buttons.installed then return end
    local input = Device.input
    if not input or not input.handleKeyBoardEv then return end
    Buttons.installed = true
    local tracker = Buttons.tracker(
        function(s, f) UIManager:scheduleIn(s, f) end,
        function(f) UIManager:unschedule(f) end)
    local orig = input.handleKeyBoardEv
    input.handleKeyBoardEv = function(self, ev)
        local out = orig(self, ev)
        local o = Buttons.opts
        local key = type(out) == "table" and out.args and out.args[1]
        local name = type(key) == "table" and key.key
        if not name or not (DOWN[name] or UP[name]) then return out end
        local top = UIManager:getTopmostVisibleWidget()
        local reader = o.reader()
        local reading = reader and top == reader
        local list = top and top.onPageButton
        local holds = reading and o.holds()
        -- sin nada que cambiar, KOReader sigue como siempre
        if not (list or holds or tracker.holding(name) or (reading and o.inverted())) then return out end
        local direction = DOWN[name] and 1 or -1
        if o.inverted() then direction = -direction end
        local function turn()
            if list then
                top:onPageButton(direction)
            elseif reader then
                reader:handleEvent(Event:new("GotoViewRel", direction))
            end
        end
        if not (holds or tracker.holding(name)) then
            if ev.value == 1 then turn() end -- al pulsar, sin esperar a soltar
            return nil
        end
        local taken = tracker.key(name, ev.value, turn, function()
            if not reading then return end
            if DOWN[name] then o.menu() else o.clean() end
        end)
        if taken then return nil end
        return out
    end
end

return Buttons
