--[[--
Textos y datos fijos: formatos, idiomas, autores, los dos espacios.
--]]
local Sources = require("biblioteca_sources")

----------------------------------------------------------------- textos
local function mb(n) return (string.format("%.1f MB", (n or 0) / 1048576):gsub("%.", ",")) end
local function percent(p) return string.format("%d %%", math.floor((p or 0) * 100 + 0.5)) end

local ACCENT_UP = { ["á"] = "Á", ["é"] = "É", ["í"] = "Í", ["ó"] = "Ó", ["ú"] = "Ú", ["ñ"] = "Ñ", ["ü"] = "Ü",
    ["à"] = "À", ["è"] = "È", ["ç"] = "Ç" }
--- Mayúsculas que respetan tildes (string.upper solo entiende ASCII).
local function upper(s) return (s:upper():gsub("\195[\128-\191]", ACCENT_UP)) end

local function langName(code)
    for _, l in ipairs(Sources.LANGUAGES) do if l[1] == code then return l[2] end end
    return code
end

--- "Cervantes Saavedra, Miguel de" -> "Miguel de Cervantes Saavedra"
local function shortAuthor(book)
    local a = book.authors or ""
    if book.source_id == "openlibrary" then return a:match("^[^,]+") or a end
    a = a:match("^[^;\n]+") or a
    local last, first = a:match("^([^,]+),%s*([^,]+)")
    if last and not first:match("%d") then return first .. " " .. last end
    return a
end

local PLAIN = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ñ"] = "n", ["à"] = "a", ["è"] = "e", ["ç"] = "c" }
--- Texto comparable: minúsculas, sin tildes ni signos.
local function norm(str)
    str = (str or ""):gsub("\195[\128-\191]", PLAIN):lower():gsub("[^%w ]", " "):gsub("%s+", " ")
    return (str:gsub("^ ", ""):gsub(" $", ""))
end

--- Apellido principal del autor (para comparar copias del mismo libro).
local function surname(book)
    local a = book.authors or ""
    local last = a:match("^([^,;]+),") -- "Cervantes Saavedra, Miguel de"
    if not last then last = (a:match("^[^,;]+") or ""):match("(%S+)%s*$") end -- "Miguel de Cervantes"
    return norm(last or ""):match("^(%S+)") or ""
end

--- ¿Son el mismo libro? Mismo apellido y un título contiene al otro.
local function sameBook(a, b)
    local ta, tb = norm(a.title), norm(b.title)
    if #ta < 3 or #tb < 3 then return false end
    local sa, sb = surname(a), surname(b)
    if sa == "" or sb == "" or not (sa:find(sb, 1, true) or sb:find(sa, 1, true)) then return false end
    -- " don quijote " dentro de " el ingenioso hidalgo don quijote de la mancha "
    local pa, pb = " " .. ta .. " ", " " .. tb .. " "
    return pa:find(pb, 1, true) ~= nil or pb:find(pa, 1, true) ~= nil
end

local function sourceName(id)
    local s = Sources.byId[id or ""]
    return s and s.name or "Tu dispositivo"
end

local LANG_ES = {
    English = "Inglés", Spanish = "Español", French = "Francés", German = "Alemán", Italian = "Italiano",
    Portuguese = "Portugués", Latin = "Latín", Catalan = "Catalán", Galician = "Gallego",
    spa = "Español", eng = "Inglés", fre = "Francés", ger = "Alemán", ita = "Italiano", por = "Portugués",
    lat = "Latín", cat = "Catalán",
}

local EXT = { EPUB = "epub", PDF = "pdf", MOBI = "mobi", TXT = "txt" }

local DISCOVER = {
    estudio = { { "Inteligencia artificial", "machine learning" }, { "Física", "physics" },
                { "Matemáticas", "mathematics" }, { "Economía", "economics" },
                { "Programación", "programming" }, { "Estadística", "statistics" } },
    es = { { "Poesía", "poesía" }, { "Novela", "novela" }, { "Teatro", "teatro" },
           { "Cuentos", "cuentos" }, { "Filosofía", "filosofía" }, { "Historia", "historia" } },
    other = { { "Poesía", "poetry" }, { "Novela", "novel" }, { "Teatro", "drama" },
              { "Cuentos", "stories" }, { "Filosofía", "philosophy" }, { "Ciencia", "science" } },
}

-- Cada espacio tiene sus textos, su color de cabecera y sus atajos.
local MODES = {
    lectura = {
        name = "LECTURA", other = "estudio", switch = "Estudio  →",
        greeting = "¿Qué quieres leer hoy?", hint = "Buscar título, autor o tema…",
        continue = "SEGUIR LEYENDO", recent = "DESCARGADOS", lib_title = "Mis libros",
        empty = "Aún no has descargado libros. Busca uno arriba: se guardan en ",
        search_title = "Buscar libros", search_hint = "Título, autor o tema",
        header = "#000000", paper = "#FFFFFF", accent = "#000000",
        tabs = { { "home", "Inicio" }, { "results", "Buscar" }, { "library", "Mis libros" }, { "settings", "Ajustes" } },
    },
    estudio = {
        name = "ESTUDIO", other = "lectura", switch = "←  Lectura",
        greeting = "¿Qué estudiamos hoy?", hint = "Tema, título, autor o id de arXiv",
        continue = "SEGUIR ESTUDIANDO", recent = "RECIENTES", lib_title = "Mis estudios",
        empty = "Aún no hay documentos. Busca papers o libros de texto arriba, o copia tus PDF y slides en ",
        search_title = "Buscar para estudiar", search_hint = "Tema, título, autor o id de arXiv",
        header = "#1F4E79", paper = "#FFFFFF", accent = "#1F4E79",
        tabs = { { "home", "Inicio" }, { "results", "Buscar" }, { "queue", "Por leer" }, { "notes", "Notas" }, { "settings", "Ajustes" } },
    },
}

local PALETTE = { "#B4462F", "#2F5A86", "#3D6A4A", "#6B4C8A", "#8A6A2F", "#1F1F1F", "#2F6F73" }
local function hash(s)
    local h = 0
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    return h
end

local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

return {
    mb = mb, percent = percent, upper = upper, langName = langName,
    shortAuthor = shortAuthor, norm = norm, surname = surname, sameBook = sameBook,
    sourceName = sourceName, LANG_ES = LANG_ES, EXT = EXT, DISCOVER = DISCOVER,
    MODES = MODES, PALETTE = PALETTE, hash = hash, plural = plural,
}
