--[[--
La tarjeta del diccionario y el traductor. Añade sus funciones a biblioteca_selection.
--]]
local UIManager = require("ui/uimanager")
local TextBoxWidget = require("ui/widget/textboxwidget")
local util = require("util")
local logger = require("logger")
local Device = require("device")
local Dialogs = require("biblioteca_dialogs")

return function(S)

----------------------------------------------------------------- diccionario

--- Dirección que abre el traductor de la app Biblioteca. El idioma del libro
-- sirve de pista cuando el texto es muy corto para adivinarlo.
function S.translateUrl(ui, text, study)
    local props = ui and ui.doc_props
    local language = props and props.language and props.language:lower():sub(1, 2) or ""
    return "biblioteca://traducir?texto=" .. util.urlEncode(text)
        .. (language:match("^%a%a$") and ("&idioma=" .. language) or "")
        .. (study and "&tema=estudio" or "")
end

local translating = false

--- Abre el traductor. Al volver hay que limpiar la tinta (ver `cameBack`).
function S.translate(ui, text, study)
    translating = true
    return Device:openLink(S.translateUrl(ui, text, study))
end

--- La hoja del traductor es de Android y al cerrarse deja su huella en la tinta:
-- se pide un refresco completo. Llamar al volver a KOReader.
function S.cameBack()
    if not translating then return end
    translating = false
    UIManager:scheduleIn(0.3, function()
        logger.info("Biblioteca: limpiando la pantalla tras traducir")
        if not require("biblioteca_boox").clean() then UIManager:setDirty("all", "full") end
    end)
end

--- La definición como texto corrido (muchos diccionarios vienen en HTML).
function S.plain(definition, is_html)
    local s = definition or ""
    if is_html then
        s = s:gsub("<[bB][rR]%s*/?>", "\n"):gsub("<[lL][iI][^>]*>", "\n• ")
            :gsub("</[pP]>", "\n"):gsub("</[dD][iI][vV]>", "\n"):gsub("%b<>", "")
        s = util.htmlEntitiesToUtf8(s)
    end
    s = ("\n" .. s):gsub("[ \t]+\n", "\n"):gsub("\n•%f[\n]", ""):gsub("\n•%f[\n]", "")
    s = s:gsub("[ \t]+\n", "\n"):gsub("\n%s*\n%s*\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Códigos con que los diccionarios dicen de qué idioma traducen, en su nombre.
local CODES = { es = { "%(es%-", "^spanish", "^español", "spa%-" }, en = { "%(en%-", "^english", "eng%-" },
    ru = { "%(ru%-", "^russian", "^русский", "rus%-" } }

--- Primero la palabra exacta y, entre iguales, el diccionario del idioma del libro.
-- KOReader también devuelve palabras "parecidas" (poder → pod).
function S.order(results, word, language)
    local codes = CODES[(language or ""):lower():sub(1, 2)] or {}
    local wanted = (word or ""):lower()
    local scored = {}
    for i, r in ipairs(results) do
        local score = (r.word or ""):lower() == wanted and 2 or 0
        local name = (r.dict or ""):lower()
        for _, code in ipairs(codes) do
            if name:find(code) then score = score + 1; break end
        end
        scored[i] = { r = r, score = score, at = i }
    end
    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.at < b.at
    end)
    local out = {}
    for i, x in ipairs(scored) do out[i] = x.r end
    return out
end

--- El idioma que sigue al actual en la lista de Wikipedia (o nil si solo hay uno).
function S.nextLanguage(languages, current)
    if not languages or #languages < 2 then return nil end
    for i, code in ipairs(languages) do
        if code == current then return languages[i % #languages + 1] end
    end
    return languages[1]
end

--- Lo que se muestra cuando ningún diccionario conoce la palabra.
local function noResults(word, first)
    return { { word = word, dict = "Sin resultados", definition = first.lookup_cancelled
        and "Se interrumpió la búsqueda."
        or "Esta palabra no está en tus diccionarios.\n\nPrueba con «Traducir», o selecciónala en singular o en infinitivo." } }
end

--- La definición, partida en páginas de alto fijo. Devuelve el widget de la página `page`
-- (ajustada al rango) y cuántas hay.
local function definitionPage(k, text, CW, SH, long, page)
    local function body(extra)
        local o = { text = text, face = k.face("serif", 18), width = CW, bgcolor = k.theme(), line_height = 0.2 }
        for key, v in pairs(extra) do o[key] = v end
        return TextBoxWidget:new(o)
    end
    local whole = body({})
    local line_h, total = whole.line_height_px, #whole.vertical_string_list
    whole:free()
    local per = math.max(4, math.floor(SH * (long and 0.62 or 0.36) / line_h))
    local pages = math.max(1, math.ceil(total / per))
    page = math.max(1, math.min(page, pages))
    if pages == 1 then return body({}), pages, page end
    return body({ height = per * line_h, top_line_num = (page - 1) * per + 1 }), pages, page
end

--- Una fila de botones del mismo ancho: { { texto, acción, primary = bool }… }.
local function buttonStrip(k, CW, buttons)
    local g = k.px(10)
    local bw = math.floor((CW - (#buttons - 1) * g) / #buttons)
    local cells = {}
    for i, b in ipairs(buttons) do
        if i > 1 then cells[#cells + 1] = k.gap(g) end
        cells[#cells + 1] = k.button(b[1], b[2], { w = bw, h = k.px(46), primary = b.primary })
    end
    return k.row(unpack(cells))
end

local function dictionary(rd, word, results, close_callback)
    local hl = rd.ui and rd.ui.highlight
    local props = rd.ui and rd.ui.doc_props
    local wiki = rd.is_wiki
    -- Wikipedia ya viene ordenada por relevancia
    if not wiki then results = S.order(results, word, props and props.language) end
    local missing = results[1].no_result
    if missing then results = noResults(word, results[1]) end
    local entry, page = 1, 1
    local dlg
    local function finished()
        if hl then hl:clear() end
        if close_callback then close_callback() end
    end
    local function closing(then_do)
        return function()
            if Dialogs.settling() then return end
            dlg._gone = true
            UIManager:close(dlg)
            if then_do then then_do() end
        end
    end
    dlg = Dialogs.Custom:new{
        position = "bottom", -- sin refresco rápido: en blanco y negro el texto largo (Wikipedia) sale áspero y con restos grises
        tap_close_callback = finished,
        builder = function(k, SW, SH)
            local PAPER = k.theme()
            local M = k.px(28)
            local CW = SW - 2 * M
            local r = results[entry]
            local items = { k.vs(18) }
            local function add(w) items[#items + 1] = w end
            add(k.para(r.word or word, "serif", 26, CW, k.px(70), { bold = true, bg = PAPER }))
            local source = wiki and ("Wikipedia " .. (r.lang or ""):upper()) or r.dict or "Diccionario"
            if r.is_wiki_fullpage then source = source .. "  ·  artículo completo" end
            if #results > 1 then source = source .. "  ·  " .. entry .. " de " .. #results end
            add(k.txt(source, "sans", 12, { color = k.MUTED, max_width = CW }))
            add(k.vs(10))
            add(k.rule(CW, k.thin(1)))
            add(k.vs(10))

            local body, pages
            body, pages, page = definitionPage(k, S.plain(r.definition, r.is_html), CW, SH, r.is_wiki_fullpage, page)
            add(body)
            add(k.vs(12))

            local function strip(buttons) add(buttonStrip(k, CW, buttons)) end
            local function turn(e, p)
                return function() entry, page = e, p; dlg:rebuild() end
            end
            local nav = {}
            if pages > 1 then
                if page > 1 then nav[#nav + 1] = { "‹ Subir", turn(entry, page - 1) } end
                nav[#nav + 1] = { page < pages and ("Seguir leyendo ›  " .. page .. "/" .. pages) or "Volver al inicio",
                    turn(entry, page < pages and page + 1 or 1) }
            end
            if #results > 1 then
                nav[#nav + 1] = { wiki and "Otro resultado" or "Otro diccionario", turn(entry % #results + 1, 1) }
            end
            if #nav > 0 then strip(nav); add(k.vs(10)) end

            local actions = {}
            local selected = hl and hl.selected_text
            if selected and hl.hold_pos then
                actions[#actions + 1] = { "Subrayar", closing(function()
                    hl:saveHighlight(true)
                    hl:clear()
                end) }
            end
            if wiki then
                -- volver a consultar Wikipedia: otra tarjeta sustituye a esta
                local function again(title, full, lang)
                    return closing(function() rd:onLookupWikipedia(title, true, nil, full, lang, close_callback) end)
                end
                if not r.is_wiki_fullpage then
                    actions[#actions + 1] = { "Artículo completo", again(r.word, true, r.lang) }
                end
                local lang = S.nextLanguage(rd.wiki_languages, r.lang)
                if lang then actions[#actions + 1] = { "En " .. lang:upper(), again(word, false, lang) } end
            elseif Device:isAndroid() then
                actions[#actions + 1] = { "Traducir", closing(function()
                    S.translate(rd.ui, word)
                    finished()
                end), primary = missing }
            end
            actions[#actions + 1] = { "Cerrar", closing(finished), primary = not missing }
            strip(actions)
            add(k.vs(18))
            items.align = "left"
            return k.sheet(SW, M, items)
        end,
    }
    dlg.onPageButton = function(_, d) -- botones laterales: seguir leyendo la definición
        page = page + d
        dlg:rebuild()
    end
    UIManager:show(dlg)
end

S.dictionary = dictionary

end
