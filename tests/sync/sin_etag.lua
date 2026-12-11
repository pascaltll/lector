-- Un WebDAV sin ETag (arrancar el servidor con SIN_ETAG=1): sigue funcionando como antes.
return function(E)
    local Cloud, conf, sh = E.Cloud, E.conf, E.sh
    local dir = E.ROOT .. "/A"; os.execute("rm -rf '" .. dir .. "' && mkdir -p '" .. dir .. "'")
    local f = io.open(dir .. "/uno.epub", "w"); f:write("x"); f:close()
    local books = { { name = "uno.epub", path = dir .. "/uno.epub", meta = { title = "t", progress = 0.3, read_at = 100, status = "reading" } } }
    local C = { url = conf.url, user = "u", password = "p" }
    local ok1 = pcall(Cloud.sync, C, dir, books, "A", "libros", nil, nil, { state = {}, device_id = "A" })
    local ok2, err = pcall(Cloud.sync, C, dir, books, "A", "libros", nil, nil, { state = {}, device_id = "A" })
    print(ok1 and ok2 and "  ok: sincroniza dos veces sin error aunque no haya ETag" or ("  FALLA: " .. tostring(err)))
    os.exit(ok1 and ok2 and 0 or 1)
end
