--[[--
Ajustes (lectura, pantalla, KOReader, fuentes, idioma) y la nube.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local Dialogs = require("biblioteca_dialogs")
local Eink = require("biblioteca_eink")
local ButtonDialog, ConfirmBox = Dialogs.Sheet, Dialogs.Confirm -- con nuestro estilo
local Device = require("device")
local DownloadMgr = require("ui/downloadmgr")
local InfoMessage = Dialogs.Alert
local InputDialog = Dialogs.Entry
local NetworkMgr = require("ui/network/manager")
local Notification = Dialogs.Toast
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local util = require("util")
local Cloud = require("biblioteca_cloud")
local Lector = require("biblioteca_lector")
local Auto = require("biblioteca_autosync")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local Jobs = require("biblioteca_jobs")
local Reading = require("biblioteca_reading")
local Sources = require("biblioteca_sources")
local Kit = require("biblioteca_kit")
local MUTED, px, thin, face, tap, col, row = Kit.MUTED, Kit.px, Kit.thin, Kit.face, Kit.tap, Kit.col, Kit.row
local vs, gap, rule, box, txt, label, langName = Kit.vs, Kit.gap, Kit.rule, Kit.box, Kit.txt, Kit.label, Kit.langName
local UI = require("biblioteca_ui")
local READERS = UI.READERS

----------------------------------------------------------------- Ajustes
function UI:page_settings(bodyH)
    local CW, items = self.CW, {}
    local study = self.store:isStudy()
    items[#items + 1] = vs(24)
    items[#items + 1] = txt("Ajustes", "serif", 34, { bold = true })
    items[#items + 1] = vs(10)
    local names = {}
    for _, s in ipairs(self:enabledSources()) do names[#names + 1] = s.name end
    local sections = {
        { "LEER", {
            { "Leer con", READERS[self:readerFor()] .. (study and " · recomendado para papers" or ""),
                function() self:chooseReader() end },
            study and { "Cómo abrir papers y slides",
                Reading.byId[self.store:get("study_view", "ancho")].name .. " · las slides se ven enteras",
                function() self:chooseView() end } or false,
            { "Libros escaneados", Reading.byId[self.store:get("scan_view", "escaneado")].name .. " · se abren en KOReader",
                function() self:chooseView(nil, true) end },
            { "Pantalla al leer (KOReader)", self.store:get("screen_every")
                and ("Se limpia cada " .. (self.store:get("screen_every") == 1 and "página" or (self.store:get("screen_every") .. " páginas")))
                or self.store:get("screen_auto", true)
                and "Automática: limpia más a menudo escaneados y slides, menos las novelas"
                or "La de KOReader, igual para todo", function() self:chooseScreen() end },
            { "Pantalla en Biblioteca", (function()
                for _, l in ipairs(Eink.LEVELS) do if l.id == Eink.level() then return l.name .. " · " .. l.desc end end
            end)(), function() self:chooseEink() end },
            { "Modo de pantalla de Boox", "Regal, HD o Velocidad: cómo elegirlo para cada lector",
                function() self:einkGuide() end },
        } },
        { "A TU GUSTO", {
            { "Botones laterales", (self.store:get("buttons_invert", false) and "Arriba avanza, abajo retrocede"
                or "Abajo avanza, arriba retrocede") .. " · mantener: " .. (self.store:get("buttons_hold", false)
                and "menú y limpiar" or "lo decide la Boox"), function() self:chooseButtons() end },
            { "Barra de abajo", "Elige qué ves mientras lees", function() self:chooseFooter() end },
            { "Pantalla de reposo", ({ frase = "Uno de tus subrayados, distinto cada vez",
                portada = "La portada de tu libro", ninguna = "La que tengas en la Boox" })[
                require("biblioteca_sleep").style(self.store)], function() self:chooseSleep() end },
        } },
        { "KOREADER", {
            { "Panel de lectura", self.store:get("reading_panel", true)
                and "Al tocar arriba o abajo en la página: contenidos, notas, letra, modo"
                or "Desactivado: menús originales de KOReader", function()
                    self.store:set("reading_panel", not self.store:get("reading_panel", true))
                    UIManager:show(Notification:new{ text = "Se aplica al abrir el próximo libro" })
                    self:refresh("ui")
                end },
            { "Barra de estado del libro", self.store:get("own_footer", true)
                and "Capítulo, hora, página y progreso; al tocarla, el panel" or "La original de KOReader", function()
                    self.store:set("own_footer", not self.store:get("own_footer", true))
                    UIManager:show(Notification:new{ text = "Se aplica al abrir el próximo libro" })
                    self:refresh("ui")
                end },
            { "Avisos y menús de KOReader", self.store:get("restyle_koreader", true)
                and "Con el estilo de Biblioteca" or "Los originales de KOReader", function()
                    self.store:set("restyle_koreader", not self.store:get("restyle_koreader", true))
                    self:refresh("ui")
                end },
            { "Explorador de archivos", "El de KOReader, para abrir cualquier archivo. Vuelve con «Biblioteca» en su menú",
                function() self.plugin:showExplorer() end },
        } },
        { "BUSCAR", {
            { "Idioma de búsqueda", langName(self.store:lang()), function() self:chooseLang() end },
            { "Fuentes", table.concat(names, ", "), function() self:chooseSources() end },
            { "Portadas de internet", self.store:showCovers() and "Activadas: se descargan las portadas reales"
                or "Desactivadas: solo portadas tipográficas", function()
                    self.store:set("real_covers", not self.store:showCovers()); self:refresh("ui")
                end },
            { "Token de GitHub (opcional)", (self.store:get("github_token") or "") ~= ""
                and "Configurado: límite de consultas ampliado"
                or "Sin token: 10 búsquedas por minuto", function() self:askToken() end },
        } },
        { "LA APP", {
            { "Actualizaciones", (function()
                local v = require("biblioteca_update").current()
                return v and ("Versión " .. v.version .. " · toca para buscar otra") or "Instalación suelta del plugin"
            end)(), function() require("biblioteca_update").check(self.store) end },
        } },
        { "ARCHIVOS", {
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
        } },
    }
    local blocks = {}
    for _, sec in ipairs(sections) do
        local rows = { vs(14), label(sec[1]), vs(6) }
        local first = true
        for _, r in ipairs(sec[2]) do if r then
            local chevron = txt("›", "sans", 26)
            local info = col(txt(r[1], "serif", 18, { bold = true, max_width = CW - px(40) }), vs(3),
                txt(r[2], "sans", 13, { color = MUTED, max_width = CW - px(40) }))
            local block = col(rule(CW, thin(1)), tap(box(CW, px(62), row(info, gap(CW - info:getSize().w - chevron:getSize().w), chevron)), r[3]))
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
        title_align = "left",
        title_face = face("sans", 15),
        info_face = face("sans", 15),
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
            .. "KOReader: mejor con papers a dos columnas y libros escaneados (recorte de márgenes, "
            .. "columna a columna, texto adaptado, contraste). Los subrayados de «Notas» son los de KOReader.\n\n"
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

----------------------------------------------------------------- nube
function UI:chooseCloud()
    local dlg
    local buttons = {
        { { text = "Mi laptop (Obsidian)", callback = function() UIManager:close(dlg); self:findLaptop() end } },
    }
    for _, p in ipairs(Cloud.PRESETS) do
        buttons[#buttons + 1] = { { text = p[1], callback = function() UIManager:close(dlg); self:askCloud(p) end } }
    end
    if self.store:get("cloud") then
        buttons[#buttons + 1] = { { text = "Desconectar la nube", callback = function()
            UIManager:close(dlg)
            self.store:set("cloud", nil)
            self.store:set("cloud_last_by", nil)
            self:refresh("ui")
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancelar", callback = function() UIManager:close(dlg) end } }
    dlg = ButtonDialog:new{
        title = "Nube (WebDAV)\nLectura se guarda en «Biblioteca/libros», Estudio en «Biblioteca/estudio/<materia>» y el catálogo en «Biblioteca/biblioteca.json».",
        buttons = buttons,
    }
    UIManager:show(dlg)
end

function UI:findLaptop()
    local msg = InfoMessage:new{ text = "Buscando tu laptop en esta red…" }
    UIManager:show(msg)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Lector.search() end, function(found, err)
            UIManager:close(msg)
            if not found or #found == 0 then
                UIManager:show(InfoMessage:new{ text = "No encontré tu laptop.\n\nAbre Obsidian, activa la sincronización y comprueba que ambos estén en la misma Wi-Fi."
                    .. (err and ("\n" .. tostring(err)) or "") })
                return
            end
            self:askCode(found[1])
        end)
    end)
end

function UI:askCode(laptop)
    local dlg
    dlg = InputDialog:new{
        title = "Código de «" .. laptop.name .. "»",
        input = "",
        input_hint = "6 cifras",
        input_type = "number",
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Vincular", is_enter_default = true, callback = function()
                local code = tostring(dlg:getInputText()):gsub("%D", "")
                if #code ~= 6 then
                    UIManager:show(Notification:new{ text = "El código tiene 6 cifras" })
                    return
                end
                UIManager:close(dlg)
                Jobs.run(function() return Lector.pair(laptop.url, code) end, function(conf, err)
                    if not conf then
                        UIManager:show(InfoMessage:new{ text = "No se pudo vincular:\n" .. tostring(err) })
                        return
                    end
                    self:testCloud(conf)
                end)
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:askCloud(preset)
    local cur = self.store:get("cloud") or {}
    local dlg
    dlg = MultiInputDialog:new{
        title = preset[1],
        fields = {
            { description = "Dirección WebDAV", text = (cur.url and cur.url ~= "") and cur.url or preset[2], hint = "https://…" },
            { description = "Usuario", text = cur.user or "", hint = "usuario" },
            { description = "Contraseña", text = cur.password or "", hint = "contraseña de aplicación", text_type = "password" },
        },
        description = preset[3],
        buttons = { {
            { text = "Cancelar", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Probar y guardar", is_enter_default = true, callback = function()
                local f = dlg:getFields()
                local conf = { url = f[1]:gsub("%s", ""):gsub("/+$", ""), user = f[2]:gsub("^%s+", ""):gsub("%s+$", ""), password = f[3] }
                UIManager:close(dlg)
                self:testCloud(conf)
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function UI:testCloud(conf)
    local msg = InfoMessage:new{ text = "Conectando con " .. conf.url .. "…" }
    UIManager:show(msg)
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Cloud.test(conf) end, function(res, err)
            UIManager:close(msg)
            if not res then
                UIManager:show(InfoMessage:new{ text = "No se pudo conectar:\n" .. tostring(err) })
                return
            end
            self.store:set("cloud", conf)
            UIManager:show(InfoMessage:new{ text = "Nube conectada.\n\nHay " .. res.books
                .. " libros en «Biblioteca/libros». Sincroniza desde «Mis libros».", timeout = 4 })
            local w = self:live()
            if w then w:refresh("ui") end
        end)
    end)
end

function UI:syncCloud()
    local conf = self.store:get("cloud")
    if not conf then return end
    local dir = self.store:downloadDir()
    util.makePath(dir)
    local section = self.store:isStudy() and "estudio" or "libros"
    local books = Auto.books(self.store, section)
    local queue = section == "estudio" and require("biblioteca_queue").snapshot(self.store) or nil
    self.st.syncing = true
    self:refresh("ui")
    local device = Device.model or "Boox"
    NetworkMgr:runWhenOnline(function()
        Jobs.run(function() return Cloud.sync(conf, dir, books, device, section, queue) end, function(res, err)
            self.st.syncing = false
            local w = self:live()
            if not res then
                UIManager:show(InfoMessage:new{ text = "No se pudo sincronizar:\n" .. tostring(err) })
            else
                Auto.save(self.store, section, res)
                local text = string.format("Nube: %d subidos, %d bajados", #res.up, #res.down)
                if (res.updated or 0) > 0 then
                    text = text .. string.format(" · %d PDF actualizados", res.updated)
                end
                local pos = res.positions
                if pos and pos.received + pos.sent > 0 then
                    text = text .. string.format(" · páginas: %d recibidas, %d enviadas", pos.received, pos.sent)
                end
                if (res.marks or 0) > 0 then
                    text = text .. string.format(" · %d cambios de subrayados", res.marks)
                end
                if (res.annotations or 0) > 0 then
                    text = text .. string.format(" · %d subrayados enviados", res.annotations)
                end
                UIManager:show(Notification:new{ text = text })
                if w then w._lib = nil end
            end
            if w then w:refresh("ui") end
        end)
    end)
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

