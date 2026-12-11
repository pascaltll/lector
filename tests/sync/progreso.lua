-- Pruebas del progreso de lectura entre dispositivos (gana lo más reciente).
return function(E)
    local Cloud, conf, sh = E.Cloud, E.conf, E.sh
    local Progress = require("biblioteca_progress")
    local base, srv = E.ROOT, arg[4]
    local fails, total = 0, 0
    local function check(cond, label) total = total + 1; if not cond then fails = fails + 1; print("  FALLA: " .. label) else print("  ok: " .. label) end end
    local function write(p, t) local f = io.open(p, "w"); f:write(t or "x"); f:close() end
    local function catalog() local f = io.open(srv .. "/dav/Biblioteca/biblioteca.json"); local j = require("json").decode(f:read("*a")); f:close(); return j end

    local function device(name)
        local d = { name = name, dir = base .. "/" .. name, data = {}, reading = {} }
        os.execute("rm -rf '" .. d.dir .. "' && mkdir -p '" .. d.dir .. "'")
        d.store = { get = function(_, k, def) local v = d.data[k]; if v == nil then return def end return v end,
            set = function(_, k, v) d.data[k] = v end, removeRecord = function() end }
        return d
    end
    local function sync(d)
        local books = {}
        for n in sh("ls '" .. d.dir .. "'"):gmatch("[^\n]+") do
            local r = d.reading[n]
            books[#books + 1] = { name = n, path = d.dir .. "/" .. n,
                meta = { title = n, progress = r and r[1] or 0, read_at = r and r[2] or 0, status = "reading" } }
        end
        local prog = { state = d.data.progress_state or {}, device_id = d.name }
        local ok, res = pcall(Cloud.sync, { url = conf.url, user = "u", password = "p" }, d.dir, books, d.name, "libros", nil, nil, prog)
        if ok then Progress.save(d.store, res) end
        return ok, res
    end
    local function entry() return catalog().books["libro.epub"] end
    local A, B, C = device("A"), device("B"), device("C")
    write(A.dir .. "/libro.epub"); write(B.dir .. "/libro.epub"); write(C.dir .. "/libro.epub")
    local P = function(d) return d.dir .. "/libro.epub" end

    print("1. A lee hasta el 40 %")
    A.reading["libro.epub"] = { 0.40, 1000 }; sync(A)
    check(entry().progress == 0.4 and entry().read_at == 1000 and entry().read_by == "A", "el catálogo guarda progreso, hora y quién")

    print("2. B (no lo ha leído) recibe una oferta, no un cambio en silencio")
    sync(B)
    local offer = Progress.offer(B.store, P(B))
    check(offer and offer.progress == 0.4 and offer.at == 1000, "oferta de seguir en el 40 %")
    check(entry().read_by == "A", "B no pisó el catálogo con su 0 %")

    print("3. B acepta y no devuelve eco")
    Progress.answer(B.store, P(B), 0.4); B.reading["libro.epub"] = { 0.40, 5000 }
    sync(B)
    check(Progress.offer(B.store, P(B)) == nil and entry().read_by == "A", "sin oferta y sin eco")

    print("4. B sigue leyendo (70 %): gana lo más reciente")
    B.reading["libro.epub"] = { 0.70, 6000 }; sync(B)
    check(entry().progress == 0.7 and entry().read_by == "B", "el catálogo pasa al 70 %")
    sync(A)
    check(Progress.offer(A.store, P(A)) and Progress.offer(A.store, P(A)).progress == 0.7, "A recibe oferta del 70 %")

    print("5. A decide quedarse donde estaba")
    Progress.answer(A.store, P(A), 0.40); sync(A)
    check(Progress.offer(A.store, P(A)) == nil and entry().progress == 0.7, "no se vuelve a preguntar y el 70 % se mantiene")

    print("6. abrir un libro en 0 % no pisa el progreso de otro")
    C.reading["libro.epub"] = { 0.0, 9000 }; sync(C)
    check(entry().progress == 0.7 and entry().read_by == "B", "C abrió en 0 % y el catálogo sigue en 70 %")
    check(Progress.offer(C.store, P(C)) ~= nil, "C recibe la oferta del 70 %")

    print("7. volver a leer desde el principio gana si es más reciente")
    B.reading["libro.epub"] = { 0.10, 12000 }; sync(B)
    check(entry().progress == 0.1, "releer baja el progreso (antes nunca bajaba)")

    print("8. los dos leyeron sin sincronizar: gana la hora más reciente")
    A.reading["libro.epub"] = { 0.90, 13000 }; B.reading["libro.epub"] = { 0.20, 13500 }
    sync(A); check(entry().progress == 0.9, "A sube su 90 %")
    sync(B); check(entry().progress == 0.2 and entry().read_by == "B", "B, que leyó después, se queda con el catálogo")

    print("9. diferencia pequeña: no molesta")
    A.reading["libro.epub"] = { 0.21, 13400 }
    local before = Progress.offer(A.store, P(A))
    Progress.answer(A.store, P(A), 0.21); sync(A)
    check(Progress.offer(A.store, P(A)) == nil, "21 % contra 20 %: sin oferta")

    print("10. dos Boox del mismo modelo no se confunden")
    local M1, M2 = device("M1"), device("M2")
    write(M1.dir .. "/libro.epub"); write(M2.dir .. "/libro.epub")
    local function syncModel(d) -- mismo nombre de modelo, distinto id
        local books = { { name = "libro.epub", path = P(d), meta = { title = "x", progress = d.reading[1], read_at = d.reading[2], status = "reading" } } }
        local ok, res = pcall(Cloud.sync, { url = conf.url, user = "u", password = "p" }, d.dir, books, "gocolor7", "libros", nil, nil, { state = d.data.progress_state or {}, device_id = d.name })
        if ok then Progress.save(d.store, res) end
    end
    M1.reading = { 0.5, 20000 }; syncModel(M1)
    M2.reading = { 0, 0 }; syncModel(M2)
    check(Progress.offer(M2.store, P(M2)) ~= nil, "M2 recibe oferta de M1 aunque ambas se llamen «gocolor7»")

    print(string.format("\n%d comprobaciones, %d fallos", total, fails))
    os.exit(fails == 0 and 0 or 1)
end
