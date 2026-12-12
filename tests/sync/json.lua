-- JSON mínimo (solo para la prueba): hace de rapidjson
local M = {}
local function enc(v)
    local t = type(v)
    if t == "table" then
        if #v > 0 or next(v) == nil then local o = {}; for i, x in ipairs(v) do o[i] = enc(x) end; return "[" .. table.concat(o, ",") .. "]" end
        local keys = {}; for k in pairs(v) do keys[#keys + 1] = tostring(k) end; table.sort(keys)
        local o = {}; for _, k in ipairs(keys) do o[#o + 1] = enc(k) .. ":" .. enc((function() local x = v[k]; if x == nil then x = v[tonumber(k)] end return x end)()) end
        return "{" .. table.concat(o, ",") .. "}"
    elseif t == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
    else return tostring(v) end
end
M.encode = function(v) return enc(v) end
M.decode = function(s)
    local i = 1
    local function ws() i = s:find("%S", i) or #s + 1 end
    local val
    local function str() if s:sub(i, i) ~= '"' then error("JSON inválido") end local j = i + 1; local o = {}
        while true do
            local e = s:find('["\\]', j) -- trozos enteros, no letra a letra
            if not e then error("JSON cortado") end
            if e > j then o[#o + 1] = s:sub(j, e - 1) end
            local c = s:sub(e, e)
            if c == '"' then i = e + 1; return table.concat(o) end
            local n = s:sub(e + 1, e + 1)
            if n == "u" then o[#o + 1] = (function(cp) return cp < 256 and string.char(cp) or "?" end)(tonumber(s:sub(e + 2, e + 5), 16)); j = e + 6
            else o[#o + 1] = ({ n = "\n", t = "\t", r = "\r" })[n] or n; j = e + 2 end
        end end
    function val() ws(); local c = s:sub(i, i)
        if c == "{" then local t = {}; i = i + 1; ws(); if s:sub(i, i) == "}" then i = i + 1; return t end
            while true do ws(); local k = str(); ws(); i = i + 1; t[k] = val(); ws(); local d = s:sub(i, i); i = i + 1; if d == "}" then return t end end
        elseif c == "[" then local t = {}; i = i + 1; ws(); if s:sub(i, i) == "]" then i = i + 1; return t end
            while true do t[#t + 1] = val(); ws(); local d = s:sub(i, i); i = i + 1; if d == "]" then return t end end
        elseif c == '"' then return str()
        else local w = s:match("^[%w%.%-%+]+", i); if not w then error("JSON inválido") end i = i + #w
            if w == "true" then return true elseif w == "false" then return false elseif w == "null" then return nil end
            return tonumber(w) end end
    local v = val(); ws(); if i <= #s then error("JSON con basura al final") end
    return v
end
return M
