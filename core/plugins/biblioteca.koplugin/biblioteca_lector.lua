--[[--
Encuentra en la red local la laptop con el plugin «Lector» de Obsidian.

La Boox pregunta por difusión UDP y la laptop responde. Una vez vinculadas, se
la reconoce por su identificador aunque cambie de red o de dirección, y solo si
demuestra que conoce la contraseña.

Las funciones son bloqueantes: se llaman desde un proceso hijo (Jobs).
--]]
local socket = require("socket")
local http = require("socket.http")
local ltn12 = require("ltn12")
local sha2 = require("ffi/sha2")
local socketutil = require("socketutil")

local Lector = {}
local PORT = 8766

local function newUdp()
    return assert((socket.udp4 or socket.udp)())
end

-- A quién preguntar: por difusión y, como muchos routers no la reparten entre
-- equipos Wi-Fi, también una por una a todas las direcciones de la subred.
local function targets()
    local list = { "255.255.255.255" }
    local probe = newUdp()
    if probe:setpeername("192.0.2.1", 9) then -- no envía nada, solo elige la interfaz
        local ip = probe:getsockname()
        local prefix = ip and ip:match("^(%d+%.%d+%.%d+)%.")
        if prefix then
            for host = 255, 1, -1 do list[#list + 1] = prefix .. "." .. host end
        end
    end
    probe:close()
    return list
end

--- Laptops que responden: { { id, url, proof, name, nonce }, … }
function Lector.search()
    local udp = newUdp()
    assert(udp:setsockname("0.0.0.0", 0))
    udp:setoption("broadcast", true)
    udp:settimeout(0.3)
    local nonce = string.format("%d-%d", os.time(), math.floor(socket.gettime() * 1000000) % 1000000000)
    local found, seen = {}, {}
    local list = targets()
    for _ = 1, 3 do -- por Wi-Fi algún mensaje puede perderse
        for i, ip in ipairs(list) do
            udp:sendto("LECTOR? " .. nonce, ip, PORT)
            if i % 32 == 0 then socket.sleep(0.02) end -- sin saturar la cola de envío
        end
        local deadline = socket.gettime() + 1.2
        while socket.gettime() < deadline do
            local data, ip = udp:receivefrom()
            if data then
                local id, port, proof, name = data:match("^LECTOR (%w+) (%d+) (%x+) (%S+)$")
                if id and not seen[id] then
                    seen[id] = true
                    found[#found + 1] = { id = id, url = "http://" .. ip .. ":" .. port, proof = proof, name = name, nonce = nonce }
                end
            end
        end
        if #found > 0 then break end
    end
    udp:close()
    return found
end

--- Dirección actual de la laptop ya vinculada, o nil.
function Lector.find(conf)
    for _, l in ipairs(Lector.search()) do
        if l.id == conf.lector_id and l.proof == sha2.sha256(conf.password .. ":" .. l.nonce .. ":" .. l.id) then
            return l.url
        end
    end
end

--- Canjea el código de 6 cifras por los datos de conexión.
function Lector.pair(url, code)
    local chunks = {}
    socketutil:set_timeout(10, 20)
    local status = socket.skip(1, http.request{ url = url .. "/pair?code=" .. code, sink = ltn12.sink.table(chunks) })
    socketutil:reset_timeout()
    if status == 403 then error("código incorrecto o caducado. Pide uno nuevo en Obsidian.", 0) end
    if status ~= 200 then error("la laptop no respondió", 0) end
    local user, password, id = table.concat(chunks):match("^(%S+)\n(%S+)\n(%S+)")
    if not user then error("respuesta no válida", 0) end
    return { url = url, user = user, password = password, lector_id = id }
end

return Lector
