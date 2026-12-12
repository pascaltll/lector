--[[--
Sincroniza solo con la laptop al abrir Biblioteca y al cerrar un documento.
Es silencioso: si la laptop no está, no molesta; solo avisa si llegó algo.
--]]
local Device = require("device")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")
local Cloud = require("biblioteca_cloud")
local Jobs = require("biblioteca_jobs")
local Queue = require("biblioteca_queue")
local Removed = require("biblioteca_removed")
local Progress = require("biblioteca_progress")

local Auto = {}
local MIN_GAP = 60 -- segundos entre dos intentos, salvo al cerrar un documento
local WATCH = 20   -- con Biblioteca abierta, cada cuánto se revisa «Por leer»
local MAX_WAIT = 600 -- con la laptop apagada, como mucho cada 10 minutos

--- Lo que hay en la Boox en una sección ("libros" o "estudio"), como lo pide Cloud.sync.
function Auto.books(store, section)
    local books = {}
    for _, it in ipairs(store:library(section == "estudio" and "estudio" or "lectura")) do
        local name = it.path:match("([^/]+)$")
        if section == "estudio" then name = (it.subject or "General") .. "/" .. name end
        books[#books + 1] = {
            name = name, path = it.path,
            meta = { title = it.title, authors = it.authors, source_id = it.source_id,
                id = it.source_id and it.id or nil, format = it.format, cover_url = it.cover_url,
                progress = math.floor((it.pct or 0) * 1000 + 0.5) / 1000, status = it.state, read_at = it.read_at },
        }
    end
    return books
end

--- Clave de un libro de la biblioteca en la nube: «libros/a.epub» o «estudio/Materia/a.pdf».
function Auto.key(store, it)
    local file = it.path:match("([^/]+)$")
    if store:isStudy() then return "estudio/" .. (it.subject or "General") .. "/" .. file end
    return "libros/" .. file
end

--- Guarda lo que dejó una sincronización: fichas de lo bajado y fecha.
function Auto.save(store, section, res)
    Removed.save(store, res, section)
    Progress.save(store, res)
    if res.queue_ops then res.queued = Queue.receive(store, res.queue_ops) end
    for _, d in ipairs(res.down) do
        local m = d.meta or {}
        store:addRecord(d.path, m, { label = m.format or (d.path:match("%.(%w+)$") or ""):upper() })
    end
    local all_last = store:get("cloud_last_by", {})
    all_last[section] = { time = os.time(), up = #res.up, down = #res.down, total = res.total }
    store:set("cloud_last_by", all_last)
end

function Auto.start(store, state, force)
    local conf = store:get("cloud")
    -- Solo con la laptop vinculada: nunca usa datos ni nubes de terceros sin pedirlo.
    if not conf or not conf.lector_id or state.syncing or not NetworkMgr:isConnected() then return end
    if not force and os.time() - (state.auto_last or 0) < MIN_GAP then return end
    state.auto_last = os.time()

    local sections = {}
    for _, section in ipairs({ "estudio", "libros" }) do
        local dir = store:downloadDir(section == "estudio" and "estudio" or "lectura")
        util.makePath(dir)
        sections[#sections + 1] = { name = section, dir = dir, books = Auto.books(store, section), rm = Removed.snapshot(store), prog = Progress.snapshot(store),
            queue = section == "estudio" and Queue.snapshot(store) or nil }
    end
    local device = Device.model or "Boox"
    state.syncing = true
    state.auto_job = Jobs.run(function()
        local out = {}
        for _, s in ipairs(sections) do
            -- cada sección por separado: si una falla, lo que logró la otra no se pierde
            local done, r = pcall(Cloud.sync, conf, s.dir, s.books, device, s.name, s.queue, s.rm, s.prog)
            out[s.name] = done and r or { error = tostring(r) }
        end
        return out
    end, function(res, err)
        state.syncing, state.auto_job = false, nil
        local w = state.widget
        local new_files, pages, marks, queued, failed, held = 0, 0, 0, 0, 0, 0
        if res then
            for _, s in ipairs(sections) do
                local r = res[s.name]
                if r.error then
                    logger.info("Biblioteca: sincronización automática de", s.name, "no disponible:", r.error)
                else
                    Auto.save(store, s.name, r)
                    new_files = new_files + #r.down + (r.updated or 0)
                    pages = pages + (r.positions and r.positions.received or 0)
                    marks = marks + (r.marks or 0)
                    queued = queued + (r.queued or 0)
                    failed = failed + #(r.failed or {})
                    held = held + #(r.removal and r.removal.held or {})
                end
            end
        else
            logger.info("Biblioteca: sincronización automática no disponible:", err)
        end
        if w and (new_files + pages + marks + queued > 0 or w.screen == "library") then
            w._lib = nil
            w:refresh("ui")
        end
        if failed > 0 then
            UIManager:show(Notification:new{
                text = string.format("No se pudieron sincronizar %d archivos; se reintentará", failed),
            })
        elseif held > 0 then
            UIManager:show(Notification:new{
                text = string.format("%d libros se quitaron en otro dispositivo. Revísalos en Ajustes › Nube › Papelera", held),
            })
        elseif new_files + pages + marks > 0 then
            UIManager:show(Notification:new{
                text = string.format("De tu laptop: %d archivos, %d páginas, %d subrayados", new_files, pages, marks),
            })
        end
    end)
end

local function checkQueue(store, state, conf, done)
    local snapshot = Queue.snapshot(store)
    state.queue_job = Jobs.run(function() return Cloud.syncQueue(conf, snapshot) end, function(res, err)
        state.queue_job = nil
        if res then
            conf.url = res.url -- se recuerda para no buscar la laptop cada vez
            local w = state.widget
            if Queue.receive(store, res.ops) > 0 and w then
                w:refresh("ui")
                UIManager:show(Notification:new{ text = "«Por leer» actualizada desde la laptop" })
            end
        end
        done(res ~= nil)
    end)
end

--- Mientras Biblioteca está abierta, mantiene «Por leer» al día con la laptop.
function Auto.watch(store, state)
    local conf = store:get("cloud")
    if not conf or not conf.lector_id then return end
    if state.watch then UIManager:unschedule(state.watch) end
    local wait = WATCH
    local function tick()
        if state.watch ~= tick or not state.widget then return end
        if state.syncing or state.queue_job or not NetworkMgr:isConnected() then
            return UIManager:scheduleIn(wait, tick)
        end
        checkQueue(store, state, conf, function(reached)
            wait = reached and WATCH or math.min(wait * 2, MAX_WAIT)
            UIManager:scheduleIn(wait, tick)
        end)
    end
    state.watch = tick
    UIManager:scheduleIn(5, tick)
end

--- Antes de abrir un documento: que la sincronización no escriba sus datos a la vez.
function Auto.cancel(state)
    if state.queue_job then
        state.queue_job:cancel()
        state.queue_job = nil
    end
    if state.watch then
        UIManager:unschedule(state.watch)
        state.watch = nil
    end
    if state.auto_job then
        state.auto_job:cancel()
        state.auto_job, state.syncing, state.auto_last = nil, false, nil
    end
end

return Auto
