--[[--
Leer cómics por streaming (OPDS-PSE: Kavita, Komga…).

El servidor da cada página como una imagen suelta. Aquí se bajan de una en una
(la siguiente se prepara mientras lees la actual) y se muestran a pantalla completa.
Al cerrar se borran: leer así no ocupa espacio en el lector.

Toque: borde izquierdo página anterior, borde derecho página siguiente, centro menú.
También deslizando o con los botones de página. Pellizcar hacia afuera (o «Ampliar» en el
menú) abre la página en el visor de imágenes de KOReader: zoom, desplazar y girar.

Añade sus métodos a la ventana de Biblioteca (biblioteca_ui).
--]]
local DataStorage = require("datastorage")
local Device = require("device")
local Dialogs = require("biblioteca_dialogs")
local GestureRange = require("ui/gesturerange")
local Http = require("biblioteca_http")
local ImageViewer = require("ui/widget/imageviewer")
local ImageWidget = require("ui/widget/imagewidget")
local Jobs = require("biblioteca_jobs")
local NetworkMgr = require("ui/network/manager")
local O = require("biblioteca_opds")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local UI = require("biblioteca_ui")

local PREFETCH = 2 -- páginas que se preparan por delante
local PROGRESS_DELAY = 4 -- segundos sin pasar de página antes de avisar al servidor

local function key(book) return tostring(book.source_id) .. "|" .. tostring(book.id) end

-- El lector de imágenes elige el decodificador por la extensión: se mira el tipo real del archivo.
local function imageExtension(file)
    local f = io.open(file, "rb")
    if not f then return nil end
    local head = f:read(12) or ""
    f:close()
    if head:sub(1, 4) == "\137PNG" then return "png" end
    if head:sub(1, 2) == "\255\216" then return "jpg" end
    if head:sub(1, 4) == "GIF8" then return "gif" end
    if head:sub(1, 4) == "RIFF" and head:sub(9, 12) == "WEBP" then return "webp" end
end

--- Última página leída de este libro (1 si no hay).
function UI:streamPage(book)
    local saved = self.store:get("stream_pages", {})
    return math.max(1, math.min(book.stream.count, tonumber(saved[key(book)]) or 1))
end

local function remember(store, book, page)
    local saved = store:get("stream_pages", {})
    saved[key(book)] = page
    store:set("stream_pages", saved)
end

--- Abre el visor de páginas de un libro con `stream = { url, count }`.
function UI:openStream(book)
    NetworkMgr:runWhenOnline(function() self:showStream(book) end)
end

function UI:showStream(book)
    local store = self.store
    local count = book.stream.count
    local dir = DataStorage:getDataDir() .. "/cache/biblioteca/stream/" .. util.getSafeFilename(key(book), nil, 80)
    util.makePath(dir)
    local cur = self:streamPage(book)
    local base = 0 -- el estándar numera desde 0; algún servidor empieza en 1 (se comprueba al fallar la primera)
    local pending, failed, ext = {}, {}, {} -- ext[n]: extensión del archivo de la página n
    local dlg, last_image
    local self_ui = self

    local function path(n) return string.format("%s/p%d.%s", dir, n, ext[n] or "img") end
    local function cached(n) return ext[n] ~= nil and (lfs.attributes(path(n), "size") or 0) > 0 end
    local function pageUrl(n)
        return (book.stream.url:gsub("{pageNumber}", function() return tostring(n - 1 + base) end))
    end

    -- Baja la página n en un proceso aparte y avisa al terminar (varios avisos a la vez, un solo pedido).
    local function fetch(n, done)
        if n < 1 or n > count or cached(n) then return done and done(true) end
        if pending[n] then
            if done then table.insert(pending[n], done) end
            return
        end
        pending[n] = { done }
        failed[n] = nil
        local url, stem = pageUrl(n), string.format("%s/p%d", dir, n)
        Jobs.run(function()
            local ok, err = Http.download(url, stem .. ".part")
            if not ok then error(err, 0) end
            local kind = imageExtension(stem .. ".part")
            if not kind then
                os.remove(stem .. ".part")
                error("el servidor no devolvió una imagen", 0)
            end
            if not os.rename(stem .. ".part", stem .. "." .. kind) then error("no se pudo guardar la página", 0) end
            return { ext = kind }
        end, function(res, err)
            local waiting = pending[n]
            pending[n] = nil
            if res then ext[n] = res.ext end
            if not res and n == 1 and base == 0 and tostring(err):find("4%d%d") then
                base = 1 -- servidores que numeran desde 1: reintentar
                return fetch(n, function(ok) for _, f in ipairs(waiting) do f(ok) end end)
            end
            if not res then failed[n] = tostring(err) end
            for _, f in ipairs(waiting) do f(res ~= nil) end
        end)
    end

    -- Komga no anota la página al servirla: se le avisa (con retardo, para no enviar una por cada giro).
    local endpoint = O.progressEndpoint(book.stream.url)
    local sent_page, sending = cur -- la página con la que se abre no se envía: no se ha leído nada
    local sendProgress
    local function scheduleProgress()
        if not endpoint then return end
        UIManager:unschedule(sendProgress)
        UIManager:scheduleIn(PROGRESS_DELAY, sendProgress)
    end
    sendProgress = function()
        if not endpoint or sending or cur == sent_page then return end
        local page = cur
        local body = string.format('{"page":%d,"completed":%s}', page, page >= count and "true" or "false")
        sending = true
        Jobs.run(function()
            local code, err = Http.send("PATCH", endpoint, body, { ["Content-Type"] = "application/json" })
            if not code then error(err, 0) end
            if code >= 300 then error("el servidor respondió " .. code, 0) end
            return { page = page }
        end, function(res, err)
            sending = false
            if res then
                sent_page = res.page
                if cur ~= sent_page then scheduleProgress() end -- pasó de página mientras se enviaba
            else
                logger.info("Biblioteca: no se pudo enviar el progreso al servidor:", err)
            end
        end)
    end

    local function prefetch()
        for n = cur + 1, math.min(count, cur + PREFETCH) do fetch(n) end
    end

    local function show(n)
        cur = math.max(1, math.min(count, n))
        remember(store, book, cur)
        scheduleProgress()
        if dlg then dlg:rebuild() end
        local shown = cur
        fetch(cur, function()
            if dlg and cur == shown then dlg:rebuild() end
            if cur == shown then prefetch() end
        end)
    end

    local function builder(k, SW, SH)
        local PAPER = k.theme()
        local strip = k.px(44)
        local M = k.px(20)
        local body
        if last_image then pcall(last_image.free, last_image); last_image = nil end
        if cached(cur) then
            local ok, img = pcall(function()
                local i = ImageWidget:new{ file = path(cur), width = SW, height = SH - strip, scale_factor = 0,
                    file_do_cache = false } -- una página grande no cabe en la caché de imágenes (8 MB)
                i:getSize()
                return i
            end)
            if ok then
                last_image = img
                body = k.box(SW, SH - strip, img, { bg = k.WHITE, align = "center" })
            else
                failed[cur] = "no se pudo mostrar la imagen"
                logger.warn("Biblioteca: página", cur, "no se dibuja:", img, path(cur), lfs.attributes(path(cur), "size"))
            end
        end
        if not body then
            local msg = failed[cur] and ("No se pudo cargar la página " .. cur .. ".\n" .. failed[cur] .. "\nToca para reintentar.")
                or ("Cargando la página " .. cur .. "…")
            body = k.box(SW, SH - strip, k.para(msg, "serif", 17, SW - 2 * M, nil, { color = k.MUTED, bg = PAPER }),
                { bg = PAPER, align = "center" })
        end
        local pos = k.txt(cur .. " / " .. count, "sansb", 13)
        local title = k.txt(book.title or "", "sans", 12, { color = k.MUTED, max_width = SW - 2 * M - pos:getSize().w - k.px(20) })
        local foot = k.box(SW, strip, k.row(k.gap(M), title, k.gap(SW - 2 * M - title:getSize().w - pos:getSize().w), pos), { bg = PAPER })
        return k.box(SW, SH, k.col(body, k.rule(SW, k.thin(1)), foot), { bg = PAPER, valign = "top" })
    end

    -- zoom, desplazamiento y giro con el visor de imágenes de KOReader (ya evita la caché de 8 MB)
    local function zoom()
        if not cached(cur) then return end
        local ok, err = pcall(function()
            -- modal: las ventanas modales (este visor lo es) tapan a las que no, y el zoom quedaría debajo
            UIManager:show(ImageViewer:new{ file = path(cur), fullscreen = true, with_title_bar = false,
                buttons_visible = true, scale_factor = 0, modal = true })
        end)
        if not ok then
            logger.warn("Biblioteca: no se pudo abrir el zoom:", err)
            UIManager:show(Dialogs.Toast:new{ text = "No se pudo ampliar la página" })
        end
    end

    local function menu()
        UIManager:show(Dialogs.Sheet:new{
            title = book.title,
            buttons = {
                { { text = "Ampliar esta página", callback = zoom } },
                { { text = "Ir al inicio", callback = function() show(1) end },
                  { text = "A la mitad", callback = function() show(math.ceil(count / 2)) end },
                  { text = "Al final", callback = function() show(count) end } },
                { { text = "Salir", callback = function() UIManager:close(dlg) end } },
            },
        })
    end

    dlg = Dialogs.Custom:new{ position = "bottom", modal = true, builder = builder }
    local SW = dlg.dimen.w
    dlg.ges_events = { -- pantalla completa: no hay «fuera» que cierre el visor
        TapStream = { GestureRange:new{ ges = "tap", range = dlg.dimen } },
        SwipeStream = { GestureRange:new{ ges = "swipe", range = dlg.dimen } },
        SpreadStream = { GestureRange:new{ ges = "spread", range = dlg.dimen } },
    }
    dlg.onSpreadStream = function() zoom(); return true end
    dlg.onTapStream = function(_, _, ges)
        if Dialogs.settling() then return true end
        local x = ges.pos.x
        if failed[cur] and not cached(cur) then show(cur)
        elseif x < SW / 3 then show(cur - 1)
        elseif x > SW * 2 / 3 then show(cur + 1)
        else menu() end
        return true
    end
    dlg.onSwipeStream = function(_, _, ges)
        if ges.direction == "west" then show(cur + 1) elseif ges.direction == "east" then show(cur - 1) end
        return true
    end
    dlg.onNextPage = function() show(cur + 1); return true end
    dlg.onPrevPage = function() show(cur - 1); return true end
    dlg.onPageButton = function(_, d) show(cur + d) end
    if Device:hasKeys() then
        dlg.key_events = dlg.key_events or {}
        dlg.key_events.NextPage = { { Device.input.group.PgFwd } }
        dlg.key_events.PrevPage = { { Device.input.group.PgBack } }
    end
    -- al cerrar, las páginas bajadas se borran
    local closing = dlg.onCloseWidget
    dlg.onCloseWidget = function(self)
        UIManager:unschedule(sendProgress)
        sendProgress() -- lo último que leíste, sin esperar el retardo
        if last_image then pcall(last_image.free, last_image); last_image = nil end
        for name in lfs.dir(dir) do
            if name ~= "." and name ~= ".." then os.remove(dir .. "/" .. name) end
        end
        lfs.rmdir(dir)
        local result = closing(self)
        self_ui:refresh("ui") -- la ficha muestra la página en la que quedaste
        return result
    end
    UIManager:show(dlg, "flashui")
    show(cur)
end
