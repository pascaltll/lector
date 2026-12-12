-- Envío de progreso a Komga con biblioteca_http real contra el Komga de pruebas.
-- uso: luajit progreso_komga.lua URL_STREAM USUARIO CLAVE   (URL_STREAM = dirección PSE con {pageNumber})
local home = (os.getenv("BOOX_RAIZ") or ".") .. "/core/"
package.path = home .. "plugins/biblioteca.koplugin/?.lua;" .. home .. "frontend/?.lua;" .. home .. "base/?.lua;" .. package.path
local stream, user, pass = arg[1], arg[2], arg[3]
package.loaded["util"] = { unicodeCodepointToUtf8 = function(c) return utf8.char(c) end }
package.loaded["json"] = { decode = function() error("x") end }
local ltn12 = { sink = { table = function(t) return function(c) if c then t[#t+1] = c end return 1 end end, null = function() return function() return 1 end end, file = function() return function() return 1 end end },
    source = { string = function(s) local d = false; return function() if d then return nil end d = true; return s end end } }
package.loaded["ltn12"] = ltn12
package.loaded["socket"] = { skip = function(n, ...) return select(n + 1, ...) end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end, USER_AGENT = "t", LARGE_BLOCK_TIMEOUT = 1, LARGE_TOTAL_TIMEOUT = 1, FILE_BLOCK_TIMEOUT = 1 }
package.loaded["mime"] = { b64 = function(s) local h = io.popen("printf %s '" .. s .. "' | base64 -w0"); local r = h:read("*a"); h:close(); return r end }
package.loaded["socket.url"] = { parse = function(u) local sch, host, port = u:match("^(%a+)://([^:/]+):?(%d*)"); return { scheme = sch, host = host, port = port ~= "" and port or nil } end,
    absolute = function(base, href) return href end }
local seen = {}
package.loaded["socket.http"] = { request = function(r)
    local args = { "curl -s -D /tmp/ph.txt -o /tmp/pb.txt --max-time 20 -X " .. r.method }
    for k, v in pairs(r.headers) do args[#args + 1] = string.format("-H '%s: %s'", k, v) end
    if r.source then local body = r.source(); local f = io.open("/tmp/pbody.txt", "w"); f:write(body); f:close(); args[#args + 1] = "--data-binary @/tmp/pbody.txt"
        seen[#seen + 1] = { method = r.method, body = body, length = r.headers["Content-Length"] } end
    args[#args + 1] = "'" .. r.url .. "'"
    os.execute(table.concat(args, " "))
    local hf = io.open("/tmp/ph.txt"):read("*a")
    return 1, tonumber(hf:match("HTTP/%S+ (%d+)")) or 0, {}, hf:match("^[^\r\n]*")
end }
local Http = require("biblioteca_http")
local O = require("biblioteca_opds")
local fails = 0
local function check(c, l) if not c then fails = fails + 1; print("  FALLA: " .. l) else print("  ok: " .. l) end end

print("endpoint")
check(O.progressEndpoint("http://h:25600/opds/v1.2/books/ABC123/pages/{pageNumber}") == "http://h:25600/api/v1/books/ABC123/read-progress", "Komga → API de progreso")
check(O.progressEndpoint("http://h/komga/opds/v1.2/books/X/pages/{pageNumber}?a=1") == "http://h/komga/api/v1/books/X/read-progress", "Komga detrás de un prefijo")
check(O.progressEndpoint("http://h:5000/api/opds/KEY/series/3/pages/{pageNumber}") == nil, "Kavita → ninguno (lo anota solo)")
check(O.progressEndpoint(nil) == nil, "sin dirección")

local id = stream:match("/books/([^/]+)/pages/")
local ep = O.progressEndpoint(stream)
Http.setCredentials({ { url = ep, user = user, pass = pass } })
print("envío real")
local code = Http.send("PATCH", ep, '{"page":3,"completed":false}', { ["Content-Type"] = "application/json" })
check(code == 204, "PATCH page=3 → " .. tostring(code))
check(seen[1] and seen[1].method == "PATCH" and tonumber(seen[1].length) == #seen[1].body, "cuerpo y Content-Length coinciden")
code = Http.send("PATCH", ep, '{"page":6,"completed":true}', { ["Content-Type"] = "application/json" })
check(code == 204, "PATCH completado → " .. tostring(code))
code = Http.send("PATCH", ep:gsub(id, "NOEXISTE"), '{"page":1,"completed":false}', { ["Content-Type"] = "application/json" })
check(code == 404, "libro inexistente → " .. tostring(code))
Http.setCredentials({ { url = ep, user = user, pass = "mala" } })
code = Http.send("PATCH", ep, '{"page":1,"completed":false}', { ["Content-Type"] = "application/json" })
check(code == 401, "contraseña mala → " .. tostring(code))
os.exit(fails == 0 and 0 or 1)
