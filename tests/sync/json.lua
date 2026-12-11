-- JSON mínimo (solo para la prueba): hace de rapidjson
local M = {}
local function enc(v)
    local t = type(v)
    if t == "table" then
        if #v > 0 or next(v) == nil then local o = {}; for i, x in ipairs(v) do o[i] = enc(x) end; return "[" .. table.concat(o, ",") .. "]" end
        local keys = {}; for k in pairs(v) do keys[#keys + 1] = tostring(k) end; table.sort(keys)
        local o = {}; for _, k in ipairs(keys) do o[#o + 1] = enc(k) .. ":" .. enc(v[k] ~= nil and v[k] or v[tonumber(k)]) end
        return "{" .. table.concat(o, ",") .. "}"
    elseif t == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
    else return tostring(v) end
end
M.encode = function(v) return enc(v) end
M.decode = function(s)
    local i = 1
    local function ws() i = s:find("%S", i) or #s + 1 end
    local val
    local function str() local j = i + 1; local o = {}
        while true do local c = s:sub(j, j)
            if c == '"' then i = j + 1; return table.concat(o) end
            if c == "\\" then local n = s:sub(j + 1, j + 1)
                if n == "u" then o[#o + 1] = utf8.char(tonumber(s:sub(j + 2, j + 5), 16)); j = j + 6
                else o[#o + 1] = ({ n = "\n", t = "\t", r = "\r" })[n] or n; j = j + 2 end
            else o[#o + 1] = c; j = j + 1 end end end
    function val() ws(); local c = s:sub(i, i)
        if c == "{" then local t = {}; i = i + 1; ws(); if s:sub(i, i) == "}" then i = i + 1; return t end
            while true do ws(); local k = str(); ws(); i = i + 1; t[k] = val(); ws(); local d = s:sub(i, i); i = i + 1; if d == "}" then return t end end
        elseif c == "[" then local t = {}; i = i + 1; ws(); if s:sub(i, i) == "]" then i = i + 1; return t end
            while true do t[#t + 1] = val(); ws(); local d = s:sub(i, i); i = i + 1; if d == "]" then return t end end
        elseif c == '"' then return str()
        else local w = s:match("^[%w%.%-%+]+", i); i = i + #w
            if w == "true" then return true elseif w == "false" then return false elseif w == "null" then return nil end
            return tonumber(w) end end
    return val()
end
return M
