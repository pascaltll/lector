--[[--
Barra de estado del libro con el estilo de Biblioteca.

KOReader sigue llevando la barra (cuándo se ve, cuándo se actualiza, cuánto sitio
reserva bajo el texto); aquí solo se cambia cómo se dibuja y qué pasa al tocarla:

    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━  (progreso, color del espacio)
    Capítulo LXIII. De lo mal que le avino…          16:20 · 2067 / 2232 · 93 %

Se cambian métodos de *esta* barra (la instancia del libro abierto), no los de KOReader.
--]]
local Device = require("device")
local Geom = require("ui/geometry")
local Screen = Device.screen

local Footer = {}

local HEIGHT = 30 -- en unidades de la maqueta (632 × 840)

local function battery()
    local ok, pct = pcall(function() return Device:getPowerDevice():getCapacity() end)
    if ok and tonumber(pct) and pct <= 20 then return "batería " .. pct .. " %" end -- solo si queda poca
end

--- `prepare()` fija medidas y tema; `kit()` da las piezas de dibujo; `actions.tap/hold`.
function Footer.install(ui, prepare, kit, actions)
    local f = ui.view and ui.view.footer
    if not f or f._biblioteca or (f.settings and f.settings.disabled) then return end
    f._biblioteca = true
    prepare()
    local k = kit()
    local H = k.px(HEIGHT)

    f.getHeight = function() return H end

    f.paintTo = function(self, bb, x, y)
        prepare()
        k = kit()
        local _, ACCENT = k.theme()
        local SW, SH = Screen:getWidth(), Screen:getHeight()
        local M = k.px(28)
        local CW = SW - 2 * M
        local doc = ui.document
        if not doc then return end
        local cur = ui:getCurrentPage() or 1
        local total = doc:getPageCount() or 1
        local pct = total > 0 and cur / total or 0
        local chapter
        pcall(function() chapter = ui.toc:getTocTitleByPage(ui.paging and cur or doc:getXPointer()) end)
        if not chapter or chapter == "" then
            local props = ui.doc_props or {}
            chapter = props.display_title or props.title or ""
        end
        local right = { os.date("%H:%M"), cur .. " / " .. total, math.floor(pct * 100 + 0.5) .. " %" }
        local low = battery()
        if low then table.insert(right, 1, low) end
        local rt = k.txt(table.concat(right, "  ·  "), "sans", 11, { color = k.MUTED })
        local lt = k.txt(chapter:gsub("%s+", " "), "sans", 11, { color = k.MUTED, max_width = CW - rt:getSize().w - k.px(16) })
        local line = k.row(lt, k.gap(CW - lt:getSize().w - rt:getSize().w), rt)
        local barH = math.max(2, k.px(2.5))
        local content = k.col(k.vs(4), k.bar(CW, barH, pct, ACCENT), k.vs(5), line)
        local dimen = Geom:new{ x = 0, y = SH - H, w = SW, h = H }
        -- fondo blanco, como la página (el papel crema del tema es para las pantallas de Biblioteca)
        local w = k.box(SW, H, k.row(k.gap(M), content), { bg = k.WHITE, valign = "top" })
        w:paintTo(bb, x + dimen.x, y + dimen.y)
        if self.footer_content then self.footer_content.dimen = dimen end -- zona que KOReader refresca
    end

    -- Tocar la barra abre el panel de Biblioteca; mantenerla pulsada, «Ir a página».
    f.TapFooter = function() return actions.tap() end
    f.onHoldFooter = function() return actions.hold() end
end

return Footer
