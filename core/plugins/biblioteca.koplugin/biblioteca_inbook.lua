--[[--
Mientras se lee: abrir nuestro panel, cambiar el modo y cada cuánto limpiar la pantalla.
Añade sus métodos al plugin (main.lua).
--]]
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")
local Reading = require("biblioteca_reading")
local UI = require("biblioteca_ui")
local Eink = require("biblioteca_eink")
local _ = require("gettext")

local store = require("biblioteca_store") -- el mismo que inicia main.lua

return function(Biblioteca, state)

----------------------------------------------------------------- panel de lectura
-- Tocar abajo en la página abre nuestro panel en vez del menú inferior de KOReader.
function Biblioteca:registerPanel()
    local G = G_defaults and G_defaults:readSetting("DTAP_ZONE_CONFIG") or { x = 0, y = 7 / 8, w = 1, h = 1 / 8 }
    local T = G_defaults and G_defaults:readSetting("DTAP_ZONE_MENU") or { x = 0, y = 0, w = 1, h = 1 / 8 }
    local handler = function() return self:showPanel() end
    self.ui:registerTouchZones({
        { -- abajo: en vez del menú de ajustes de página
            id = "biblioteca_panel_tap", ges = "tap",
            screen_zone = { ratio_x = G.x, ratio_y = G.y, ratio_w = G.w, ratio_h = G.h },
            overrides = { "readerconfigmenu_tap", "readerconfigmenu_ext_tap", "tap_forward", "tap_backward" },
            handler = handler,
        },
        { -- arriba: en vez del menú de KOReader (sin la esquina derecha, que pone marcadores)
            id = "biblioteca_panel_top_tap", ges = "tap",
            screen_zone = { ratio_x = T.x, ratio_y = T.y, ratio_w = T.w * 7 / 8, ratio_h = T.h },
            overrides = { "readermenu_tap", "readermenu_ext_tap", "tap_forward", "tap_backward" },
            handler = handler,
        },
        { -- centro de la página, como en el lector de Boox
            id = "biblioteca_panel_center_tap", ges = "tap",
            screen_zone = { ratio_x = 1 / 3, ratio_y = 1 / 3, ratio_w = 1 / 3, ratio_h = 1 / 3 },
            overrides = { "tap_forward", "tap_backward" },
            handler = handler,
        },
    })
    -- Tocar donde KOReader abriría sus menús (zonas «extendidas», más altas en el centro) abre
    -- nuestro panel. Deslizar desde arriba o abajo no hace nada: esos bordes son de la Boox.
    -- Sus menús siguen disponibles con los eventos ShowMenu / ShowConfigMenu (Más opciones).
    local cfg, menu = self.ui.config, self.ui.menu
    if cfg then
        cfg.onTapShowConfigMenu = function() return self:showPanel() end
        cfg.onSwipeShowConfigMenu = function() end
    end
    if menu then
        menu.onTapShowMenu = function() return self:showPanel() end
        menu.onSwipeShowMenu = function() end
    end
    -- Tocar un enlace o un subrayado sigue teniendo prioridad sobre el panel.
    local dg = self.ui.touch_zone_dg
    if dg and self.ui._ordered_touch_zones then
        for _, ours in ipairs({ "biblioteca_panel_tap", "biblioteca_panel_top_tap", "biblioteca_panel_center_tap" }) do
            for _, first in ipairs({ "tap_link", "readerhighlight_tap" }) do
                if dg:checkNode(first) then dg:addNodeDep(ours, first) end
            end
        end
        local ordered = {}
        for _, id in ipairs(dg:serialize()) do ordered[#ordered + 1] = self.ui._zones[id] end
        self.ui._ordered_touch_zones = ordered
    end
end

function Biblioteca:showPanel()
    if not self.ui.document then return end
    UI.prepare(self:spaceOf(self.ui.document.file))
    return require("biblioteca_panel").show(self.ui, {
        library = function()
            self.ui:onHome()
        end,
        chooseMode = function() self:chooseModeHere() end,
        cleanScreen = function() Eink.full() end,
        refreshInfo = function()
            for _, r in ipairs(Biblioteca.REFRESH) do
                if r.id == state.refresh_kind then
                    return "Pantalla: " .. r.name:lower() .. " · se limpia cada "
                        .. (r.every == 1 and "página" or (r.every .. " páginas"))
                end
            end
        end,
    })
end

--- Cambiar el modo de lectura del documento abierto (se cierra y se reabre en la misma página).
function Biblioteca:chooseModeHere()
    local Dialogs = require("biblioteca_dialogs")
    local path = self.ui.document.file
    local scanned = Reading.isScanned(path, store:records()[path])
    local cur = Reading.current(path) or "original"
    local list = {}
    if scanned then for _, p in ipairs(Reading.SCAN_PRESETS) do list[#list + 1] = p end end
    for _, p in ipairs(Reading.PRESETS) do list[#list + 1] = p end
    local dlg
    local buttons, lines = {}, {}
    for _, p in ipairs(list) do
        lines[#lines + 1] = "• " .. p.name .. ": " .. p.short
        buttons[#buttons + 1] = { { text = p.name .. (p.id == cur and "  ✓" or ""), callback = function()
            UIManager:close(dlg)
            self.ui:reloadDocument(function(file) Reading.apply(file, p.id) end)
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = Dialogs.Sheet:new{
        title = "Modo de lectura" .. (scanned and " · libro escaneado" or "") .. "\n\n" .. table.concat(lines, "\n"),
        buttons = buttons,
    }
    UIManager:show(dlg)
end

----------------------------------------------------------------- pantalla
-- Cada cuántos pasos de página KOReader hace una limpieza completa (destello) de la
-- pantalla e-ink, según lo que se lee: el texto aguanta más; las imágenes grises de un
-- escaneo dejan más "fantasma" en la pantalla en color. No toca el ajuste guardado del
-- usuario: se restaura al cerrar el documento.
Biblioteca.REFRESH = {
    { id = "texto", name = "Novela (texto)", every = 8 },
    { id = "pdf", name = "Paper o texto de PDF", every = 4 },
    { id = "escaneado", name = "Libro escaneado", every = 2 },
    { id = "diapositivas", name = "Diapositivas", every = 1 },
}
function Biblioteca:refreshKind()
    local doc = self.ui.document
    if not self.ui.paging then return "texto" end
    local view = Reading.current(doc.file)
    if view == "diapositivas" then return "diapositivas" end
    if view == "escaneado_texto" then return "pdf" end -- refluido: ya es texto limpio
    if Reading.isScanned(doc.file, store:records()[doc.file]) then return "escaneado" end
    return "pdf"
end

function Biblioteca:applyRefreshProfile()
    local chosen = store:get("screen_every") -- un número fijo elegido por ti
    if not (chosen or store:get("screen_auto", true)) or not self.ui.document then return end
    local kind = not chosen and self:refreshKind() or nil
    local every = chosen
    for _, r in ipairs(Biblioteca.REFRESH) do if r.id == kind then every = r.every end end
    if not every then return end
    if state.user_refresh == nil then state.user_refresh = UIManager.FULL_REFRESH_COUNT end
    UIManager.FULL_REFRESH_COUNT = every
    state.refresh_kind = kind
end

end
