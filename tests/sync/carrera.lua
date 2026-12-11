-- Dos sincronizaciones del catálogo que se solapan: ninguna debe perder los cambios de la otra.
return function(E)
    local Cloud, conf, sh = E.Cloud, E.conf, E.sh
    local Progress = require("biblioteca_progress")
    local base, srv = E.ROOT, arg[4]
    local CAT = os.getenv("CAT_PATH") or (srv .. "/dav/Biblioteca/biblioteca.json")
    local fails, total = 0, 0
    local function check(cond, label) total = total + 1; if not cond then fails = fails + 1; print("  FALLA: " .. label) else print("  ok: " .. label) end end
    local function write(p, t) local f = io.open(p, "w"); f:write(t or "x"); f:close() end
    local function catalog() local f = io.open(CAT); local j = require("json").decode(f:read("*a")); f:close(); return j end
    local function device(name, books)
        local d = { name = name, dir = base .. "/" .. name, data = {}, reading = {} }
        os.execute("rm -rf '" .. d.dir .. "' && mkdir -p '" .. d.dir .. "'")
        d.store = { get = function(_, k, def) local v = d.data[k]; if v == nil then return def end return v end,
            set = function(_, k, v) d.data[k] = v end, removeRecord = function() end }
        for _, b in ipairs(books) do write(d.dir .. "/" .. b) end
        return d
    end
    local function sync(d)
        local books = {}
        for n in sh("ls '" .. d.dir .. "'"):gmatch("[^\n]+") do
            local r = d.reading[n]
            books[#books + 1] = { name = n, path = d.dir .. "/" .. n,
                meta = { title = d.name .. ":" .. n, progress = r and r[1] or 0, read_at = r and r[2] or 0, status = "reading" } }
        end
        local prog = { state = d.data.progress_state or {}, device_id = d.name }
        local ok, res = pcall(Cloud.sync, { url = conf.url, user = "u", password = "p" }, d.dir, books, d.name, "libros", nil, nil, prog)
        if ok then Progress.save(d.store, res) else print("   error: " .. tostring(res)) end
        return ok, res
    end

    local A, B = device("A", { "uno.epub" }), device("B", { "dos.epub" })
    A.reading["uno.epub"] = { 0.3, 1000 }; B.reading["dos.epub"] = { 0.6, 1000 }
    sync(A); sync(B); sync(A) -- los dos libros ya están en el catálogo

    print("1. A lee «uno» y sincroniza; justo antes de escribir, B sincroniza «dos»")
    A.reading["uno.epub"] = { 0.5, 2000 }; B.reading["dos.epub"] = { 0.9, 2000 }
    PUT_HOOK = function() sync(B) end
    sync(A)
    local c = catalog()
    check(c.books["uno.epub"].progress == 0.5, "el cambio de A está en el catálogo")
    check(c.books["dos.epub"].progress == 0.9, "el cambio de B (que escribió en medio) NO se perdió")

    print("2. lo mismo con una lápida de B en medio")
    require("biblioteca_removed")
    os.remove(B.dir .. "/dos.epub")
    require("biblioteca_removed").removeEverywhere(B.store, "libros/dos.epub")
    A.reading["uno.epub"] = { 0.6, 3000 }
    local function syncRm(d)
        local books = {}
        for n in sh("ls '" .. d.dir .. "'"):gmatch("[^\n]+") do books[#books + 1] = { name = n, path = d.dir .. "/" .. n, meta = { title = n, progress = 0.6, read_at = 3000, status = "reading" } } end
        local rm = require("biblioteca_removed").snapshot(d.store)
        local ok, res = pcall(Cloud.sync, { url = conf.url, user = "u", password = "p" }, d.dir, books, d.name, "libros", nil, rm, { state = d.data.progress_state or {}, device_id = d.name })
        if ok then require("biblioteca_removed").save(d.store, res, "libros") end
    end
    PUT_HOOK = function() syncRm(B) end
    sync(A)
    c = catalog()
    check(c.books["uno.epub"].progress == 0.6, "el cambio de A sigue ahí")
    check(c.removed and c.removed["libros/dos.epub"], "la lápida de B (escrita en medio) NO se perdió")

    print("3. los subrayados de un documento (pushMarks) se guardan mientras otra sincronización escribe")
    local C = device("C", { "tres.epub" })
    C.reading["tres.epub"] = { 0.4, 4000 }; sync(C)
    C.reading["tres.epub"] = { 0.45, 5000 }
    PUT_HOOK = function()
        Cloud.pushMarks({ url = conf.url, user = "u", password = "p" }, "libros/tres.epub", { { id = "m1", text = "hola" } }, { ids = {}, boox = {} }, "epub_marks")
    end
    sync(C)
    c = catalog()
    check(c.books["tres.epub"].progress == 0.45, "el progreso de C está")
    check(c.epub_marks and c.epub_marks["libros/tres.epub"] and #c.epub_marks["libros/tres.epub"] == 1, "los subrayados guardados en medio NO se perdieron")

    print("4. si el catálogo cambia en cada intento, se rinde con un error claro y no lo corrompe")
    local n = 0
    PUT_HOOK_EACH = function()
        n = n + 1
        local cat = catalog(); cat.books["ruido" .. n] = { title = "r" }
        local f = io.open(CAT, "w"); f:write(require("json").encode(cat)); f:close()
    end
    C.reading["tres.epub"] = { 0.5, 6000 }
    local ok, err = pcall(function()
        local books = { { name = "tres.epub", path = C.dir .. "/tres.epub", meta = { title = "t", progress = 0.5, read_at = 6000, status = "reading" } } }
        return Cloud.sync({ url = conf.url, user = "u", password = "p" }, C.dir, books, "C", "libros", nil, nil, { state = {}, device_id = "C" })
    end)
    PUT_HOOK_EACH = nil
    check(not ok and tostring(err):match("catálogo"), "error claro: " .. tostring(err))
    check(catalog().books["uno.epub"] ~= nil, "el catálogo sigue siendo válido")

    print(string.format("\n%d comprobaciones, %d fallos", total, fails))
    os.exit(fails == 0 and 0 or 1)
end
