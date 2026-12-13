--[[--
Ajustes (lectura, pantalla, KOReader, fuentes, idioma) y la nube.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local Eink = require("biblioteca_eink")
local ButtonDialog, ConfirmBox = Dialogs.Sheet, Dialogs.Confirm -- con nuestro estilo
local DownloadMgr = require("ui/downloadmgr")
local InfoMessage = Dialogs.Alert
local InputDialog = Dialogs.Entry
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Lector = require("biblioteca_lector")
local Reading = require("biblioteca_reading")
local Sources = require("biblioteca_sources")
local Kit = require("biblioteca_kit")
local MUTED, px, thin, tap, col, row = Kit.MUTED, Kit.px, Kit.thin, Kit.tap, Kit.col, Kit.row
local vs, gap, rule, box, txt, label, langName = Kit.vs, Kit.gap, Kit.rule, Kit.box, Kit.txt, Kit.label, Kit.langName
local UI = require("biblioteca_ui")
local READERS = UI.READERS

----------------------------------------------------------------- Ajustes
--- Cambia un ajuste de sí/no y redibuja. `note`: aviso opcional.
function UI:toggle(name, default, note)
    self.store:set(name, not self.store:get(name, default))
    if note then UIManager:show(Notification:new{ text = note }) end
    self:refresh("ui")
end

-- Cada sección devuelve sus filas: { título, resumen, qué hacer al tocarla } (false = no se muestra).
local function readingRows(self, study)
    return {
        { "Leer con", READERS[self:readerFor()] .. (study and " · recomendado para papers" or ""),
            function() self:chooseReader() end },
        study and { "Cómo abrir papers y slides",
            Reading.byId[self.store:get("study_view", "ancho")].name .. " · las slides se ven enteras",
            function() self:chooseView() end } or false,
        { "Libros escaneados", Reading.byId[self.store:get("scan_view", "escaneado")].name .. " · se abren en Lector",
            function() self:chooseView(nil, true) end },
        { "Pantalla al leer (Lector)", self.store:get("screen_every")
            and ("Se limpia cada " .. (self.store:get("screen_every") == 1 and "página" or (self.store:get("screen_every") .. " páginas")))
            or self.store:get("screen_auto", true)
            and "Automática: limpia más a menudo escaneados y slides, menos las novelas"
            or "La de Lector, igual para todo", function() self:chooseScreen() end },
        { "Pantalla en Biblioteca", (function()
            for _, l in ipairs(Eink.LEVELS) do if l.id == Eink.level() then return l.name .. " · " .. l.desc end end
        end)(), function() self:chooseEink() end },
        { "Modo de pantalla de Boox", "Regal, HD o Velocidad: cómo elegirlo para cada lector",
            function() self:einkGuide() end },
    }
end

local function tasteRows(self)
    return {
        { "Botones laterales", (self.store:get("buttons_invert", false) and "Arriba avanza, abajo retrocede"
            or "Abajo avanza, arriba retrocede") .. " · mantener: " .. (self.store:get("buttons_hold", false)
            and "menú y limpiar" or "lo decide la Boox"), function() self:chooseButtons() end },
        { "Descubrir en el inicio", self.store:get("home_discover", false)
            and "Se muestran temas para buscar libros nuevos" or "Oculto: el inicio es solo para tus libros",
            function() self:toggle("home_discover", false) end },
        { "Barra de abajo", "Elige qué ves mientras lees", function() self:chooseFooter() end },
        { "Pantalla de reposo", ({ frase = "Uno de tus subrayados, distinto cada vez",
            portada = "La portada de tu libro", ninguna = "La que tengas en la Boox" })[
            require("biblioteca_sleep").style(self.store)], function() self:chooseSleep() end },
    }
end

local function koreaderRows(self)
    return {
        { "Panel de lectura", self.store:get("reading_panel", true)
            and "Al tocar arriba o abajo en la página: contenidos, notas, letra, modo"
            or "Desactivado: menús originales de Lector", function() self:toggle("reading_panel", true, "Se aplica al abrir el próximo libro") end },
        { "Barra de estado del libro", self.store:get("own_footer", true)
            and "Capítulo, hora, página y progreso; al tocarla, el panel" or "La original de Lector", function() self:toggle("own_footer", true, "Se aplica al abrir el próximo libro") end },
        { "Avisos y menús de Lector", self.store:get("restyle_koreader", true)
            and "Con el estilo de Biblioteca" or "Los originales de Lector", function() self:toggle("restyle_koreader", true) end },
        { "Teclado rápido", self.store:get("fast_typing", true)
            and "Al escribir, la pantalla responde antes (blanco y negro); al terminar se limpia"
            or "Con la calidad normal de la pantalla", function() self:toggle("fast_typing", true) end },
        { "Explorador de archivos", "El de Lector, para abrir cualquier archivo. Vuelve con «Biblioteca» en su menú",
            function() self.plugin:showExplorer() end },
    }
end

local function searchRows(self)
    local names = {}
    for _, s in ipairs(self:enabledSources()) do names[#names + 1] = s.name end
    return {
        { "Idioma de búsqueda", langName(self.store:lang()), function() self:chooseLang() end },
        { "Fuentes", table.concat(names, ", "), function() self:chooseSources() end },
        { "Mis catálogos", self:catalogsSummary(), function() self:chooseCatalogs() end },
        { "Portadas de internet", self.store:showCovers() and "Activadas: se descargan las portadas reales"
            or "Desactivadas: solo portadas tipográficas", function()
                self.store:set("real_covers", not self.store:showCovers()); self:refresh("ui")
            end },
        { "Token de GitHub (opcional)", (self.store:get("github_token") or "") ~= ""
            and "Configurado: límite de consultas ampliado"
            or "Sin token: 10 búsquedas por minuto", function() self:askToken() end },
    }
end

local function appRows()
    return {
        { "Actualizaciones", (function()
            local v = require("biblioteca_update").current()
            return v and ("Versión " .. v.version .. " · toca para buscar otra") or "Instalación suelta del plugin"
        end)(), function() require("biblioteca_update").check() end },
    }
end

local function filesRows(self, study)
    return {
        { study and "Carpeta de Estudio" or "Carpeta de Lectura", self.store:downloadDir(), function() self:chooseDir() end },
        { "Nube (WebDAV)", self.store:get("cloud") and self.store:get("cloud").url
            or "Sin conectar: Yandex Disk, Nextcloud, Koofr…", function() self:chooseCloud() end },
        { "Borrar portadas guardadas", self.store:coverCount() .. " en caché", function()
            UIManager:show(ConfirmBox:new{
                text = "¿Borrar las portadas guardadas?\n\nSe vuelven a descargar cuando hagan falta.",
                ok_text = "Borrar",
                ok_callback = function()
                    local n = self.store:clearCovers()
                    self.st.cover_tried = {}
                    UIManager:show(Notification:new{ text = n .. " portadas borradas" })
                    self:refresh("ui")
                end,
            })
        end },
        { "Acerca de", "Solo fuentes legales: dominio público y acceso abierto", function()
            UIManager:show(InfoMessage:new{ text = "Biblioteca\n\nBusca y descarga libros y documentos de fuentes legales: Project Gutenberg, "
                .. "Open Library, Internet Archive, GitHub (libros libres publicados por sus autores) y arXiv.\n\n"
                .. "Pasa de página con los botones físicos o deslizando." })
        end },
    }
end

--- Una fila de ajustes: título, resumen y flecha. `r` = { título, resumen, acción }.
local function settingsRow(CW, r)
    local chevron = txt("›", "sans", 26)
    local info = col(txt(r[1], "serif", 18, { bold = true, max_width = CW - px(40) }), vs(3),
        txt(r[2], "sans", 13, { color = MUTED, max_width = CW - px(40) }))
    return col(rule(CW, thin(1)), tap(box(CW, px(62), row(info, gap(CW - info:getSize().w - chevron:getSize().w), chevron)), r[3]))
end

function UI:page_settings(bodyH)
    local CW, items = self.CW, {}
    local study = self.store:isStudy()
    items[#items + 1] = vs(24)
    items[#items + 1] = txt("Ajustes", "serif", 34, { bold = true })
    items[#items + 1] = vs(10)
    local sections = {
        { "LEER", readingRows(self, study) },
        { "A TU GUSTO", tasteRows(self) },
        { "KOREADER", koreaderRows(self) },
        { "BUSCAR", searchRows(self) },
        { "LA APP", appRows() },
        { "ARCHIVOS", filesRows(self, study) },
    }
    local blocks = {}
    for _, sec in ipairs(sections) do
        local rows = { vs(14), label(sec[1]), vs(6) }
        local first = true
        for _, r in ipairs(sec[2]) do if r then
            local block = settingsRow(CW, r)
            if first then -- el título de la sección va pegado a su primera fila
                rows[#rows + 1] = block
                rows.align = "left"
                blocks[#blocks + 1] = VerticalGroup:new(rows)
                first = false
            else
                blocks[#blocks + 1] = block
            end
        end end
        blocks[#blocks + 1] = rule(CW, thin(1))
    end
    self:pagedBlocks(blocks, bodyH, items)
    return items
end

function UI:chooseReader()
    local dlg
    local cur = self:readerFor()
    local buttons = {}
    for _, id in ipairs({ "neo", "koreader" }) do
        buttons[#buttons + 1] = { { text = READERS[id] .. (id == cur and "  ✓" or ""), callback = function()
            UIManager:close(dlg)
            self.store:set("reader_" .. self.store:mode(), id)
            self:refresh("ui")
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{
        title = "Leer " .. (self.store:isStudy() and "documentos" or "libros") .. " con\n\n"
            .. "Lector de Boox: el de tu Boox, con su aspecto y sus menús. Va muy bien con novelas (EPUB).\n"
            .. "Lector: mejor con papers a dos columnas y libros escaneados (recorte de márgenes, "
            .. "columna a columna, texto adaptado, contraste). Los subrayados de «Notas» son los de Lector.\n\n"
            .. "Siempre puedes abrir un libro con el otro manteniéndolo pulsado.",
        buttons = buttons,
    }
    UIManager:show(dlg)
end

function UI:chooseLang()
    local dlg
    local cur = self.store:lang()
    local buttons = {}
    for _, l in ipairs(Sources.LANGUAGES) do
        buttons[#buttons + 1] = { {
            text = l[2] .. (l[1] == cur and "  ✓" or ""),
            callback = function()
                UIManager:close(dlg)
                self.store:setLang(l[1])
                self:refresh("ui")
            end,
        } }
    end
    dlg = ButtonDialog:new{ title = "Idioma de búsqueda", buttons = buttons }
    UIManager:show(dlg)
end

function UI:chooseSources()
    local dlg
    local disabled = self.store:get("disabled", {})
    local buttons = {}
    for _, s in ipairs(self:modeSources()) do
        buttons[#buttons + 1] = { {
            text = (disabled[s.id] and "○  " or "●  ") .. s.name,
            callback = function()
                local on = 0
                for _, o in ipairs(self:modeSources()) do if not disabled[o.id] then on = on + 1 end end
                if not disabled[s.id] and on <= 1 then
                    UIManager:show(Notification:new{ text = "Deja al menos una fuente activa" })
                    return
                end
                disabled[s.id] = not disabled[s.id] or nil
                self.store:set("disabled", disabled)
                UIManager:close(dlg)
                self:refresh("ui")
                self:chooseSources()
            end,
        } }
    end
    buttons[#buttons + 1] = { { text = "Listo", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{ title = "Fuentes de " .. self:M().name:lower(), buttons = buttons }
    UIManager:show(dlg)
end

function UI:askToken()
    local dlg
    dlg = InputDialog:new{
        title = "Token de GitHub",
        input = self.store:get("github_token") or "",
        input_hint = "github_pat_…",
        text_type = "password",
        description = "Opcional. Sube el límite de 10 búsquedas por minuto. Créalo en github.com → Settings → "
            .. "Developer settings → Fine-grained tokens, sin ningún permiso (solo lectura pública).",
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Borrar", callback = function()
                UIManager:close(dlg)
                self.store:set("github_token", nil)
                Sources.byId.github.token = nil
                self:refresh("ui")
            end },
            { text = "Guardar", is_enter_default = true, callback = function()
                local t = dlg:getInputText():gsub("%s", "")
                UIManager:close(dlg)
                self.store:set("github_token", t ~= "" and t or nil)
                Sources.byId.github.token = t ~= "" and t or nil
                self:refresh("ui")
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:chooseDir()
    DownloadMgr:new{
        onConfirm = function(path)
            self.store:set(self.store:isStudy() and "study_dir" or "download_dir", path)
            self._lib = nil
            self:refresh("ui")
        end,
    }:chooseDir(self.store:downloadDir())
end

