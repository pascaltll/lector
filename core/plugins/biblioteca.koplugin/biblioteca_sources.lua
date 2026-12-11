--[[--
Fuentes de libros. Cada fuente tiene:
  id, name
  search(query, lang) -> lista de libros o nil, error
  details(book)       -> (opcional) completa book.formats
Un libro es una tabla: { source, id, title, authors, year, language, description, formats = {{label, url}} }
--]]
local Http = require("biblioteca_http")
local util = require("util")

local FORMAT_ORDER = { EPUB = 1, AZW3 = 2, MOBI = 3, FB2 = 4, PDF = 5, DJVU = 6, TXT = 7 }
local function sortFormats(formats)
    table.sort(formats, function(a, b) return (FORMAT_ORDER[a.label] or 9) < (FORMAT_ORDER[b.label] or 9) end)
    return formats
end

-- ISO 639-1 -> código MARC que usa Open Library
local MARC = { es = "spa", en = "eng", fr = "fre", de = "ger", it = "ita", pt = "por", la = "lat" }

local function join(t, sep, max)
    local out = {}
    for i, v in ipairs(t or {}) do
        if max and i > max then break end
        out[#out + 1] = tostring(v)
    end
    return table.concat(out, sep or ", ")
end

---------------------------------------------------------------- Gutenberg
-- Usa la búsqueda OPDS oficial (rápida). Los enlaces de descarga siguen un
-- patrón fijo, así que no hace falta una segunda petición por libro.
local Gutenberg = { id = "gutenberg", name = "Project Gutenberg", modes = { lectura = true } }

local function xmlUnescape(s)
    return (s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
        :gsub("&#(%d+);", function(n) return util.unicodeCodepointToUtf8(tonumber(n)) end)
        :gsub("&amp;", "&"))
end

function Gutenberg.search(query, lang)
    local q = query
    if lang then q = q .. " l." .. lang end
    local xml, err = Http.get("https://www.gutenberg.org/ebooks/search.opds/?query=" .. Http.enc(q))
    if not xml then return nil, err end
    local books = {}
    for entry in xml:gmatch("<entry>(.-)</entry>") do
        local id = entry:match("<id>[^<]*/ebooks/(%d+)%.opds</id>")
        if id then
            local title = xmlUnescape(entry:match("<title>(.-)</title>") or "?")
            -- "Don Quijote (Spanish)" -> título + idioma
            local clean, language = title:match("^(.-)%s+%(([%a%s]+)%)$")
            local base = "https://www.gutenberg.org/ebooks/" .. id
            books[#books + 1] = {
                source_id = "gutenberg",
                id = id,
                title = clean or title,
                authors = xmlUnescape(entry:match("<content[^>]*>(.-)</content>") or ""),
                language = language or (lang == nil and "English" or nil),
                cover_url = "https://www.gutenberg.org/cache/epub/" .. id .. "/pg" .. id .. ".cover.medium.jpg",
                formats = {
                    { label = "EPUB", url = base .. ".epub3.images" },
                    { label = "MOBI", url = base .. ".kf8.images" },
                    { label = "TXT", url = base .. ".txt.utf-8" },
                },
            }
        end
    end
    return books
end

---------------------------------------------------------------- Open Library
local OpenLibrary = { id = "openlibrary", name = "Open Library", modes = { lectura = true, estudio = true } }

function OpenLibrary.search(query, lang)
    local q = query .. " ebook_access:public"
    if lang and MARC[lang] then q = q .. " language:" .. MARC[lang] end
    local url = "https://openlibrary.org/search.json?q=" .. Http.enc(q)
        .. "&fields=key,title,author_name,first_publish_year,ia,language,cover_i&limit=40"
    local data, err = Http.getJSON(url)
    if not data then return nil, err end
    local books = {}
    for __, o in ipairs(data.docs or {}) do
        if o.ia and o.ia[1] then
            books[#books + 1] = {
                source_id = "openlibrary",
                id = o.key,
                title = o.title or "?",
                authors = join(o.author_name, ", ", 3),
                year = o.first_publish_year and tostring(o.first_publish_year),
                language = join(o.language, ", ", 3),
                ia = { o.ia[1], o.ia[2], o.ia[3] },
                cover_url = (tonumber(o.cover_i) or 0) > 0
                    and ("https://covers.openlibrary.org/b/id/" .. o.cover_i .. "-M.jpg") or nil,
            }
        end
    end
    return books
end

--- Consulta los archivos del ítem en Internet Archive.
function OpenLibrary.details(book)
    for __, ia in ipairs(book.ia or {}) do
        local data = Http.getJSON("https://archive.org/metadata/" .. ia)
        if data and data.files then
            local formats, seen = {}, {}
            -- ¿Escaneo? Internet Archive guarda las imágenes de página (jp2) y el OCR (abbyy/hocr).
            -- Entonces su EPUB y TXT son texto reconocido automáticamente (con errores) y el
            -- PDF es el libro de verdad: el PDF va primero.
            local scanned = false
            for __, f in ipairs(data.files) do
                local n = f.name or ""
                if n:match("_jp2%.zip$") or n:match("_abbyy%.gz$") or n:match("_hocr%.html$") or n:match("_chocr%.html%.gz$") then
                    scanned = true
                end
            end
            for __, f in ipairs(data.files) do
                local name, fmt = f.name or "", (f.format or ""):lower()
                local label = (name:match("%.epub$") and "EPUB") or (name:match("%.pdf$") and "PDF")
                    or (name:match("_djvu%.txt$") and "TXT")
                if label and not seen[label] and f.private ~= "true"
                   and not fmt:find("encrypted") and not name:find("_lcp%.") then
                    seen[label] = true
                    formats[#formats + 1] = { label = label, size = tonumber(f.size),
                        url = "https://archive.org/download/" .. ia .. "/" .. Http.enc(name) }
                end
            end
            if #formats > 0 then
                book.formats = sortFormats(formats)
                book.scanned = scanned or nil
                if scanned then
                    table.sort(book.formats, function(a, b)
                        local ra = a.label == "PDF" and 1 or a.label == "EPUB" and 2 or 3
                        local rb = b.label == "PDF" and 1 or b.label == "EPUB" and 2 or 3
                        return ra < rb
                    end)
                    for __, f in ipairs(book.formats) do
                        if f.label == "PDF" then f.title = "PDF · páginas originales"
                        else f.title = f.label .. " · texto reconocido (con errores)" end
                    end
                end
                local d = data.metadata and data.metadata.description
                if type(d) == "table" then d = table.concat(d, "\n") end
                if type(d) == "string" then book.description = util.htmlToPlainTextIfHtml(d) end
                return true
            end
        end
    end
    book.formats = {}
    return true
end

---------------------------------------------------------------- GitHub
-- Libros libres publicados en repositorios con el topic "book" o "ebook".
-- Los archivos salen de las releases y, si no hay, del propio repositorio.
-- Sin token GitHub permite 10 búsquedas por minuto y 60 consultas por hora.
local GitHub = { id = "github", name = "GitHub", token = nil, modes = { lectura = true, estudio = true } } -- token: lo pone la interfaz

local BOOK_FILE = { epub = "EPUB", pdf = "PDF", mobi = "MOBI", azw3 = "AZW3", fb2 = "FB2", djvu = "DJVU" }

local function ghHeaders()
    local h = { Accept = "application/vnd.github+json" }
    if GitHub.token and GitHub.token ~= "" then h.Authorization = "Bearer " .. GitHub.token end
    return h
end

local function ghAPI(path)
    local data, err, code, headers = Http.getJSON("https://api.github.com/" .. path, ghHeaders())
    if data then return data end
    if (code == 403 or code == 429) and headers and headers["x-ratelimit-remaining"] == "0" then
        local reset = tonumber(headers["x-ratelimit-reset"])
        local mins = reset and math.max(1, math.ceil((reset - os.time()) / 60)) or nil
        return nil, "límite de consultas de GitHub alcanzado" .. (mins and (", espera " .. mins .. " min") or "")
            .. (GitHub.token and GitHub.token ~= "" and "" or " (con un token en Ajustes el límite es mucho mayor)")
    end
    if code == 401 then return nil, "el token de GitHub no es válido" end
    return nil, err
end

function GitHub.search(query, lang)
    local function find(topic)
        local data, err = ghAPI("search/repositories?q=" .. Http.enc(query .. " topic:" .. topic)
            .. "&sort=stars&per_page=25")
        if not data then return nil, err end
        return data.items or {}
    end
    local repos, err = find("book")
    if not repos then return nil, err end
    if #repos == 0 then
        repos, err = find("ebook")
        if not repos then return nil, err end
    end
    local books = {}
    for __, r in ipairs(repos) do
        local owner = type(r.owner) == "table" and r.owner or {}
        local name = (r.name or r.full_name or "?"):gsub("[-_]", " ")
        local desc = type(r.description) == "string" and r.description or nil
        books[#books + 1] = {
            source_id = "github",
            id = r.full_name,
            title = name,
            authors = owner.login or "",
            year = type(r.updated_at) == "string" and r.updated_at:sub(1, 4) or nil,
            cover_url = owner.avatar_url and (owner.avatar_url .. (owner.avatar_url:find("?", 1, true) and "&" or "?") .. "s=300") or nil,
            description = (desc and (desc .. "\n\n") or "") .. "★ " .. tostring(r.stargazers_count or 0)
                .. "  ·  github.com/" .. tostring(r.full_name),
            branch = r.default_branch or "HEAD",
            stars = r.stargazers_count,
        }
    end
    return books
end

--- Para "Más de este autor": otros libros del mismo usuario u organización.
function GitHub.moreQuery(book)
    return book.authors ~= "" and ("user:" .. book.authors) or nil
end

local function ghFormat(path, url, size)
    local ext = path:match("%.([%w]+)$")
    local label = ext and BOOK_FILE[ext:lower()]
    if not label then return nil end
    local file = path:match("([^/]+)$")
    return { label = label, url = url, size = size, name = file, title = label .. " · " .. file }
end

function GitHub.details(book)
    local full = book.id
    local formats = {}
    -- 1) archivos adjuntos a las releases
    local releases, err = ghAPI("repos/" .. full .. "/releases?per_page=5")
    if not releases then error(err, 0) end
    for __, rel in ipairs(releases) do
        for __, a in ipairs(rel.assets or {}) do
            local f = a.name and ghFormat(a.name, a.browser_download_url, tonumber(a.size))
            if f and #formats < 12 then formats[#formats + 1] = f end
        end
    end
    -- 2) archivos dentro del repositorio
    if #formats == 0 then
        local branch = book.branch or "HEAD"
        local tree, err2 = ghAPI("repos/" .. full .. "/git/trees/" .. Http.enc(branch) .. "?recursive=1")
        if not tree then error(err2, 0) end
        for __, t in ipairs(tree.tree or {}) do
            if t.type == "blob" and #formats < 12 then
                local parts = {}
                for seg in t.path:gmatch("[^/]+") do parts[#parts + 1] = Http.enc(seg) end
                local f = ghFormat(t.path, "https://raw.githubusercontent.com/" .. full .. "/"
                    .. Http.enc(branch) .. "/" .. table.concat(parts, "/"), tonumber(t.size))
                if f then formats[#formats + 1] = f end
            end
        end
    end
    book.formats = sortFormats(formats)
    return true
end

---------------------------------------------------------------- Internet Archive
-- Búsqueda directa en archive.org: textos de dominio público y colecciones
-- libres que no están en Open Library. Se excluyen los libros "en préstamo".
local InternetArchive = { id = "archive", name = "Internet Archive", modes = { lectura = true, estudio = true } }

local IA_LANG = {
    es = "spa OR Spanish OR español", en = "eng OR English", fr = "fre OR French OR français",
    de = "ger OR German OR Deutsch", it = "ita OR Italian OR italiano", pt = "por OR Portuguese OR português",
    la = "lat OR Latin",
}

local function first(v)
    if type(v) == "table" then return v[1] end
    return v
end

function InternetArchive.search(query, lang)
    local q = "(" .. query .. ") AND mediatype:texts"
        .. " AND -collection:(inlibrary OR printdisabled OR lendinglibrary) AND -access-restricted-item:true"
    if lang and IA_LANG[lang] then q = q .. " AND language:(" .. IA_LANG[lang] .. ")" end
    local url = "https://archive.org/advancedsearch.php?q=" .. Http.enc(q)
    for __, f in ipairs({ "identifier", "title", "creator", "year", "language", "description" }) do
        url = url .. "&fl%5B%5D=" .. f
    end
    local data, err = Http.getJSON(url .. "&rows=40&output=json")
    if not data then return nil, err end
    local books = {}
    for __, d in ipairs(data.response and data.response.docs or {}) do
        if type(d.identifier) == "string" then
            local creators = type(d.creator) == "table" and d.creator or { d.creator }
            local desc = d.description
            if type(desc) == "table" then desc = table.concat(desc, "\n") end
            books[#books + 1] = {
                source_id = "archive",
                id = d.identifier,
                title = tostring(first(d.title) or d.identifier),
                authors = table.concat(creators, "; "),
                year = d.year and tostring(first(d.year)):match("%d%d%d%d") or nil,
                language = type(first(d.language)) == "string" and first(d.language) or nil,
                ia = { d.identifier },
                cover_url = "https://archive.org/services/img/" .. d.identifier,
                description = type(desc) == "string" and #desc > 20 and util.htmlToPlainTextIfHtml(desc) or nil,
            }
        end
    end
    return books
end

-- Los archivos se consultan igual que en Open Library (metadatos del ítem).
InternetArchive.details = function(book) return OpenLibrary.details(book) end

---------------------------------------------------------------- arXiv
-- Artículos científicos (física, matemáticas, informática, economía…), PDF libre.
local Arxiv = { id = "arxiv", name = "arXiv", modes = { estudio = true } }

function Arxiv.search(query)
    local terms = {}
    for w in query:gmatch("%S+") do terms[#terms + 1] = "all:" .. w end
    local url = "https://export.arxiv.org/api/query?search_query=" .. Http.enc(table.concat(terms, " AND "))
        .. "&max_results=40&sortBy=relevance"
    local xml, err = Http.get(url)
    if not xml then return nil, err end
    local books = {}
    for entry in xml:gmatch("<entry>(.-)</entry>") do
        local abs = entry:match("<id>([^<]+)</id>") or ""
        local id = abs:match("arxiv%.org/abs/(.+)$")
        if id then
            local authors = {}
            for name in entry:gmatch("<author>%s*<name>(.-)</name>") do
                if #authors < 4 then authors[#authors + 1] = xmlUnescape(name) end
            end
            local clean = function(t) return xmlUnescape(t or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "") end
            local pdf = entry:match('<link[^>]-href="([^"]+)"[^>]-title="pdf"') or ("https://arxiv.org/pdf/" .. id)
            books[#books + 1] = {
                source_id = "arxiv",
                id = id,
                title = (clean(entry:match("<title>(.-)</title>"))),
                authors = table.concat(authors, "; "),
                year = (entry:match("<published>(%d%d%d%d)") or nil),
                language = nil,
                description = (clean(entry:match("<summary>(.-)</summary>"))),
                category = entry:match('<arxiv:primary_category[^>]-term="([^"]+)"'),
                formats = { { label = "PDF", url = pdf:gsub("^http:", "https:") } },
            }
        end
    end
    return books
end

local byId = { gutenberg = Gutenberg, openlibrary = OpenLibrary, archive = InternetArchive, github = GitHub, arxiv = Arxiv }
local list = { Gutenberg, OpenLibrary, InternetArchive, GitHub, Arxiv }

--- Catálogos OPDS del usuario: se añaden al final de la lista, quitando los anteriores.
local function setCatalogs(catalogs)
    for i = #list, 1, -1 do
        if list[i].catalog then byId[list[i].id] = nil; table.remove(list, i) end
    end
    local Opds = require("biblioteca_opds")
    for _, cat in ipairs(catalogs or {}) do
        local source = Opds.source(cat)
        list[#list + 1] = source
        byId[source.id] = source
    end
    Http.setCredentials(catalogs)
end

return {
    list = list,
    byId = byId,
    setCatalogs = setCatalogs,
    LANGUAGES = {
        { "", "Todos" }, { "es", "Español" }, { "en", "Inglés" }, { "fr", "Francés" },
        { "de", "Alemán" }, { "it", "Italiano" }, { "pt", "Portugués" }, { "la", "Latín" },
    },
}
