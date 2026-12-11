--[[--
Trae a KOReader los subrayados hechos en NeoReader (el lector de Boox). La app
Biblioteca los deja en koreader/biblioteca_neoreader_marcas.json.

En un PDF se añaden al documento (con `neo_id`) y de ahí viajan a la laptop como
los demás. En un EPUB no hay forma de situarlos: se envía su texto a la laptop.
Es en un solo sentido: en NeoReader no se escribe nada.
--]]
local Neo = {}

local function full(path) return (path:gsub("^/sdcard/", "/storage/emulated/0/")) end

-- El mismo subrayado puede estar dos veces en NeoReader (un libro que se movió).
local function signature(page, text) return "=" .. tostring(page) .. "|" .. (text or "") end

-- NeoReader guarda el color como número ARGB: se busca el más parecido de KOReader.
local COLORS = {
    yellow = { 255, 255, 0 }, orange = { 255, 150, 0 }, red = { 255, 60, 60 }, green = { 0, 190, 60 },
    cyan = { 0, 230, 230 }, blue = { 40, 100, 255 }, purple = { 200, 40, 255 }, gray = { 150, 150, 150 },
}
function Neo.color(argb)
    local n = (tonumber(argb) or 0) % 0x1000000
    local r, g, b = math.floor(n / 0x10000), math.floor(n / 0x100) % 0x100, n % 0x100
    local best, distance = "yellow", math.huge
    for name, c in pairs(COLORS) do
        local d = (r - c[1]) ^ 2 + (g - c[2]) ^ 2 + (b - c[3]) ^ 2
        if d < distance then best, distance = name, d end
    end
    return best
end

local function date(ms) return os.date("%Y-%m-%d %H:%M:%S", math.floor((tonumber(ms) or 0) / 1000)) end

--- Pone al día un PDF. `state.seen` = { id = nota ya traída }: lo que borres aquí
-- o en la laptop no vuelve. Modifica `annotations`; devuelve cuántos cambiaron.
function Neo.merge(annotations, list, state, tracked, pages)
    if not tracked then state.seen = {} end
    state.seen = state.seen or {}
    local listed, here, changed = {}, {}, 0
    for _, m in ipairs(list) do listed[m.id] = true end
    -- lo que borraste en NeoReader
    for i = #annotations, 1, -1 do
        local id = annotations[i].neo_id
        if id and not listed[id] then
            state.seen[signature(annotations[i].page, annotations[i].text)] = nil
            table.remove(annotations, i)
            changed = changed + 1
        end
    end
    for _, a in ipairs(annotations) do
        if a.neo_id then here[a.neo_id] = a end
    end
    for _, m in ipairs(list) do
        local boxes = m.boxes
        local note = type(m.note) == "string" and m.note or ""
        if type(m.id) == "string" and type(m.page) == "number" and boxes and boxes[1]
            and (not pages or m.page <= pages) then
            local old = here[m.id]
            if old and state.seen[m.id] ~= note then
                old.note = note ~= "" and note or nil
                changed = changed + 1
            elseif not old and state.seen[m.id] == nil and not state.seen[signature(m.page, m.text)] then
                local first, last = boxes[1], boxes[#boxes]
                annotations[#annotations + 1] = {
                    neo_id = m.id, page = m.page, pageno = m.page, drawer = "lighten",
                    color = Neo.color(m.color), datetime = date(m.time),
                    text = m.text or "", note = note ~= "" and note or nil, pboxes = boxes,
                    pos0 = { page = m.page, x = first.x + 1, y = first.y + first.h / 2, zoom = 1, rotation = 0,
                        lector_boxes = boxes },
                    pos1 = { page = m.page, x = last.x + last.w - 1, y = last.y + last.h / 2, zoom = 1, rotation = 0 },
                }
                changed = changed + 1
            end
            -- una copia repetida no se marca: ocupa el sitio si la otra desaparece
            if old or state.seen[m.id] ~= nil or not state.seen[signature(m.page, m.text)] then
                state.seen[m.id] = note
                state.seen[signature(m.page, m.text)] = true
            end
        end
    end
    if changed > 0 then -- KOReader las espera en orden de lectura
        table.sort(annotations, function(a, b)
            if type(a.page) ~= "number" or type(b.page) ~= "number" then return false end
            if a.page ~= b.page then return a.page < b.page end
            return ((a.pos0 or {}).y or 0) < ((b.pos0 or {}).y or 0)
        end)
    end
    return changed
end

local function dataFile(name)
    return require("datastorage"):getDataDir() .. "/" .. name
end

local function readJson(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local ok, data = pcall(require("rapidjson").decode, f:read("*a"))
    f:close()
    return ok and type(data) == "table" and data or nil
end

--- Pasa lo apuntado bajo la ruta vieja de un archivo a la nueva. `moves` = { vieja = nueva }.
-- `join(a, b)` decide qué queda si había algo en las dos.
function Neo.relocate(data, moves, join)
    local out = {}
    for path, value in pairs(data) do
        local now = moves[full(path)] or full(path)
        if out[now] == nil then out[now] = value else out[now] = join(out[now], value) end
    end
    return out
end

--- Los archivos que se cambiaron de carpeta: NeoReader los sigue recordando donde estaban.
function Neo.moves()
    return readJson(dataFile("biblioteca_movidos.json")) or {}
end

--- Todo lo copiado de NeoReader, por ruta. nil si la app aún no ha dejado nada.
function Neo.load()
    local data = readJson(dataFile("biblioteca_neoreader_marcas.json"))
    if not data then return nil end
    return Neo.relocate(data, Neo.moves(), function(a, b)
        local both = {}
        for _, m in ipairs(a) do both[#both + 1] = m end
        for _, m in ipairs(b) do both[#both + 1] = m end
        return both
    end)
end

--- Los de un libro sin páginas fijas, como los espera la laptop.
function Neo.textMarks(path, all)
    local out, done = {}, {}
    for _, m in ipairs(((all or Neo.load()) or {})[full(path)] or {}) do
        if m.text and m.text ~= "" and not done[signature(m.page, m.text)] then
            done[signature(m.page, m.text)] = true
            out[#out + 1] = { page = m.page, text = m.text, note = m.note ~= "" and m.note or nil, datetime = date(m.time) }
        end
    end
    return out
end

local function stateFile() return require("datastorage"):getSettingsDir() .. "/biblioteca_neo.json" end

local function saveStates(states)
    local out = io.open(stateFile(), "w")
    if out then
        out:write(require("rapidjson").encode(states))
        out:close()
    end
end

--- Actualiza los PDF de la lista (sin abrirlos). Devuelve cuántos subrayados cambiaron.
function Neo.run(local_books)
    local all = Neo.load()
    if not all then return 0 end
    local DocSettings = require("docsettings")
    local states = readJson(stateFile()) or {}
    local total = 0
    for _, b in ipairs(local_books) do
        local path = full(b.path)
        local list = all[path]
        if b.name:lower():match("%.pdf$") and (list or states[path]) then
            local ds = DocSettings:open(b.path)
            local annotations = ds:readSetting("annotations") or {}
            local state = type(states[path]) == "table" and states[path] or {}
            local tracked = ds:readSetting("biblioteca_neo") == true
            local n = Neo.merge(annotations, list or {}, state, tracked, ds:readSetting("doc_pages"))
            if n > 0 or not tracked then
                ds:saveSetting("annotations", annotations)
                ds:saveSetting("biblioteca_neo", true)
                ds:flush()
                total = total + n
            end
            states[path] = state
        end
    end
    saveStates(states)
    return total
end

--- Lo mismo para el PDF que se acaba de abrir en KOReader.
function Neo.opened(ui)
    local path = ui.document and ui.document.file
    if not path or not path:lower():match("%.pdf$") then return 0 end
    path = full(path)
    local all = Neo.load()
    if not all then return 0 end
    local states = readJson(stateFile()) or {}
    if not all[path] and not states[path] then return 0 end
    local state = type(states[path]) == "table" and states[path] or {}
    local tracked = ui.doc_settings:readSetting("biblioteca_neo") == true
    local n = Neo.merge(ui.annotation.annotations, all[path] or {}, state, tracked, ui.document:getPageCount())
    if n > 0 or not tracked then
        ui.doc_settings:saveSetting("biblioteca_neo", true)
        ui:saveSettings()
        ui.view:resetHighlightBoxesCache()
        require("ui/uimanager"):setDirty(ui.dialog, "ui")
    end
    states[path] = state
    saveStates(states)
    return n
end

return Neo
