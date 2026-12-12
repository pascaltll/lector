--[[--
Lápidas: borrar libros sin que la sincronización los resucite.

Nada destructivo viaja por la red: «borrar de todos» escribe una lápida en el
catálogo (`removed`) y el archivo en la nube se queda donde está. La papelera es
el conjunto de lápidas; restaurar es quitar la lápida. La laptop escribe las
suyas aparte (`quitados.json`). Ver docs/SYNC.md.

Estado de cada Boox (`rm`), que guarda el proceso principal y recibe una copia:
    applied   { clave = at }   lápidas ya atendidas aquí
    skip      { clave = true } quitados solo de este dispositivo
    pending   { {id, op = "remove"|"restore", key, at}, … } sin enviar todavía
    confirmed { clave = true } borrados retenidos que el usuario ya aprobó
Las claves son «libros/a.epub» o «estudio/Materia/a.pdf».

Casi todo aquí es puro (sin red ni disco) y se prueba por separado; solo `Removed.run` toca archivos.
--]]
local Removed = {}

Removed.MAX_AUTO = 5 -- borrados por sincronización sin pedir confirmación

local function empty(rm)
    rm = rm or {}
    return {
        applied = rm.applied or {}, skip = rm.skip or {},
        pending = rm.pending or {}, confirmed = rm.confirmed or {}, held = rm.held or {},
    }
end
Removed.empty = empty

--- Lápidas de una sección: nombre -> { at, by, source = "catalog"|"laptop" }.
-- Si ambos lados la tienen manda la de la laptop (no se puede restaurar desde la Boox).
function Removed.tombstones(catalog, laptop, section)
    local out, prefix = {}, section .. "/"
    local function add(map, source)
        for key, t in pairs(type(map) == "table" and map or {}) do
            if type(key) == "string" and key:sub(1, #prefix) == prefix and type(t) == "table" then
                out[key:sub(#prefix + 1)] = { at = tonumber(t.at) or 0, by = t.by, source = source }
            end
        end
    end
    add(catalog.removed, "catalog")
    add(laptop, "laptop")
    return out
end

--- Atiende las operaciones pendientes de la sección. Modifica `catalog.removed`.
-- remote: { nombre = tamaño } de lo que hay en la nube. Devuelve { done = {ids}, applied = {}, forget = {}, unrestorable = n }.
function Removed.applyOps(rm, catalog, section, remote, device, laptop)
    rm = empty(rm)
    if type(catalog.removed) ~= "table" then catalog.removed = {} end
    local out = { done = {}, applied = {}, forget = {}, unrestorable = 0 }
    local prefix = section .. "/"
    local ops = {}
    for _, op in ipairs(rm.pending) do
        if type(op.key) == "string" and op.key:sub(1, #prefix) == prefix then ops[#ops + 1] = op end
    end
    table.sort(ops, function(a, b) return (a.at or 0) < (b.at or 0) end) -- la última manda
    for _, op in ipairs(ops) do
        local name = op.key:sub(#prefix + 1)
        if op.op == "remove" then
            -- sin copia en la nube no hay nada que ocultar: otros dispositivos la subirán si la tienen
            if remote[name] then
                catalog.removed[op.key] = { at = op.at, by = device }
                out.applied[op.key] = op.at
            end
        elseif op.op == "restore" then
            if type(laptop) == "table" and laptop[op.key] then
                out.unrestorable = out.unrestorable + 1 -- la quitó la laptop: se recupera en Obsidian
            elseif type(catalog.removed[op.key]) == "table" and op.seen and tonumber(catalog.removed[op.key].at) ~= tonumber(op.seen) then
                -- otra Boox lo borró de nuevo después de lo que se vio al restaurar: la lápida nueva se queda
            else
                catalog.removed[op.key] = nil
                out.forget[#out.forget + 1] = op.key
            end
        end
        out.done[#out.done + 1] = op.id
    end
    return out
end

--- La laptop avisa (`altas.json`) cuando vuelve a poner un libro que tenía lápida de la Boox:
-- `{ clave = { tomb_at = hora de la lápida que vio } }`. Si coincide con la lápida actual, esa
-- lápida ya no vale y se quita. Se compara la hora **de la lápida**, no relojes de dos equipos.
-- Devuelve las claves que se quitaron.
function Removed.revive(catalog, section, altas)
    local out, prefix = {}, section .. "/"
    if type(catalog.removed) ~= "table" or type(altas) ~= "table" then return out end
    for key, t in pairs(catalog.removed) do
        local back = altas[key]
        if type(key) == "string" and key:sub(1, #prefix) == prefix and type(t) == "table"
           and type(back) == "table" and tonumber(back.tomb_at) == tonumber(t.at) then
            catalog.removed[key] = nil
            out[#out + 1] = key
        end
    end
    table.sort(out)
    return out
end

--- Decide qué hacer con cada lápida de la sección.
-- tombs: de Removed.tombstones; here: { nombre = true } lo que hay en la Boox;
-- remote: { nombre = tamaño } lo que hay en la nube.
-- Devuelve:
--   delete  nombres cuyo archivo local se borra
--   hold    borrados retenidos por pasar de MAX_AUTO
--   readd   nombres que se volvieron a añadir aquí (hay que quitar la lápida y subir)
--   applied { clave = at } lápidas atendidas
--   forget  claves de `applied` cuya lápida ya no existe
--   skipUp  nombres que no deben subirse; skipDown, los que no deben bajarse
function Removed.plan(tombs, here, remote, rm, section)
    rm = empty(rm)
    local plan = { delete = {}, hold = {}, readd = {}, applied = {}, forget = {}, unskip = {}, skipUp = {}, skipDown = {} }
    local names = {}
    for name in pairs(tombs) do names[#names + 1] = name end
    table.sort(names) -- mismo orden siempre: el tope de borrados es predecible
    local auto = 0
    for _, name in ipairs(names) do
        local t = tombs[name]
        local key = section .. "/" .. name
        plan.skipUp[name], plan.skipDown[name] = true, true
        if not here[name] then
            plan.applied[key] = t.at
        elseif rm.applied[key] == t.at then
            -- ya la atendí y el archivo está otra vez aquí: lo añadieron de nuevo
            if t.source == "catalog" then
                plan.readd[#plan.readd + 1] = name
                plan.skipUp[name], plan.skipDown[name] = nil, nil
            end -- si la lápida es de la laptop, se queda sin sincronizar
        elseif remote[name] or t.source == "laptop" then
            if rm.confirmed[key] then
                plan.delete[#plan.delete + 1] = name
                plan.applied[key] = t.at
            elseif auto < Removed.MAX_AUTO then
                auto = auto + 1
                plan.delete[#plan.delete + 1] = name
                plan.applied[key] = t.at
            else
                plan.hold[#plan.hold + 1] = name
            end
        end -- sin copia en la nube se conserva: es la única que existe
    end
    local prefix = section .. "/"
    for key in pairs(rm.applied) do
        if key:sub(1, #prefix) == prefix and not tombs[key:sub(#prefix + 1)] then plan.forget[#plan.forget + 1] = key end
    end
    -- quitados solo aquí: si el archivo reapareció (lo bajaron a mano), ya no cuenta
    for key in pairs(rm.skip) do
        if key:sub(1, #prefix) == prefix then
            local name = key:sub(#prefix + 1)
            if here[name] then plan.unskip[#plan.unskip + 1] = key else plan.skipDown[name] = true end
        end
    end
    return plan
end

--- Un paso completo de la sincronización: atiende las operaciones pendientes, decide y borra
-- los archivos locales que otro dispositivo (o la laptop) quitó. Modifica `catalog.removed`.
-- `local_books` = { {name, path}… }; `remote` = { nombre = tamaño }; `laptop` = quitados.json.
-- Devuelve el plan (ver Removed.plan), los nombres ya borrados `gone` y lo que hay que guardar
-- en esta Boox (`removal`, para Removed.save). Es lo único de este módulo que toca el disco.
function Removed.run(rm, catalog, section, local_books, remote, device, laptop, altas)
    local ops = Removed.applyOps(rm, catalog, section, remote, device, laptop)
    local revived = Removed.revive(catalog, section, altas)
    local present, paths = {}, {}
    for _, b in ipairs(local_books) do present[b.name] = true; paths[b.name] = b.path end
    local plan = Removed.plan(Removed.tombstones(catalog, laptop, section), present, remote, empty(rm), section)

    local prefix = section .. "/"
    local gone, deleted = {}, {}
    for _, name in ipairs(plan.delete) do
        if os.remove(paths[name]) then
            gone[name] = true
            deleted[#deleted + 1] = paths[name]
        else
            plan.applied[prefix .. name] = nil -- no se pudo borrar: se reintenta
        end
    end
    for _, name in ipairs(plan.readd) do catalog.removed[prefix .. name] = nil end

    local applied, forget = ops.applied, ops.forget
    for _, key in ipairs(revived) do forget[#forget + 1] = key end
    for key, at in pairs(plan.applied) do applied[key] = at end
    for _, key in ipairs(plan.forget) do forget[#forget + 1] = key end
    return plan, gone, { done = ops.done, applied = applied, forget = forget, unskip = plan.unskip,
        deleted = deleted, held = plan.hold, readded = plan.readd, unrestorable = ops.unrestorable }
end

---------------------------------------------------------------- estado en la Boox
local KEY = "removed_state"

--- Copia del estado para pasarlo a la sincronización (que corre en otro proceso).
function Removed.snapshot(store)
    local rm = empty(store:get(KEY, {}))
    return rm
end

local function append(store, op, key)
    local rm = empty(store:get(KEY, {}))
    local at = os.time()
    rm.pending[#rm.pending + 1] = { id = at .. ":" .. #rm.pending .. ":" .. key, op = op, key = key, at = at }
    return rm
end

--- «Borrar de todos»: anota la operación (se envía en la próxima sincronización).
function Removed.removeEverywhere(store, key)
    local rm = append(store, "remove", key)
    rm.applied[key] = rm.pending[#rm.pending].at -- si el archivo vuelve a aparecer aquí, es una alta nueva
    rm.skip[key] = nil
    store:set(KEY, rm)
end

--- «Quitar de este dispositivo»: no se vuelve a bajar.
function Removed.removeHere(store, key)
    local rm = empty(store:get(KEY, {}))
    rm.skip[key] = true
    store:set(KEY, rm)
end

--- «Volver a bajar» un libro quitado solo de aquí.
function Removed.bringBack(store, key)
    local rm = empty(store:get(KEY, {}))
    rm.skip[key] = nil
    store:set(KEY, rm)
end

--- Restaurar una lápida (se envía en la próxima sincronización).
-- `seen` = hora de la lápida que la persona vio en la papelera: si otra Boox borra de nuevo antes de
-- que esto llegue, esa lápida es otra y se queda (se compara la hora de la lápida, no relojes distintos).
function Removed.restore(store, key, seen)
    local rm = append(store, "restore", key)
    rm.pending[#rm.pending].seen = seen
    rm.applied[key] = nil
    store:set(KEY, rm)
end

--- Aprueba un borrado retenido: la próxima sincronización lo aplica.
function Removed.confirm(store, key)
    local rm = empty(store:get(KEY, {}))
    rm.confirmed[key] = true
    store:set(KEY, rm)
end

--- Los libros quitados solo de aquí, como lista de claves.
function Removed.skipped(store)
    local out = {}
    for key in pairs(empty(store:get(KEY, {})).skip) do out[#out + 1] = key end
    table.sort(out)
    return out
end

--- Borrados retenidos (por pasar del tope) pendientes de que el usuario los apruebe.
function Removed.held(store)
    local out = {}
    for key in pairs(empty(store:get(KEY, {})).held or {}) do out[#out + 1] = key end
    table.sort(out)
    return out
end

--- Guarda lo que devolvió una sincronización de `section` (`res` = resultado de Cloud.sync).
-- Devuelve cuántos archivos locales se borraron.
function Removed.save(store, res, section)
    local r = res and res.removal
    if not r then return 0 end
    local rm = empty(store:get(KEY, {}))
    local done = {}
    for _, id in ipairs(r.done or {}) do done[id] = true end
    local pending = {}
    for _, op in ipairs(rm.pending) do
        if not done[op.id] then pending[#pending + 1] = op end
    end
    rm.pending = pending
    local prefix = (section or "") .. "/"
    rm.held = rm.held or {}
    for key in pairs(rm.held) do
        if key:sub(1, #prefix) == prefix then rm.held[key] = nil end
    end
    for _, name in ipairs(r.held or {}) do rm.held[prefix .. name] = true end
    for key, at in pairs(r.applied or {}) do rm.applied[key] = at; rm.confirmed[key] = nil end
    for _, key in ipairs(r.forget or {}) do rm.applied[key] = nil; rm.confirmed[key] = nil end
    for _, key in ipairs(r.unskip or {}) do rm.skip[key] = nil end
    store:set(KEY, rm)
    for _, path in ipairs(r.deleted or {}) do store:removeRecord(path) end
    return #(r.deleted or {})
end

return Removed
