--[[--
La lista «Por leer», compartida con la laptop.

La Boox guarda la lista y la publica en biblioteca.json (`queue`). La laptop pide
cambios en porleer.json ("agregar" o "quitar"); cada uno se aplica una sola vez y
se anota en `queue_applied` para que la laptop deje de pedirlo.
--]]
local Queue = {}

--- Aplica los cambios de la laptop que aún no se aplicaron. Modifica `list` y
-- devuelve la lista, los ids ya atendidos y cuántos cambios hubo.
function Queue.apply(list, ops, applied)
    local done, changed = {}, 0
    for _, op in ipairs(ops) do
        if op.id then
            done[op.id] = true
            if not applied[op.id] then
                if op.op == "quitar" then
                    for i = #list, 1, -1 do
                        -- si se volvió a agregar aquí después, se queda
                        if list[i].key == op.key and (list[i].added or 0) <= (op.time or 0) then
                            table.remove(list, i)
                            changed = changed + 1
                        end
                    end
                elseif op.op == "agregar" and op.doc and op.key then
                    local there = false
                    for _, e in ipairs(list) do
                        if e.key == op.key or e.doc == op.doc then there = true end
                    end
                    if not there then
                        list[#list + 1] = {
                            key = op.key, doc = op.doc, subject = op.subject, prio = "primero", added = op.time,
                            book = { title = op.title, authors = op.authors, id = op.doc },
                        }
                        changed = changed + 1
                    end
                end
            end
        end
    end
    return list, done, changed
end

--- Lo que se publica para la laptop.
function Queue.publish(list)
    local out = {}
    for _, e in ipairs(list) do
        local b = e.book or {}
        out[#out + 1] = {
            key = e.key, title = b.title, authors = type(b.authors) == "string" and b.authors or nil,
            year = b.year and tostring(b.year) or nil, subject = e.subject, prio = e.prio,
            added = e.added, doc = e.doc,
        }
    end
    return out
end

--- Copia de la lista, anotando en cada elemento qué documento descargado es.
function Queue.snapshot(store)
    local root = store:studyDir() .. "/"
    local list = {}
    for _, e in ipairs(store:queue()) do
        local copy = {}
        for k, v in pairs(e) do copy[k] = v end
        local path = e.book and store:findRecord(e.book)
        if not copy.doc and path and path:sub(1, #root) == root and path:sub(#root + 1):find("/") then
            copy.doc = "estudio/" .. path:sub(#root + 1)
        end
        list[#list + 1] = copy
    end
    return { list = list, applied = store:get("queue_applied", {}) }
end

--- Guarda en la Boox los cambios que llegaron. Devuelve cuántos fueron.
local function sameKeys(a, b)
    for k in pairs(a) do if b[k] == nil then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function Queue.receive(store, ops)
    local now = Queue.snapshot(store)
    local list, done, changed = Queue.apply(now.list, ops, now.applied)
    if changed > 0 then store:set("queue", list) end
    -- guardar escribe todo el archivo de ajustes: solo si hay algo nuevo (se llama cada 20 s)
    if not sameKeys(done, now.applied or {}) then store:set("queue_applied", done) end
    return changed
end

return Queue
