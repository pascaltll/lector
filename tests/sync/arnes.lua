-- Ejecuta el Cloud.sync real contra el servidor WebDAV de prueba.
-- uso: luajit arnes.lua PUERTO CARPETA_LOCAL ESCENARIO [CARPETA_SERVIDOR]
-- (ver correr.sh: levanta servidor.py y corre las lápidas)
local HERE = (arg[0]:match("^(.*)/[^/]*$") or ".")
local dir = HERE .. "/../../core/plugins/biblioteca.koplugin/"
package.path = dir .. "?.lua;" .. HERE .. "/?.lua;" .. package.path
local PORT, LOCAL, SCENARIO = arg[1], arg[2], arg[3]
local function now() local h = io.popen("date +%s.%N"); local v = tonumber(h:read("*a")); h:close(); return v end
local function sh(c) local h = io.popen(c); local r = h:read("*a"); h:close(); return r end

package.loaded["rapidjson"] = require("json")
local ltn = { source = {}, sink = {} }
ltn.source.string = function(s) local d = false; return function() if d then return nil end d = true; return s end end
ltn.source.file = function(f) return function() local c = f:read(65536); if not c then f:close() end return c end end
ltn.sink.table = function(t) return function(c) if c then t[#t + 1] = c end return 1 end end
ltn.sink.file = function(f) return function(c) if c then f:write(c) else f:close() end return 1 end end
package.loaded["ltn12"] = ltn
package.loaded["socket"] = { skip = function(n, ...) return select(n + 1, ...) end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end, USER_AGENT = "t", FILE_BLOCK_TIMEOUT = 1, FILE_TOTAL_TIMEOUT = 1 }
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(p, what) local s = tonumber(sh("stat -c %s '" .. p .. "' 2>/dev/null")); if what == "size" then return s end return s and "file" end,
    mkdir = function(p) os.execute("mkdir -p '" .. p .. "'") end }
package.loaded["biblioteca_http"] = { enc = function(s) return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end }
for _, n in ipairs({ "biblioteca_position", "biblioteca_marks", "biblioteca_neo", "biblioteca_queue" }) do package.loaded[n] = {} end
package.loaded["biblioteca_position"].run = function() return { received = 0 } end
package.loaded["biblioteca_neo"] = {}
local Annotations = require("biblioteca_annotations") -- el real: pushMarks usa Annotations.publish
Annotations.run = function() return 0 end
package.loaded["biblioteca_marks"].run = function() return 0 end
package.loaded["biblioteca_neo"].run = function() end
package.loaded["biblioteca_lector"] = { find = function(c) return c.url end }
local requests = 0
PUT_HOOK = nil -- las pruebas lo usan para colar otra sincronización justo antes de un PUT del catálogo
package.loaded["socket.http"] = { request = function(r)
    requests = requests + 1
    if PUT_HOOK_EACH and r.method == "PUT" and r.url:match("biblioteca%.json$") then PUT_HOOK_EACH() end
    if PUT_HOOK and r.method == "PUT" and r.url:match("biblioteca%.json$") then local h = PUT_HOOK; PUT_HOOK = nil; h() end
    local args = { "curl -s -D /tmp/nh.txt -o /tmp/nb.txt --max-time 300" }
    local body
    if r.source then local parts = {}; while true do local c = r.source(); if not c then break end parts[#parts + 1] = c end; body = table.concat(parts) end
    if r.method == "PUT" then
        local f = io.open("/tmp/nu.bin", "wb"); f:write(body or ""); f:close(); args[#args + 1] = "-T /tmp/nu.bin"
    elseif body then
        local f = io.open("/tmp/nu.bin", "wb"); f:write(body); f:close(); args[#args + 1] = "-X " .. r.method .. " --data-binary @/tmp/nu.bin"
    else args[#args + 1] = "-X " .. r.method end
    for k, v in pairs(r.headers or {}) do if k ~= "Content-Length" then args[#args + 1] = string.format("-H '%s: %s'", k, v) end end
    if r.user then args[#args + 1] = "-u " .. r.user .. ":" .. (r.password or "") end
    args[#args + 1] = "'" .. r.url .. "'"
    os.execute(table.concat(args, " "))
    local hf = io.open("/tmp/nh.txt"):read("*a"); local bf = io.open("/tmp/nb.txt"):read("*a")
    local code = tonumber(hf:match("HTTP/%S+ (%d+)")) or 0
    if bf ~= "" and r.sink then r.sink(bf) end
    local headers = {}
    for name, value in hf:gmatch("\n([%w%-]+):%s*([^\r\n]*)") do headers[name:lower()] = value end
    return 1, code, headers, hf:match("^[^\r\n]*")
end }
local Cloud = require("biblioteca_cloud")
local conf = { url = "http://127.0.0.1:" .. PORT .. (os.getenv("DAV_BASE") or "/dav"), user = "u", password = "p" }

local function books(dirpath, skip)
    local out = {}
    for name in sh("ls '" .. dirpath .. "'"):gmatch("[^\n]+") do
        if not (skip and skip[name]) then
            out[#out + 1] = { name = name, path = dirpath .. "/" .. name, size = 0,
                meta = { title = name, authors = "Prueba", progress = 0.25, status = "reading", format = "EPUB" } }
        end
    end
    return out
end
local function run(label, list)
    local t0, r0 = now(), requests
    local ok, res = pcall(Cloud.sync, conf, LOCAL, list, "Boox", "libros")
    local dt = now() - t0
    if ok then print(string.format("%-34s %6.1f s  peticiones %-5d subidos %-4d bajados %-4d total %d", label, dt, requests - r0, #res.up, #res.down, res.total))
    else print(string.format("%-34s %6.1f s  peticiones %-5d ERROR: %s", label, dt, requests - r0, tostring(res))) end
    if ok and res.failed and #res.failed > 0 then print("   fallidos: " .. #res.failed .. " (" .. res.failed[1].error .. ")") end
    return ok, res
end

if SCENARIO == "sin_etag" then
    return dofile(HERE .. "/sin_etag.lua")({ Cloud = Cloud, conf = conf, sh = sh, ROOT = LOCAL })
elseif SCENARIO == "fallos" then
    return dofile(HERE .. "/fallos.lua")({ Cloud = Cloud, conf = conf, sh = sh, PORT = PORT, ROOT = LOCAL })
elseif SCENARIO == "carrera" then
    return dofile(HERE .. "/carrera.lua")({ Cloud = Cloud, conf = conf, sh = sh, PORT = PORT, ROOT = LOCAL })
elseif SCENARIO == "progreso" then
    return dofile(HERE .. "/progreso.lua")({ Cloud = Cloud, conf = conf, sh = sh, PORT = PORT, ROOT = LOCAL })
elseif SCENARIO == "lapidas" then
    return dofile(HERE .. "/lapidas.lua")({ Cloud = Cloud, conf = conf, sh = sh, PORT = PORT, ROOT = LOCAL })
elseif SCENARIO == "base" then
    run("1. primera sincronización", books(LOCAL))
    run("2. sin cambios", books(LOCAL))
    -- se borran 50 libros en la Boox
    local skip, n = {}, 0
    for name in sh("ls '" .. LOCAL .. "'"):gmatch("[^\n]+") do if n < 50 then skip[name] = true; os.remove(LOCAL .. "/" .. name); n = n + 1 end end
    local ok, res = run("3. tras borrar 50 en la Boox", books(LOCAL))
    print("   → vuelven a bajarse: " .. (ok and #res.down or "?") .. " de los 50 borrados")
elseif SCENARIO == "falla" then
    run("1. con un fallo a mitad", books(LOCAL))
elseif SCENARIO == "reintento" then
    run("2. reintento sin fallo", books(LOCAL))
end
