-- Simulador de la sincronización: varias Boox, la laptop (Obsidian) y un servidor WebDAV de mentira
-- en el mismo proceso, ejecutando el código REAL del plugin (Cloud, Catalog, Removed, Progress,
-- Marks, Annotations, Position, Queue y Autosync). Solo se sustituyen la red, el disco de KOReader
-- (DocSettings) y la interfaz. Todo es determinista: el reloj es virtual y la red es una tabla.
--
-- El lado de la laptop (lo que hace el plugin de Obsidian) está reescrito aquí en Lua, siguiendo
-- sus reglas: ver docs del repo `obsidian-lector` (removed.js, positions.js, main.js).
local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or ".")
local PLUGIN = HERE .. "/../../../core/plugins/biblioteca.koplugin/"
package.path = PLUGIN .. "?.lua;" .. HERE .. "/../?.lua;" .. package.path
local json = require("json")

local World = {}
World.__index = World
local W -- el mundo activo (los módulos simulados lo consultan)

local function sh(cmd) local h = io.popen(cmd); local r = h:read("*a"); h:close(); return r end
local function readFile(p) local f = io.open(p, "rb"); if not f then return nil end local d = f:read("*a"); f:close(); return d end
local function writeFile(p, d) local f = assert(io.open(p, "wb")); f:write(d); f:close() end
local made = {} -- carpetas ya creadas: un proceso `mkdir` por archivo hacía lentas las pruebas
local function mkdirp(p)
    if made[p] then return end
    os.execute("mkdir -p '" .. p .. "'")
    made[p] = true
end
local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return string.format("%08x%x", h, #s)
end
local function dirname(p) return p:match("^(.*)/[^/]*$") or "" end
local function basename(p) return p:match("[^/]+$") or p end
local function deepcopy(v) if type(v) ~= "table" then return v end local o = {} for k, x in pairs(v) do o[k] = deepcopy(x) end return o end
World.deepcopy, World.json = deepcopy, json

---------------------------------------------------------------- servidor WebDAV en memoria
local Server = {}
Server.__index = Server
local function newServer(opts)
    return setmetatable({ files = {}, dirs = { dav = true }, etags = opts.etag ~= false, overwrite = opts.overwrite == true,
        log = {}, counts = {} }, Server)
end
local function enc(s) return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function dec(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local function xml(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

function Server:each() return pairs(self.files) end

function Server:path(url)
    local p = url:gsub("^https?://[^/]+", ""):gsub("%?.*$", ""):gsub("^/+", ""):gsub("/+$", "")
    local parts = {}
    for seg in p:gmatch("[^/]+") do parts[#parts + 1] = dec(seg) end
    return table.concat(parts, "/"), parts
end

function Server:handle(r)
    local path, parts = self:path(r.url)
    local method = r.method or "GET"
    self.counts[method] = (self.counts[method] or 0) + 1
    local function reply(code, body, headers)
        headers = headers or {}
        headers.date = os.date("!%a, %d %b %Y %H:%M:%S GMT", W.now)
        if body and body ~= "" and r.sink then r.sink(body) end
        return 1, code, headers, "HTTP/1.1 " .. code
    end
    local isCatalog = (path == "dav/Biblioteca/biblioteca.json")
    local parent = dirname(path)
    if method == "MKCOL" then
        if self.dirs[path] or self.files[path] then return reply(405) end
        if not self.dirs[parent] then return reply(409) end
        self.dirs[path] = true
        return reply(201)
    elseif method == "PROPFIND" then
        if not self.dirs[path] then return reply(404) end
        local items = { string.format("<d:response><d:href>/%s/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>", (function()
            local o = {} for _, p in ipairs(parts) do o[#o + 1] = enc(p) end return table.concat(o, "/") end)()) }
        local prefix = path .. "/"
        local seen = {}
        local function child(full, isDir)
            local rest = full:sub(#prefix + 1)
            local name = rest:match("^([^/]+)")
            if not name or name:sub(1, 1) == "." or seen[name] then return end
            if rest ~= name then return end -- solo un nivel
            seen[name] = true
            local href = "/" .. table.concat({ (function() local o = {} for _, p in ipairs(parts) do o[#o + 1] = enc(p) end return table.concat(o, "/") end)(), enc(name) }, "/")
            if isDir then
                items[#items + 1] = "<d:response><d:href>" .. xml(href) .. "/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>"
            else
                items[#items + 1] = "<d:response><d:href>" .. xml(href) .. "</d:href><d:propstat><d:prop><d:resourcetype/><d:getcontentlength>" .. #self.files[full].data .. "</d:getcontentlength></d:prop></d:propstat></d:response>"
            end
        end
        local names = {}
        for full in pairs(self.dirs) do if full:sub(1, #prefix) == prefix then names[#names + 1] = { full, true } end end
        for full in pairs(self.files) do if full:sub(1, #prefix) == prefix then names[#names + 1] = { full, false } end end
        table.sort(names, function(a, b) return a[1] < b[1] end)
        for _, n in ipairs(names) do child(n[1], n[2]) end
        return reply(207, '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">' .. table.concat(items) .. "</d:multistatus>")
    elseif method == "GET" then
        local f = self.files[path]
        if not f then return reply(404) end
        local h = {}
        if self.etags and isCatalog then h.etag = f.etag end
        local cut = W.truncate and W.truncate(path)
        if cut == "silencio" then
            r.sink(f.data:sub(1, math.floor(#f.data / 2)))
            return reply(200, "") -- termina «bien» pero con menos bytes de los anunciados
        elseif cut then
            r.sink(f.data:sub(1, math.floor(#f.data / 2)))
            return nil, "closed" -- se cortó a medias
        end
        return reply(200, f.data, h)
    elseif method == "PUT" then
        W.puts = (W.puts or 0) + 1
        local chunks = {}
        if r.source then while true do local c = r.source(); if not c then break end chunks[#chunks + 1] = c end end
        local body = table.concat(chunks)
        if not self.dirs[parent] then return reply(409) end
        if isCatalog then
            if not pcall(json.decode, body) then return reply(400) end
            local want = r.headers and r.headers["If-Match"]
            local cur = self.files[path]
            if self.etags and want and (not cur or want ~= cur.etag) then return reply(412) end
            if cur then self.files[parent .. "/.biblioteca.json.anterior"] = { data = cur.data, etag = cur.etag } end
            self.files[path] = { data = body, etag = '"' .. hash(body) .. '"' }
            self.catalogWrites = (self.catalogWrites or 0) + 1
            return reply(201)
        end
        local cur = self.files[path]
        if not cur then
            self.files[path] = { data = body, etag = '"' .. hash(body) .. '"' }
            local key = path:match("^dav/Biblioteca/(libros/[^/]+)$") or path:match("^dav/Biblioteca/(estudio/[^/]+/[^/]+)$")
            if key and W.mode == "laptop" then W:onFileArrived(key) end -- Obsidian ve el archivo nuevo (evento «create»)
        elseif cur.data ~= body then
            if self.overwrite then
                self.files[path] = { data = body, etag = '"' .. hash(body) .. '"' }
            else
                local stem, ext = basename(path):match("^(.*)(%.%w+)$")
                local copy = parent .. "/" .. (stem or basename(path)) .. " (conflicto 2026-01-01-00-00-" .. string.format("%02d", (self.conflicts or 0) % 60) .. ")" .. (ext or "")
                self.conflicts = (self.conflicts or 0) + 1
                self.files[copy] = { data = body, etag = '"' .. hash(body) .. '"' }
            end
        end
        return reply(201)
    end
    return reply(405) -- DELETE, MOVE…: la laptop no los acepta
end

---------------------------------------------------------------- servidor REAL (el de Obsidian, en node)
-- Con `backend = "real"` la Boox habla por HTTP con el servidor verdadero del plugin de Obsidian (otro repositorio)
-- y la «laptop» del simulador escribe en su carpeta, como hace Obsidian. Sirve para comprobar que la Boox y la
-- laptop reales se entienden (pruebas de contrato). Cada petición lanza `curl`: es más lento que el modo en memoria.
local function realBackend(w)
    local repo = os.getenv("OBSIDIAN_LECTOR") or (os.getenv("HOME") .. "/Code/obsidian-lector")
    local here = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or ".")
    if not io.open(repo .. "/src/sync/server.js") then return nil, "no encuentro el plugin de Obsidian en " .. repo end
    local root = w.root .. "/vault"
    os.execute("mkdir -p '" .. root .. "'")
    local portfile = w.root .. "/port"
    w.node = io.popen("exec node '" .. here .. "/../real/servidor.mjs' '" .. root .. "' '" .. portfile .. "' 2>'" .. w.root .. "/node.log'", "w")
    local port
    for _ = 1, 100 do
        local f = io.open(portfile)
        if f then port = f:read("*a"); f:close() end
        if port and port ~= "" then break end
        os.execute("sleep 0.1")
    end
    if not port or port == "" then return nil, "el servidor de Obsidian no arrancó" end
    local function rel(path) return (path:gsub("^dav/Biblioteca/?", "")) end
    local files = setmetatable({}, {
        __index = function(_, path)
            local f = io.open(root .. "/" .. rel(path), "rb")
            if not f then return nil end
            local data = f:read("*a"); f:close()
            return { data = data, etag = '"' .. hash(data) .. '"' }
        end,
        __newindex = function(_, path, v)
            local target = root .. "/" .. rel(path)
            if v == nil then os.remove(target) return end
            os.execute("mkdir -p '" .. dirname(target) .. "'")
            local f = assert(io.open(target, "wb")); f:write(v.data); f:close()
        end,
    })
    local dirs = setmetatable({}, {
        __index = function(_, path) return os.execute("test -d '" .. root .. "/" .. rel(path) .. "'") == 0 end,
        __newindex = function(_, path, v) if v then os.execute("mkdir -p '" .. root .. "/" .. rel(path) .. "'") end end,
    })
    local server = { files = files, dirs = dirs, root = root, port = port, counts = {} }
    function server:each()
        local h = io.popen("cd '" .. root .. "' && find . -type f 2>/dev/null")
        local list = {}
        for line in h:lines() do
            local p = line:gsub("^%./", "")
            list[#list + 1] = "dav/Biblioteca/" .. p
        end
        h:close()
        table.sort(list)
        local i = 0
        return function() i = i + 1; local p = list[i]; if p then return p, files[p] end end
    end
    return server
end

-- la laptop REAL: ejecuta removed.js del plugin de Obsidian (ver real/laptop.mjs)
local function bridge(w, op, ...)
    local here = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or ".")
    local args = {}
    for _, a in ipairs({ ... }) do args[#args + 1] = "'" .. a:gsub("'", "'\\''") .. "'" end
    local h = io.popen("node '" .. here .. "/../real/laptop.mjs' '" .. w.server.root .. "' " .. math.floor(w.now) .. " " .. op .. " " .. table.concat(args, " ") .. " 2>&1")
    local out = h:read("*a"); h:close()
    local ok, res = pcall(json.decode, out:match("({.*})%s*$") or "{}")
    if not ok then error("laptop real: " .. out, 0) end
    return res
end

-- una petición HTTP de verdad (curl) con la interfaz de socket.http.request
local function realRequest(w, r)
    local port = w.server.port
    local url = (r.url or ""):gsub("^https?://[^/]+", "http://127.0.0.1:" .. port)
    local tmp = w.root .. "/req"
    local args = { "curl", "-s", "-i", "-m", "20", "-X", r.method or "GET", "-u", "u:p", "--http1.1" }
    for k, v in pairs(r.headers or {}) do
        if k:lower() ~= "content-length" then args[#args + 1] = "-H"; args[#args + 1] = "'" .. k .. ": " .. tostring(v) .. "'" end
    end
    if r.source then
        local chunks = {}
        while true do local c = r.source(); if not c then break end chunks[#chunks + 1] = c end
        local f = assert(io.open(tmp, "wb")); f:write(table.concat(chunks)); f:close()
        args[#args + 1] = "--data-binary"; args[#args + 1] = "@" .. tmp
    end
    args[#args + 1] = "'" .. url .. "'"
    local h = io.popen(table.concat(args, " ") .. " 2>/dev/null")
    local raw = h:read("*a"); h:close()
    local head, body = raw:match("^(HTTP/[^\r]*\r\n.-)\r\n\r\n(.*)$")
    if not head then return nil, "sin respuesta" end
    -- un 100-continue previo
    while head:match("^HTTP/1.1 100") do head, body = body:match("^(HTTP/[^\r]*\r\n.-)\r\n\r\n(.*)$"); if not head then return nil, "sin respuesta" end end
    local code = tonumber(head:match("^HTTP/%S+ (%d+)"))
    local headers = {}
    for k, v in head:gmatch("\r\n([^:\r]+):%s*([^\r]*)") do headers[k:lower()] = v end
    headers.date = os.date("!%a, %d %b %Y %H:%M:%S GMT", w.now) -- la hora de este mundo, no la real
    if body ~= "" and r.sink then r.sink(body) end
    return 1, code, headers, head:match("^[^\r]*")
end

---------------------------------------------------------------- módulos simulados
local function installStubs()
    package.loaded["rapidjson"] = json
    local ltn = { source = {}, sink = {} }
    ltn.source.string = function(s) local d = false; return function() if d then return nil end d = true; return s end end
    ltn.source.file = function(f) return function() local c = f:read(65536); if not c then f:close() end return c end end
    ltn.sink.table = function(t) return function(c) if c then t[#t + 1] = c end return 1 end end
    ltn.sink.file = function(f) return function(c) if c then f:write(c) else f:close() end return 1 end end
    package.loaded["ltn12"] = ltn
    package.loaded["socket"] = { skip = function(n, ...) return select(n + 1, ...) end, gettime = function() return W.now end, sleep = function() end,
        udp4 = function() error("sin red real") end }
    package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end, USER_AGENT = "sim",
        FILE_BLOCK_TIMEOUT = 1, FILE_TOTAL_TIMEOUT = 1 }
    package.loaded["biblioteca_http"] = { enc = enc }
    package.loaded["socket.http"] = { request = function(r)
        local cur = W.cur
        -- bitácora de las últimas peticiones: si algo se atasca o falla, se ve en qué paso iba
        W.trace = W.trace or {}
        W.trace[#W.trace + 1] = string.format("%s %s %s", cur and cur.name or "?", r.method or "GET", (r.url or ""):gsub("^https?://[^/]+", ""))
        if #W.trace > 25 then table.remove(W.trace, 1) end
        if cur and cur.net == "unreachable" then return nil, "connection refused" end
        for i, fault in ipairs(W.faults) do
            local reply = fault(r)
            if reply then
                if reply.once then table.remove(W.faults, i) end
                if reply.err then return nil, reply.err end
                if reply.body and r.sink then r.sink(reply.body) end
                return 1, reply.code, reply.headers or {}, "HTTP/1.1 " .. reply.code
            end
        end
        W.requests = W.requests + 1
        if W.real then
            local a, b, c, d = realRequest(W, r)
            local key = (r.method == "PUT" and b and b < 300 and r.url) and (r.url:match("/Biblioteca/(libros/[^/]+)$") or r.url:match("/Biblioteca/(estudio/[^/]+/[^/]+)$")) or nil
            if key and W.mode == "laptop" then W:onFileArrived((key:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))) end
            return a, b, c, d
        end
        return W.server:handle(r)
    end }
    package.loaded["libs/libkoreader-lfs"] = {
        attributes = function(p, what)
            if what == "modification" then
                local doc = W.sidecars[p]
                return doc and doc.mtime or 0
            end
            local f = io.open(p, "rb")
            if not f then return nil end
            local size = f:seek("end"); f:close()
            if what == "size" then return size end
            return { size = size, mode = "file" }
        end,
        mkdir = function(p) mkdirp(p) end,
    }
    package.loaded["biblioteca_lector"] = { find = function(conf)
        if not W.laptopOn then return nil end
        return conf.url
    end }
    package.loaded["datastorage"] = { getSettingsDir = function() return W.cur.settings end, getDataDir = function() return W.cur.dir end }
    package.loaded["docsettings"] = (function()
        local DS = {}
        local function obj(path)
            local o = {}
            function o:readSetting(k) local d = W.docs[path]; return d and d[k] end
            function o:saveSetting(k, v) W.docs[path] = W.docs[path] or {}; W.docs[path][k] = v end
            function o:flush()
                W.docs[path] = W.docs[path] or {}
                W.sidecars[path .. ".sdr/metadata"] = { mtime = W.now + W.cur.offset }
            end
            return o
        end
        function DS:hasSidecarFile(path) return W.docs[path] ~= nil end
        function DS:findSidecarFile(path) if W.docs[path] then return path .. ".sdr/metadata" end end
        function DS:open(path) return obj(path) end
        return DS
    end)()
    package.loaded["biblioteca_neo"] = { run = function() end, load = function() return {} end, textMarks = function() return {} end }
    package.loaded["device"] = { model = "SimBoox" }
    package.loaded["ui/network/manager"] = { isConnected = function() return W.cur.net ~= "off" end }
    package.loaded["ui/widget/notification"] = { new = function(_, t) return t end }
    package.loaded["ui/uimanager"] = { show = function(_, w) W.messages[#W.messages + 1] = w.text end,
        scheduleIn = function() end, unschedule = function() end }
    package.loaded["logger"] = { info = function(...) W.logs[#W.logs + 1] = table.concat({ ... }, " ") end }
    package.loaded["util"] = { makePath = function(p) mkdirp(p) end }
    package.loaded["biblioteca_jobs"] = { run = function(fn, done)
        -- como el proceso hijo real: el resultado vuelve como JSON (se pierden funciones y huecos)
        local ok, res = pcall(fn)
        if ok then
            local round = json.decode(json.encode(res))
            done(round, nil)
        else
            done(nil, tostring(res))
        end
        return { cancel = function() end }
    end }
end

---------------------------------------------------------------- el mundo
function World.new(opts)
    opts = opts or {}
    local w = setmetatable({
        now = 1800000000, mode = opts.mode or "laptop", laptopOn = true, server = newServer(opts), faults = {},
        requests = 0, messages = {}, logs = {}, docs = {}, sidecars = {}, devices = {}, order = {},
        seen = {}, -- libros que la laptop ha visto (para los borrados fuera de Obsidian)
        root = sh("mktemp -d"):gsub("%s+$", ""), model = { alive = {}, dead = {}, skip = {}, reads = {}, marks = {} },
        queueOps = 0,
    }, World)
    W = w
    if opts.backend == "real" then
        local server, err = realBackend(w)
        if not server then error("backend real: " .. tostring(err), 0) end
        w.server, w.real, w._bridge = server, true, bridge
    end
    installStubs()
    for _, name in ipairs({ "biblioteca_cloud", "biblioteca_cloud_dav", "biblioteca_catalog", "biblioteca_removed", "biblioteca_progress",
        "biblioteca_position", "biblioteca_marks", "biblioteca_annotations", "biblioteca_queue", "biblioteca_autosync", "biblioteca_files" }) do
        package.loaded[name] = nil
    end
    w.Cloud, w.Removed, w.Progress, w.Queue, w.Auto = require("biblioteca_cloud"), require("biblioteca_removed"),
        require("biblioteca_progress"), require("biblioteca_queue"), require("biblioteca_autosync")
    if not w.real then w.server.dirs["dav/Biblioteca"] = nil end
    return w
end

function World:close()
    if self.node then self.node:close() end
    os.execute("rm -rf '" .. self.root .. "'")
    for p in pairs(made) do if p:sub(1, #self.root) == self.root then made[p] = nil end end
end
function World:tick(seconds) self.now = self.now + (seconds or 60) end

---------------------------------------------------------------- dispositivos (Boox)
local Device = {}
Device.__index = Device

function World:device(name, opts)
    opts = opts or {}
    local d = setmetatable({ w = self, name = name, offset = opts.offset or 0, net = "on",
        dir = self.root .. "/" .. name, settings = self.root .. "/" .. name .. "/.settings", data = { device_id = name },
        reading = {}, state = {} }, Device)
    mkdirp(d.dir .. "/libros"); mkdirp(d.dir .. "/estudio"); mkdirp(d.settings)
    d.conf = { url = self.real and ("http://127.0.0.1:" .. self.server.port) or "http://sim/dav", user = "u", password = "p", lector_id = (self.mode == "laptop") and "laptop-1" or nil }
    d.data.cloud = d.conf
    d.store = d:newStore()
    self.devices[name] = d
    self.order[#self.order + 1] = name
    return d
end

function Device:newStore()
    local d = self
    local store = {}
    function store:get(k, def) local v = d.data[k]; if v == nil then return def end return v end
    function store:set(k, v) d.data[k] = v end
    function store:removeRecord(path) end
    function store:addRecord() end
    function store:isStudy() return false end
    function store:downloadDir(kind) return d.dir .. "/" .. (kind == "estudio" and "estudio" or "libros") end
    function store:studyDir() return d.dir .. "/estudio" end
    function store:queue() return d.data.queue or {} end
    function store:findRecord() return nil end
    function store:library(kind)
        local out = {}
        if kind == "estudio" then
            for rel in sh("cd '" .. d.dir .. "/estudio' && find . -type f -not -name '*.part' -not -path '*/.*' -printf '%P\\n' | sort"):gmatch("[^\n]+") do
                local subject, file = rel:match("^([^/]+)/(.+)$")
                if subject then out[#out + 1] = d:item("estudio/" .. rel, d.dir .. "/estudio/" .. rel, file, subject) end
            end
        else
            for file in sh("ls -1 '" .. d.dir .. "/libros' 2>/dev/null | grep -v '%.part$'"):gmatch("[^\n]+") do
                if not file:match("%.part$") then out[#out + 1] = d:item("libros/" .. file, d.dir .. "/libros/" .. file, file) end
            end
        end
        return out
    end
    return store
end

function Device:item(key, path, file, subject)
    local r = self.reading[key]
    return { path = path, title = file:gsub("%.%w+$", ""), authors = "", pct = r and r.pct or 0, state = r and r.state or "new",
        read_at = r and r.at, subject = subject, format = (file:match("%.(%w+)$") or ""):upper() }
end

function Device:path(key) return self.dir .. "/" .. key end
function Device:has(key) return readFile(self:path(key)) ~= nil end
function Device:content(key) return readFile(self:path(key)) end

--- Todas las claves que hay en la Boox ("libros/a.epub", "estudio/Mat/a.pdf").
function Device:keys()
    local out = {}
    for _, item in ipairs(self.store:library("lectura")) do out[#out + 1] = item.path:sub(#self.dir + 2) end
    for _, item in ipairs(self.store:library("estudio")) do out[#out + 1] = item.path:sub(#self.dir + 2) end
    table.sort(out)
    return out
end

--- Acciones del usuario en la Boox.
function Device:add(key, content)
    mkdirp(dirname(self:path(key)))
    writeFile(self:path(key), content or ("contenido de " .. key))
    self.w.model.alive[key] = true
    self.w.model.dead[key] = nil
    self.w.model.content = self.w.model.content or {}
    self.w.model.content[key] = content or ("contenido de " .. key)
end
function Device:read(key, pct, state)
    self.w:tick(2) -- dos lecturas nunca ocurren en el mismo segundo
    self.reading[key] = { pct = pct, at = self.w.now + self.offset, state = state or "reading" }
    if key:match("%.pdf$") then
        local p = self:path(key)
        self.w.docs[p] = self.w.docs[p] or {}
        self.w.docs[p].doc_pages = 100
        self.w.docs[p].last_page = math.max(1, math.floor(pct * 100))
        self.w.sidecars[p .. ".sdr/metadata"] = { mtime = self.w.now + self.offset }
    end
    self.w.model.reads[key] = self.w.model.reads[key] or {}
    self.w.model.reads[key][self.name] = { pct = pct, at = self.w.now }
end
function Device:removeHere(key)
    os.remove(self:path(key))
    self.w.Removed.removeHere(self.store, key)
    self.w.model.skip[self.name .. "|" .. key] = true
end
function Device:bringBack(key)
    self.w.Removed.bringBack(self.store, key)
    self.w.model.skip[self.name .. "|" .. key] = nil
end
function Device:removeEverywhere(key)
    os.remove(self:path(key))
    self.w.Removed.removeEverywhere(self.store, key)
    self.w.model.alive[key], self.w.model.dead[key] = nil, "boox"
end
function Device:restore(key)
    local tomb = (self.w:catalog().removed or {})[key] -- lo que la papelera de la nube le muestra a la persona
    self.w.Removed.restore(self.store, key, tomb and tonumber(tomb.at) or nil)
    if self.w.model.dead[key] == "boox" then self.w.model.alive[key], self.w.model.dead[key] = true, nil end
end
function Device:highlight(key, page, text)
    local p = self:path(key)
    self.w.docs[p] = self.w.docs[p] or {}
    local doc = self.w.docs[p]
    doc.annotations = doc.annotations or {}
    self.w.queueOps = self.w.queueOps + 1
    doc.annotations[#doc.annotations + 1] = { drawer = "lighten", color = "yellow", page = page, pageno = page, text = text or "texto",
        datetime = string.format("2026-12-12 10:%02d:%02d", math.floor(self.w.queueOps / 60) % 60, self.w.queueOps % 60),
        pboxes = { { x = 10 + self.w.queueOps, y = 20, w = 100, h = 12 } } }
    self.w.model.owner = self.w.model.owner or {}
    self.w.model.owner[key] = self.w.model.owner[key] or self.name
    doc.mtime = self.w.now + self.offset
    self.w.sidecars[p .. ".sdr/metadata"] = { mtime = self.w.now + self.offset }
    return doc.annotations[#doc.annotations]
end
function Device:eraseHighlight(key, index)
    local doc = self.w.docs[self:path(key)]
    if not (doc and doc.annotations) then return end
    local n = 0 -- el n-ésimo subrayado propio (los que llegaron de la laptop traen lector_id y no se tocan aquí)
    for i, a in ipairs(doc.annotations) do
        if not a.lector_id then n = n + 1; if n == (index or 1) then table.remove(doc.annotations, i); return end end
    end
end
function Device:annotations(key)
    local doc = self.w.docs[self:path(key)]
    return doc and doc.annotations or {}
end
function Device:queueAdd(key)
    for _, e in ipairs(self.data.queue or {}) do if e.key == key then return end end -- la pantalla no deja agregar dos veces
    self.data.queue = self.data.queue or {}
    local item = { key = key, doc = key, subject = key:match("^estudio/([^/]+)/"), prio = "primero", added = self.w.now + self.offset,
        book = { title = basename(key), id = key } }
    self.data.queue[#self.data.queue + 1] = item
    self.w.model.queue = self.w.model.queue or {}
    self.w.model.queue[key] = true
end

--- Sincroniza como lo hace la Boox. `how`: "auto" (al abrir Biblioteca: Auto.start, solo laptop)
-- o "manual:estudio" / "manual:libros" (botón Sincronizar: una sección, sirve para cualquier WebDAV).
function Device:sync(how)
    local w = self.w
    W = w
    local previous = w.cur
    w.cur = self
    how = how or (w.mode == "laptop" and "auto" or "manual:libros")
    local real_time = os.time
    os.time = function(t) if t then return real_time(t) end return w.now + self.offset end
    local saved_messages = w.messages
    w.messages, w.logs = {}, {}
    local before = w.requests
    local result = { ok = true }
    local ok, err = pcall(function()
        if how == "auto" then
            local state = {}
            w.Auto.start(self.store, state, true)
            result.syncing = state.syncing
        else
            local section = how:match("^manual:(%w+)$")
            local dir = self.dir .. "/" .. section
            local books = w.Auto.books(self.store, section)
            local queue = section == "estudio" and w.Queue.snapshot(self.store) or nil
            local rm, prog = w.Removed.snapshot(self.store), w.Progress.snapshot(self.store)
            if self.net == "off" then error("sin conexión (wifi apagado)", 0) end
            local res = json.decode(json.encode(w.Cloud.sync(self.conf, dir, books, "SimBoox", section, queue, rm, prog)))
            w.Auto.save(self.store, section, res)
            result.res = res
        end
    end)
    os.time = real_time
    result.ok, result.err = ok, not ok and tostring(err) or nil
    result.requests = w.requests - before
    result.messages, result.logs = w.messages, w.logs
    if previous then w.messages = saved_messages end
    w.cur = previous
    return result
end

---------------------------------------------------------------- la laptop (lo que hace el plugin de Obsidian)
local BIB = "dav/Biblioteca/"
function World:srvJson(name)
    local f = self.server.files[BIB .. name]
    if not f then return {} end
    local ok, t = pcall(json.decode, f.data)
    return ok and type(t) == "table" and t or {}
end
function World:srvSet(name, t)
    local body = json.encode(t)
    self.server.files[BIB .. name] = { data = body, etag = '"' .. hash(body) .. '"' }
end
function World:srvKeys()
    local out = {}
    for path in self.server:each() do
        local key = path:match("^dav/Biblioteca/(libros/[^/]+)$") or path:match("^dav/Biblioteca/(estudio/[^/]+/[^/]+)$")
        if key and not key:match("/%.") then out[#out + 1] = key end
    end
    table.sort(out)
    return out
end
function World:inCloud(key) return self.server.files[BIB .. key] ~= nil end
local function ensureDirs(self, key)
    local acc = "dav/Biblioteca"
    self.server.dirs[acc] = true
    for seg in dirname(key):gmatch("[^/]+") do acc = acc .. "/" .. seg; self.server.dirs[acc] = true end
end

-- `restored` de removed.js: al aparecer un archivo se quita su lápida de la laptop y, si la Boox
-- había hecho «borrar de todos», se avisa en altas.json con la hora de ESA lápida.
local function restored(self, key)
    if self.real then return self:bridge("added", key) end
    local q = self:srvJson("quitados.json")
    if q[key] then q[key] = nil; self:srvSet("quitados.json", q) end
    local tomb = (self:srvJson("biblioteca.json").removed or {})[key]
    if type(tomb) == "table" and tonumber(tomb.at) then
        local back = self:srvJson("altas.json")
        if not (back[key] and back[key].tomb_at == tonumber(tomb.at)) then
            back[key] = { tomb_at = tonumber(tomb.at) }
            self:srvSet("altas.json", back)
        end
    end
end
local function tomb(self, key)
    if self.real then return self:bridge("deleted", key) end
    local q = self:srvJson("quitados.json")
    q[key] = { at = math.floor(self.now) }
    self:srvSet("quitados.json", q)
end

function World:bridge(op, ...) return self._bridge(self, op, ...) end
function World:onFileArrived(key)
    self.seen[key] = true
    restored(self, key)
end
function World:laptopAdd(key, content)
    ensureDirs(self, key)
    self.model.content = self.model.content or {}
    local body = content or self.model.content[key] or ("contenido de " .. key) -- el mismo libro de siempre
    self.model.content[key] = body
    self.server.files[BIB .. key] = { data = body, etag = '"' .. hash(body) .. '"' }
    self.seen[key] = true
    self.model.alive[key], self.model.dead[key] = true, nil
    restored(self, key)
end
function World:laptopDelete(key)
    self.server.files[BIB .. key] = nil
    self.seen[key] = nil
    self.model.alive[key], self.model.dead[key] = nil, "laptop"
    tomb(self, key)
end
function World:laptopRename(old, new)
    local f = self.server.files[BIB .. old]
    self:laptopDelete(old)
    self:laptopAdd(new, f and f.data)
end
-- borrado con Obsidian cerrado, el explorador o git: Obsidian no avisa
function World:laptopDeleteOutside(key)
    self.server.files[BIB .. key] = nil
    self.model.alive[key], self.model.dead[key] = nil, "laptop"
end
-- al abrir Obsidian (reconcileBooks)
function World:laptopOpen()
    if self.real then local r = self:bridge("open"); return r.count, r.suspicious end
    local current, present = {}, {}
    for _, key in ipairs(self:srvKeys()) do present[key] = true; current[#current + 1] = key end
    local previous = {}
    for key in pairs(self.seen) do previous[#previous + 1] = key end
    local gone = {}
    for _, key in ipairs(previous) do if not present[key] then gone[#gone + 1] = key end end
    local suspicious = #previous >= 6 and #gone > #previous / 2
    if not suspicious then for _, key in ipairs(gone) do tomb(self, key) end end
    self.seen = {}
    for _, key in ipairs(current) do self.seen[key] = true end
    return #gone, suspicious
end
function World:laptopReadPage(key, page, pages)
    local t = self:srvJson("laptop.json")
    t[key] = { page = page, pages = pages or 100, time = math.floor(self.now) }
    self:srvSet("laptop.json", t)
end
function World:laptopMark(key, id, page, text)
    local t = self:srvJson("marcas.json")
    t[key] = t[key] or {}
    t[key][#t[key] + 1] = { id = id, page = page, text = text or "de la laptop", color = "yellow", datetime = "2026-12-12 09:00:00",
        boxes = { { x = 50, y = 60, w = 100, h = 12 } } }
    self:srvSet("marcas.json", t)
    self.model.marks[key] = self.model.marks[key] or {}
    self.model.marks[key][id] = true
    self.model.everMarked = self.model.everMarked or {}
    self.model.everMarked[key .. "|" .. id] = true
end
function World:laptopUnmark(key, id)
    local t = self:srvJson("marcas.json")
    local out = {}
    for _, m in ipairs(t[key] or {}) do if m.id ~= id then out[#out + 1] = m end end
    t[key] = out
    self:srvSet("marcas.json", t)
    if self.model.marks[key] then self.model.marks[key][id] = nil end
end
function World:laptopEraseBooxMark(key, ann)
    local t = self:srvJson("borrados.json")
    t[key] = t[key] or {}
    t[key][#t[key] + 1] = { datetime = ann.datetime, page = ann.page, x = ann.pboxes[1].x, y = ann.pboxes[1].y }
    self:srvSet("borrados.json", t)
end
function World:laptopQueue(op, key, title)
    self.queueOps = self.queueOps + 1
    local t = self:srvJson("porleer.json")
    t.ops = t.ops or {}
    t.ops[#t.ops + 1] = { id = "op" .. self.queueOps, op = op, key = key, doc = key, title = title or basename(key), time = math.floor(self.now),
        subject = key:match("^estudio/([^/]+)/") }
    self:srvSet("porleer.json", t)
    self.model.queue = self.model.queue or {}
    self.model.queue[key] = (op == "agregar") or nil
end
function World:catalog() return self:srvJson("biblioteca.json") end

---------------------------------------------------------------- acciones de red y de varios pasos
--- Una falla de la red para la próxima petición que cumpla `match(r)`. `kind`: "503", "429", "cuerpo", "corte", "412".
function World:fail(match, kind, times)
    local count = times or 1
    self.faults[#self.faults + 1] = function(r)
        if not match(r) then return nil end
        count = count - 1
        local out = { once = count <= 0 }
        if kind == "503" then out.code = 503
        elseif kind == "429" then out.code = 429
        elseif kind == "500" then out.code = 500
        elseif kind == "cuerpo" then out.code, out.body = 200, "<html>portal cautivo</html>"
        elseif kind == "vacio" then out.code, out.body = 200, ""
        elseif kind == "corte" then out.err = "closed"
        else out.code = 412 end
        return out
    end
end
function World:clearFaults() self.faults = {} end
local function is(method, pattern) return function(r) return r.method == method and r.url:match(pattern) end end
World.is = is

--- Sincroniza a todas las Boox (las que estén en línea) varias rondas, con la laptop encendida, y
-- aprueba los borrados retenidos. Es «dejar que todo se asiente».
function World:settle(rounds)
    self.laptopOn = true
    self:clearFaults()
    local last = {}
    for round = 1, rounds or 4 do
        for _, name in ipairs(self.order) do
            local d = self.devices[name]
            if d.net ~= "off" then
                d.net = "on"
                if self.mode == "laptop" then
                    last[name] = d:sync("auto")
                else
                    d:sync("manual:libros"); last[name] = d:sync("manual:estudio")
                end
                for _, key in ipairs(self.Removed.held(d.store)) do self.Removed.confirm(d.store, key) end
            end
        end
    end
    return last
end

-- Lo que hace el usuario en una Boox usa el reloj de ESA Boox (con su desfase), igual que al sincronizar.
for _, name in ipairs({ "add", "read", "removeHere", "bringBack", "removeEverywhere", "restore", "highlight", "eraseHighlight", "queueAdd" }) do
    local original = Device[name]
    Device[name] = function(self, ...)
        local real_time = os.time
        os.time = function(t) if t then return real_time(t) end return self.w.now + self.offset end
        local res = table.pack(pcall(original, self, ...))
        os.time = real_time
        if not res[1] then error(res[2], 0) end
        return unpack(res, 2, res.n)
    end
end

return World
