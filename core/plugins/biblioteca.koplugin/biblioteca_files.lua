--[[--
Rutas y archivos JSON.
--]]
local Files = {}

--- /sdcard y /storage/emulated/0 son la misma carpeta: una sola forma de escribirla.
function Files.canon(path) return (path:gsub("^/sdcard/", "/storage/emulated/0/")) end

--- La tabla guardada en un archivo JSON, o nil si no está o no se entiende.
function Files.readJson(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local ok, data = pcall(require("rapidjson").decode, f:read("*a"))
    f:close()
    return ok and type(data) == "table" and data or nil
end

function Files.writeJson(path, data)
    local out = io.open(path, "w")
    if out then
        out:write(require("rapidjson").encode(data))
        out:close()
    end
end

return Files
