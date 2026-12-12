local home = (os.getenv("BOOX_RAIZ") or ".") .. "/core/"
package.path = home .. "plugins/biblioteca.koplugin/?.lua;" .. home .. "frontend/?.lua;" .. home .. "base/?.lua;" .. package.path
local calls = 0
package.loaded["ltn12"] = { sink = { table = function(t) return function(c) if c then t[#t+1] = c end return 1 end end, null = function() return function() return 1 end end, file = function(f) return function(c) if c then f:write(c) end return 1 end end } }
package.loaded["json"] = { decode = {} }
package.loaded["socket"] = { skip = function(n, ...) return select(n + 1, ...) end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end, USER_AGENT = "t", LARGE_BLOCK_TIMEOUT = 1, LARGE_TOTAL_TIMEOUT = 1, FILE_BLOCK_TIMEOUT = 1 }
package.loaded["mime"] = { b64 = function(s) local h = io.popen("printf %s '" .. s .. "' | base64 -w0"); local r = h:read("*a"); h:close(); return r end }
package.loaded["socket.url"] = { parse = function(u) local sch, host, port = u:match("^(%a+)://([^:/]+):?(%d*)"); return { scheme = sch, host = host, port = port ~= "" and port or nil } end,
  absolute = function(b, h) return h end }
package.loaded["socket.http"] = { request = function(r)
    calls = calls + 1
    local args = { "curl -s -D /tmp/h.txt -o /tmp/b.txt -X " .. r.method }
    for k, v in pairs(r.headers) do args[#args + 1] = string.format("-H '%s: %s'", k, v) end
    args[#args + 1] = "'" .. r.url .. "'"
    os.execute(table.concat(args, " "))
    local hf = io.open("/tmp/h.txt"):read("*a"); local bf = io.open("/tmp/b.txt"):read("*a")
    local code = tonumber(hf:match("HTTP/%S+ (%d+)"))
    local h = {}; for k, v in hf:gmatch("\r?\n([%w%-]+): ([^\r\n]*)") do h[k:lower()] = v end
    if bf ~= "" then r.sink(bf) end
    return 1, code, h, hf:match("^[^\r\n]*")
end }
package.loaded["ffi/sha2"] = nil
local Http = require("biblioteca_http")
local url = "http://localhost:8080/opds"
local pass = io.open(os.getenv("HOME") .. "/Code/boox_apps/servidor-pruebas/credenciales.txt"):read("*a"):match("contraseña: (%S+)")
Http.setCredentials({ { url = url, user = "lector", pass = pass } })
local body, err = Http.get(url)
assert(body and body:find("<feed"), "Digest: " .. tostring(err))
local first = calls
Http.get(url .. "/search")
assert(calls == first + 1, "el segundo pedido debe ir directo con Digest, sin otro 401 (" .. (calls - first) .. ")")
print("OK: Calibre con Digest (primer pedido " .. first .. " intentos, siguientes 1)")
Http.setCredentials({ { url = url, user = "lector", pass = "mal" } })
local b2, e2 = Http.get(url)
assert(not b2 and e2:find("401"), "contraseña mala debe dar 401, dio " .. tostring(e2))
print("OK: contraseña incorrecta → 401")
