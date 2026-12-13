--[[--
Barra de estado del libro con el estilo de Biblioteca.

KOReader sigue llevando la barra (cuándo se ve, cuándo se actualiza, cuánto sitio
reserva bajo el texto); aquí solo se cambia cómo se dibuja y qué pasa al tocarla:

    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━  (progreso, color del espacio)
    Capítulo LXIII. De lo mal que le avino…          16:20 · 2067 / 2232 · 93 %

Se le da a *esta* barra (la del libro abierto) un `skin` que el núcleo (readerfooter.lua) respeta; ya no se
sustituyen sus métodos.
--]]
local Device = require("device")
local Geom = require("ui/geometry")
local Screen = Device.screen

local Footer = {}

local HEIGHT = 30 -- en unidades de la maqueta (632 × 840)

local function battery(always)
    local ok, pct = pcall(function() return Device:getPowerDevice():getCapacity() end)
    if ok and tonumber(pct) and (always or pct <= 20) then return "batería " .. pct .. " %" end
end

-- Qué se puede mostrar en la barra, y lo que sale si no se ha elegido otra cosa.
Footer.ITEMS = {
    { "chapter", "Capítulo", true },
    { "time", "Hora", true },
    { "pages", "Página", true },
    { "percent", "Porcentaje", true },
    { "left", "Minutos para acabar el capítulo", false },
    { "battery", "Batería siempre (si no, solo cuando queda poca)", false },
}

function Footer.shows(chosen, id)
    if chosen and chosen[id] ~= nil then return chosen[id] end
    for _, item in ipairs(Footer.ITEMS) do
        if item[1] == id then return item[3] end
    end
end

-- Según tu ritmo de lectura (lo mide el plugin de estadísticas de KOReader).
local function minutesLeft(ui, page, total)
    local ok, text = pcall(function()
        local pace = ui.statistics and ui.statistics.avg_time
        if not pace or pace ~= pace or pace <= 0 then return nil end
        local left = ui.toc:getChapterPagesLeft(page) or (total - page)
        return math.max(1, math.ceil(left * pace / 60)) .. " min del cap."
    end)
    return ok and text or nil
end

--- `prepare()` fija medidas y tema; `kit()` da las piezas de dibujo; `actions.tap/hold`;
-- `chosen()` dice qué elementos quiere ver el lector.
function Footer.install(ui, prepare, kit, actions, chosen)
    local f = ui.view and ui.view.footer
    if not f or f._biblioteca or (f.settings and f.settings.disabled) then return end
    f._biblioteca = true
    prepare()
    local k = kit()
    local H = k.px(HEIGHT)

    -- Piezas que el núcleo (`ReaderFooter.skin`, ver readerfooter.lua) usa en lugar de las suyas.
    local function paint(self, bb, x, y)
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
        local wanted = chosen and chosen()
        local function on(id) return Footer.shows(wanted, id) end
        local right = {}
        local left = on("left") and minutesLeft(ui, cur, total)
        if left then right[#right + 1] = left end
        local power = battery(on("battery"))
        if power then right[#right + 1] = power end
        if on("time") then right[#right + 1] = os.date("%H:%M") end
        if on("pages") then right[#right + 1] = cur .. " / " .. total end
        if on("percent") then right[#right + 1] = math.floor(pct * 100 + 0.5) .. " %" end
        if not on("chapter") then chapter = "" end
        local rt = k.txt(table.concat(right, "  ·  "), "sans", 11, { color = k.MUTED })
        local lt = k.txt(chapter:gsub("%s+", " "), "sans", 11, { color = k.MUTED, max_width = CW - rt:getSize().w - k.px(16) })
        local line = k.row(lt, k.gap(CW - lt:getSize().w - rt:getSize().w), rt)
        -- Barra: relleno negro sobre pista blanca con un hilo fino debajo. Sin pista gris: en la pantalla de color
        -- un gris que se vuelve a dibujar pasa por negro y la barra parecía llenarse entera antes de volver a su sitio.
        local barH = math.max(3, k.px(3))
        local top = k.col(k.vs(3), k.bar(CW, barH, pct, ACCENT, k.WHITE), k.rule(CW, k.thin(1)), k.vs(4))
        local content = k.col(top, line)
        local dimen = Geom:new{ x = 0, y = SH - H, w = SW, h = H }
        -- KOReader refresca `footer_content.dimen` tras cada página. Si el relleno no cambió ni un píxel, se
        -- refresca solo la línea de texto (capítulo, páginas, hora) y la barra ni se toca; así no parpadea.
        local fill = math.floor(pct * CW)
        local same = self._bib_fill == fill and self._bib_width == CW
        self._bib_fill, self._bib_width = fill, CW
        local refresh = dimen
        if same then
            local bar_h = top:getSize().h
            refresh = Geom:new{ x = 0, y = dimen.y + bar_h, w = SW, h = H - bar_h }
        end
        -- fondo blanco, como la página (el papel crema del tema es para las pantallas de Biblioteca)
        local w = k.box(SW, H, k.row(k.gap(M), content), { bg = k.WHITE, valign = "top" })
        w:paintTo(bb, x + dimen.x, y + dimen.y)
        self._bib_refresh = refresh -- lo que pide refrescar `skin.refresh_area`
        if self.footer_content then self.footer_content.dimen = dimen end -- zona de la barra entera (para la pulsación larga)
    end

    -- Tocar la barra abre el panel de Biblioteca; mantenerla pulsada, «Ir a página».
    f.skin = {
        height = function() return H end,
        paint = paint,
        refresh_area = function() return ui.view and ui.view.footer and ui.view.footer._bib_refresh end,
        tap = function() return actions.tap() end,
        hold = function() return actions.hold() end,
    }
end

return Footer
