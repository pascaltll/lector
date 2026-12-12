--[[--
Progreso de lectura entre dispositivos: gana lo leído más recientemente.

Cada entrada del catálogo guarda `progress`, `status`, `read_at` (hora de lectura),
`read_on` (nombre del dispositivo, para mostrar) y `read_by` (id único de la Boox).

- Se sube solo si aquí **te moviste** desde lo último acordado: abrir un libro en el
  0 % no pisa el 80 % que dejaste en otro lado.
- Lo que otro dispositivo leyó después no se aplica en silencio: queda como
  *oferta* y al abrir el libro se pregunta «continuar en el N %».

Estado de cada Boox (`state[clave] = { progress = milésimas, remote_at }`) = lo último
acordado. Lo guarda el proceso principal y la sincronización recibe una copia.
La parte de decidir es pura y se prueba por separado; ver docs/SYNC.md.
--]]
local Progress = {}

Progress.THRESHOLD = 0.03 -- diferencia mínima para molestar con una pregunta
local MOVED = 0.005       -- por debajo de esto no cuenta como «te moviste» (KOReader recalcula el %)

local function permille(p) return math.floor((tonumber(p) or 0) * 1000 + 0.5) end

--- Decide qué hacer con un libro.
-- state  = lo acordado { progress, remote_at } o nil
-- mine   = { progress (0..1), at } si se ha leído aquí, o nil
-- theirs = { progress, at, by } lo que dice el catálogo, o nil
-- Devuelve "publish" (subir lo mío), "offer" (otro leyó después y la diferencia es
-- grande), "seen" (otro leyó después pero da igual: solo se anota) o nil.
function Progress.decide(state, mine, theirs, device_id)
    local agreed = state and state.progress or 0
    local seen_at = state and state.remote_at or 0
    local remote_new = theirs ~= nil and theirs.by ~= device_id and (theirs.at or 0) > seen_at
    local local_new = mine ~= nil and math.abs(permille(mine.progress) - agreed) >= MOVED * 1000
    if local_new and (not remote_new or mine.at >= theirs.at) then return "publish" end
    if remote_new then
        local diff = math.abs((theirs.progress or 0) - (mine and mine.progress or 0))
        return diff >= Progress.THRESHOLD and "offer" or "seen"
    end
end

--- Aplica la decisión a cada libro de la sección. Modifica `entry` (la ficha del catálogo).
-- `skew`: segundos que se adelanta el servidor respecto de esta Boox (ver Dav.skew).
-- Devuelve { updates = {clave = estado}, offers = {ruta = oferta}, checked = {rutas}, published = n }.
function Progress.run(prog, books, catalog_books, section, device, skew)
    local out = { updates = {}, offers = {}, checked = {}, published = 0 }
    local state = prog.state or {}
    for _, b in ipairs(books) do
        local key = section .. "/" .. b.name
        local entry = catalog_books[b.name]
        if entry then
            local at = tonumber(b.meta.read_at) or 0
            if at > 0 then at = at + (skew or 0) end -- a la hora del servidor, que es la de todos
            local mine = at > 0 and { progress = b.meta.progress or 0, at = at } or nil
            local theirs = tonumber(entry.read_at) and { progress = entry.progress or 0, at = entry.read_at, by = entry.read_by } or nil
            local action = Progress.decide(state[key], mine, theirs, prog.device_id)
            out.checked[#out.checked + 1] = b.path
            local seen = math.max(state[key] and state[key].remote_at or 0, theirs and theirs.at or 0)
            if action == "publish" then
                entry.progress, entry.status = b.meta.progress, b.meta.status
                entry.read_at, entry.read_on, entry.read_by = mine.at, device, prog.device_id
                out.updates[key] = { progress = permille(mine.progress), remote_at = mine.at }
                out.published = out.published + 1
            elseif action == "offer" then
                out.offers[b.path] = { key = key, progress = theirs.progress, at = theirs.at, on = entry.read_on }
            elseif action == "seen" then
                out.updates[key] = { progress = state[key] and state[key].progress or permille(mine and mine.progress or 0),
                    remote_at = seen }
            end
        end
    end
    return out
end

---------------------------------------------------------------- estado en la Boox
local STATE, OFFERS, ID = "progress_state", "progress_offers", "device_id"

--- «hace un momento / hace 3 h / hace 2 días».
function Progress.ago(at)
    local d = os.time() - at
    if d < 3600 then return "hace un momento" end
    if d < 86400 then return string.format("hace %d h", math.floor(d / 3600)) end
    return string.format("hace %d días", math.floor(d / 86400))
end

--- Identificador único de esta Boox (dos del mismo modelo se llaman igual).
function Progress.deviceId(store)
    local id = store:get(ID)
    if not id then
        math.randomseed(os.time() + math.floor(os.clock() * 1e6))
        id = string.format("%08x%08x", math.random(0, 0x7fffffff), math.random(0, 0x7fffffff))
        store:set(ID, id)
    end
    return id
end

function Progress.snapshot(store)
    return { state = store:get(STATE, {}), device_id = Progress.deviceId(store) }
end

--- Guarda lo que devolvió una sincronización (`res` = resultado de Cloud.sync).
function Progress.save(store, res)
    local r = res and res.progress
    if not r then return end
    local state, offers = store:get(STATE, {}), store:get(OFFERS, {})
    for key, s in pairs(r.updates or {}) do state[key] = s end
    for _, path in ipairs(r.checked or {}) do offers[path] = nil end
    for path, offer in pairs(r.offers or {}) do offers[path] = offer end
    store:set(STATE, state)
    store:set(OFFERS, offers)
end

--- Oferta pendiente de un libro, o nil.
function Progress.offer(store, path)
    return store:get(OFFERS, {})[path]
end

--- Quita la oferta y anota la respuesta: lo acordado pasa a ser `progress`.
function Progress.answer(store, path, progress)
    local state, offers = store:get(STATE, {}), store:get(OFFERS, {})
    local offer = offers[path]
    if not offer then return end
    state[offer.key] = { progress = permille(progress), remote_at = offer.at }
    offers[path] = nil
    store:set(STATE, state)
    store:set(OFFERS, offers)
end

return Progress
