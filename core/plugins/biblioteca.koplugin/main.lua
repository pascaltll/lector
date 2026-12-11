--[[--
Biblioteca: busca y descarga libros de dominio público desde KOReader.

Estructura de un plugin de KOReader:
  _meta.lua   -> nombre y descripción (pantalla "Gestión de plugins")
  main.lua    -> devuelve un WidgetContainer; KOReader crea una instancia
                 en el explorador de archivos y otra al abrir cada libro.
Los módulos propios se cargan AQUÍ arriba: KOReader solo añade la carpeta del
plugin a package.path mientras lo carga.
--]]
local Device = require("device")
local util = require("util")
local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Event = require("ui/event")
local Dialogs = require("biblioteca_dialogs")
local Reading = require("biblioteca_reading")
local Store = require("biblioteca_store")
local UI = require("biblioteca_ui")
require("biblioteca_reader") -- pantallas del lector (se cargan aquí: ver arriba)
local Footer = require("biblioteca_footer")
local Boox = require("biblioteca_boox")
local Eink = require("biblioteca_eink")
require("biblioteca_options") -- ajustes avanzados de página y texto
local Auto = require("biblioteca_autosync")
local Marks = require("biblioteca_marks")
local Live = require("biblioteca_live")
local Neo = require("biblioteca_neo")
local Rotation = require("biblioteca_rotation")
local _ = require("gettext")

-- KOReader crea una instancia del plugin en el explorador y otra en cada
-- libro; el estado (resultados, descarga en curso…) se comparte entre ellas.
local store
local state = {}

--- ¿Nos ha abierto la app "Biblioteca" (lanzador)? Pasa una ruta especial
-- /biblioteca/abrir/<marca>[/estudio]. Cada marca solo se atiende una vez: KOReader
-- conserva el último intent aunque se reanude por otros motivos.
local function launcherRequest()
    if not Device:isAndroid() then return nil end
    local ok, android = pcall(require, "android")
    if not ok or not android.getIntent then return nil end
    local path = android.getIntent() or ""
    local token, mode = path:match("^/biblioteca/abrir/(%d+)/?(%a*)$")
    if not token or token == store:get("launch_token") then return nil end
    store:set("launch_token", token)
    return mode ~= "" and mode or "any"
end

local Biblioteca = WidgetContainer:extend{
    name = "biblioteca",
    is_doc_only = false, -- disponible también fuera de un libro
}

--- Espacio (lectura/estudio) al que pertenece un archivo.
local function spaceOf(path)
    local study = store:studyDir() .. "/"
    return path and path:sub(1, #study) == study and "estudio" or "lectura"
end

--- Tema para los diálogos de KOReader: el del libro abierto, o el espacio actual.
local function prepareTheme()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local inst = ReaderUI and ReaderUI.instance
    local file = inst and inst.document and inst.document.file
    UI.prepare(file and spaceOf(file) or store:mode())
end

--- Ajustes de KOReader que Biblioteca cambia una sola vez (luego se pueden cambiar a mano).
local function koreaderDefaults()
    local v = store:get("koreader_defaults", 0)
    if v >= 2 then return end
    if v < 1 then
        -- Mantener pulsada una palabra abre el menú de subrayar (no el diccionario, que no viene instalado).
        G_reader_settings:saveSetting("highlight_action_on_single_word", true)
    end
    -- Biblioteca es la pantalla de inicio: KOReader no abre además Favoritos/Historial debajo.
    G_reader_settings:saveSetting("start_with", "filemanager")
    G_reader_settings:flush()
    store:set("koreader_defaults", 2)
end

--- El botón "Traducir" de una selección usa el traductor de la app Biblioteca,
-- que funciona sin internet (el de KOReader necesita conexión).
function Biblioteca:offlineTranslate()
    if not Device:isAndroid() or not self.ui.highlight then return end
    self.ui.highlight:addToHighlightDialog("07_translate", function(this)
        return {
            text = "Traducir",
            callback = function()
                local text = this.selected_text and this.selected_text.text
                if not text or text == "" then return end
                text = util.cleanupSelectedText(text)
                this:onClose()
                require("biblioteca_selection").translate(self.ui, text, store:isStudy())
            end,
        }
    end)
end

function Biblioteca:init()
    store = store or Store:init()
    koreaderDefaults()
    Eink.setLevel(function() return store:get("eink_level", "equilibrada") end)
    local Sleep = require("biblioteca_sleep")
    Sleep.apply(Sleep.style(store))
    UIManager:scheduleIn(20, function() require("biblioteca_update").daily(store) end)
    Boox.install() -- refrescos con limpieza → refresco completo de Boox
    -- Los avisos, confirmaciones y menús del propio KOReader, con nuestro estilo.
    Dialogs.install(prepareTheme, function() return store:get("restyle_koreader", true) end)
    -- Acción asignable a gestos / atajos (Ajustes → Gestos)
    Dispatcher:registerAction("biblioteca_show", {
        category = "none", event = "ShowBiblioteca", title = _("Biblioteca: buscar libros"), general = true,
    })
    self.ui.menu:registerToMainMenu(self)
    if self.ui.document then
        Marks.install(self.ui.document)
        self:offlineTranslate()
        if store:get("reading_panel", true) then self:registerPanel() end
        require("biblioteca_reader").hookSearch(self.ui, function() return store:get("restyle_koreader", true) end)
        local document = self.ui.document.file
        require("biblioteca_reader").style = {
            get = function() return store:get("fixed_style") end,
            set = function(v) store:set("fixed_style", v) end,
        }
        require("biblioteca_buttons").install{
            reader = function() return require("apps/reader/readerui").instance end,
            menu = function()
                local ui = require("apps/reader/readerui").instance
                if ui and ui.biblioteca then ui.biblioteca:showPanel() end
            end,
            clean = function()
                if not require("biblioteca_boox").clean() then UIManager:setDirty("all", "full") end
            end,
            inverted = function() return store:get("buttons_invert", false) end,
            holds = function() return store:get("buttons_hold", false) end,
        }
        require("biblioteca_selection").install(self.ui, function() UI.prepare(spaceOf(document)) end,
            function() return store:get("restyle_koreader", true) and Dialogs.kit ~= nil or false end)
        if store:get("own_footer", true) then
            local file = self.ui.document.file
            Footer.install(self.ui, function() UI.prepare(spaceOf(file)) end, function() return Dialogs.kit end, {
                tap = function() return self:showPanel() end,
                hold = function() require("biblioteca_reader").gotoDialog(self.ui); return true end,
            }, function() return store:get("footer_items") end)
        end
        return
    end
    -- Explorador de KOReader: Biblioteca hace de pantalla de inicio y lo tapa siempre
    -- (al arrancar, al cerrar un libro, desde el icono). Solo se ve si se pide en Ajustes.
    local request = launcherRequest()
    if request then state.explorer = nil end
    if state.explorer then return end
    state.return_after_read = nil
    -- El explorador es nuevo y está encima: una ventana de Biblioteca que quedara de antes
    -- está debajo. Se cierra y se abre otra encima (en la misma pantalla).
    if state.widget then
        local screen = state.widget.screen
        UIManager:close(state.widget)
        state.widget = nil
        local simple = { results = true, library = true, queue = true, notes = true, settings = true }
        state.reopen_screen = not request and simple[screen] and screen or nil
    end
    UIManager:nextTick(function() self:showFromLauncher(request) end)
end

function Biblioteca:addToMainMenu(menu_items)
    menu_items.biblioteca = {
        text = _("Biblioteca (buscar libros)"),
        sorting_hint = "search", -- menú de la lupa, junto a "Catálogo OPDS"
        callback = function() self:onShowBiblioteca() end,
    }
end

-- Los métodos on<Evento> responden a eventos (aquí, el de Dispatcher)
function Biblioteca:onShowBiblioteca()
    state.explorer = nil
    if state.widget then return true end
    state.widget = UI:new{ plugin = self, store = store, st = state, screen = state.reopen_screen }
    state.reopen_screen = nil
    Rotation.follow()
    UIManager:show(state.widget, "flashui")
    Auto.watch(store, state)
    return true
end

function Biblioteca:showFromLauncher(mode)
    if mode == "estudio" or mode == "lectura" then store:set("mode", mode) end
    if state.widget then
        -- Desde el icono: siempre a Inicio. Al volver de un libro: donde estaba.
        if mode then state.widget:go("home") else state.widget:refresh("flashui") end
        Auto.watch(store, state)
    else
        self:onShowBiblioteca()
    end
    self:autoSync(2)
end

--- Sincronizar solo, un momento después de mostrar la pantalla.
function Biblioteca:autoSync(delay)
    UIManager:scheduleIn(delay, function()
        local ReaderUI = package.loaded["apps/reader/readerui"]
        if ReaderUI and ReaderUI.instance then return end -- ya está leyendo otra cosa
        local closed = state.doc_closed
        state.doc_closed = nil
        Auto.start(store, state, closed)
    end)
end

--- Salir de Biblioteca: a la pantalla de inicio de la Boox. KOReader sigue abierto
-- debajo (vuelve al instante); si la app «Biblioteca» no responde, se cierra KOReader.
function Biblioteca:leave()
    if Device:isAndroid() and Device.openLink then
        local ok = Device:openLink("biblioteca://salir")
        if ok == true or ok == 1 then return end
    end
    if state.widget then UIManager:close(state.widget) end
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then FileManager.instance:onClose() else UIManager:quit() end
end

--- Mostrar el explorador de archivos de KOReader (hasta volver a abrir Biblioteca).
function Biblioteca:showExplorer()
    state.explorer = true
    if state.widget then UIManager:close(state.widget, "flashui") end
    local FileManager = require("apps/filemanager/filemanager")
    if not FileManager.instance then FileManager:showFiles() end
end

-- Recién abierto un documento de Estudio: si es una presentación (páginas
-- horizontales), mostrar la página entera en vez de ajustar al ancho.
function Biblioteca:onReaderReady()
    UIManager:nextTick(Rotation.follow) -- después de la del documento
    if self.live then self.live:stop() end
    local ok, err = pcall(Neo.opened, self.ui) -- lo subrayado en NeoReader
    if not ok then require("logger").warn("Biblioteca: subrayados de NeoReader:", err) end
    self.live = Live.new(self.ui, store)
    if state.opening_msg then UIManager:close(state.opening_msg); state.opening_msg = nil end
    -- Con un libro abierto (desde Biblioteca o desde fuera) la ventana sobra debajo.
    state.close_ui_on_open = nil
    if state.widget then UIManager:close(state.widget); state.widget = nil end
    pcall(self.applyRefreshProfile, self)
    self:refreshSleepScreen(3)
    UIManager:nextTick(function()
        if self.ui.document then pcall(require("biblioteca_reader").applyStyle, self.ui, store:get("fixed_style")) end
    end)
    local go = state.goto_page
    state.goto_page = nil
    if go and self.ui.document and self.ui.document.file == go.path then
        UIManager:nextTick(function()
            if type(go.page) == "string" and self.ui.rolling then
                self.ui:handleEvent(Event:new("GotoXPointer", go.page, go.page))
            elseif tonumber(go.page) then
                self.ui:handleEvent(Event:new("GotoPage", tonumber(go.page)))
            end
        end)
    end
    local path = state.check_slides
    state.check_slides = nil
    local doc = self.ui.document
    if not path or not doc or doc.file ~= path or not doc.getNativePageDimensions then return end
    local ok, dim = pcall(doc.getNativePageDimensions, doc, 1)
    if ok and dim and dim.w > dim.h * 1.15 then
        if doc.configurable and doc.configurable.text_wrap == 1 then -- el reflujo destroza las slides
            self.ui:handleEvent(Event:new("ToggleReflow"))
        end
        self.ui:handleEvent(Event:new("SetZoomMode", "page"))
        self.ui.doc_settings:saveSetting("biblioteca_view", "diapositivas")
    end
end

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

function Biblioteca:spaceOf(path) return spaceOf(path) end

function Biblioteca:showPanel()
    if not self.ui.document then return end
    UI.prepare(self:spaceOf(self.ui.document.file))
    return require("biblioteca_panel").show(self.ui, {
        library = function()
            state.return_after_read = true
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

-- KOReader ya estaba abierto y el lanzador lo trae al frente.
-- Subrayar, borrar o cambiar una nota: enviarlo enseguida.
function Biblioteca:onAnnotationsModified()
    if self.live then self.live:changed() end
end

--- Deja lista la imagen para el próximo bloqueo (sin estorbar lo que estés haciendo).
function Biblioteca:refreshSleepScreen(delay)
    UIManager:scheduleIn(delay, function() require("biblioteca_sleep").refresh(self.ui, store) end)
end

function Biblioteca:onSuspend()
    if self.live then self.live:pause() end
end

function Biblioteca:onResume()
    Rotation.follow()
    require("biblioteca_selection").cameBack()
    self:refreshSleepScreen(2) -- otra frase para la próxima vez
    if self.live then self.live:schedule(5) end -- la Wi-Fi tarda en volver
    if state.neo_open then -- de vuelta del lector de Boox: poner al día el progreso
        state.neo_open = nil
        UIManager:scheduleIn(0.6, function()
            if state.widget then state.widget._lib = nil; state.widget:refresh("ui") end
        end)
    end
    local request = launcherRequest()
    if request then
        UIManager:scheduleIn(0.5, function() self:showFromLauncher(request) end)
    elseif not self.ui.document then
        self:autoSync(5) -- al despertar, la Wi-Fi tarda unos segundos
    end
end

--- Abre un libro en el lector de Boox a través de la app "Biblioteca" (biblioteca://leer).
function Biblioteca:openInNeo(path)
    if not Device:isAndroid() or not Device.openLink then return false end
    local util = require("util")
    local ok = Device:openLink("biblioteca://leer?ruta=" .. util.urlEncode(path))
    return ok == true or ok == 1
end

function Biblioteca:openFile(path, page)
    Auto.cancel(state)
    state.return_after_read = true -- al cerrar el libro, volver a Biblioteca
    state.goto_page = page and { path = path, page = page } or nil -- desde Notas: ir al subrayado
    -- La primera vez que se abre un PDF/DjVu: los escaneados (en los dos espacios) con su
    -- modo de limpieza; los papers de Estudio con el modo de lectura elegido.
    local study = store:studyDir() .. "/"
    if Reading.isPaged(path) and not Reading.wasOpened(path) then
        if Reading.isScanned(path, store:records()[path]) then
            Reading.apply(path, store:get("scan_view", "escaneado"))
        elseif path:sub(1, #study) == study then
            local view = store:get("study_view", "ancho")
            if Reading.byId[view] and view ~= "original" then
                Reading.apply(path, view)
                state.check_slides = path
            end
        end
    end
    -- Nuestro aviso "Abriendo…" en vez del de KOReader (que se abre en modo "seamless", sin el suyo).
    local rec = store:records()[path] or {}
    local base = path:match("([^/]+)$"):gsub("%.[%w]+$", "")
    UI.prepare(self:spaceOf(path))
    local msg = require("biblioteca_dialogs").Alert:new{
        text = "Abriendo «" .. (rec.title or base:gsub(" %- .*$", "")) .. "»…", timeout = 30 }
    UIManager:show(msg)
    UIManager:forceRePaint()
    state.opening_msg = msg
    if self.ui.document then
        self.ui:switchDocument(path, true) -- estamos leyendo: cambiar de libro
    else
        require("apps/reader/readerui"):showReader(path, nil, true) -- estamos en el explorador
    end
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

function Biblioteca:onCloseDocument()
    state.doc_closed = true
    if self.live then self.live:stop(); self.live = nil end
    if state.user_refresh ~= nil then
        UIManager.FULL_REFRESH_COUNT = state.user_refresh
        state.user_refresh, state.refresh_kind = nil, nil
    end
end

return Biblioteca
