-- Recorridos al azar: una semilla produce siempre la misma secuencia de acciones (usuarios que
-- añaden, borran, leen y subrayan en varias Boox y en la laptop; redes que fallan; laptop apagada;
-- relojes desfasados). Al terminar todo se asienta y se exigen los invariantes. Si falla, el
-- mensaje trae la semilla y las acciones, para repetirlo con:  SEMILLA=n luajit simulacion.lua azar
return function(run, World, seeds)
    local is = World.is
    local function pick(t) return t[math.random(#t)] end
    local function keys(t) local o = {} for k in pairs(t) do o[#o + 1] = k end table.sort(o) return o end
    local SUBJECTS = { "General", "Física", "Cálculo & Álgebra" }
    local only = tonumber(os.getenv("SEMILLA") or "")

    local function walk(seed, mode, steps)
        local opts = { mode = mode, overwrite = (mode == "nube"), check = { queue = false } }
        run(string.format("semilla %d (%s, %d acciones)", seed, mode, steps), opts, function(w, expect)
            math.randomseed(seed)
            local devices = {
                w:device("A"), w:device("B", { offset = (os.getenv("SINRELOJ") and 0) or pick({ 0, 0, 90, 10800, -18000 }) }), w:device("C", { offset = (os.getenv("SINRELOJ") and 0) or pick({ 0, -3600, 25200 }) }),
            }
            local counter, log = 0, {}
            w.actionLog = log
            local function say(fmt, ...) log[#log + 1] = string.format(fmt, ...) end
            local function newKey(pdf)
                counter = counter + 1
                if math.random() < 0.5 then return string.format("libros/L%d.%s", counter, pdf and "pdf" or "epub") end
                return string.format("estudio/%s/E%d.%s", pick(SUBJECTS), counter, pdf and "pdf" or (math.random() < 0.7 and "pdf" or "epub"))
            end
            local function aliveKeys() return keys(w.model.alive) end
            local function inCloudAlive() local o = {} for _, k in ipairs(aliveKeys()) do if w:inCloud(k) then o[#o + 1] = k end end return o end
            local function holders(key) local o = {} for _, d in ipairs(devices) do if d:has(key) then o[#o + 1] = d end end return o end
            local laptop = (mode == "laptop")
            local function syncSome(d)
                local fault = math.random()
                local how = laptop and "auto" or pick({ "manual:libros", "manual:estudio" })
                if fault < 0.10 then d.net = "off"; say("sync %s sin wifi", d.name)
                elseif fault < 0.18 then d.net = "unreachable"; say("sync %s con red caída", d.name)
                elseif fault < 0.26 and laptop then w.laptopOn = false; say("sync %s con la laptop apagada", d.name)
                elseif fault < 0.40 then
                    local kind = pick({ "503", "429", "500", "corte", "cuerpo", "412" })
                    local target = pick({ is("GET", "biblioteca%.json$"), is("PUT", "biblioteca%.json$"), is("PROPFIND", "."), is("PUT", "%.%w+$"),
                        is("GET", "%.epub$"), is("GET", "%.pdf$"), is("GET", "quitados%.json$"), is("GET", "marcas%.json$"), is("GET", "laptop%.json$"), is("MKCOL", ".") })
                    if kind == "cuerpo" and target ~= nil then target = pick({ is("GET", "biblioteca%.json$"), is("PROPFIND", "."), is("GET", "quitados%.json$"), is("GET", "marcas%.json$") }) end -- un PUT que miente con 200 no se puede detectar
                    w:fail(target, kind, math.random(1, 2))
                    say("sync %s con fallo %s", d.name, kind)
                elseif fault < 0.48 then
                    local other = pick(devices)
                    if other ~= d then
                        local busy = false
                        w.faults[#w.faults + 1] = function(r)
                            if not busy and r.method == "PUT" and r.url:match("biblioteca%.json$") then busy = true; other:sync(laptop and "auto" or "manual:libros") end
                            return nil
                        end
                        say("sync %s con %s escribiendo en medio", d.name, other.name)
                    end
                else say("sync %s", d.name) end
                d:sync(how)
                d.net = "on"; w.laptopOn = true; w:clearFaults()
            end

            local actions = {
                { 12, function() local d = pick(devices); local k = newKey(math.random() < 0.4); d:add(k); say("%s añade %s", d.name, k) end },
                { 6, function() if not laptop then return end local k = newKey(math.random() < 0.4); w:laptopAdd(k); say("laptop añade %s", k) end },
                { 26, function() syncSome(pick(devices)) end },
                { 10, function()
                    local d = pick(devices); local own = d:keys(); if #own == 0 then return end
                    local k = pick(own); d:read(k, math.random(2, 98) / 100); say("%s lee %s a %.2f", d.name, k, d.reading[k].pct)
                end },
                { 5, function()
                    local d = pick(devices); local own = {}
                    for _, k in ipairs(d:keys()) do if w:inCloud(k) then own[#own + 1] = k end end
                    if #own == 0 then return end
                    local k = pick(own); d:removeHere(k); say("%s quita solo de aquí %s", d.name, k)
                end },
                { 3, function()
                    local d = pick(devices); local skipped = {}
                    for key in pairs(w.model.skip) do local n, k = key:match("^(%w+)|(.+)$"); if n == d.name and w.model.alive[k] then skipped[#skipped + 1] = k end end
                    table.sort(skipped); if #skipped == 0 then return end
                    local k = pick(skipped); d:bringBack(k); say("%s vuelve a bajar %s", d.name, k)
                end },
                { 5, function()
                    local cand = inCloudAlive(); if #cand == 0 then return end
                    local k = pick(cand); local hs = holders(k); if #hs == 0 then return end -- solo borra de todos quien lo tiene
                    local d = pick(hs)
                    d:removeEverywhere(k); say("%s borra de todos %s", d.name, k)
                end },
                { 3, function()
                    local dead = {}
                    local trash = w:catalog().removed or {} -- solo se restaura lo que la papelera de la nube ya muestra
                    for k, why in pairs(w.model.dead) do if why == "boox" and w:inCloud(k) and trash[k] then dead[#dead + 1] = k end end
                    table.sort(dead); if #dead == 0 then return end
                    local k = pick(dead); local d = pick(devices); d:restore(k); say("%s restaura %s", d.name, k)
                end },
                { 4, function()
                    if not laptop then return end
                    local cand = inCloudAlive(); if #cand == 0 then return end
                    local k = pick(cand); w:laptopDelete(k); say("laptop borra %s", k)
                end },
                { 2, function()
                    if not laptop then return end
                    local cand = inCloudAlive(); if #cand == 0 then return end
                    local k = pick(cand); w:laptopDeleteOutside(k); w:laptopOpen(); say("laptop borra fuera de Obsidian %s y lo abre", k)
                end },
                { 2, function()
                    if not laptop then return end
                    local dead = {}
                    local trash = w:catalog().removed or {} -- si la lápida aún no llegó a la nube, borrar en la Boox y volver a poner en la laptop se cruzan (gana el borrado)
                    local function pending(k)
                        for _, d in ipairs(devices) do
                            for _, op in ipairs((d.store:get("removed_state", {}).pending) or {}) do if op.key == k then return true end end
                        end
                        return false
                    end
                    for k, why in pairs(w.model.dead) do if (why == "laptop" or trash[k]) and not pending(k) then dead[#dead + 1] = k end end
                    table.sort(dead); if #dead == 0 then return end
                    local k = pick(dead); w:laptopAdd(k); say("laptop vuelve a poner %s", k)
                end },
                { 2, function()
                    if not laptop then return end
                    local cand = inCloudAlive(); if #cand == 0 then return end
                    local k = pick(cand); local new = newKey(k:match("%.pdf$") ~= nil):gsub("%.%w+$", "") .. "." .. k:match("%.(%w+)$")
                    w:laptopRename(k, new); say("laptop renombra %s -> %s", k, new)
                end },
                { 3, function()
                    if not laptop then return end
                    local pdfs = {}
                    for _, k in ipairs(inCloudAlive()) do if k:match("%.pdf$") then pdfs[#pdfs + 1] = k end end
                    if #pdfs == 0 then return end
                    local k = pick(pdfs); w:laptopReadPage(k, math.random(1, 90)); say("laptop lee %s", k)
                end },
                { 4, function()
                    if not laptop then return end
                    local d = pick(devices); local pdfs = {}
                    for _, k in ipairs(d:keys()) do
                        if k:match("%.pdf$") and w:inCloud(k) and (not w.model.owner or not w.model.owner[k] or w.model.owner[k] == d.name) then pdfs[#pdfs + 1] = k end
                    end
                    if #pdfs == 0 then return end
                    local k = pick(pdfs); d:highlight(k, math.random(1, 50)); say("%s subraya %s", d.name, k)
                end },
                { 2, function()
                    if not laptop or not w.model.owner then return end
                    for _, k in ipairs(keys(w.model.owner)) do
                        local d = w.devices[w.model.owner[k]]
                        if d:has(k) then
                            local own = 0
                            for _, a in ipairs(d:annotations(k)) do if not a.lector_id then own = own + 1 end end
                            if own > 0 then d:eraseHighlight(k, 1); say("%s borra un subrayado propio de %s", d.name, k); return end
                        end
                    end
                end },
                { 3, function()
                    if not laptop then return end
                    local pdfs = {}
                    for _, k in ipairs(inCloudAlive()) do if k:match("%.pdf$") then pdfs[#pdfs + 1] = k end end
                    if #pdfs == 0 then return end
                    counter = counter + 1
                    local k = pick(pdfs); w:laptopMark(k, "m" .. counter, math.random(1, 50)); say("laptop subraya %s (m%d)", k, counter)
                end },
                { 1, function()
                    if not laptop then return end
                    for _, k in ipairs(keys(w.model.marks)) do
                        local ids = keys(w.model.marks[k])
                        if #ids > 0 and w.model.alive[k] then w:laptopUnmark(k, ids[1]); say("laptop quita el subrayado %s de %s", ids[1], k); return end
                    end
                end },
                { 3, function()
                    if not laptop then return end
                    local d = pick(devices); local cand = {}
                    for _, k in ipairs(d:keys()) do if k:match("^estudio/") and w:inCloud(k) then cand[#cand + 1] = k end end
                    if #cand == 0 then return end
                    local k = pick(cand); d:queueAdd(k); say("%s agrega «Por leer» %s", d.name, k)
                end },
                { 2, function()
                    if not laptop then return end
                    local cand = {}
                    for _, k in ipairs(inCloudAlive()) do if k:match("^estudio/") then cand[#cand + 1] = k end end
                    if #cand == 0 then return end
                    local k = pick(cand); w:laptopQueue("agregar", k); say("laptop agrega «Por leer» %s", k)
                end },
                { 1, function()
                    if not laptop then return end
                    local q = keys(w.model.queue or {}); if #q == 0 then return end
                    local k = pick(q); w:laptopQueue("quitar", k); say("laptop quita «Por leer» %s", k)
                end },
                { 4, function() local s = math.random(30, 4000); w:tick(s); say("pasan %d s", s) end },
            }
            local total = 0
            for _, a in ipairs(actions) do total = total + a[1] end
            for _ = 1, steps do
                local n = math.random(total)
                for _, a in ipairs(actions) do
                    n = n - a[1]
                    if n <= 0 then a[2](); break end
                end
            end
            say("-- todo se asienta")
            local ok, err = pcall(function() w:settle(5) end)
            expect(ok, "settle falló: " .. tostring(err))
            local problems = require("invariantes").check(w, { progress = true, queue = false }) -- «Por leer» con varias Boox: límite conocido (ver SYNC.md)
            if #problems > 0 then
                for _, p in ipairs(problems) do expect(false, p) end
                expect(false, "acciones: " .. table.concat(log, " | "))
            end
            -- ya se verificó aquí: que el corredor no lo repita con otros chequeos
            w.checked = true
        end)
    end

    local steps = tonumber(os.getenv("ACCIONES") or 40)
    if only then walk(only, os.getenv("MODO") or "laptop", steps) return end
    for seed = tonumber(os.getenv("DESDE") or 1), seeds do
        if (seed % (tonumber(os.getenv("PARTES") or 1))) == (tonumber(os.getenv("PARTE") or 0)) then
            walk(seed, (seed % 5 == 0) and "nube" or "laptop", steps)
        end
    end
end
