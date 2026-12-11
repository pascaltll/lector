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
            logins[key] = "Basic " .. mime.b64(c.user .. ":" .. (c.pass or ""))
        end
    end
end

local REDIRECTS = { [301] = true, [302] = true, [303] = true, [307] = true, [308] = true }

-- make_sink() se llama en cada intento para empezar con un destino limpio.
local function request(url, make_sink, block_timeout, total_timeout, method, extra_headers)
    for _ = 1, 6 do
        socketutil:set_timeout(block_timeout, total_timeout)
        local code, headers, status = socket.skip(1, http.request{
            url = url,
            method = method or "GET",
            redirect = false,
            sink = make_sink(),
            headers = (function()
                local h = { ["Accept-Encoding"] = "identity", ["User-Agent"] = socketutil.USER_AGENT,
                    Authorization = logins[origin(url) or ""] }
                for k, v in pairs(extra_headers or {}) do h[k] = v end
                return h
            end)(),
        })
        socketutil:reset_timeout()
        if REDIRECTS[code] and headers and headers.location then
            url = socket_url.absolute(url, headers.location)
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
