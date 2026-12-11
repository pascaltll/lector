--[[--
La imagen para la pantalla de reposo de la Boox, guardada en la carpeta Screensaver.

    frase    uno de tus subrayados en grande, distinto cada vez
    portada  la portada del libro (la guarda el plugin «Cover image» de KOReader)
    ninguna  no se toca nada

En Android KOReader no puede poner la pantalla de reposo: en la Boox se elige
esa imagen una vez. La frase se renueva al abrir un libro y al desbloquear.
--]]
local Sleep = {}

Sleep.DIR = "/storage/emulated/0/Screensaver"
Sleep.PATH = Sleep.DIR .. "/portada.png"

local MIN, MAX = 25, 320 -- letras: ni una palabra suelta ni una página entera

--- Texto en una sola línea, sin las palabras cortadas con guion.
function Sleep.tidy(text)
    text = tostring(text or ""):gsub("\194\173", ""):gsub("%s+", " ")
    return (text:gsub("^ ", ""):gsub(" $", ""))
end

local function length(s)
    local _, n = s:gsub("[^\128-\191]", "")
    return n
end

--- Un nombre de archivo, escrito como un título.
function Sleep.bookName(name)
    name = tostring(name or ""):gsub("%-PDF File$", ""):gsub("_+", " ")
    return (name:gsub("^%d+ ", ""))
end

--- Elige una frase de `list` = { { text, book }, … } distinta de `last`.
function Sleep.pick(list, last, random)
    local good, seen = {}, {}
    for _, q in ipairs(list) do
        local text = Sleep.tidy(q.text)
        local n = length(text)
        if n >= MIN and n <= MAX and not seen[text] then
            seen[text] = true
            good[#good + 1] = { text = text, book = q.book }
        end
    end
    if #good > 1 then
        for i, q in ipairs(good) do
            if q.text == last then table.remove(good, i); break end
        end
    end
    if #good == 0 then return nil end
    return good[(random or math.random)(#good)]
end

local function titleFrom(path)
    return (path:match("([^/]+)$") or path):gsub("%.%w+$", "")
end

--- Tus subrayados: el libro abierto, los leídos hace poco y los de NeoReader.
function Sleep.collect(ui)
    local out = {}
    local function add(list, book)
        for _, a in ipairs(list or {}) do
            if a.text and (a.drawer or a.time) then out[#out + 1] = { text = a.text, book = book } end
        end
    end
    local open = ui and ui.document and ui.document.file
    if open and ui.annotation then
        add(ui.annotation.annotations, (ui.doc_props or {}).display_title or titleFrom(open))
    end
    pcall(function()
        local DocSettings = require("docsettings")
        local count = 0
        for _, item in ipairs(require("readhistory").hist) do
            if count >= 30 then break end
            if item.file ~= open and DocSettings:hasSidecarFile(item.file) then
                count = count + 1
                local doc = DocSettings:open(item.file)
                local props = doc:readSetting("doc_props") or {}
                add(doc:readSetting("annotations"), props.title or titleFrom(item.file))
            end
        end
    end)
    pcall(function()
        for path, list in pairs(require("biblioteca_neo").load() or {}) do add(list, titleFrom(path)) end
    end)
    return out
end

local function draw(quote, reading)
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = require("device").screen
    local Kit = require("biblioteca_kit")
    local k = require("biblioteca_dialogs").kit
    local W = math.min(Screen:getWidth(), Screen:getHeight())
    local H = math.max(Screen:getWidth(), Screen:getHeight())
    local old_w, old_h, old_k = Kit.screen()
    local old_paper, old_accent = k.theme()
    Kit.setScreen(W, H, W / 632)
    Kit.setTheme(k.WHITE, k.BLACK)

    local M = k.px(45)
    local CW = W - 2 * M
    local room = k.px(430)
    local body
    for _, size in ipairs({ 46, 40, 34, 29, 25 }) do
        body = k.para(quote.text, "serif", size, CW, nil, { bg = k.WHITE })
        if body:getSize().h <= room then break end
        body:free()
        body = nil
    end
    body = body or k.para(quote.text, "serif", 25, CW, room, { bg = k.WHITE })

    local top = k.col(
        k.vs(48), k.txt("DE TUS SUBRAYADOS", "sansb", 15), k.vs(40),
        -- la comilla ocupa solo la parte alta de su renglón
        k.box(CW, k.px(72), k.txt("“", "serif", 110, { bold = true }), { valign = "top" }), k.vs(24),
        body, k.vs(34),
        k.rule(k.px(80), k.px(4)), k.vs(22),
        k.txt(Sleep.bookName(quote.book), "sans", 19, { max_width = CW }))

    local band = k.px(90)
    local line = reading and ("Sigue leyendo · " .. reading) or "Biblioteca"
    local page = k.col(
        k.rule(W, k.px(9)),
        k.box(W, H - k.px(9) - band, k.row(k.gap(M), top), { valign = "top" }),
        k.box(W, band, k.row(k.gap(M), k.txt(line, "sans", 18, { color = k.WHITE, max_width = CW })),
            { bg = k.BLACK }))

    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BBRGB32)
    bb:fill(Blitbuffer.COLOR_WHITE)
    page:paintTo(bb, 0, 0)
    require("util").makePath(Sleep.DIR)
    bb:writePNG(Sleep.PATH)
    bb:free()
    page:free()
    Kit.setScreen(old_w, old_h, old_k)
    Kit.setTheme(old_paper, old_accent)
end

--- "página 25 de 557 · 1984" del libro abierto.
local function reading(ui)
    if not (ui and ui.document) then return nil end
    local ok, line = pcall(function()
        local title = (ui.doc_props or {}).display_title or titleFrom(ui.document.file)
        return "página " .. ui.document:getCurrentPage() .. " de " .. ui.document:getPageCount() .. " · " .. title
    end)
    return ok and line or nil
end

--- Vuelve a dibujar la frase. `store` guarda la última para no repetirla.
function Sleep.refresh(ui, store)
    if Sleep.style(store) ~= "frase" or not require("device"):isAndroid() then return end
    local ok, err = pcall(function()
        local quote = Sleep.pick(Sleep.collect(ui), store:get("sleep_last"))
        if not quote then return end
        draw(quote, reading(ui))
        store:set("sleep_last", quote.text)
    end)
    if not ok then require("logger").warn("Biblioteca: pantalla de reposo:", err) end
end

function Sleep.style(store)
    return store:get("sleep_style") or (store:get("sleep_cover", true) and "frase" or "ninguna")
end

--- Activa o desactiva la portada de KOReader según el estilo elegido.
function Sleep.apply(style)
    if not require("device"):isAndroid() or not G_reader_settings then return end
    if style == "portada" then
        require("util").makePath(Sleep.DIR)
        G_reader_settings:saveSetting("cover_image_path", Sleep.PATH)
        G_reader_settings:saveSetting("cover_image_format", "png")
        G_reader_settings:saveSetting("cover_image_background", "white")
        G_reader_settings:saveSetting("cover_image_enabled", true)
    elseif G_reader_settings:readSetting("cover_image_path") == Sleep.PATH then
        G_reader_settings:saveSetting("cover_image_enabled", false)
    end
end

return Sleep
