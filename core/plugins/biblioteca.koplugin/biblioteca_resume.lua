--[[--
«Continuar donde lo dejaste»: al abrir un libro que otro dispositivo leyó después,
se ofrece seguir ahí. Ver biblioteca_progress.lua.
--]]
local Dialogs = require("biblioteca_dialogs")
local UIManager = require("ui/uimanager")
local Progress = require("biblioteca_progress")
local UI = require("biblioteca_ui")

local function percent(p) return string.format("%d %%", math.floor(p * 100 + 0.5)) end

--- Pregunta si seguir donde lo dejó otro dispositivo y después llama a `proceed`.
function UI:askProgress(path, offer, proceed)
    local mine = self.store:readingState(path)
    local answered = false
    local function finish(accept)
        if answered then return end
        answered = true
        -- el salto lo hace main.lua cuando el libro ya está abierto (funciona con cualquier formato)
        self.st.jump = accept and { path = path, progress = offer.progress } or nil
        Progress.answer(self.store, path, accept and offer.progress or mine)
        proceed()
    end
    UIManager:show(Dialogs.Confirm:new{
        text = string.format("En «%s» leíste este libro %s, hasta el %s.\n\nAquí vas por el %s.",
            offer.on or "otro dispositivo", Progress.ago(offer.at), percent(offer.progress), percent(mine)),
        ok_text = "Seguir en el " .. percent(offer.progress),
        cancel_text = "Quedarme en el " .. percent(mine),
        ok_callback = function() finish(true) end,
        cancel_callback = function() finish(false) end,
    })
end

return UI
