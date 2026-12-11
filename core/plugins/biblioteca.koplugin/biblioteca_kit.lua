--[[--
Piezas de dibujo de Biblioteca: medidas de la maqueta (632 × 840), tipografías, cajas,
textos, botones, barras… y los textos y temas de cada espacio (Lectura / Estudio).

Lo usan la ventana (biblioteca_ui) y cada pantalla (biblioteca_home, _search, _detail,
_library, _study, _settings), además de los diálogos y paneles del lector.

Medidas y tema cambian en marcha (girar la pantalla, cambiar de espacio): se fijan con
Kit.setScreen / Kit.setTheme; los colores actuales se leen como Kit.PAPER / Kit.ACCENT.
--]]
local Blitbuffer = require("ffi/blitbuffer")
local Dialogs = require("biblioteca_dialogs")
local Eink = require("biblioteca_eink")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local ProgressWidget = require("ui/widget/progresswidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Sources = require("biblioteca_sources")
local Screen = Device.screen

----------------------------------------------------------------- medidas
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
-- En la pantalla Kaleido los grises se ven lavados: el texto secundario va casi negro.
local MUTED = Blitbuffer.ColorRGB32(0x1A, 0x1A, 0x1A, 0xFF)
local SOFT = Blitbuffer.ColorRGB32(0x4D, 0x4D, 0x4D, 0xFF)
local TRACK = Blitbuffer.ColorRGB32(0xCC, 0xCC, 0xCC, 0xFF)
-- Tema del espacio actual (lo fija UI:render): fondo y color de acento.
local PAPER, ACCENT = WHITE, BLACK
local function hex(s)
    local ok, c = pcall(Blitbuffer.colorFromString, s)
    return ok and c or BLACK
end

local W, H, K = 632, 840, 1
local faces = {}

--- Medida de la maqueta -> píxeles reales.
local function px(n) return math.floor(n * K + 0.5) end
local function thin(n) return math.max(1, px(n)) end

local FONT_FILES = { serif = "Literata-Regular.ttf", sans = "cfont", sansb = "NotoSans-Bold.ttf" }

--- Tipografía a un tamaño de la maqueta (Font:getFace vuelve a escalar por DPI).
local function face(kind, n)
    local key = kind .. ":" .. n
    if faces[key] == nil then
        local size = math.max(6, math.floor(px(n) / (Screen:scaleBySize(1000) / 1000) + 0.5))
        local f = Font:getFace(FONT_FILES[kind], size)
        if not f and kind == "serif" then f = Font:getFace("NotoSerif-Regular.ttf", size) end
        faces[key] = f or Font:getFace("cfont", size)
    end
    return faces[key]
end

----------------------------------------------------------------- piezas
-- Caja de tamaño fijo que coloca a su hijo (izquierda/centro/derecha, arriba/centro/abajo).
local Fixed = WidgetContainer:extend{ align = "left", valign = "center" }
function Fixed:getSize() return self.dimen end
function Fixed:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local c = self[1]
    if not c then return end
    local s = c:getSize()
    local ox, oy = 0, math.floor((self.dimen.h - s.h) / 2)
    if self.align == "center" then ox = math.floor((self.dimen.w - s.w) / 2)
    elseif self.align == "right" then ox = self.dimen.w - s.w end
    if self.valign == "top" then oy = 0
    elseif self.valign == "bottom" then oy = self.dimen.h - s.h end
    c:paintTo(bb, x + ox, y + oy)
end

-- Cualquier widget tocable.
-- Ojo: KOReader reparte los eventos de abajo arriba (primero a los hijos). Si todos
-- los Tap usaran el mismo nombre de evento, al tocar una fila el evento bajaría hasta
-- el botón que contiene y lo dispararía. Por eso cada Tap tiene su propio nombre.
local Tap = InputContainer:extend{}
local tap_counter = 0
function Tap:init()
    tap_counter = tap_counter + 1
    local tap_ev, hold_ev = "TapBiblio" .. tap_counter, "HoldBiblio" .. tap_counter
    local range = function() return self.dimen end
    self.ges_events = {
        [tap_ev] = { GestureRange:new{ ges = "tap", range = range } },
        [hold_ev] = { GestureRange:new{ ges = "hold", range = range } },
    }
    self["on" .. tap_ev] = function()
        if Dialogs.settling() then return true end -- rebote del toque que abrió un diálogo
        if self.callback then
            Eink.feedback(self) -- se ve el toque al instante, aunque lo que venga tarde
            self.callback()
        end
        return true
    end
    self["on" .. hold_ev] = function()
        if Dialogs.settling() then return true end
        local fn = self.hold or self.callback
        if fn then fn(); return true end
    end
end
local function tap(w, cb, hold) return Tap:new{ w, callback = cb, hold = hold } end

local function pack(...)
    local t = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v then t[#t + 1] = v end
    end
    return t
end
--- Devuelve add(...): agrega piezas a la lista `items` (los nil se saltan).
local function adder(items)
    return function(...) for _, v in ipairs(pack(...)) do items[#items + 1] = v end end
end
local function col(...) local t = pack(...); t.align = "left"; return VerticalGroup:new(t) end
local function row(...) local t = pack(...); t.align = "center"; return HorizontalGroup:new(t) end
local function rowTop(...) local t = pack(...); t.align = "top"; return HorizontalGroup:new(t) end
local function vs(n) return VerticalSpan:new{ width = px(n) } end
local function hs(n) return HorizontalSpan:new{ width = px(n) } end
local function gap(pixels) return HorizontalSpan:new{ width = math.max(0, math.floor(pixels)) } end
local function vgap(pixels) return VerticalSpan:new{ width = math.max(0, math.floor(pixels)) } end
local function rule(w, t) return LineWidget:new{ dimen = Geom:new{ w = w, h = t or thin(1) }, background = BLACK } end

local function box(w, h, child, o)
    o = o or {}
    local b, pad = o.border or 0, o.pad or 0
    return FrameContainer:new{
        bordersize = b, padding = pad, margin = 0, radius = o.radius,
        background = o.bg, color = o.border_color or BLACK,
        Fixed:new{
            dimen = Geom:new{ w = math.max(0, w - 2 * (b + pad)), h = math.max(0, h - 2 * (b + pad)) },
            align = o.align, valign = o.valign,
            child or HorizontalSpan:new{ width = 0 },
        },
    }
end

local function txt(s, kind, n, o)
    o = o or {}
    return TextWidget:new{
        text = s or "", face = face(kind, n), bold = o.bold, fgcolor = o.color or BLACK,
        max_width = o.max_width, padding = 0,
    }
end

--- Párrafo; si pasa de max_h se corta con "…" (o devuelve nil si no cabe ni una línea).
local function para(s, kind, n, width, max_h, o)
    o = o or {}
    local function make(height)
        return TextBoxWidget:new{
            text = s or "", face = face(kind, n), width = width, bold = o.bold,
            fgcolor = o.color or BLACK, bgcolor = o.bg or PAPER, alignment = o.align or "left", line_height = o.lh or 0.2,
            height = height, height_overflow_show_ellipsis = height and true or nil,
        }
    end
    local tb = make()
    if max_h and tb:getSize().h > max_h then
        local lines = math.floor(max_h / tb.line_height_px)
        tb:free()
        if lines < 1 then return nil end
        tb = make(lines * tb.line_height_px)
    end
    return tb
end

local function label(s) return txt(s, "sansb", 11, { color = ACCENT }) end

local function pill(text, active, cb)
    local t = txt(text, active and "sansb" or "sans", 13, { color = active and WHITE or BLACK })
    local h = px(34)
    return tap(box(t:getSize().w + px(28), h, t, {
        bg = active and ACCENT or PAPER, border = thin(1.5), border_color = active and ACCENT or BLACK, radius = math.floor(h / 2), align = "center",
    }), cb)
end

local function button(text, cb, o)
    o = o or {}
    local t = txt(text, "sansb", o.size or 14, { color = o.primary and WHITE or BLACK })
    return tap(box(o.w or (t:getSize().w + px(36)), o.h or px(44), t, {
        bg = o.primary and ACCENT or PAPER, border = o.primary and 0 or thin(1.5), align = "center",
    }), cb)
end

local function bar(w, h, pct, fill)
    return ProgressWidget:new{
        width = w, height = h, percentage = math.max(0, math.min(1, pct or 0)),
        bordersize = 0, radius = 0, margin_h = 0, margin_v = 0,
        fillcolor = fill or BLACK, bgcolor = TRACK,
    }
end

--- Coloca widgets en filas que no pasen de maxw.
local function flow(widgets, maxw, spacing)
    spacing = spacing or px(8)
    local rows, cur, used = {}, {}, 0
    for _, w in ipairs(widgets) do
        local ww = w:getSize().w
        if #cur > 0 and used + spacing + ww > maxw then
            rows[#rows + 1] = cur; cur, used = {}, 0
        end
        if #cur > 0 then cur[#cur + 1] = gap(spacing); used = used + spacing end
        cur[#cur + 1] = w; used = used + ww
    end
    if #cur > 0 then rows[#rows + 1] = cur end
    local out = { align = "left" }
    for i, r in ipairs(rows) do
        if i > 1 then out[#out + 1] = vgap(spacing) end
        r.align = "center"
        out[#out + 1] = HorizontalGroup:new(r)
    end
    return VerticalGroup:new(out)
end

local function measure(items)
    local h = 0
    for _, w in ipairs(items) do h = h + w:getSize().h end
    return h
end

--- La hoja que sube desde abajo: raya arriba y contenido con margen `M`.
local function sheet(SW, M, items, h)
    return box(SW, (h or measure(items)) + thin(3), col(rule(SW, thin(3)), row(gap(M), VerticalGroup:new(items))),
        { bg = PAPER, valign = "top" })
end

-- Piezas para biblioteca_dialogs (el tema se lee al construir cada diálogo).
Dialogs.kit = {
    px = px, thin = thin, txt = txt, para = para, box = box, tap = tap, row = row, col = col,
    VG = function(t) return VerticalGroup:new(t) end, rule = rule, gap = gap, vs = vs, hs = hs,
    button = button, measure = measure, MUTED = MUTED, SOFT = SOFT, WHITE = WHITE, BLACK = BLACK,
    bar = bar, label = label, flow = flow, Fixed = Fixed,
    face = face, adder = adder, sheet = sheet,
    theme = function() return PAPER, ACCENT end,
}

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

local Kit = {
    PAPER = PAPER, ACCENT = ACCENT,
    BLACK = BLACK, WHITE = WHITE, MUTED = MUTED, SOFT = SOFT, hex = hex, px = px,
    thin = thin, face = face, Fixed = Fixed, tap = tap, pack = pack, adder = adder, col = col, row = row, rowTop = rowTop,
    vs = vs, hs = hs, gap = gap, vgap = vgap, rule = rule, box = box, txt = txt, para = para,
    label = label, pill = pill, button = button, bar = bar, flow = flow, measure = measure, mb = mb,
    percent = percent, upper = upper, langName = langName,
    shortAuthor = shortAuthor, norm = norm, surname = surname, sameBook = sameBook,
    sourceName = sourceName, LANG_ES = LANG_ES, EXT = EXT, DISCOVER = DISCOVER, MODES = MODES,
    PALETTE = PALETTE, hash = hash, plural = plural,
}

--- Medidas reales de la pantalla y escala respecto a la maqueta.
function Kit.setScreen(w, h, k)
    if k ~= K then faces = {} end
    W, H, K = w, h, k
end
function Kit.screen() return W, H, K end

--- Colores del espacio actual: fondo (papel) y acento.
function Kit.setTheme(paper, accent)
    PAPER, ACCENT = paper, accent
    Kit.PAPER, Kit.ACCENT = paper, accent
end

return Kit
