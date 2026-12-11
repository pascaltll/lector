--[[--
Sincroniza la página donde te quedaste en cada PDF con la laptop.

La laptop publica sus páginas en «Biblioteca/laptop.json»; la Boox publica las
suyas en biblioteca.json (clave `positions`). Gana el último sitio donde se leyó.
--]]
local Position = {}

--- Decide qué hacer con un documento.
-- state  = lo acordado la última vez { page, laptop_time }
-- boox   = { page, time } o nil si nunca se abrió aquí
-- laptop = { page, time } o nil
-- Devuelve "apply" (mover la Boox), "publish" (avisar a la laptop) o nil.
function Position.decide(state, boox, laptop)
    local laptop_new = laptop ~= nil and laptop.time > (state and state.laptop_time or 0)
    local boox_new = boox ~= nil and (state == nil or boox.page ~= state.page)
    if laptop_new and boox_new then
        return laptop.time > boox.time and "apply" or "publish"
    elseif laptop_new then
        return "apply"
    elseif boox_new then
        return "publish"
    end
end

--- Aplica la decisión a cada PDF. Modifica `catalog.positions`.
function Position.run(catalog, laptop, section, local_books)
    local DocSettings = require("docsettings")
    local DataStorage = require("datastorage")
    local rapidjson = require("rapidjson")
    local lfs = require("libs/libkoreader-lfs")
    local state_file = DataStorage:getSettingsDir() .. "/biblioteca_posiciones.json"
    local states = {}
    local f = io.open(state_file, "r")
    if f then
        local ok, data = pcall(rapidjson.decode, f:read("*a"))
        if ok and type(data) == "table" then states = data end
        f:close()
    end
    if type(catalog.positions) ~= "table" then catalog.positions = {} end

    local result = { received = 0, sent = 0 }
    for _, b in ipairs(local_books) do
        if b.name:lower():match("%.pdf$") then
            local key = section .. "/" .. b.name
            local boox, pages
            local sidecar = DocSettings:findSidecarFile(b.path)
            if sidecar then
                local ds = DocSettings:open(b.path)
                local page = ds:readSetting("last_page")
                pages = ds:readSetting("doc_pages")
                if page then boox = { page = page, time = lfs.attributes(sidecar, "modification") or 0 } end
            end
            local other = type(laptop[key]) == "table" and laptop[key] or nil
            local state = states[key]
            local action = Position.decide(state, boox, other)
            if action == "apply" then
                local page = pages and math.min(other.page, pages) or other.page
                if not boox or boox.page ~= page then
                    local ds = DocSettings:open(b.path)
                    ds:saveSetting("last_page", page)
                    if (other.pages or 0) > 0 then ds:saveSetting("percent_finished", page / other.pages) end
                    ds:flush()
                    result.received = result.received + 1
                end
                states[key] = { page = page, laptop_time = other.time }
            elseif action == "publish" then
                catalog.positions[key] = { page = boox.page, pages = pages, time = boox.time }
                states[key] = { page = boox.page, laptop_time = other and other.time or (state and state.laptop_time) or 0 }
                result.sent = result.sent + 1
            end
        end
    end

    local out = io.open(state_file, "w")
    if out then
        out:write(rapidjson.encode(states))
        out:close()
    end
    return result
end

return Position
