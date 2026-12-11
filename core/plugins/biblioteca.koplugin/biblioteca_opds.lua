--[[--
Catálogos OPDS: textos.info, Calibre, Kavita, Komga o cualquier servidor que lo hable.

Un catálogo OPDS es una página que describe libros en un formato fijo: XML (Atom, versión 1.x)
o JSON (versión 2.0). Aquí se lee ese formato y se convierte a los mismos libros que
devuelven las demás fuentes, de modo que la búsqueda, la estantería y las descargas
funcionan igual con todos.

    source(cat)   → una fuente con search(consulta) para el buscador
    test(cat)     → comprueba que el catálogo responde y tiene búsqueda

Un catálogo (`cat`) es { id, name, url, user, pass }. Las credenciales las envía
biblioteca_http solo a ese servidor (ver Http.setCredentials).

El lector de XML viene del plugin OPDS de KOReader (que se quitó) y este módulo lo
sustituye: se conserva solo lo que la búsqueda necesita.
--]]
local Http = require("biblioteca_http")
local JSON = require("json")
local luxl = require("luxl")
local ffi = require("ffi")
local socket_url = require("socket.url")
local util = require("util")

local O = {}

local ACCEPT = { Accept = "application/atom+xml, application/opds+json;q=0.9, */*;q=0.5" }

---------------------------------------------------------------- XML → tablas
local ENTITIES = { lt = "<", gt = ">", amp = "&", quot = '"', apos = "'" }

local function unescape(str)
    return (str:gsub("(&(#?)([%d%a]+);)", function(orig, hash, name)
        if ENTITIES[name] then return ENTITIES[name] end
        if hash == "#" then
            local code = name:sub(1, 1) == "x" and tonumber(name:sub(2), 16) or tonumber(name)
            if code then return util.unicodeCodepointToUtf8(code) end
        end
        return orig
    end))
end

-- Estos elementos pueden repetirse: se guardan siempre como lista.
local REPEATED = { entry = true, link = true, Url = true, author = true }

local function build(lexer, element)
    element = element or {}
    local attr
    for event, offset, size in lexer:Lexemes() do
        local text = ffi.string(lexer.buf + offset, size)
        if event == luxl.EVENT_START then
            if text ~= "xml" then
                local child = build(lexer)
                if REPEATED[text] then
                    element[text] = element[text] or {}
                    table.insert(element[text], child)
                elseif type(element) == "table" then
                    element[text] = child
                end
            end
        elseif event == luxl.EVENT_ATTR_NAME then
            attr = unescape(text)
        elseif event == luxl.EVENT_ATTR_VAL then
            element[attr] = unescape(text)
            attr = nil
        elseif event == luxl.EVENT_TEXT then
            element = unescape(text)
        elseif event == luxl.EVENT_END then
            return element
        end
    end
    return element
end

--- Lee un documento XML. Primero se arreglan los trozos que luxl no entiende.
function O.parseXML(text)
    text = text:gsub("^\239\187\191", "")
    text = text:gsub("<%?xml%-stylesheet.-%?>", "")
    text = text:gsub("<!%-%-.-%-%->", "")
    text = text:gsub("<([%l:]+)/>", "<%1 />")
    text = text:gsub("<([bh]r)>", "<%1 />")
    text = text:gsub("<!%[CDATA%[(.-)%]%]>", function(s)
        return (s:gsub("%p", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" }))
    end)
    text = text:gsub("<content%s+[^<>]-/>", "<content />")
    text = text:gsub('<content type=".-">', "<content>")
    text = text:gsub("<content>(.-)</content>", function(s)
        return '<content type="text">' .. s:gsub("%p", { ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&apos;" }) .. "</content>"
    end)
    local lexer = luxl.new(text, #text)
    return assert(build(lexer))
end

---------------------------------------------------------------- pedir un catálogo
local function absolute(base, href)
    return socket_url.absolute(base, href)
end

--- Un valor suelto o una lista: siempre una lista.
local function asList(v)
    if v == nil then return {} end
    if type(v) == "table" and (v[1] ~= nil or next(v) == nil) then return v end
    return { v }
end

local function text(v)
    if type(v) == "string" then return v end
    if type(v) == "table" then return text(v.name or v.div or v[1]) end
    return ""
end

local function plain(s)
    s = text(s):gsub("<[^>]+>", " "):gsub("[ \t]+", " "):gsub("%s*\n%s*\n%s*", "\n\n")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local ERRORS = {
    [401] = "El catálogo pide usuario y contraseña.",
    [403] = "Usuario o contraseña incorrectos.",
    [404] = "No existe esa dirección.",
}

--- Descarga y lee un catálogo. Devuelve feed, "atom" | "json"; o nil, error.
function O.fetch(url)
    local body, err, code = Http.get(url, ACCEPT)
    if not body then return nil, ERRORS[code] or err end
    body = body:gsub("^\239\187\191", "")
    local first = body:match("^%s*(.)")
    if first == "<" then
        local ok, feed = pcall(O.parseXML, body)
        if not ok then return nil, "No es un catálogo OPDS válido." end
        return feed, "atom"
    elseif first == "{" then
        local ok, feed = pcall(JSON.decode, body)
        if not ok or type(feed) ~= "table" then return nil, "No es un catálogo OPDS válido." end
        return feed, "json"
    end
    return nil, "La dirección no devuelve un catálogo OPDS."
end

---------------------------------------------------------------- la búsqueda del catálogo
local function fill(template, query)
    local q = Http.enc(query)
    local function put() return q end -- con función, los «%» de q no se toman como referencias
    template = template:gsub("{%?[%w_,]*}", function() return "?query=" .. q end) -- OPDS 2: /buscar{?query}
    template = template:gsub("{searchTerms}", put):gsub("{query}", put)
    return (template:gsub("{[^}]*}", "")) -- parámetros opcionales que no usamos
end

--- Dirección de búsqueda del catálogo (con {searchTerms}) o nil, error.
function O.searchTemplate(feed, kind, base)
    local links = kind == "json" and asList(feed.links) or asList((feed.feed or feed).link)
    for _, link in ipairs(links) do
        local rels = asList(link.rel)
        local is_search = false
        for _, rel in ipairs(rels) do if rel == "search" then is_search = true end end
        if is_search and link.href then
            local type_ = link.type or ""
            if type_:find("opensearchdescription", 1, true) then
                -- descriptor OpenSearch: dentro viene la plantilla de la búsqueda en Atom
                local descriptor, err = O.fetch(absolute(base, link.href))
                if not descriptor then return nil, err end
                local best
                for _, u in ipairs(asList((descriptor.OpenSearchDescription or {}).Url)) do
                    local t = u.type or ""
                    if u.template and t:find("atom", 1, true) then
                        if not best or t:find("opds", 1, true) then best = u.template end
                    end
                end
                if best then return absolute(base, best) end
            elseif link.href:find("{", 1, true) then
                return absolute(base, link.href)
            end
        end
    end
    return nil, "Este catálogo no tiene búsqueda."
end

---------------------------------------------------------------- de entradas a libros
local MIME = {
    ["application/epub+zip"] = "EPUB", ["application/epub"] = "EPUB",
    ["application/pdf"] = "PDF",
    ["application/x-mobipocket-ebook"] = "MOBI", ["application/x-mobi8-ebook"] = "AZW3",
    ["application/vnd.amazon.ebook"] = "AZW3", ["application/vnd.amazon.mobi8-ebook"] = "AZW3",
    ["application/fb2+zip"] = "FB2", ["application/x-fictionbook+xml"] = "FB2", ["text/fb2+xml"] = "FB2",
    ["image/vnd.djvu"] = "DJVU", ["image/x-djvu"] = "DJVU", ["application/djvu"] = "DJVU",
    ["application/x-cbz"] = "CBZ", ["application/vnd.comicbook+zip"] = "CBZ",
    ["text/plain"] = "TXT",
}
local EXTENSIONS = { epub = "EPUB", pdf = "PDF", mobi = "MOBI", azw3 = "AZW3", fb2 = "FB2", djvu = "DJVU", cbz = "CBZ", txt = "TXT" }

local function formatLabel(mime, href)
    local label = MIME[(mime or ""):lower():match("^[^;%s]+") or ""]
    if label then return label end
    local ext = (href or ""):gsub("[?#].*$", ""):match("%.(%w+)/?$")
    return ext and EXTENSIONS[ext:lower()] or nil
end

local FORMAT_ORDER = { EPUB = 1, AZW3 = 2, MOBI = 3, FB2 = 4, PDF = 5, DJVU = 6, CBZ = 7, TXT = 8 }

local function finish(book, formats)
    if #formats == 0 then return nil end
    table.sort(formats, function(a, b) return (FORMAT_ORDER[a.label] or 99) < (FORMAT_ORDER[b.label] or 99) end)
    book.formats = formats
    return book
end

local function isAcquisition(rel)
    return rel == "http://opds-spec.org/acquisition" or rel == "http://opds-spec.org/acquisition/open-access"
end

local function addFormat(formats, seen, label, href)
    if label and href and not seen[label] then
        seen[label] = true
        formats[#formats + 1] = { label = label, url = href }
    end
end

--- Entradas Atom (OPDS 1.x) → libros. Las carpetas (sin descarga) se ignoran.
function O.booksFromAtom(feed, base, source_id)
    local books = {}
    for _, entry in ipairs((feed.feed or feed).entry or {}) do
        local formats, seen, cover, thumb = {}, {}, nil, nil
        for _, link in ipairs(entry.link or {}) do
            if link.href then
                local href = absolute(base, link.href)
                if isAcquisition(link.rel) then
                    addFormat(formats, seen, formatLabel(link.type, href), href)
                elseif link.rel == "http://opds-spec.org/image" then
                    cover = href
                elseif link.rel == "http://opds-spec.org/image/thumbnail" then
                    thumb = href
                end
            end
        end
        local names = {}
        for _, author in ipairs(entry.author or {}) do
            local name = text(author)
            if name ~= "" then names[#names + 1] = name end
        end
        local language = text(entry["dcterms:language"] or entry["dc:language"])
        local date = ""
        for _, field in ipairs({ "dcterms:issued", "dc:date", "published" }) do
            if text(entry[field]) ~= "" then date = text(entry[field]); break end
        end
        local book = finish({
            source_id = source_id,
            id = text(entry.id) ~= "" and text(entry.id) or text(entry.title),
            title = plain(entry.title) ~= "" and plain(entry.title) or "Sin título",
            authors = table.concat(names, ", "),
            language = language ~= "" and language or nil,
            year = date:match("^%d%d%d%d") or nil,
            description = plain(entry.summary or entry.content) ~= "" and plain(entry.summary or entry.content) or nil,
            cover_url = cover or thumb,
        }, formats)
        if book then books[#books + 1] = book end
    end
    return books
end

--- Publicaciones OPDS 2.0 (JSON) → libros.
function O.booksFromJSON(feed, base, source_id)
    local books = {}
    for _, pub in ipairs(feed.publications or {}) do
        local meta = pub.metadata or {}
        local formats, seen = {}, {}
        for _, link in ipairs(pub.links or {}) do
            if link.href then
                for _, rel in ipairs(asList(link.rel)) do
                    if isAcquisition(rel) then
                        local href = absolute(base, link.href)
                        addFormat(formats, seen, formatLabel(link.type, href), href)
                    end
                end
            end
        end
        local names = {}
        for _, author in ipairs(asList(meta.author)) do
            local name = text(author)
            if name ~= "" then names[#names + 1] = name end
        end
        local cover = pub.images and pub.images[1] and pub.images[1].href
        local language = text(asList(meta.language)[1])
        local book = finish({
            source_id = source_id,
            id = text(meta.identifier) ~= "" and text(meta.identifier) or text(meta.title),
            title = plain(meta.title) ~= "" and plain(meta.title) or "Sin título",
            authors = table.concat(names, ", "),
            language = language ~= "" and language or nil,
            year = text(meta.published):match("^%d%d%d%d") or nil,
            description = plain(meta.description) ~= "" and plain(meta.description) or nil,
            cover_url = cover and absolute(base, cover) or nil,
        }, formats)
        if book then books[#books + 1] = book end
    end
    return books
end

---------------------------------------------------------------- fuente para el buscador
function O.source(cat)
    local source = { id = "opds:" .. cat.id, name = cat.name, catalog = cat, modes = { lectura = true, estudio = true } }

    function source.search(query)
        local root, kind = O.fetch(cat.url)
        if not root then return nil, kind end
        local template, err = O.searchTemplate(root, kind, cat.url)
        if not template then return nil, err end
        local url = fill(template, query)
        local feed, kind2 = O.fetch(url)
        if not feed then return nil, kind2 end
        if kind2 == "json" then return O.booksFromJSON(feed, url, source.id) end
        return O.booksFromAtom(feed, url, source.id)
    end

    return source
end

--- Comprueba un catálogo. Devuelve { title, search = true|false } o nil, error.
function O.test(cat)
    local root, kind = O.fetch(cat.url)
    if not root then return nil, kind end
    local title = kind == "json" and text((root.metadata or {}).title) or text((root.feed or root).title)
    return { title = title, search = O.searchTemplate(root, kind, cat.url) ~= nil }
end

return O
