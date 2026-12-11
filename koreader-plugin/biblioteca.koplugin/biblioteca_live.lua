--[[--
Subrayados al día con la laptop mientras el documento está abierto.

Es ligero: solo mira ese documento (tres archivos pequeños de la laptop).
Unos segundos después de subrayar o borrar aquí, lo envía; y cada medio minuto
recoge lo nuevo de la laptop y repinta la página.
--]]
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local rapidjson = require("rapidjson")
local socket = require("socket")
local Annotations = require("biblioteca_annotations")
local BookMarks = require("biblioteca_bookmarks")
local Cloud = require("biblioteca_cloud")
local Jobs = require("biblioteca_jobs")
local Marks = require("biblioteca_marks")

local Live = {}
Live.__index = Live

local EVERY = 30        -- segundos entre consultas
local AFTER_CHANGE = 5  -- tras subrayar o borrar aquí
local MAX_WAIT = 600    -- con la laptop apagada, como mucho cada 10 minutos
local BOOKS = { epub = true, fb2 = true, txt = true, mobi = true, azw3 = true }

--- El nombre del documento en la biblioteca compartida, o nil si no está en ella.
local function keyOf(store, path)
    -- /sdcard y /storage/emulated/0 son la misma carpeta
    local function full(p) return (p:gsub("^/sdcard/", "/storage/emulated/0/")) end
    path = full(path)
    local function inside(dir)
        dir = full(dir)
        return path:sub(1, #dir + 1) == dir .. "/" and path:sub(#dir + 2) or nil
    end
    local study = inside(store:studyDir())
    if study then return "estudio/" .. (study:find("/") and study or "General/" .. study) end
    local book = inside(store:readingDir())
    if book and not book:find("/") then return "libros/" .. book end
end

--- Empieza a seguir el documento abierto en `ui`. Devuelve nil si no corresponde.
function Live.new(ui, store)
    local conf = store:get("cloud")
    local path = ui.document and ui.document.file
    if not conf or not conf.lector_id or not path then return end
    local ext = path:lower():match("%.(%w+)$") or ""
    if ext ~= "pdf" and not BOOKS[ext] then return end
    local key = keyOf(store, path)
    if not key then return end
    local self = setmetatable({ ui = ui, conf = conf, key = key, wait = EVERY,
        book = BOOKS[ext], missing = {} }, Live)
    self.tick = function() self:run() end
    self:schedule(3)
    return self
end

function Live:schedule(seconds)
    UIManager:unschedule(self.tick)
    if not self.stopped then UIManager:scheduleIn(seconds, self.tick) end
end

--- Hubo un cambio aquí: enviarlo enseguida.
function Live:changed()
    self.wait = EVERY
    self:schedule(AFTER_CHANGE)
end

function Live:pause()
    UIManager:unschedule(self.tick)
end

function Live:stop()
    self.stopped = true
    self:pause()
    if self.job then self.job:cancel() end
    self.job = nil
end

function Live:failed(err)
    self.wait = math.min(self.wait * 2, MAX_WAIT)
    logger.info("Biblioteca: sin la laptop (" .. tostring(err) .. "); reintento en " .. self.wait .. " s")
    self:schedule(self.wait)
end

function Live:run()
    if self.stopped or self.job then return end
    if not NetworkMgr:isConnected() then return self:failed("sin Wi-Fi") end
    local conf, started = self.conf, socket.gettime()
    self.job = Jobs.run(function() return Cloud.fetchMarks(conf) end, function(res, err)
        self.job = nil
        if self.stopped then return end
        if not res then return self:failed(err) end
        conf.url = res.url -- se recuerda la dirección para no buscarla cada vez
        logger.info(string.format("Biblioteca: consulta a la laptop en %d ms", (socket.gettime() - started) * 1000))
        if self.book then self:applyBook(res.books) else self:apply(res.marks, res.erased) end
    end)
end

-- Con un menú o una nota abiertos no se toca nada: se intenta en un momento.
function Live:busy()
    return UIManager:getTopmostVisibleWidget() ~= self.ui or self.ui.highlight.hold_pos
end

function Live:repaint()
    self.ui.view:resetHighlightBoxesCache()
    UIManager:setDirty(self.ui.dialog, "ui")
    UIManager:show(Notification:new{ text = "Subrayados actualizados desde la laptop" })
end

function Live:applyBook(books)
    if self:busy() then return self:schedule(AFTER_CHANGE) end
    local ui = self.ui
    local annotations = ui.annotation.annotations
    local states = Marks.loadStates()
    local state = type(states[self.key]) == "table" and states[self.key] or {}
    local tracked = ui.doc_settings:readSetting("biblioteca_seguimiento") == true
    local n, gone = BookMarks.update(annotations, state, tracked,
        type(books[self.key]) == "table" and books[self.key] or nil,
        BookMarks.adder(ui, self.missing))
    if n > 0 or not tracked then
        ui.doc_settings:saveSetting("biblioteca_seguimiento", true)
        ui:saveSettings()
    end
    states[self.key] = state
    Marks.saveStates(states)
    if n > 0 then self:repaint() end
    self:send(Annotations.bookMarks(ui.document.file, annotations), { ids = gone, boox = {} }, "epub_marks")
end

function Live:apply(marks, erased)
    if self:busy() then return self:schedule(AFTER_CHANGE) end
    local ui = self.ui
    local annotations = ui.annotation.annotations
    local states = Marks.loadStates()
    local state = type(states[self.key]) == "table" and states[self.key] or {}
    local tracked = ui.doc_settings:readSetting("biblioteca_seguimiento") == true
    local n, deleted = Marks.update(annotations, state, tracked,
        type(marks[self.key]) == "table" and marks[self.key] or nil,
        type(erased[self.key]) == "table" and erased[self.key] or nil,
        ui.document:getPageCount())
    if n > 0 or not tracked then
        ui.doc_settings:saveSetting("biblioteca_seguimiento", true)
        ui:saveSettings() -- primero el documento y después el estado
    end
    states[self.key] = state
    Marks.saveStates(states)
    if n > 0 then self:repaint() end
    self:send(Annotations.convert(annotations), deleted)
end

--- Solo envía si algo cambió aquí desde el último envío.
function Live:send(list, deleted, field)
    local now = rapidjson.encode({ list, deleted }, { sort_keys = true })
    if now == self.sent then
        self.wait = EVERY
        return self:schedule(EVERY)
    end
    local conf, key = self.conf, self.key
    self.job = Jobs.run(function() return Cloud.pushMarks(conf, key, list, deleted, field) end, function(res, err)
        self.job = nil
        if self.stopped then return end
        if not res then return self:failed(err) end
        self.sent = now
        self.wait = EVERY
        self:schedule(EVERY)
    end)
end

return Live
