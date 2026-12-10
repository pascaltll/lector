--[[--
Modos de lectura para el espacio Estudio (papers, apuntes, slides en PDF/DjVu).

No cambia los ajustes globales de KOReader (las novelas siguen igual): escribe
los ajustes en el archivo de ajustes propio de cada documento (su carpeta .sdr)
antes de abrirlo. KOReader los lee al abrir, y desde ahí el usuario puede seguir
cambiándolos con los menús normales de KOReader.

Claves de KOReader usadas (ver frontend/ui/data/koptoptions.lua y readerzooming.lua):
    zoom_mode            page | contentwidth | columns …
    kopt_trim_page       1 = recorte automático de márgenes, 3 = sin recorte
    kopt_zoom_factor     en modo columns: ancho visible (1.6 ≈ 2 columnas con solape del 40 %)
    kopt_zoom_direction  6 = de arriba abajo y luego de izquierda a derecha
    kopt_text_wrap       1 = reflujo (rehace el texto a la pantalla)
    kopt_contrast        1.5 oscurece el texto fino de LaTeX en e-ink
    kopt_background_cleanup 1 = solo lo esencial en blanco y negro (PDF de Internet Archive)
    kopt_page_opt        1 = quitar fondo gris / marcas de agua (más contraste)
    kopt_auto_straighten grados de enderezado automático de páginas torcidas

Libros escaneados: NeoReader los muestra tal cual. Aquí se limpian (fondo gris
fuera, más contraste, márgenes recortados) y, si se quiere, se "refluyen":
k2pdfopt recorta las líneas de la imagen y las recoloca con letra grande.
--]]
local DocSettings = require("docsettings")

local Reading = {}

Reading.PRESETS = {
    { id = "ancho", name = "Ajustar al ancho", short = "sin márgenes, ocupa todo el ancho",
      desc = "Recorta los márgenes blancos y ocupa todo el ancho. Bueno para casi todo." },
    { id = "columnas", name = "Columna a columna", short = "papers a dos columnas, una tras otra",
      desc = "Para papers a dos columnas: bajas por la columna izquierda y luego por la derecha." },
    { id = "reflujo", name = "Texto adaptado", short = "rehace el texto con letra más grande (las fórmulas pueden descolocarse)",
      desc = "Rehace el texto al tamaño de la pantalla (letra más grande). Fórmulas y figuras pueden descolocarse." },
    { id = "original", name = "Página original", short = "la página entera, sin cambios",
      desc = "Sin cambios: la página entera, tal cual." },
}
-- Modos para libros escaneados (fotos de páginas).
Reading.SCAN_PRESETS = {
    { id = "escaneado", name = "Escaneado: página limpia", short = "fondo blanco, más contraste, sin márgenes",
      desc = "La página original, limpia: fondo blanco, texto más negro y sin márgenes. Rápido." },
    { id = "escaneado_texto", name = "Escaneado: letra grande", short = "recoloca las líneas de la foto con letra más grande",
      desc = "Recorta las líneas de la imagen y las recoloca a tu pantalla con letra grande. Va algo más lento." },
    { id = "escaneado_viejo", name = "Escaneado: libro viejo o torcido", short = "endereza páginas torcidas y quita manchas",
      desc = "Endereza las páginas torcidas y quita fondos amarillentos y manchas. El más lento." },
}
Reading.byId = {}
for _, p in ipairs(Reading.PRESETS) do Reading.byId[p.id] = p end
for _, p in ipairs(Reading.SCAN_PRESETS) do Reading.byId[p.id] = p end
Reading.SLIDES = { id = "diapositivas", name = "Diapositivas", desc = "Página horizontal: se muestra entera." }

-- Formatos de página fija (los EPUB se maquetan solos y no necesitan esto).
local PAGED = { pdf = true, djvu = true, xps = true, cbz = true }
function Reading.isPaged(path)
    local ext = (path:match("%.(%w+)$") or ""):lower()
    return PAGED[ext] == true
end

local KEYS = { "zoom_mode", "kopt_zoom_mode_genus", "kopt_zoom_mode_type", "kopt_zoom_factor",
    "kopt_zoom_direction", "kopt_text_wrap", "kopt_trim_page", "kopt_contrast",
    "kopt_background_cleanup", "kopt_page_opt", "kopt_auto_straighten" }

local VALUES = {
    ancho = { zoom_mode = "contentwidth", kopt_trim_page = 1, kopt_text_wrap = 0, kopt_contrast = 1.5 },
    columnas = { zoom_mode = "columns", kopt_zoom_factor = 1.6, kopt_zoom_direction = 6,
        kopt_trim_page = 1, kopt_text_wrap = 0, kopt_contrast = 1.5 },
    reflujo = { zoom_mode = "contentwidth", kopt_trim_page = 1, kopt_text_wrap = 1, kopt_contrast = 1.5, kopt_page_scroll = 0 },
    original = { zoom_mode = "page", kopt_trim_page = 3, kopt_text_wrap = 0, kopt_contrast = 1.0 },
    -- Sin kopt_background_cleanup: con PDF de Google Books deja las páginas en blanco.
    escaneado = { zoom_mode = "contentwidth", kopt_trim_page = 1, kopt_text_wrap = 0, kopt_contrast = 1.5,
        kopt_page_opt = 1 },
    escaneado_texto = { zoom_mode = "contentwidth", kopt_trim_page = 1, kopt_text_wrap = 1, kopt_contrast = 1.5,
        kopt_page_scroll = 0 }, -- el reflujo no se lleva con el desplazamiento continuo
    escaneado_viejo = { zoom_mode = "contentwidth", kopt_trim_page = 1, kopt_text_wrap = 0, kopt_contrast = 2.0,
        kopt_page_opt = 1, kopt_auto_straighten = 5 },
}

----------------------------------------------------------------- ¿escaneado?
-- Programas que producen PDF a partir de escáneres / OCR.
local SCAN_PRODUCERS = { "luradocument", "internet archive", "abbyy", "finereader", "capture", "clearscan",
    "tesseract", "ocrmypdf", "scan", "canon", "epson", "xerox", "kodak", "fujitsu", "ricoh", "konica",
    "digitized", "google", "djvu", "readiris", "omnipage" }

--- ¿Es un libro escaneado? (DjVu, PDF de escáner/OCR, o PDF sin texto).
-- `hint`: el registro de la descarga (Internet Archive marca los escaneos).
function Reading.isScanned(path, hint)
    if hint and hint.scanned then return true end
    local ext = (path:match("%.(%w+)$") or ""):lower()
    if ext == "djvu" then return true end
    if ext ~= "pdf" then return false end
    if DocSettings:hasSidecarFile(path) then
        local known = DocSettings:open(path):readSetting("biblioteca_scanned")
        if known ~= nil then return known end
    end
    local DocumentRegistry = require("document/documentregistry")
    local ok, doc = pcall(DocumentRegistry.openDocument, DocumentRegistry, path)
    if not ok or not doc then return false end
    local scanned = false
    pcall(function()
        local props = doc:getProps() or {}
        local who = ((props.producer or "") .. " " .. (props.creator or "")):lower()
        for _, w in ipairs(SCAN_PRODUCERS) do
            if who:find(w, 1, true) then scanned = true; break end
        end
        if not scanned then -- sin capa de texto en las primeras páginas
            local words, n = 0, doc:getPageCount()
            for pg = 1, math.min(n, 6) do
                local boxes = doc:getPageTextBoxes(pg)
                for _, line in ipairs(boxes or {}) do words = words + #line end
                if words > 20 then break end
            end
            scanned = words <= 20 and n > 2
        end
    end)
    doc:close()
    local ds = DocSettings:open(path)
    ds:saveSetting("biblioteca_scanned", scanned)
    ds:flush()
    return scanned
end

--- ¿Ya se abrió alguna vez (o ya tiene modo puesto)? Un sidecar con solo la marca de
-- "escaneado" no cuenta.
function Reading.wasOpened(path)
    if not DocSettings:hasSidecarFile(path) then return false end
    local ds = DocSettings:open(path)
    return ds:readSetting("biblioteca_view") ~= nil or ds:readSetting("percent_finished") ~= nil
        or ds:readSetting("last_page") ~= nil
end

--- Modo aplicado a un documento (o nil).
function Reading.current(path)
    if not Reading.wasOpened(path) then return nil end
    return DocSettings:open(path):readSetting("biblioteca_view")
end

--- Escribe los ajustes del modo `id` en el documento (conserva página, notas, etc.).
function Reading.apply(path, id)
    local values = VALUES[id]
    if not values then return end
    local ds = DocSettings:open(path)
    for _, k in ipairs(KEYS) do ds:delSetting(k) end
    for k, v in pairs(values) do ds:saveSetting(k, v) end
    ds:saveSetting("biblioteca_view", id)
    ds:flush()
end

return Reading
