--[[--
Ajustes de pantalla y lectura: modo, botones, reposo, barra de abajo y tinta.
--]]
local Dialogs = require("biblioteca_dialogs")
local Eink = require("biblioteca_eink")
local ButtonDialog = Dialogs.Sheet -- con nuestro estilo
local InfoMessage = Dialogs.Alert
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local Lector = require("biblioteca_lector")
local Reading = require("biblioteca_reading")
local UI = require("biblioteca_ui")

--- Elegir modo de lectura. Sin `path`: el modo por defecto de Estudio (se aplica la
-- primera vez que se abre cada documento). Con `path`: ese documento.
function UI:chooseView(path, for_scans)
    local dlg
    local scanned = for_scans or (path and Reading.isScanned(path, self.store:records()[path]))
    local key = for_scans and "scan_view" or "study_view"
    local cur = path and (Reading.current(path) or "original") or self.store:get(key, for_scans and "escaneado" or "ancho")
    local list = {}
    if scanned then for _, p in ipairs(Reading.SCAN_PRESETS) do list[#list + 1] = p end end
    if not for_scans then for _, p in ipairs(Reading.PRESETS) do list[#list + 1] = p end end
    local buttons = {}
    for _, p in ipairs(list) do
        buttons[#buttons + 1] = { {
            text = p.name .. (p.id == cur and "  ✓" or ""),
            callback = function()
                UIManager:close(dlg)
                if path then
                    local open_doc = self.plugin.ui and self.plugin.ui.document
                    if open_doc and open_doc.file == path then
                        UIManager:show(InfoMessage:new{ text = "Este documento está abierto. Ciérralo primero, o cámbialo desde el menú de KOReader (icono de página)." })
                        return
                    end
                    Reading.apply(path, p.id)
                    UIManager:show(Notification:new{ text = "«" .. p.name .. "»: se verá así al abrirlo" })
                else
                    self.store:set(key, p.id)
                    self:refresh("ui")
                end
            end,
        } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    local lines = {}
    for _, p in ipairs(list) do lines[#lines + 1] = "• " .. p.name .. ": " .. p.short end
    local title = path and (scanned and "Modo de lectura · libro escaneado" or "Modo de lectura de este documento")
        or (for_scans and "Cómo abrir los libros escaneados" or "Cómo abrir papers y slides (PDF)")
    local foot = ""
    if not path then
        foot = for_scans and "\n\nSe aplica la primera vez que abres cada escaneado (PDF de fotos de páginas o DjVu), en los dos espacios. Siempre se abren en KOReader."
            or "\n\nSe aplica al abrir cada documento por primera vez. Las slides siempre se ven enteras; las novelas no cambian."
    end
    dlg = ButtonDialog:new{
        title = title .. "\n\n" .. table.concat(lines, "\n") .. foot,
        buttons = buttons,
    }
    UIManager:show(dlg)
end

function UI:chooseButtons()
    local dlg
    local inverted, holds = self.store:get("buttons_invert", false), self.store:get("buttons_hold", false)
    local function pick(key, value)
        return function()
            UIManager:close(dlg)
            self.store:set(key, value)
            self:chooseButtons()
        end
    end
    local function mark(on) return on and "●  " or "○  " end
    dlg = ButtonDialog:new{
        title = "Botones laterales\n\nUn toque pasa página. Mantenerlos pulsados lo decide la Boox, "
            .. "salvo que elijas lo contrario.",
        buttons = {
            { { text = mark(not inverted) .. "Abajo avanza", callback = pick("buttons_invert", false) } },
            { { text = mark(inverted) .. "Arriba avanza", callback = pick("buttons_invert", true) } },
            { { text = mark(not holds) .. "Mantener: lo que diga la Boox", callback = pick("buttons_hold", false) } },
            { { text = mark(holds) .. "Mantener: abajo menú, arriba limpiar", callback = pick("buttons_hold", true) } },
            { { text = "Listo", callback = function() UIManager:close(dlg); self:refresh("ui") end } },
        },
    }
    UIManager:show(dlg)
end

function UI:chooseSleep()
    local Sleep = require("biblioteca_sleep")
    local current = Sleep.style(self.store)
    local dlg
    local rows = {}
    for _, o in ipairs({ { "frase", "Una frase que subrayaste" }, { "portada", "La portada del libro" },
        { "ninguna", "La que tenga la Boox" } }) do
        rows[#rows + 1] = { { text = o[2] .. (current == o[1] and "  ✓" or ""), callback = function()
            UIManager:close(dlg)
            self.store:set("sleep_style", o[1])
            Sleep.apply(o[1])
            Sleep.refresh(self.plugin.ui, self.store)
            self:refresh("ui")
        end } }
    end
    rows[#rows + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{
        title = "Pantalla de reposo\n\nLa imagen se guarda en Screensaver/portada.png. Elígela una vez en los "
            .. "ajustes de pantalla de reposo de la Boox.",
        buttons = rows,
    }
    UIManager:show(dlg)
end

function UI:chooseFooter()
    local Footer = require("biblioteca_footer")
    local dlg
    local chosen = self.store:get("footer_items") or {}
    local rows = {}
    for _, item in ipairs(Footer.ITEMS) do
        local on = Footer.shows(chosen, item[1])
        rows[#rows + 1] = { { text = (on and "●  " or "○  ") .. item[2], callback = function()
            UIManager:close(dlg)
            chosen[item[1]] = not on
            self.store:set("footer_items", chosen)
            self:chooseFooter()
        end } }
    end
    rows[#rows + 1] = { { text = "Listo", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = "Barra de abajo\n\nToca para mostrar u ocultar cada cosa.", buttons = rows }
    UIManager:show(dlg)
end

function UI:chooseScreen()
    local dlg
    local every = self.store:get("screen_every")
    local auto = not every and self.store:get("screen_auto", true)
    local lines = {}
    for _, r in ipairs(self.plugin.REFRESH or {}) do
        lines[#lines + 1] = "• " .. r.name .. ": cada " .. (r.every == 1 and "página" or (r.every .. " páginas"))
    end
    dlg = ButtonDialog:new{
        title = "Pantalla al leer en KOReader\n\nLa pantalla e-ink deja restos («fantasmas») de la página anterior. "
            .. "Cada cierto número de páginas se limpia con un destello. En automático depende de lo que lees:\n"
            .. table.concat(lines, "\n") .. "\n\nDesde el panel de lectura también puedes «Limpiar pantalla» cuando quieras.",
        buttons = {
            { { text = "Automática según el documento" .. (auto and "  ✓" or ""), callback = function()
                UIManager:close(dlg); self.store:set("screen_every", nil); self.store:set("screen_auto", true); self:refresh("ui")
            end } },
            { { text = "Cada página" .. (every == 1 and "  ✓" or ""), callback = function()
                UIManager:close(dlg); self.store:set("screen_every", 1); self:refresh("ui")
            end } },
            { { text = "Cada 6 páginas" .. (every == 6 and "  ✓" or ""), callback = function()
                UIManager:close(dlg); self.store:set("screen_every", 6); self:refresh("ui")
            end } },
            { { text = "Cada 15 páginas" .. (every == 15 and "  ✓" or ""), callback = function()
                UIManager:close(dlg); self.store:set("screen_every", 15); self:refresh("ui")
            end } },
            { { text = "La de KOReader (igual para todo)" .. (not auto and not every and "  ✓" or ""), callback = function()
                UIManager:close(dlg); self.store:set("screen_every", nil); self.store:set("screen_auto", false); self:refresh("ui")
            end } },
            { { text = "Cancelar", callback = function() UIManager:close(dlg) end } },
        },
    }
    UIManager:show(dlg)
end

function UI:chooseEink()
    local dlg
    local rows = {}
    for _, l in ipairs(Eink.LEVELS) do
        rows[#rows + 1] = { { text = l.name .. (l.id == Eink.level() and "  ✓" or ""), callback = function()
            UIManager:close(dlg); self.store:set("eink_level", l.id); self:refresh("flashui")
        end } }
    end
    rows[#rows + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    local lines = {}
    for _, l in ipairs(Eink.LEVELS) do lines[#lines + 1] = "• " .. l.name .. ": " .. l.desc end
    dlg = ButtonDialog:new{
        title = "Pantalla en Biblioteca\n\nCada toque se marca al instante. Los cambios pequeños se dibujan "
            .. "sin destello; los grandes (cambiar de pantalla, portadas en color, cerrar una hoja grande) "
            .. "limpian los restos según el nivel:\n" .. table.concat(lines, "\n"),
        buttons = rows,
    }
    UIManager:show(dlg)
end

function UI:einkGuide()
    UIManager:show(InfoMessage:new{ text = "Modo de pantalla de Boox\n\n"
        .. "Boox guarda la pantalla de cada app por separado (desliza desde la esquina inferior "
        .. "derecha, o Centro de control → Centro E-Ink). Biblioteca no puede cambiarlo por ti; "
        .. "quedó así:\n\n"
        .. "• KOReader (Biblioteca, papers, escaneados): HD. Limpieza por toques en 50 (el máximo) "
        .. "y activa en segundo plano 1 h, para volver al mismo sitio después de leer en el lector de Boox.\n"
        .. "• Lector de Boox (novelas): Regal, sin limpiezas automáticas. Se ajusta en su propio "
        .. "menú → Actualizar.\n\n"
        .. "Deja «Actualización completa al cambiar de página» apagada en KOReader: Biblioteca ya "
        .. "decide cuándo limpiar según lo que lees. Si prefieres rapidez, elige Velocidad (deja más restos)." })
end
