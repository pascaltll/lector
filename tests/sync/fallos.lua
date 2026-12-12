-- Fallos de la sincronización que se encontraron y arreglaron (ver docs del plugin de Obsidian):
-- cada bloque falló antes del arreglo.
return function(E)
    local Cloud, conf, sh = E.Cloud, E.conf, E.sh
    local srv = arg[4]
    local CAT = srv .. "/dav/Biblioteca/biblioteca.json"
    local fails = 0
    local function check(cond, label) if not cond then fails = fails + 1; print("  FALLA: " .. label) else print("  ok: " .. label) end end
    local function write(p, t) os.execute("mkdir -p '" .. p:match("^(.*)/[^/]*$") .. "'"); local f = io.open(p, "w"); f:write(t or "x"); f:close() end
    local function exists(p) local f = io.open(p); if f then f:close() return true end end
    local function catalog() local f = io.open(CAT); local j = require("json").decode(f:read("*a")); f:close(); return j end
    local function dev(name, files)
        local d = E.ROOT .. "/" .. name
        os.execute("rm -rf '" .. d .. "' && mkdir -p '" .. d .. "'")
        for _, n in ipairs(files) do write(d .. "/" .. n) end
        return d
    end
    local function list(d)
        local out = {}
        for n in sh("ls '" .. d .. "'"):gmatch("[^\n]+") do
            if not n:match("%.part$") then out[#out + 1] = { name = n, path = d .. "/" .. n, meta = { title = n, progress = 0.1, status = "reading" } } end
        end
        return out
    end
    local function sync(d, c, ...) return pcall(Cloud.sync, c or conf, d, list(d), "Boox", "libros", ...) end
    local real = package.loaded["socket.http"].request
    local function intercept(fn) package.loaded["socket.http"].request = function(r) local a = fn(r); if a then return unpack(a) end return real(r) end end
    local function restore() package.loaded["socket.http"].request = real end
    local function names(res) local t = {} for _, d in ipairs(res.down) do t[#t + 1] = d.path:match("[^/]+$") end table.sort(t) return table.concat(t, "|") end

    print("1. el GET del catálogo falla (503): no se escribe nada")
    local A, B = dev("A", { "uno.epub" }), dev("B", { "dos.epub" })
    sync(A); sync(B); sync(A)
    local cj = catalog(); cj.removed = { ["libros/viejo.epub"] = { at = 5, by = "B" } }; cj.positions = { ["libros/x.pdf"] = { page = 40, time = 9 } }
    write(CAT, require("json").encode(cj))
    local once = true
    intercept(function(r) if once and r.method == "GET" and r.url:match("biblioteca%.json$") then once = false; return { 1, 503, {}, "HTTP/1.1 503" } end end)
    local ok = sync(A); restore()
    local after = catalog()
    check(not ok, "la sincronización falla en vez de seguir con un catálogo vacío")
    check(after.removed and after.removed["libros/viejo.epub"] and after.positions and after.positions["libros/x.pdf"], "la lápida y la posición de otra Boox siguen en la nube")
    intercept(function(r) if r.method == "GET" and r.url:match("biblioteca%.json$") then return { 1, 200, {}, "HTTP/1.1 200" } end end) -- 200 sin cuerpo válido
    ok = sync(A); restore()
    check(not ok and catalog().removed, "un cuerpo que no es JSON tampoco se toma por «no hay catálogo»")
    os.remove(CAT)
    ok = sync(A)
    check(ok and catalog().books and catalog().books["uno.epub"], "un 404 sí es «no hay catálogo todavía»: se crea")

    print("2. fusión de «Por leer» (arreglo) con dos escritores")
    local Catalog = require("biblioteca_catalog")
    local m = Catalog.merge({ queue = { { key = "A" }, { key = "B" } } }, { queue = { { key = "B" } } }, { queue = { { key = "A" }, { key = "B" }, { key = "C" } } }).queue
    check(#m == 2 and m[1].key == "B" and m[2].key == "C", "quitar A y que otro agregue C deja B y C, sin huecos")
    m = Catalog.merge({ queue = { { key = "A", added = 1 } } }, { queue = { { key = "A", added = 1 }, { key = "X", added = 5 } } },
        { queue = { { key = "A", added = 1 }, { key = "Y", added = 6 } } }).queue
    check(#m == 3 and m[2].key == "X" and m[3].key == "Y", "dos que agregan a la vez se conservan los dos")
    check(require("json").encode(m):match("^%["), "sigue siendo un arreglo en el JSON")
    m = Catalog.merge({ queue = { { key = "A" } } }, { queue = {} }, { queue = { { key = "A" } } }).queue
    check(#m == 0, "quitar el último elemento lo quita")

    print("3. una copia de conflicto del servidor no se baja como libro")
    os.execute("rm -rf '" .. srv .. "/dav'")
    local P = dev("P", { "uno.epub" }); sync(P)
    write(srv .. "/dav/Biblioteca/libros/uno (conflicto 2026-12-12-03-43-29).epub", "otra")
    local C = dev("C", {})
    local _, res = sync(C)
    check(names(res) == "uno.epub", "solo baja uno.epub")

    print("4. una descarga cortada no deja .part ni un archivo a medias")
    write(srv .. "/dav/Biblioteca/libros/grande.epub", string.rep("x", 5000))
    local D = dev("D", {})
    intercept(function(r) if r.method == "GET" and r.url:match("grande") then return { nil, "closed" } end end)
    _, res = sync(D); restore()
    check(not exists(D .. "/grande.epub") and not exists(D .. "/grande.epub.part"), "no queda ni el archivo ni su .part")
    check(res and res.failed and #res.failed == 1, "se cuenta como fallido y la sincronización sigue")
    intercept(function(r) if r.method == "GET" and r.url:match("grande") then
        local f = io.open(D .. "/grande.epub.part", "w"); f:close()
        r.sink("xxxx"); return { 1, 200, {}, "HTTP/1.1 200" } end end) -- llegan 4 de 5000 bytes
    _, res = sync(D); restore()
    check(not exists(D .. "/grande.epub"), "llegó incompleto (tamaño distinto al anunciado): no se guarda")
    _, res = sync(D)
    check(exists(D .. "/grande.epub"), "el reintento sin fallos lo baja")

    print("5. quitados.json ilegible: el libro quitado en la laptop no resucita")
    local conf2 = { url = conf.url, user = "u", password = "p", lector_id = "x" }
    local F = dev("F", { "zz.epub" })
    sync(F, conf2)
    os.remove(srv .. "/dav/Biblioteca/libros/zz.epub")
    write(srv .. "/dav/Biblioteca/quitados.json", '{"libros/zz.epub":{"at":1000}}')
    intercept(function(r) if r.method == "GET" and r.url:match("quitados%.json$") then return { 1, 500, {}, "HTTP/1.1 500" } end end)
    ok = sync(F, conf2); restore()
    check(not ok and not exists(srv .. "/dav/Biblioteca/libros/zz.epub"), "la sincronización se detiene y no vuelve a subir el libro")
    sync(F, conf2)
    check(not exists(F .. "/zz.epub") and not exists(srv .. "/dav/Biblioteca/libros/zz.epub"), "con la lectura bien, la lápida se cumple")

    print("6. «borrar de todos» y luego la laptop vuelve a poner el archivo")
    local Removed = require("biblioteca_removed")
    local store = { data = {}, get = function(s, k, d) local v = s.data[k]; if v == nil then return d end return v end, set = function(s, k, v) s.data[k] = v end, removeRecord = function() end }
    local G = dev("G", { "tt.epub" }); sync(G, conf2)
    os.remove(G .. "/tt.epub"); Removed.removeEverywhere(store, "libros/tt.epub")
    local function syncRm(d, c)
        local okk, r = pcall(Cloud.sync, c or conf, d, list(d), "Boox", "libros", nil, Removed.snapshot(store), { state = {}, device_id = "G" })
        if okk then Removed.save(store, r, "libros") end
        return okk, r
    end
    syncRm(G, conf2)
    local tomb = catalog().removed["libros/tt.epub"]
    local H = dev("H", {}); _, res = sync(H, conf2)
    check(not names(res):find("tt.epub", 1, true), "con la lápida, otra Boox no lo baja")
    write(srv .. "/dav/Biblioteca/altas.json", '{"libros/tt.epub":{"tomb_at":' .. (tomb.at + 1) .. '}}') -- de otra lápida: no cuenta
    _, res = sync(H, conf2)
    check(not names(res):find("tt.epub", 1, true), "un aviso de otra lápida no la quita")
    write(srv .. "/dav/Biblioteca/altas.json", '{"libros/tt.epub":{"tomb_at":' .. tomb.at .. '}}')
    _, res = sync(H, conf2)
    check(names(res):find("tt.epub", 1, true), "con el aviso de la laptop (misma lápida) se vuelve a bajar")
    check(not (catalog().removed or {})["libros/tt.epub"], "la lápida desaparece del catálogo")
    local okk, r3 = syncRm(G, conf2)
    check(okk and exists(G .. "/tt.epub"), "la Boox que borró también lo recupera")

    print("7. una Boox con la hora mal: las horas que se comparan se llevan a la del servidor")
    local Dav = require("biblioteca_cloud_dav")
    check(Dav.parseDate("Thu, 01 Jan 1970 00:00:00 GMT") == 0, "parseDate: el origen")
    local want = tonumber(sh("date -u -d '2026-12-12 04:10:58' +%s"))
    check(Dav.parseDate("Sat, 12 Dec 2026 04:10:58 GMT") == want, "parseDate: una fecha real")
    check(Dav.parseDate("Mon, 29 Feb 2016 23:59:59 GMT") == tonumber(sh("date -u -d '2016-02-29 23:59:59' +%s")), "parseDate: año bisiesto")
    check(Dav.skew(nil) == 0 and Dav.skew("basura") == 0, "sin cabecera Date no se corrige nada")
    check(Dav.skew("Sat, 12 Dec 2026 04:10:58 GMT", want - 30) == 0, "30 s de diferencia se ignoran")
    check(Dav.skew("Sat, 12 Dec 2026 04:10:58 GMT", want - 3600) == 3600, "una Boox 1 h atrasada: +3600")
    os.execute("rm -rf '" .. srv .. "/dav'")
    local Z = dev("Z", { "libro.epub" })
    local function skewedSync(offset)
        intercept(function(r)
            if r.method == "GET" and r.url:match("biblioteca%.json$") then
                local a = { real(r) }
                local t = os.time() + offset
                a[3] = a[3] or {}; a[3].date = os.date("!%a, %d %b %Y %H:%M:%S GMT", t)
                return a
            end
        end)
        local now = os.time()
        local books = { { name = "libro.epub", path = Z .. "/libro.epub", meta = { title = "x", progress = 0.5, status = "reading", read_at = now } } }
        local okk, r = pcall(Cloud.sync, conf, Z, books, "Boox", "libros", nil, nil, { state = {}, device_id = "Z" })
        restore()
        return okk, r, now
    end
    local okk, _, now = skewedSync(-7200) -- el servidor va 2 h por detrás de esta Boox
    check(okk and math.abs(catalog().books["libro.epub"].read_at - (now - 7200)) <= 5, "la hora de lectura se publica a la del servidor (−2 h)")
    os.execute("rm -rf '" .. srv .. "/dav'")
    dev("Z", { "libro.epub" })
    okk, _, now = skewedSync(0)
    check(okk and catalog().books["libro.epub"].read_at == now, "sin desfase, la hora no se toca")

    print(fails == 0 and "TODO BIEN" or ("FALLAN " .. fails))
    if fails > 0 then os.exit(1) end
end
