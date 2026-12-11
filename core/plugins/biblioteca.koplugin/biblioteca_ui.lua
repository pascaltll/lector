--[[--
Interfaz de Biblioteca: rediseño editorial para e-ink.

Una sola ventana a pantalla completa con cuatro secciones (Inicio, Buscar,
Mis libros, Ajustes) más la ficha de cada libro. Las medidas salen de la
maqueta (632 × 840) y se escalan al ancho real de la pantalla.

Todo lo que usa la red corre en un proceso aparte (biblioteca_jobs), así que
la interfaz nunca se congela: se puede seguir navegando mientras se busca o
se descarga.
--]]
local Dialogs = require("biblioteca_dialogs")
local Eink = require("biblioteca_eink")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = Dialogs.Alert
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Http = require("biblioteca_http")
local Jobs = require("biblioteca_jobs")
local logger = require("logger")
local Reading = require("biblioteca_reading")
local Sources = require("biblioteca_sources")
local Screen = Device.screen
local Kit = require("biblioteca_kit")
local BLACK, WHITE, SOFT, hex, px, thin, Fixed = Kit.BLACK, Kit.WHITE, Kit.SOFT, Kit.hex, Kit.px, Kit.thin, Kit.Fixed
local tap, col, row, rowTop, hs, gap, vgap = Kit.tap, Kit.col, Kit.row, Kit.rowTop, Kit.hs, Kit.gap, Kit.vgap
local rule, box, txt, para, label, shortAuthor, MODES = Kit.rule, Kit.box, Kit.txt, Kit.para, Kit.label, Kit.shortAuthor, Kit.MODES
local PALETTE, hash = Kit.PALETTE, Kit.hash

----------------------------------------------------------------- ventana
local HEADER, NAV, MARGIN = 52, 64, 28

local UI = InputContainer:extend{
    covers_fullscreen = true,
    store = nil, -- biblioteca_store
    st = nil,    -- estado compartido (sobrevive al cerrar y reabrir)
    plugin = nil,
}

--- Medidas y tema sin abrir la ventana (para el panel de lectura dentro de un libro).
function UI.prepare(mode)
    local W, H = Screen:getWidth(), Screen:getHeight()
    -- Paneles y hojas del lector: misma escala en vertical y en horizontal (en horizontal
    -- min(W/632, H/840) lo encogía todo un 25 %). La ventana de Biblioteca usa la suya (UI:init).
    local K = math.min(W, H) / 632
    if H < W then K = math.min(K, H / 640) end -- que el panel quepa en horizontal
    Kit.setScreen(W, H, K)
    local m = MODES[mode] or MODES.lectura
    Kit.setTheme(hex(m.paper), hex(m.accent))
end

--- Medidas de la ventana de Biblioteca (escala de la maqueta según ancho y alto).
local function windowScreen()
    local W, H = Screen:getWidth(), Screen:getHeight()
    Kit.setScreen(W, H, math.min(W / 632, H / 840))
    return W, H
end

function UI:init()
    local W, H = windowScreen()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.CW = W - 2 * px(MARGIN)
    self.screen = self.screen or "home"
    self.lib_page, self.lib_filter = 1, nil
    Sources.byId.github.token = self.store:get("github_token")
    Sources.setCatalogs(self:catalogs())
    if Device:hasKeys() then
        local Input = Device.input
        self.key_events = {
            BackKey = { { Input.group.Back } },
            NextPg = { { Input.group.PgFwd } },
            PrevPg = { { Input.group.PgBack } },
        }
    end
    self.ges_events = { Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } } }
    self:render()
end

--- La pantalla cambió de tamaño (giro, o un libro en horizontal que se cierra): medidas
-- nuevas y volver a dibujar. KOReader lo avisa con SetDimensions (Android) y al girar.
function UI:relayout()
    local W, H = windowScreen()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.CW = W - 2 * px(MARGIN)
    self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    self:refresh("full")
end
function UI:onSetDimensions() UIManager:nextTick(function() if not self.closed then self:relayout() end end) end
UI.onScreenResize = UI.onSetDimensions
UI.onSetRotationMode = UI.onSetDimensions

function UI:render()
    -- Medidas al día: la pantalla pudo girar mientras no se veía, y los paneles del
    -- lector usan otra escala (UI.prepare).
    local W, H = windowScreen()
    if W ~= self.dimen.w or H ~= self.dimen.h then
        self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
        self.CW = W - 2 * px(MARGIN)
    end
    self.want_covers = {}
    Kit.setTheme(hex(self:M().paper), hex(self:M().accent))
    local PAPER = Kit.PAPER
    local bodyH = H - px(HEADER) - px(NAV)
    local items = self["page_" .. self.screen](self, bodyH)
    items.align = "left"
    local body = rowTop(gap(px(MARGIN)), VerticalGroup:new(items))
    self[1] = FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0, background = PAPER,
        col(self:header(), Fixed:new{ dimen = Geom:new{ w = W, h = bodyH }, valign = "top", body }, self:nav()),
    }
    self:fetchCovers()
end

function UI:refresh(mode)
    if self.closed then return end
    self:render()
    if mode == nil or mode == "ui" then mode = Eink.small() end
    UIManager:setDirty(self, mode)
end

function UI:go(screen)
    if screen ~= self.screen and screen ~= "detail" and self.screen ~= "detail" then self.lib_page = 1 end
    self.screen = screen
    self._lib = nil
    self:refresh(Eink.screen(self:hasImages()))
end

--- La ventana abierta ahora mismo (las tareas en segundo plano pueden
-- terminar después de cerrarla y volver a abrirla).
function UI:live() return self.st.widget end

function UI:M() return MODES[self.store:mode()] end

-- Lo que se guarda aparte en cada espacio (la búsqueda de uno no aparece en el otro).
local SEARCH_KEYS = { "query", "results", "errors", "page", "filter", "searching", "search_job" }

function UI:switchMode()
    local from = self.store:mode()
    local to = MODES[from].other
    self.st.modes = self.st.modes or {}
    local saved = {}
    for _, k in ipairs(SEARCH_KEYS) do saved[k] = self.st[k]; self.st[k] = nil end
    self.st.modes[from] = saved
    for k, v in pairs(self.st.modes[to] or {}) do self.st[k] = v end
    self.store:set("mode", to)
    self.lib_filter, self.lib_page, self._lib = nil, 1, nil
    self.subject_view, self.notes_filter, self.queue_filter = nil, nil, nil
    self.screen = "home"
    self:refresh("flashui")
end

function UI:close() UIManager:close(self, "flashui") end
function UI:onCloseWidget() self.closed = true; if self.st.widget == self then self.st.widget = nil end end

function UI:back()
    if self.screen == "detail" then self:go(self.detail.from)
    elseif self.screen == "browse" then self:browseUp()
    elseif self.screen ~= "home" then self:go("home")
    else self.plugin:leave() end -- Biblioteca es la pantalla de inicio: salir a la de la Boox
end
function UI:onBackKey() self:back(); return true end

function UI:onNextPg() self:turn(1); return true end
function UI:onPrevPg() self:turn(-1); return true end
function UI:onSwipe(_, ges)
    if ges.direction == "west" then self:turn(1)
    elseif ges.direction == "east" then self:turn(-1) end
    return true
end

function UI:turn(d)
    if self.screen == "browse" then
        self:browseTurn(d)
    elseif self.screen == "results" and self.st.results then
        local pages = math.max(1, math.ceil(#self:visibleResults() / 8))
        local p = math.max(1, math.min(pages, (self.st.page or 1) + d))
        if p ~= self.st.page then self.st.page = p; self:refresh(Eink.page(true)) end
    elseif (self.screen == "library" or self.screen == "subject" or self.screen == "queue"
            or self.screen == "notes" or self.screen == "settings") and self.lib_pages then
        local p = math.max(1, math.min(self.lib_pages, self.lib_page + d))
        if p ~= self.lib_page then self.lib_page = p; self:refresh(Eink.page(self:hasImages())) end
    end
end

--- ¿La pantalla actual muestra portadas reales (imágenes en color, dejan más restos)?
function UI:hasImages()
    local s = self.screen
    if s == "results" or s == "detail" or s == "browse" then return true end
    return not self.store:isStudy() and (s == "home" or s == "library")
end

function UI:tab(id)
    if id == "results" and not self.st.results and not self.st.searching then
        self:askSearch()
    else
        self:go(id)
    end
end

function UI:lib()
    if not self._lib then self._lib = self.store:library() end
    return self._lib
end

-- Con qué se leen los libros de cada espacio. Por defecto: novelas en el lector de
-- Boox (NeoReader); papers, apuntes y escaneados en KOReader (columnas, recorte, reflujo).
local READERS = { neo = "Lector de Boox (NeoReader)", koreader = "KOReader" }
UI.READERS = READERS
--- Lector para un libro (sin `path`: el elegido para el espacio). Los escaneados van
-- siempre a KOReader: el lector de Boox los muestra sin limpiar ni adaptar.
function UI:readerFor(path)
    if path and Reading.isPaged(path) and Reading.isScanned(path, self.store:records()[path]) then return "koreader" end
    if path then -- un libro empezado sigue en el lector donde va más avanzado
        local pct, _, _, by = self.store:readingState(path)
        if pct > 0 and by then return by end
    end
    return self.store:get("reader_" .. self.store:mode(), self.store:isStudy() and "koreader" or "neo")
end

--- Abre un libro. `page` (desde Notas) siempre va a KOReader, que es donde están los subrayados.
function UI:openBook(path, page, reader)
    reader = reader or (page and "koreader") or self:readerFor(path)
    -- otro dispositivo lo leyó después: se ofrece seguir ahí (el lector de Boox guarda su posición aparte)
    local offer = reader ~= "neo" and not page and require("biblioteca_progress").offer(self.store, path)
    if offer then
        return self:askProgress(path, offer, function() self:openBook(path, page, reader) end)
    end
    if reader == "neo" then
        if self.plugin:openInNeo(path) then
            self.st.neo_open = true -- al volver se refresca el progreso
            return
        end
        -- Sin respuesta: Boox suele "congelar" la app Biblioteca (la que pasa el libro al lector de Boox).
        UIManager:show(InfoMessage:new{ text = "Se abre en KOReader\n\nEl lector de Boox no respondió: Boox ha "
            .. "congelado la app «Biblioteca». Ábrela una vez desde su icono, o quítala de las apps congeladas "
            .. "en los ajustes de aplicaciones de la Boox.", timeout = 6 })
    end
    -- La ventana se queda debajo hasta que el libro está abierto (main.lua la cierra
    -- en onReaderReady): así no asoma el explorador de KOReader mientras carga.
    self.plugin:openFile(path, page)
end

----------------------------------------------------------------- marco
function UI:header()
    local W = Kit.screen()
    local h, m = px(HEADER), px(MARGIN)
    local left
    if self.screen == "detail" then
        local t = txt("‹  Volver", "sansb", 15, { color = WHITE })
        left = tap(box(t:getSize().w + px(20), h, t), function() self:back() end)
    else
        left = txt("B I B L I O T E C A   ·   " .. self:M().name:gsub(".", "%0 "), "sansb", 13, { color = WHITE })
    end
    local ct = txt("×", "sans", 22, { color = WHITE })
    local right = tap(box(ct:getSize().w + px(24), h, ct, { align = "right" }), function() self.plugin:leave() end)
    local st = txt(self:M().switch, "sansb", 12, { color = WHITE })
    local switch = tap(box(st:getSize().w + px(24), px(32), st, { border = thin(1.5), border_color = WHITE, align = "center", radius = px(16) }),
        function() self:switchMode() end)
    local bg = hex(self:M().header)
    return box(W, h, row(gap(m), left, gap(W - 2 * m - left:getSize().w - switch:getSize().w - px(12) - right:getSize().w),
        switch, hs(12), right), { bg = bg })
end

function UI:nav()
    local W = Kit.screen()
    local PAPER, ACCENT = Kit.PAPER, Kit.ACCENT
    local h, sep = px(NAV), thin(1)
    local active = self.screen == "detail" and self.detail.from or self.screen
    if active == "subject" then active = "home" end
    if active == "browse" then active = "results" end
    local tabs = self:M().tabs
    local n = #tabs
    local cw = math.floor((W - (n - 1) * sep) / n)
    local cells = {}
    for i, t in ipairs(tabs) do
        local on = t[1] == active
        local w = (i == n) and (W - (n - 1) * sep - (n - 1) * cw) or cw
        if i > 1 then cells[#cells + 1] = LineWidget:new{ dimen = Geom:new{ w = sep, h = h - thin(2) }, background = BLACK } end
        cells[#cells + 1] = tap(box(w, h - thin(2), txt(t[2], on and "sansb" or "sans", 14, { color = on and WHITE or BLACK }),
            { bg = on and ACCENT or PAPER, align = "center" }), function() self:tab(t[1]) end)
    end
    cells.align = "center"
    return col(rule(W, thin(2)), HorizontalGroup:new(cells))
end

function UI:searchField(query)
    local t = txt(query or self:M().hint, "sans", 17,
        { color = query and BLACK or SOFT, max_width = self.CW - px(140) })
    local action = txt("BUSCAR", "sansb", 12)
    local inner = self.CW - 2 * thin(2)
    return tap(box(self.CW, px(56), row(hs(18), t, gap(inner - px(36) - t:getSize().w - action:getSize().w), action),
        { border = thin(2) }), function() self:askSearch() end)
end

function UI:labelRow(left, right, cb)
    local l = label(left)
    if not right then return l end
    local r = tap(txt(right, "sansb", 13), cb)
    return row(l, gap(self.CW - l:getSize().w - r:getSize().w), r)
end

----------------------------------------------------------------- portadas
function UI:cover(book, w, h)
    local path = self.store:cachedCover(book)
    if path then
        local ok, img = pcall(function()
            local i = ImageWidget:new{ file = path, width = w - 2, height = h - 2, scale_factor = 0 }
            i:getSize()
            return i
        end)
        if ok and img then return box(w, h, img, { border = 1, align = "center", bg = WHITE }) end
    elseif self.store:needsCover(book) then
        self.want_covers[#self.want_covers + 1] = book
    end
    -- Portada tipográfica: color según el título, texto en blanco.
    local bg = hex(PALETTE[hash(book.title or "?") % #PALETTE + 1])
    local pad = math.max(3, math.floor(w * 0.09))
    local inner = w - 2 * pad - 2
    local _, _, K = Kit.screen()
    local n = w * 0.14 / K -- tamaño en unidades de la maqueta
    local title = para(book.title or "?", "serif", n, inner, math.floor((h - 2 * pad) * 0.72), { bold = true, color = WHITE, bg = bg, lh = 0.1 })
    local a = shortAuthor(book)
    local author = a ~= "" and txt(a, "sans", n * 0.6, { color = WHITE, max_width = inner }) or nil
    return box(w, h, col(title, author and vgap(pad / 2), author), { bg = bg, border = 1, pad = pad, valign = "top" })
end

--- Descarga en segundo plano las portadas que se acaban de pedir.
function UI:fetchCovers()
    local st = self.st
    st.cover_tried = st.cover_tried or {}
    local need = {}
    for _, b in ipairs(self.want_covers) do
        local path = self.store:coverPath(b)
        if not st.cover_tried[path] then
            st.cover_tried[path] = true
            need[#need + 1] = { url = b.cover_url, path = path }
        end
    end
    if #need == 0 or not NetworkMgr:isOnline() then return end
    Jobs.run(function()
        for _, n in ipairs(need) do
            local ok, err = Http.download(n.url, n.path .. ".part")
            if not ok then
                logger.warn("Biblioteca: portada no disponible:", n.url, err)
                local f = io.open(n.path .. ".none", "w"); if f then f:close() end
            else
                os.rename(n.path .. ".part", n.path)
            end
        end
        return {}
    end, function()
        local w = self:live()
        if w then w:refresh("ui") end
    end)
end

-- Las pantallas añaden sus métodos a UI (cada una hace require("biblioteca_ui")).
package.loaded["biblioteca_ui"] = UI
for _, screen in ipairs({ "home", "search", "detail", "library", "study", "study_queue", "study_notes",
    "settings", "settings_screen", "settings_cloud", "trash", "resume", "settings_catalogs", "streaming", "browse" }) do
    require("biblioteca_" .. screen)
end

return UI
