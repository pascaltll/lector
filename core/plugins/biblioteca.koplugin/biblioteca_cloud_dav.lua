--[[--
WebDAV: hablar con el servidor (la laptop o un servicio en la nube).
--]]
local http = require("socket.http")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")
local lfs = require("libs/libkoreader-lfs")
local Http = require("biblioteca_http")
local Lector = require("biblioteca_lector")

local function joinUrl(base, ...)
    local url = base:gsub("/+$", "")
    for _, seg in ipairs({ ... }) do url = url .. "/" .. Http.enc(seg) end
    return url
end

--- Petición WebDAV. Devuelve código, cabeceras, cuerpo.
local function dav(conf, method, url, opts)
    opts = opts or {}
    local chunks = {}
    local headers = opts.headers or {}
    headers["User-Agent"] = socketutil.USER_AGENT
    socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
    local code, resp_headers, status = socket.skip(1, http.request{
        url = url, method = method, headers = headers,
        user = conf.user ~= "" and conf.user or nil, password = conf.password,
        source = opts.source, sink = opts.sink or ltn12.sink.table(chunks),
    })
    socketutil:reset_timeout()
    if type(code) ~= "number" then
        error("sin conexión con " .. conf.url .. " (" .. tostring(status or code) .. ")", 0)
    end
    if code == 401 then error("usuario o contraseña incorrectos", 0) end
    return code, resp_headers, table.concat(chunks)
end

local function ok(code) return code >= 200 and code < 300 end

-- Si es la laptop vinculada, su dirección puede haber cambiado: se busca de nuevo.
local function locate(conf)
    if not conf.lector_id then return end
    local url = Lector.find(conf)
    if not url then
        error("no encuentro tu laptop. Abre Obsidian, activa la sincronización y usa la misma Wi-Fi.", 0)
    end
    conf.url = url
end

local function mkcol(conf, url)
    local code = dav(conf, "MKCOL", url)
    -- 405: ya existe
    if not ok(code) and code ~= 405 then error("no se pudo crear la carpeta " .. url .. " (" .. code .. ")", 0) end
end

--- Contenido de una carpeta: archivos { [nombre] = tamaño } y subcarpetas { nombre, … }.
local function list(conf, url)
    local body = [[<?xml version="1.0"?><a:propfind xmlns:a="DAV:"><a:prop><a:resourcetype/><a:getcontentlength/></a:prop></a:propfind>]]
    local code, _, res = dav(conf, "PROPFIND", url .. "/", {
        headers = { ["Content-Type"] = "application/xml", ["Depth"] = "1", ["Content-Length"] = #body },
        source = ltn12.source.string(body),
    })
    if not ok(code) then error("no se pudo listar " .. url .. " (" .. code .. ")", 0) end
    -- un portal cautivo o un proxy responde 200 con una página: eso no es una carpeta vacía
    if type(res) ~= "string" or not res:find("multistatus", 1, true) then
        error("respuesta inválida al listar " .. url, 0)
    end
    local files, folders = {}, {}
    local function decode(x)
        x = x:gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
        x = x:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
        x = (x:match("^https?://[^/]+(.*)$") or x):gsub("/+$", "") -- solo la ruta, sin "/" final
        return x
    end
    local self_path = decode(url)
    for item in res:gmatch("<[^:>]*:?response[^>]*>(.-)</[^:>]*:?response>") do
        local path = decode(item:match("<[^:>]*:?href[^>]*>(.-)</[^:>]*:?href>") or "")
        local name = path:match("([^/]+)$") or ""
        local is_file = item:find("<[^:>]*:?resourcetype%s*/>") or item:find("<[^:>]*:?resourcetype>%s*</[^:>]*:?resourcetype>")
        if is_file then
            files[name] = tonumber(item:match("getcontentlength[^>]*>(%d+)<")) or 0
        elseif path ~= self_path and name ~= "" then -- la propia carpeta también aparece: se descarta
            folders[#folders + 1] = name
        end
    end
    return files, folders
end

local function put(conf, url, path)
    local f = assert(io.open(path, "rb"))
    local code = dav(conf, "PUT", url, {
        headers = { ["Content-Length"] = lfs.attributes(path, "size") },
        source = ltn12.source.file(f),
    })
    if not ok(code) then error("no se pudo subir " .. path:match("[^/]+$") .. " (" .. code .. ")", 0) end
end

--- Baja un archivo. Va a `.part` y solo recibe su nombre si llegó entero (`size` = el que
-- anunció el servidor, si se conoce). Ante cualquier fallo no queda nada a medias.
local function get(conf, url, path, size)
    local part = path .. ".part"
    local f = assert(io.open(part, "wb"))
    local done, code = pcall(dav, conf, "GET", url, { sink = ltn12.sink.file(f) })
    pcall(f.close, f) -- si la descarga se cortó, el sumidero no llegó a cerrarlo
    local name = path:match("[^/]+$")
    if not done then
        os.remove(part)
        error(code, 0)
    end
    if not ok(code) then
        os.remove(part)
        error("no se pudo bajar " .. name .. " (" .. code .. ")", 0)
    end
    if size and size > 0 and lfs.attributes(part, "size") ~= size then
        os.remove(part)
        error("la descarga de " .. name .. " llegó incompleta", 0)
    end
    if not os.rename(part, path) then
        os.remove(part)
        error("no se pudo guardar " .. name, 0)
    end
end

-- PDF que cambiaron en la laptop (p. ej. tras reconocer su texto): se reemplaza el
-- de aquí. Los subrayados de KOReader viven aparte y no se tocan.

--- La hora (UTC, en segundos) que dice la cabecera `Date` de una respuesta HTTP, o nil.
-- "Sat, 12 Dec 2026 04:10:58 GMT"
local MONTHS = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }
local function parseDate(text)
    if type(text) ~= "string" then return nil end
    local d, mon, y, h, mi, s = text:match("(%d+) (%a+) (%d+) (%d+):(%d+):(%d+)")
    local m = MONTHS[mon or ""]
    if not m then return nil end
    d, y, h, mi, s = tonumber(d), tonumber(y), tonumber(h), tonumber(mi), tonumber(s)
    -- días desde 1970 (calendario gregoriano), sin depender de la zona horaria del equipo
    local yy = m <= 2 and y - 1 or y
    local era = math.floor(yy / 400)
    local yoe = yy - era * 400
    local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return (era * 146097 + doe - 719468) * 86400 + h * 3600 + mi * 60 + s
end

--- Cuánto se adelanta (+) o atrasa (−) el servidor respecto de esta Boox, en segundos.
-- Las horas que se comparan entre equipos (progreso, páginas) se corrigen con esto: una Boox
-- sin red o con la pila agotada puede tener la hora muy mal. Por debajo de `tolerance` se
-- ignora (la cabecera solo tiene segundos y la respuesta tarda).
local function skew(date_header, now, tolerance)
    local server = parseDate(date_header)
    if not server then return 0 end
    local diff = server - (now or os.time())
    return math.abs(diff) > (tolerance or 120) and diff or 0
end

return { parseDate = parseDate, skew = skew, joinUrl = joinUrl, dav = dav, ok = ok, locate = locate, mkcol = mkcol, list = list, put = put, get = get }
