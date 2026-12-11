--[[--
Peticiones HTTP para el plugin Biblioteca.

KOReader usa LuaSocket + LuaSec. Las llamadas son *bloqueantes*: la interfaz
se congela mientras duran, por eso el navegador muestra un aviso antes.
Seguimos las redirecciones a mano (archive.org redirige a sus servidores).
--]]
local JSON = require("json")
local http = require("socket.http")
local ltn12 = require("ltn12")
local socket = require("socket")
local socket_url = require("socket.url")
local socketutil = require("socketutil")
local mime = require("mime")

local M = {}

-- Usuario y contraseña de los catálogos privados: solo se envían al servidor al que
-- pertenecen (mismo esquema, dirección y puerto), también tras una redirección.
-- logins[origen] = { user, pass, scheme = nil | "basic" | "digest", challenge, nc }
local logins = {}

local function origin(url)
    local parts = socket_url.parse(url or "")
    if not (parts and parts.host and parts.scheme) then return nil end
    return parts.scheme .. "://" .. parts.host:lower() .. ":" .. (parts.port or (parts.scheme == "https" and "443" or "80"))
end

--- Registra los catálogos con usuario: lista de { url, user, pass }.
function M.setCredentials(list)
    logins = {}
    for _, c in ipairs(list or {}) do
        local key = origin(c.url)
        if key and (c.user or "") ~= "" then
            logins[key] = { user = c.user, pass = c.pass or "" }
        end
    end
end

-- Lee los parámetros de «WWW-Authenticate: Digest realm="x", nonce="y", …».
local function parseChallenge(header)
    local list = type(header) == "table" and header or { header }
    for _, h in ipairs(list) do
        local rest = tostring(h):match("^%s*[Dd]igest%s+(.*)")
        if rest then
            local c = {}
            for k, v in rest:gmatch('(%w+)="([^"]*)"') do c[k:lower()] = v end
            for k, v in rest:gmatch('(%w+)=([^%s,"]+)') do c[k:lower()] = c[k:lower()] or v end
            if c.nonce then return c end
        end
    end
end

local function digestHeader(login, method, url)
    local c = login.challenge
    login.nc = (login.nc or 0) + 1
    local nc = string.format("%08x", login.nc)
    local cnonce = string.format("%08x%08x", os.time(), math.random(0, 0x7fffffff))
    local uri = url:match("^%a+://[^/]*(.*)$") or "/"
    if uri == "" then uri = "/" end
    local md5 = require("ffi/sha2").md5
    local ha1 = md5(login.user .. ":" .. (c.realm or "") .. ":" .. login.pass)
    local ha2 = md5(method .. ":" .. uri)
    local qop = c.qop and c.qop:find("auth", 1, true) and "auth" or nil
    local response = qop and md5(table.concat({ ha1, c.nonce, nc, cnonce, qop, ha2 }, ":"))
        or md5(ha1 .. ":" .. c.nonce .. ":" .. ha2)
    local parts = { string.format('username="%s", realm="%s", nonce="%s", uri="%s", response="%s"',
        login.user, c.realm or "", c.nonce, uri, response) }
    if qop then parts[#parts + 1] = string.format('qop=%s, nc=%s, cnonce="%s"', qop, nc, cnonce) end
    if c.opaque then parts[#parts + 1] = string.format('opaque="%s"', c.opaque) end
    return "Digest " .. table.concat(parts, ", ")
end

-- Cabecera Authorization para esta petición (nil si aún no sabemos qué pide el servidor).
local function authorization(login, method, url)
    if not login then return nil end
    if login.scheme == "digest" then return digestHeader(login, method, url) end
    if login.scheme == "basic" then return "Basic " .. mime.b64(login.user .. ":" .. login.pass) end
end

local REDIRECTS = { [301] = true, [302] = true, [303] = true, [307] = true, [308] = true }

-- make_sink() se llama en cada intento para empezar con un destino limpio.
local function request(url, make_sink, block_timeout, total_timeout, method, extra_headers, body)
    method = method or "GET"
    local retried = {} -- origen -> ya reintentamos tras un 401
    for _ = 1, 8 do
        local key = origin(url) or ""
        local login = logins[key]
        socketutil:set_timeout(block_timeout, total_timeout)
        local code, headers, status = socket.skip(1, http.request{
            url = url,
            method = method,
            redirect = false,
            sink = make_sink(),
            source = body and ltn12.source.string(body) or nil, -- uno nuevo en cada intento (Digest repite la petición)
            headers = (function()
                local h = { ["Accept-Encoding"] = "identity", ["User-Agent"] = socketutil.USER_AGENT,
                    Authorization = authorization(login, method, url),
                    ["Content-Length"] = body and #body or nil }
                for k, v in pairs(extra_headers or {}) do h[k] = v end
                return h
            end)(),
        })
        socketutil:reset_timeout()
        if REDIRECTS[code] and headers and headers.location then
            url = socket_url.absolute(url, headers.location)
        elseif code == 401 and login and not retried[key] then
            -- El servidor pide usuario: Digest si lo ofrece (Calibre), si no Basic (Komga).
            retried[key] = true
            local challenge = parseChallenge(headers and headers["www-authenticate"])
            if challenge then
                login.scheme, login.challenge, login.nc = "digest", challenge, 0
            else
                login.scheme = "basic"
            end
        else
            return code, headers, status
        end
    end
    return nil, nil, "demasiadas redirecciones"
end

--- Devuelve el cuerpo, o nil, error, código, cabeceras.
function M.get(url, headers)
    local chunks
    local code, resp_headers, status = request(url, function()
        chunks = {}
        return ltn12.sink.table(chunks)
    end, socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT, nil, headers)
    if code ~= 200 then
        return nil, tostring(status or code or "sin conexión"), code, resp_headers
    end
    return table.concat(chunks)
end

function M.getJSON(url, headers)
    local body, err, code, resp_headers = M.get(url, headers)
    if not body then return nil, err, code, resp_headers end
    local ok, data = pcall(JSON.decode, body, JSON.decode.simple)
    if not ok or type(data) ~= "table" then return nil, "respuesta no válida" end
    return data
end

--- Petición con cuerpo (PATCH, POST…). Devuelve el código, o nil y el error si no hubo conexión.
function M.send(method, url, body, headers)
    local code, _, status = request(url, function() return ltn12.sink.null() end,
        socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT, method, headers, body)
    if not code then return nil, tostring(status or "sin conexión") end
    return code
end

--- Descarga un archivo a disco. Devuelve true o nil, error.
function M.download(url, path)
    local fh
    local code, _, status = request(url, function()
        if fh then pcall(fh.close, fh) end
        fh = assert(io.open(path, "wb"))
        return ltn12.sink.file(fh)
    end, socketutil.FILE_BLOCK_TIMEOUT, 600)
    if fh then pcall(fh.close, fh) end
    if code ~= 200 then
        os.remove(path)
        return nil, tostring(status or code or "sin conexión")
    end
    return true
end

--- Tamaño del archivo (Content-Length) o nil.
function M.size(url)
    local code, headers = request(url, function() return ltn12.sink.null() end, 10, 20, "HEAD")
    if code == 200 and headers then return tonumber(headers["content-length"]) end
end

function M.enc(s)
    return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

return M
