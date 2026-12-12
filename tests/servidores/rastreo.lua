-- Rastreo masivo: recorre todo el árbol de un catálogo con biblioteca_opds + biblioteca_http reales.
-- uso: luajit rastreo.lua URL USUARIO CLAVE [máx_peticiones]
local home = (os.getenv("BOOX_RAIZ") or ".") .. "/core/"
package.path = home .. "plugins/biblioteca.koplugin/?.lua;" .. home .. "frontend/?.lua;" .. home .. "base/?.lua;" .. package.path
local root, user, pass, maxreq = arg[1], arg[2], arg[3], tonumber(arg[4]) or 3000
local function now() local h = io.popen("date +%s.%N"); local v = tonumber(h:read("*a")); h:close(); return v end
local reqs, req_time = 0, 0
package.loaded["util"] = { unicodeCodepointToUtf8 = function(c) return utf8 and utf8.char(c) or "?" end }
package.loaded["json"] = { decode = function() error("json no usado") end }
package.loaded["ltn12"] = { sink = { table = function(t) return function(c) if c then t[#t+1] = c end return 1 end end, null = function() return function() return 1 end end, file = function() return function() return 1 end end } }
package.loaded["socket"] = { skip = function(n, ...) return select(n + 1, ...) end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end, USER_AGENT = "t", LARGE_BLOCK_TIMEOUT = 1, LARGE_TOTAL_TIMEOUT = 1, FILE_BLOCK_TIMEOUT = 1 }
package.loaded["mime"] = { b64 = function(s) local h = io.popen("printf %s '" .. s .. "' | base64 -w0"); local r = h:read("*a"); h:close(); return r end }
local function parse(u) local sch, host, port = u:match("^(%a+)://([^:/]+):?(%d*)"); return { scheme = sch, host = host, port = port ~= "" and port or nil } end
local function absolute(base, href)
    if href:match("^https?://") then return href end
    local origin = base:match("^(https?://[^/]+)")
    if href:sub(1, 1) == "/" then return origin .. href end
    return (base:gsub("[^/]*$", "")) .. href
end
package.loaded["socket.url"] = { parse = parse, absolute = absolute }
package.loaded["socket.http"] = { request = function(r)
    local t0 = now()
    local args = { "curl -s -D /tmp/rh.txt -o /tmp/rb.txt --max-time 60 -X " .. r.method }
    for k, v in pairs(r.headers) do args[#args + 1] = string.format("-H '%s: %s'", k, v) end
    args[#args + 1] = "'" .. r.url .. "'"
    os.execute(table.concat(args, " "))
    local hf = io.open("/tmp/rh.txt"):read("*a"); local bf = io.open("/tmp/rb.txt"):read("*a")
    local code = tonumber(hf:match("HTTP/%S+ (%d+)")) or 0
    local h = {}; for k, v in hf:gmatch("\r?\n([%w%-]+): ([^\r\n]*)") do h[k:lower()] = v end
    if bf ~= "" then r.sink(bf) end
    req_time = req_time + (now() - t0); reqs = reqs + 1
    return 1, code, h, hf:match("^[^\r\n]*")
end }
local Http = require("biblioteca_http")
local O = require("biblioteca_opds")
Http.setCredentials({ { url = root, user = user, pass = pass } })
local cat = { id = "r", name = "R", url = root }

local t_start, parse_time = now(), 0
local seen_url, books, folders_seen, errors, pages = {}, {}, 0, {}, 0
local formats, streams, max_feed = {}, 0, 0
local queue = { root }; seen_url[root] = true
local head = 1
while head <= #queue and reqs < maxreq do
    local url = queue[head]; head = head + 1
    local tp = now()
    local view, err = O.browse(cat, url)
    local dt = now() - tp
    if not view then errors[#errors + 1] = url .. " -> " .. tostring(err)
    else
        pages = pages + 1
        max_feed = math.max(max_feed, #view.folders + #view.books)
        for _, f in ipairs(view.folders) do
            folders_seen = folders_seen + 1
            if not seen_url[f.url] then seen_url[f.url] = true; queue[#queue + 1] = f.url end
        end
        if view.next and not seen_url[view.next] then seen_url[view.next] = true; queue[#queue + 1] = view.next end
        for _, b in ipairs(view.books) do
            local id = b.id
            if not books[id] then
                books[id] = b
                for _, f in ipairs(b.formats or {}) do formats[f.label] = (formats[f.label] or 0) + 1 end
                if b.stream then streams = streams + 1 end
            end
        end
    end
end
local total = now() - t_start
local n = 0; for _ in pairs(books) do n = n + 1 end
print(string.format("peticiones: %d  páginas leídas: %d  carpetas vistas: %d  libros distintos: %d", reqs, pages, folders_seen, n))
print(string.format("tiempo total: %.1f s  (red %.1f s, análisis %.1f s)  media por página: %.0f ms", total, req_time, total - req_time, total / math.max(1, pages) * 1000))
print(string.format("entrada más grande: %d elementos   memoria Lua: %.1f MB", max_feed, collectgarbage("count") / 1024))
local f = {}; for k, v in pairs(formats) do f[#f + 1] = k .. "=" .. v end; table.sort(f)
print("formatos: " .. table.concat(f, " ") .. "   con streaming: " .. streams)
print("errores: " .. #errors); for i = 1, math.min(5, #errors) do print("  " .. errors[i]) end
