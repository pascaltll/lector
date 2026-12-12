-- Pruebas de OPDS sin red: catálogos de ejemplo de Kavita, Komga, Calibre y textos.info.
-- Se corren con tests/correr.sh (o: BOOX_RAIZ=<repo> luajit tests/opds/opds.lua).
local root = os.getenv("BOOX_RAIZ") or "."
local home = root .. "/core/"
package.path = home .. "plugins/biblioteca.koplugin/?.lua;" .. home .. "frontend/?.lua;" .. package.path
local fixtures = root .. "/tests/opds/datos/"
local function read(f) local h = assert(io.open(fixtures .. f)); local s = h:read("*a"); h:close(); return s end

-- piezas de KOReader que aquí no existen
package.loaded["util"] = { unicodeCodepointToUtf8 = function(c) return utf8 and utf8.char(c) or "?" end }
package.loaded["json"] = { decode = function(s) return assert(loadstring("return " .. s:gsub('"([^"]-)":', '["%1"]=') :gsub("%[%]", "{}") :gsub("null", "nil")))() end }
package.loaded["socket.url"] = { absolute = function(base, href)
    if href:match("^https?://") then return href end
    local origin = base:match("^(https?://[^/]+)")
    if href:sub(1, 1) == "/" then return origin .. href end
    return base:gsub("[^/]*$", "") .. href
end }
local requested = {}
local pages = {}
package.loaded["biblioteca_http"] = {
    enc = function(s) return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end,
    get = function(url) requested[#requested + 1] = url; local b = pages[url]; if b then return b end; return nil, "404", 404 end,
}
local O = require("biblioteca_opds")

-- 1) catálogo real de textos.info: raíz → descriptor OpenSearch → resultados
pages["https://www.textos.info/catalogo.atom"] = read("textos.atom")
pages["https://www.textos.info/opensearch.xml"] = [[<?xml version="1.0"?><OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
<Url type="text/html" template="https://www.textos.info/buscar/{searchTerms}"/>
<Url type="application/atom+xml" template="https://www.textos.info/busqueda.atom&amp;query={searchTerms}"/>
<Url type="application/atom+xml;profile=opds-catalog;kind=acquisition" template="https://www.textos.info/busqueda.atom&amp;query={searchTerms}"/></OpenSearchDescription>]]
pages["https://www.textos.info/busqueda.atom&query=don%20qui%C3%B1ote"] = read("busca.atom")
local src = O.source({ id = "t", name = "textos.info", url = "https://www.textos.info/catalogo.atom" })
local books, err = src.search("don quiñote")
assert(books, err)
assert(#books > 5, "pocos libros: " .. #books)
local b = books[1]
assert(b.title == "Capítulos que se le Olvidaron a Cervantes", b.title)
assert(b.authors == "Juan Montalvo", b.authors)
assert(b.source_id == "opds-t" and b.language == "es")
assert(b.formats[1].label == "EPUB" and b.formats[1].url:match("/epub$"), "formato")
assert(#b.formats >= 2, "debe traer más de un formato")
assert(b.description and b.description:find("Buscapié") == nil and #b.description > 50)
assert(requested[#requested] == "https://www.textos.info/busqueda.atom&query=don%20qui%C3%B1ote", requested[#requested])
print("OK: textos.info real:", #books, "libros; primero:", b.title, "|", b.formats[1].label, b.year or "-")

-- 2) prueba del catálogo
local info = O.test({ url = "https://www.textos.info/catalogo.atom" })
assert(info.title == "textos.info" and info.search == true)
print("OK: prueba del catálogo")

-- 3) estilo Calibre: búsqueda con plantilla directa y enlaces relativos
pages["http://srv:8080/opds"] = [[<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>Calibre</title>
<link rel="search" type="application/atom+xml" href="/opds/search/{searchTerms}"/></feed>]]
pages["http://srv:8080/opds/search/borges"] = [[<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>r</title>
<entry><title>El Aleph</title><id>urn:uuid:1</id><author><name>Jorge Luis Borges</name></author><author><name>Otro</name></author>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/get/epub/1"/>
<link rel="http://opds-spec.org/acquisition" type="application/pdf" href="/get/pdf/1"/>
<link rel="http://opds-spec.org/image" type="image/jpeg" href="/get/cover/1"/></entry>
<entry><title>Carpeta sin libro</title><link rel="subsection" type="application/atom+xml" href="/opds/x"/></entry></feed>]]
local calibre = O.source({ id = "c", name = "Calibre", url = "http://srv:8080/opds" })
local r = assert(calibre.search("borges"))
assert(#r == 1 and r[1].title == "El Aleph" and r[1].authors == "Jorge Luis Borges, Otro")
assert(r[1].formats[1].url == "http://srv:8080/get/epub/1" and r[1].cover_url == "http://srv:8080/get/cover/1")
print("OK: estilo Calibre (enlaces relativos, dos autores, carpetas ignoradas)")

-- 4) OPDS 2.0 (Kavita, Komga…)
pages["http://k/opds"] = '{"metadata":{"title":"Kavita"},"links":[{"rel":"search","href":"/search{?query}","type":"application/opds+json","templated":true}],"publications":[]}'
pages["http://k/search?query=akira"] = '{"publications":[{"metadata":{"title":"Akira 1","author":{"name":"Otomo"},"language":"ja","published":"1984-12-06"},"links":[{"rel":"http://opds-spec.org/acquisition","type":"application/x-cbz","href":"/dl/1"}],"images":[{"href":"/cover/1"}]}]}'
local json = package.loaded["json"]
json.decode = function(s)  -- decodificador mínimo para esta prueba
    local f = assert(loadstring("return " .. s:gsub('"([%w_]+)":', '%1='):gsub('"@','"') ))
    return f and f() end
local ok_json, parsed = pcall(function() return O.booksFromJSON({ publications = { { metadata = { title = "Akira 1", author = { name = "Otomo" }, language = "ja", published = "1984-12-06" },
    links = { { rel = "http://opds-spec.org/acquisition", type = "application/x-cbz", href = "/dl/1" } }, images = { { href = "/cover/1" } } } } }, "http://k/search?query=akira", "opds:k") end)
assert(ok_json and #parsed == 1 and parsed[1].formats[1].label == "CBZ" and parsed[1].formats[1].url == "http://k/dl/1"
    and parsed[1].year == "1984" and parsed[1].authors == "Otomo" and parsed[1].cover_url == "http://k/cover/1")
local tpl = O.searchTemplate({ links = { { rel = "search", href = "/search{?query}", templated = true } } }, "json", "http://k/opds")
assert(tpl == "http://k/search{?query}", tpl)
print("OK: OPDS 2.0 (publicaciones y plantilla {?query})")

-- 5) errores comprensibles
local nada = O.source({ id = "n", name = "Nada", url = "http://nadie/opds" })
local res, e = nada.search("x")
assert(res == nil and e == "No existe esa dirección." or e == "404", tostring(e))
pages["http://sinbusca/opds"] = '<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>x</title></feed>'
local _, e2 = O.source({ id = "s", name = "S", url = "http://sinbusca/opds" }).search("x")
assert(e2 == "Este catálogo no tiene búsqueda.", e2)
print("OK: errores")

-- 6) Komga real: la búsqueda devuelve series; hay que entrar en ellas para ver los archivos
local id = read("komga-id.txt"):gsub("%s", "")
pages["http://localhost:25600/opds/v1.2/catalog"] = read("komga-root.atom")
pages["http://localhost:25600/opds/v1.2/search"] = read("komga-osd.xml")
pages["http://localhost:25600/opds/v1.2/series?search=quijote"] = read("komga-series.atom")
pages["http://localhost:25600/opds/v1.2/series/" .. id] = read("komga-serie.atom")
local komga = O.source({ id = "k", name = "Komga", url = "http://localhost:25600/opds/v1.2/catalog" })
local kb, kerr = komga.search("quijote")
assert(kb, kerr)
assert(#kb == 1, "se esperaba 1 libro (la otra serie no está en la prueba) y hay " .. #kb)
assert(kb[1].title:find("Quijote") and kb[1].formats[1].label == "EPUB", "formato")
assert(kb[1].authors == "Miguel de Cervantes Saavedra", "autor repetido: " .. kb[1].authors)
assert(kb[1].description == nil, "la sinopsis falsa «epub - 1.2 MiB» debe descartarse")
assert(kb[1].cover_url:find("/thumbnail$"), kb[1].cover_url)
assert(kb[1].formats[1].url:find("/file/Don%%20Quijote"), kb[1].formats[1].url)
-- 7) Kavita real: clave en la dirección, plantilla relativa, series -> libros, PSE
local K = read("kavita-key.txt"):gsub("%s", "")
local base = "http://localhost:5000/api/opds/" .. K
pages[base] = read("kavita-root.xml")
pages["http://localhost:5000/api/opds/" .. K .. "/search"] = read("kavita-search.xml")
pages[base .. "/series?query=quijote"] = read("kavita-busca.xml")
pages[base .. "/series/1"] = read("kavita-serie.xml")
pages[base .. "/series/2"] = read("kavita-serie.xml")
local kav = O.source({ id = "kv", name = "Kavita", url = base })
local vb, verr = kav.search("quijote")
assert(vb, verr)
assert(#vb >= 1, "Kavita: sin libros")
assert(vb[1].formats[1].url:find("/download/", 1, true) and vb[1].formats[1].url:find("^http://localhost:5000"), "descarga absoluta")
assert(vb[1].cover_url and vb[1].cover_url:find("apiKey="), "portada con clave")
print("OK: Kavita real (" .. #vb .. " libros, clave en URL, descarga y portada absolutas)")

-- 8) Calibre real: plantilla en un enlace rel="search", descargas /get/epub/N/biblioteca
pages["http://localhost:8080/opds"] = read("calibre-root.xml")
pages["http://localhost:8080/opds/search/quijote?library_id=biblioteca"] = read("calibre-busca.xml")
local cal = O.source({ id = "cal", name = "Calibre", url = "http://localhost:8080/opds" })
local cb, cerr = cal.search("quijote")
assert(cb, cerr)
assert(#cb == 3, "Calibre: esperaba 3 libros, hay " .. #cb)
assert(cb[1].formats[1].url == "http://localhost:8080/get/epub/3/biblioteca", cb[1].formats[1].url)
assert(cb[1].cover_url == "http://localhost:8080/get/thumb/3/biblioteca" or cb[1].cover_url:find("/get/"), tostring(cb[1].cover_url))
print("OK: Calibre real (" .. #cb .. " libros, descarga y portada absolutas)")

-- 9) Kavita real, cómic: enlace de streaming (OPDS-PSE) y título sin el símbolo de «sin leer»
local feed = O.parseXML(read("kavita-comic-4.xml"))
local cbooks = O.booksFromAtom(feed, base, "kv")
local comic
for _, b in ipairs(cbooks) do if b.stream then comic = b end end
assert(comic, "Kavita: el cómic no trae streaming")
assert(comic.stream.count == 6, "páginas: " .. tostring(comic.stream.count))
assert(comic.stream.url:find("{pageNumber}", 1, true) and comic.stream.url:find("^http://localhost:5000"), comic.stream.url)
assert(not comic.title:find("\226", 1, true), "título con símbolo: " .. comic.title)
assert(comic.formats and comic.formats[1].label == "CBZ", "también se puede descargar el CBZ")
print("OK: streaming PSE de Kavita (" .. comic.stream.count .. " páginas, " .. comic.title .. ")")

-- 10) Komga real, cómic: streaming con espacio de nombres pse:
local kfeed = O.parseXML(read("komga-comic-serie.atom"))
local kcomics = O.booksFromAtom(kfeed, "http://localhost:25600/opds/v1.2/series/x", "k")
local kc
for _, b in ipairs(kcomics) do if b.stream then kc = b end end
assert(kc and kc.stream.count == 6, "Komga: sin streaming")
assert(kc.stream.url == "http://localhost:25600/opds/v1.2/books/0SGFKX96714A8/pages/{pageNumber}", kc.stream.url)
print("OK: streaming PSE de Komga (" .. kc.stream.count .. " páginas)")

-- 11) Explorar: carpetas con título, libros y página siguiente
local kroot = O.browse({ id = "kv" }, base)
assert(kroot and #kroot.folders >= 2, "Kavita: carpetas de la raíz")
assert(kroot.folders[1].title ~= "" and kroot.folders[1].url:find("^http"), "carpeta con título y dirección")
pages["http://x/p1"] = '<feed xmlns="http://www.w3.org/2005/Atom"><title>Autores</title><link rel="next" type="application/atom+xml" href="/p2"/><entry><title>Ana</title><id>a</id><link type="application/atom+xml;profile=opds-catalog" href="/ana"/></entry></feed>'
local pg = O.browse({ id = "x" }, "http://x/p1")
assert(pg.title == "Autores" and #pg.folders == 1 and pg.folders[1].title == "Ana", "página con carpeta")
assert(pg.next == "http://x/p2", "página siguiente: " .. tostring(pg.next))
print("OK: explorar (carpetas con título, página siguiente)")

print("OK: Komga real (series → libros, autor sin repetir, sinopsis falsa descartada)")

-- 12) Miniaturas de carpetas y progreso en Komga
assert(O.folderCover("http://h:25600/opds/v1.2/series/0ABC") == "http://h:25600/api/v1/series/0ABC/thumbnail", "Komga: miniatura derivada")
assert(O.folderCover("http://h:25600/opds/v1.2/series/latest") == nil and O.folderCover("http://h:25600/opds/v1.2/series/new") == nil, "listas de Komga: sin miniatura")
assert(O.folderCover("http://h:25600/opds/v1.2/series/0ABC?page=2") == nil and O.folderCover("http://h/opds/autores") == nil, "solo series de Komga")
local kseries = O.booksFromAtom(O.parseXML(read("komga-series.atom")), "http://localhost:25600/opds/v1.2/series", "k")
local _, _, ksubs = O.booksFromAtom(O.parseXML(read("komga-series.atom")), "http://localhost:25600/opds/v1.2/series", "k")
assert(#ksubs >= 1 and ksubs[1].cover_url and ksubs[1].cover_url:find("/api/v1/series/.+/thumbnail$"), "carpeta de Komga con miniatura: " .. tostring(ksubs[1] and ksubs[1].cover_url))
local _, _, with = O.booksFromAtom(O.parseXML('<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>Serie</title><id>s</id><link rel="http://opds-spec.org/image/thumbnail" href="/t.jpg"/><link rel="subsection" type="application/atom+xml;profile=opds-catalog" href="/s"/></entry></feed>'), "http://x/o", "x")
assert(with[1].cover_url == "http://x/t.jpg", "la miniatura del feed se usa tal cual (Kavita)")
local _, _, without = O.booksFromAtom(O.parseXML('<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>Ana</title><id>a</id><link rel="subsection" type="application/atom+xml;profile=opds-catalog" href="/ana"/></entry></feed>'), "http://x/o", "x")
assert(without[1].cover_url == nil, "sin miniatura (Calibre, autores): nada que descargar")
assert(O.progressEndpoint("http://h:25600/opds/v1.2/books/AB/pages/{pageNumber}") == "http://h:25600/api/v1/books/AB/read-progress", "Komga: progreso")
assert(O.progressEndpoint("http://h:5000/api/opds/KEY/series/3/pages/{pageNumber}") == nil, "Kavita: lo anota el servidor")
print("OK: miniaturas de carpetas y progreso de Komga")
