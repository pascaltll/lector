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
    if #formats == 0 and not book.stream then return nil end
    table.sort(formats, function(a, b) return (FORMAT_ORDER[a.label] or 99) < (FORMAT_ORDER[b.label] or 99) end)
    book.formats = formats
    return book
end

-- Streaming de páginas (OPDS-PSE): la plantilla lleva {pageNumber} y el enlace dice cuántas hay.
local PSE = "http://vaemendis.net/opds-pse/stream"

local function streamOf(href, count)
    count = tonumber(count)
    if href and count and count > 0 and href:find("{pageNumber}", 1, true) then
        return { url = href, count = count }
    end
end

-- Kavita antepone un símbolo de lectura («⭘ », «◔ », «⬤ »…) a los títulos.
local function cleanTitle(title)
    title = title:gsub("^Continue Reading from:%s*", "")
    return (title:gsub("^\226[\150\151\172\173][\128-\191]%s+", ""))
end

-- Kavita repite el libro que sigues leyendo en una entrada «Continue Reading from: …».
-- Un libro es el mismo si su primera descarga (o su streaming) es la misma dirección.
local function sameAs(seen, book)
    local id = book.formats and book.formats[1] and book.formats[1].url or book.stream and book.stream.url
    if not id then return false end
    if seen[id] then return true end
    seen[id] = true
    return false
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

--- Nombres sin repetir (Komga y otros repiten al autor), unidos con comas.
local function joinNames(list)
    local names, seen = {}, {}
    for _, author in ipairs(list) do
        local name = text(author)
        if name ~= "" and not seen[name] then seen[name] = true; names[#names + 1] = name end
    end
    return table.concat(names, ", ")
end

--- Algunos servidores (Komga, Kavita) rellenan la sinopsis con «epub - 1.2 MiB».
local function realDescription(value)
    local d = plain(value)
    if d == "" or d:match("^%w+ %- [%d%.,]+ %a+$") or d:match("^File Type:") then return nil end
    return d
end

--- Entradas Atom (OPDS 1.x). Devuelve los libros y las carpetas (series, autores…):
-- direcciones de catálogos que contienen más libros.
--- Komga no anota qué página leíste al pedírsela por PSE: hay que decírselo. Devuelve la dirección de
-- su API de progreso para un libro cuya dirección de streaming es la de Komga, o nil (Kavita lo
-- anota solo al servir las páginas).
function O.progressEndpoint(stream_url)
    local prefix, id = tostring(stream_url or ""):match("^(https?://.-)/opds/v1%.%d/books/([^/?#]+)/pages/")
    if prefix and id then return prefix .. "/api/v1/books/" .. id .. "/read-progress" end
end

--- Komga no pone miniatura en las entradas de sus series, pero tiene un punto para pedirla.
function O.folderCover(url)
    local prefix, id = tostring(url or ""):match("^(https?://.-)/opds/v1%.%d/series/([^/?#]+)$")
    -- los identificadores de Komga llevan mayúsculas o cifras; «latest», «new»… son listas, no series
    if prefix and id and id:find("[%u%d]") then return prefix .. "/api/v1/series/" .. id .. "/thumbnail" end
end

function O.booksFromAtom(feed, base, source_id)
    local books, folders, subs, seen_books = {}, {}, {}, {}
    for _, entry in ipairs((feed.feed or feed).entry or {}) do
        local formats, seen, cover, thumb, folder, stream = {}, {}, nil, nil, nil, nil
        for _, link in ipairs(entry.link or {}) do
            if link.href then
                local href = absolute(base, link.href)
                if link.rel == PSE then
                    for key, value in pairs(link) do -- el prefijo (pse:, p5:…) cambia según el servidor
                        if type(key) == "string" and key:match("count$") then stream = streamOf(href, value) end
                    end
                elseif isAcquisition(link.rel) then
                    addFormat(formats, seen, formatLabel(link.type, href), href)
                elseif link.rel == "http://opds-spec.org/image" then
                    cover = href
                elseif link.rel == "http://opds-spec.org/image/thumbnail" then
                    thumb = href
                elseif (link.type or ""):find("opds-catalog", 1, true) and link.rel ~= "alternate" then
                    folder = folder or href
                end
            end
        end
        if #formats == 0 and not stream and folder then
            folders[#folders + 1] = folder
            subs[#subs + 1] = { title = cleanTitle(plain(entry.title)), url = folder,
                cover_url = thumb or cover or O.folderCover(folder) }
        end
        local authors = joinNames(entry.author or {})
        local language = text(entry["dcterms:language"] or entry["dc:language"])
        local date = ""
        for _, field in ipairs({ "dcterms:issued", "dc:date", "published" }) do
            if text(entry[field]) ~= "" then date = text(entry[field]); break end
        end
        local book = finish({
            source_id = source_id,
            id = text(entry.id) ~= "" and text(entry.id) or text(entry.title),
            title = plain(entry.title) ~= "" and cleanTitle(plain(entry.title)) or "Sin título",
            authors = authors,
            stream = stream,
            language = language ~= "" and language or nil,
            year = date:match("^%d%d%d%d") or nil,
            description = realDescription(entry.summary) or realDescription(entry.content),
            cover_url = cover or thumb,
        }, formats)
        if book and not sameAs(seen_books, book) then books[#books + 1] = book end
    end
    return books, folders, subs
end

--- Publicaciones OPDS 2.0 (JSON). Devuelve los libros y las carpetas, como booksFromAtom.
function O.booksFromJSON(feed, base, source_id)
    local books, folders, subs = {}, {}, {}
    for _, nav in ipairs(feed.navigation or {}) do
        if nav.href then
            folders[#folders + 1] = absolute(base, nav.href)
            subs[#subs + 1] = { title = plain(nav.title or ""), url = folders[#folders] }
        end
    end
    for _, pub in ipairs(feed.publications or {}) do
        local meta = pub.metadata or {}
        local formats, seen, stream = {}, {}, nil
        for _, link in ipairs(pub.links or {}) do
            if link.href then
                for _, rel in ipairs(asList(link.rel)) do
                    if rel == PSE then
                        local props = link.properties or {}
                        stream = streamOf(absolute(base, link.href), props["pse:count"] or props.numberOfItems)
                    elseif isAcquisition(rel) then
                        local href = absolute(base, link.href)
                        addFormat(formats, seen, formatLabel(link.type, href), href)
                    end
                end
            end
        end
        local cover = pub.images and pub.images[1] and pub.images[1].href
        local language = text(asList(meta.language)[1])
        local book = finish({
            source_id = source_id,
            id = text(meta.identifier) ~= "" and text(meta.identifier) or text(meta.title),
            title = plain(meta.title) ~= "" and cleanTitle(plain(meta.title)) or "Sin título",
            stream = stream,
            authors = joinNames(asList(meta.author)),
            language = language ~= "" and language or nil,
            year = text(meta.published):match("^%d%d%d%d") or nil,
            description = realDescription(meta.description),
            cover_url = cover and absolute(base, cover) or nil,
        }, formats)
        if book then books[#books + 1] = book end
    end
    return books, folders, subs
end

---------------------------------------------------------------- fuente para el buscador
local MAX_FOLDERS, MAX_BOOKS = 8, 60

--- Pide un catálogo y devuelve sus libros y sus carpetas, o nil, error.
local function read(url, source_id)
    local feed, kind = O.fetch(url)
    if not feed then return nil, kind end
    if kind == "json" then return O.booksFromJSON(feed, url, source_id) end
    return O.booksFromAtom(feed, url, source_id)
end

--- Dirección de la página siguiente de un catálogo largo (rel="next"), o nil.
local function nextPage(feed, kind, base)
    local links = kind == "json" and feed.links or (feed.feed or feed).link or {}
    for _, link in ipairs(links) do
        for _, rel in ipairs(asList(link.rel)) do
            if rel == "next" and link.href then return absolute(base, link.href) end
        end
    end
end

--- Una página del catálogo para explorarlo: { title, folders = {{title, url}}, books, next }.
function O.browse(cat, url)
    local feed, kind = O.fetch(url)
    if not feed then return nil, kind end
    local source_id = "opds-" .. cat.id
    local books, _, subs
    if kind == "json" then books, _, subs = O.booksFromJSON(feed, url, source_id)
    else books, _, subs = O.booksFromAtom(feed, url, source_id) end
    local title = kind == "json" and text((feed.metadata or {}).title) or text((feed.feed or feed).title)
    return { title = plain(title), folders = subs, books = books, next = nextPage(feed, kind, url) }
end

function O.source(cat)
    local source = { id = "opds-" .. cat.id, name = cat.name, catalog = cat, modes = { lectura = true, estudio = true } }

    function source.search(query)
        local root, kind = O.fetch(cat.url)
        if not root then return nil, kind end
        local template, err = O.searchTemplate(root, kind, cat.url)
        if not template then return nil, err end
        local books, folders = read(fill(template, query), source.id)
        if not books then return nil, folders end
        -- Komga y Kavita buscan series, no libros: se entra en las primeras para ver sus archivos
        for i = 1, math.min(#folders, MAX_FOLDERS) do
            if #books >= MAX_BOOKS then break end
            local more = read(folders[i], source.id)
            for _, book in ipairs(more or {}) do books[#books + 1] = book end
        end
        return books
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
