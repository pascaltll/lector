-- Pruebas de lápidas con dos Boox (A y B) y la laptop sobre el mismo servidor.
return function(E)
    local Cloud, conf, sh = E.Cloud, E.conf, E.sh
        local Removed = require("biblioteca_removed")
    local base = E.ROOT
    local srv = arg[4]
    local fails, total = 0, 0
    local function check(cond, label) total = total + 1; if not cond then fails = fails + 1; print("  FALLA: " .. label) else print("  ok: " .. label) end end
    local function exists(p) return os.execute("test -e '" .. p .. "'") == 0 or os.execute("test -e '" .. p .. "'") == true end
    local function write(p, text) local f = io.open(p, "w"); f:write(text or "x"); f:close() end

    local function device(name)
        local d = { name = name, dir = base .. "/" .. name, data = {} }
        os.execute("rm -rf '" .. d.dir .. "' && mkdir -p '" .. d.dir .. "'")
        d.store = { get = function(_, k, def) return d.data[k] or def end, set = function(_, k, v) d.data[k] = v end,
            removeRecord = function() end }
        return d
    end
    local function key(n) return "libros/" .. n end
    local function sync(d, lap)
        local books = {}
        for n in sh("ls '" .. d.dir .. "'"):gmatch("[^\n]+") do
            books[#books + 1] = { name = n, path = d.dir .. "/" .. n, meta = { title = n, progress = 0.1, status = "reading" } }
        end
        local rm = Removed.snapshot(d.store)
        local c = { url = conf.url, user = "u", password = "p", lector_id = lap and "L" or nil }
        local ok, res = pcall(Cloud.sync, c, d.dir, books, d.name, "libros", nil, rm, { state = {}, device_id = d.name })
        if ok then Removed.save(d.store, res) end
        return ok, res
    end
    local function files(d) local t = {}; for n in sh("ls '" .. d.dir .. "'"):gmatch("[^\n]+") do t[n] = true end; return t end
    local function cloudHas(n) return exists(srv .. "/dav/Biblioteca/libros/" .. n) end
    local function catalog() local f = io.open(srv .. "/dav/Biblioteca/biblioteca.json"); local j = require("json").decode(f:read("*a")); f:close(); return j end
    local A, B = device("A"), device("B")
    for i = 1, 3 do write(A.dir .. "/libro" .. i .. ".epub") end

    print("1. A sube 3 y B los recibe")
    sync(A); sync(B)
    check(files(B)["libro1.epub"] and files(B)["libro3.epub"], "B tiene los libros")

    print("2. B «quita de este dispositivo» libro1")
    os.remove(B.dir .. "/libro1.epub"); Removed.removeHere(B.store, key("libro1.epub"))
    sync(B)
    check(not files(B)["libro1.epub"], "no se vuelve a bajar")
    check(cloudHas("libro1.epub") and files(A)["libro1.epub"], "la nube y A siguen con él")
    Removed.bringBack(B.store, key("libro1.epub")); sync(B)
    check(files(B)["libro1.epub"], "«volver a bajar» lo trae")

    print("3. A «borra de todos» libro2")
    os.remove(A.dir .. "/libro2.epub"); Removed.removeEverywhere(A.store, key("libro2.epub"))
    sync(A)
    check(catalog().removed and catalog().removed[key("libro2.epub")], "lápida en el catálogo")
    check(cloudHas("libro2.epub"), "el archivo NO se toca en la nube")
    sync(B)
    check(not files(B)["libro2.epub"], "B lo borra")
    sync(A); sync(B)
    check(not files(A)["libro2.epub"] and not files(B)["libro2.epub"], "nadie lo resucita")

    print("4. B restaura libro2")
    Removed.restore(B.store, key("libro2.epub")); sync(B)
    check(catalog().removed[key("libro2.epub")] == nil, "lápida quitada")
    check(files(B)["libro2.epub"], "B lo vuelve a bajar")
    sync(A); check(files(A)["libro2.epub"], "A también")

    print("5. volver a añadir un libro borrado (mismo nombre)")
    os.remove(A.dir .. "/libro3.epub"); Removed.removeEverywhere(A.store, key("libro3.epub")); sync(A)
    write(A.dir .. "/libro3.epub", "version nueva"); sync(A)
    check(catalog().removed[key("libro3.epub")] == nil and files(A)["libro3.epub"], "la lápida se quita y el archivo se queda")

    print("6. borrar de todos algo que nunca se subió")
    write(A.dir .. "/nuevo.epub"); os.remove(A.dir .. "/nuevo.epub"); Removed.removeEverywhere(A.store, key("nuevo.epub"))
    local ok = sync(A)
    check(ok and catalog().removed[key("nuevo.epub")] == nil, "no deja lápida inútil")
    check(#Removed.snapshot(A.store).pending == 0, "la operación se descarta")

    print("7. no se pierde la única copia")
    local c = catalog(); c.removed = c.removed or {}; c.removed[key("solo-en-B.epub")] = { at = 5, by = "A" }
    local f = io.open(srv .. "/dav/Biblioteca/biblioteca.json", "w"); f:write(require("json").encode(c)); f:close()
    write(B.dir .. "/solo-en-B.epub", "unico"); sync(B)
    check(files(B)["solo-en-B.epub"], "B conserva su archivo")
    check(not cloudHas("solo-en-B.epub"), "y no lo sube (hay lápida)")

    print("8. sin conexión: la operación espera")
    os.remove(B.dir .. "/libro3.epub"); Removed.removeEverywhere(B.store, key("libro3.epub"))
    local saved = conf.url; conf.url = "http://127.0.0.1:1/dav"
    local ok2 = sync(B); conf.url = saved
    check(not ok2 and #Removed.snapshot(B.store).pending == 1, "sigue pendiente tras el error")
    sync(B); check(#Removed.snapshot(B.store).pending == 0 and catalog().removed[key("libro3.epub")], "se envía al volver la red")

    print("9. borrado masivo desde la laptop (tope de 5)")
    local C = device("C")
    for i = 1, 8 do write(C.dir .. "/m" .. i .. ".epub") end
    sync(C)
    local q = {}; for i = 1, 8 do q[key("m" .. i .. ".epub")] = { at = 100 } end
    local qf = io.open(srv .. "/dav/Biblioteca/quitados.json", "w"); qf:write(require("json").encode(q)); qf:close()
    local _, r = sync(C, true)
    local left = 0; for n in pairs(files(C)) do if n:match("^m") then left = left + 1 end end
    check(left == 3 and #r.removal.held == 3, "solo borra 5 y retiene 3 (quedan " .. left .. ")")
    for _, n in ipairs(r.removal.held) do Removed.confirm(C.store, key(n)) end
    sync(C, true)
    left = 0; for n in pairs(files(C)) do if n:match("^m") then left = left + 1 end end
    check(left == 0, "tras confirmar se borran los demás")

    print("10. lápida de la laptop: no se resucita ni se restaura desde la Boox")
    write(C.dir .. "/m1.epub", "otra vez"); sync(C, true)
    local cf = io.open(srv .. "/dav/Biblioteca/libros/m1.epub"); local cloudText = cf and cf:read("*a"); if cf then cf:close() end
    check(files(C)["m1.epub"] and cloudText == "x", "archivo vuelto a añadir se conserva y no pisa la nube")
    os.remove(srv .. "/dav/Biblioteca/quitados.json"); sync(C, true)
    check(Removed.snapshot(C.store).applied[key("m1.epub")] == nil, "si la laptop recupera el archivo, la boox olvida la lápida")

    print(string.format("\n%d comprobaciones, %d fallos", total, fails))
    os.exit(fails == 0 and 0 or 1)
end
