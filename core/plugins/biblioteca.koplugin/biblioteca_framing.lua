--[[--
«Encuadrar este libro»: una caja de texto por libro (una para páginas impares y otra para pares).

Por qué: el recorte automático de KOReader mide cada página por separado, así que en libros con diseño
(capítulos con título corto, láminas, páginas a dos columnas) la letra cambia de tamaño al pasar página.
Aquí se miden unas 40 páginas repartidas, se ignora lo que no es cuerpo de texto (números de página,
texto lateral, bandas grises a sangre, decoración clara) y se guarda UNA caja por paridad como recorte
manual del libro. KOReader ya sabe usar ese recorte (`bbox` = {odd = …, even = …}, `kopt_trim_page = 0`).

Si las páginas miden cosas distintas (escaneos) una caja fija en puntos no sirve: no se encuadra y se
deja el recorte automático, que sí se adapta a cada página.
--]]
local ffi = require("ffi")

local Framing = {}

Framing.MAX_SECONDS = 45 -- tiempo máximo midiendo (la pantalla no responde mientras tanto)

local DARK = 165 -- por debajo de este gris es tinta (la decoración clara y las bandas grises quedan fuera)

--- Percentil `q` (0..1) de una lista de números.
local function percentile(list, q)
    local a = {}
    for i, v in ipairs(list) do a[i] = v end
    table.sort(a)
    local i = math.max(1, math.min(#a, math.floor(q * (#a - 1) + 1.5)))
    return a[i]
end

--- Agrupa índices activos (counts[i] >= t) uniendo huecos de hasta `gap`. Devuelve {{a, b, tinta}, …}.
local function groups(counts, n, t, gap)
    local out, cur = {}, nil
    for i = 0, n - 1 do
        if counts[i] >= t then
            if cur and i - cur[2] <= gap then
                cur[2] = i; cur[3] = cur[3] + counts[i]
            else
                cur = { i, i, counts[i] }; out[#out + 1] = cur
            end
        end
    end
    return out
end

--- Caja del cuerpo de texto de una página en gris (`g`: arreglo ffi uint8 de w*h, fila a fila).
-- Devuelve x0, y0, x1, y1 como fracciones de la página (0..1) y la tinta del cuerpo, o nil si no hay texto.
function Framing.boxOf(g, w, h)
    local colN = ffi.new("int[?]", w)
    local rowN = ffi.new("int[?]", h)
    for y = 0, h - 1 do
        local base = y * w
        for x = 0, w - 1 do
            if g[base + x] < DARK then colN[x] = colN[x] + 1; rowN[y] = rowN[y] + 1 end
        end
    end
    -- bandas y marcos a sangre: columnas casi enteras de tinta o filas casi enteras
    local badCol, badRow = {}, {}
    for x = 0, w - 1 do badCol[x] = colN[x] > h * 0.6 end
    for y = 0, h - 1 do badRow[y] = rowN[y] > w * 0.7 end
    local col2 = ffi.new("int[?]", w)
    local row2 = ffi.new("int[?]", h)
    for y = 0, h - 1 do
        if not badRow[y] then
            local base = y * w
            for x = 0, w - 1 do
                if not badCol[x] and g[base + x] < DARK then col2[x] = col2[x] + 1; row2[y] = row2[y] + 1 end
            end
        end
    end
    local function threshold(counts, n)
        local nz = {}
        for i = 0, n - 1 do if counts[i] > 0 then nz[#nz + 1] = counts[i] end end
        if #nz < 5 then return nil end
        return math.max(2, 0.2 * percentile(nz, 0.9))
    end
    local tr, tc = threshold(row2, h), threshold(col2, w)
    if not tr or not tc then return nil end

    -- filas: bloques separados por huecos > 2,5 % del alto; fuera los de los bordes que son estrechos
    -- (número de página, cabecera corta)
    local rg = groups(row2, h, tr, math.max(2, math.floor(h * 0.025)))
    local keepY = {}
    for _, g1 in ipairs(rg) do
        local c = (g1[1] + g1[2]) / 2 / h
        local x0, x1 = w, -1
        for y = g1[1], g1[2] do
            local base = y * w
            for x = 0, w - 1 do
                if not badCol[x] and g[base + x] < DARK then
                    if x < x0 then x0 = x end
                    if x > x1 then x1 = x end
                end
            end
        end
        local narrow = (x1 - x0 + 1) / w < 0.25
        if not ((c < 0.08 or c > 0.92) and narrow) then keepY[#keepY + 1] = g1 end
    end
    if #keepY == 0 then return nil end
    local y0, y1 = keepY[1][1], keepY[#keepY][2]

    -- columnas, solo con las filas del cuerpo: se descartan tiras estrechas y pobres (texto lateral girado)
    local colB = ffi.new("int[?]", w)
    for y = y0, y1 do
        if not badRow[y] then
            local base = y * w
            for x = 0, w - 1 do
                if not badCol[x] and g[base + x] < DARK then colB[x] = colB[x] + 1 end
            end
        end
    end
    local tcb = threshold(colB, w)
    if not tcb then return nil end
    local cg = groups(colB, w, tcb, math.max(2, math.floor(w * 0.05)))
    if #cg == 0 then return nil end
    local best = 0
    for _, c in ipairs(cg) do if c[3] > best then best = c[3] end end
    local x0, x1 = nil, nil
    local ink = 0
    for _, c in ipairs(cg) do
        local narrow = (c[2] - c[1] + 1) / w < 0.04
        -- pestañas o marcas pegadas al borde de la página (p. ej. el semicírculo de un lomo): no son cuerpo
        local edge = (c[1] < w * 0.01 or c[2] > w * 0.99) and (c[2] - c[1] + 1) / w < 0.10
        if not edge and not (narrow and c[3] < best * 0.05) then
            x0 = x0 and math.min(x0, c[1]) or c[1]
            x1 = x1 and math.max(x1, c[2]) or c[2]
            ink = ink + c[3]
        end
    end
    if not x0 then return nil end
    return x0 / w, y0 / h, (x1 + 1) / w, (y1 + 1) / h, ink / (w * h)
end

--- Tamaño de página típico (mediana) y si varía demasiado (más del 10 % de las páginas difiere más de un 3 %).
-- Se conoce sin pintar nada, así que se mira antes de medir.
function Framing.sizes(dims)
    local ws, hs = {}, {}
    for _, d in ipairs(dims) do ws[#ws + 1] = d.w; hs[#hs + 1] = d.h end
    if #ws < 6 then return nil end
    local mw, mh = percentile(ws, 0.5), percentile(hs, 0.5)
    local varied = 0
    for _, d in ipairs(dims) do
        if math.abs(d.w - mw) > mw * 0.03 or math.abs(d.h - mh) > mh * 0.03 then varied = varied + 1 end
    end
    return mw, mh, varied > #dims * 0.1
end

--- Une las cajas medidas en una caja por paridad.
-- `samples`: lista de { page = n, box = {x0, y0, x1, y1} (fracciones), ink = tinta, w = ancho, h = alto (puntos) }.
-- Usa solo las páginas de texto (cuerpo alto, sin láminas) y deja fuera el 5 % más extremo de cada lado.
-- Devuelve { odd = {x0,y0,x1,y1}, even = {…} } en puntos, y datos para mostrar; o nil y el motivo.
function Framing.combine(samples, dims)
    -- el tamaño de página se mira en TODAS las páginas muestreadas (también las sin caja): en un escaneo es
    -- la causa de que no se pueda encuadrar y suele ser también por lo que casi ninguna página da caja
    dims = dims or samples
    local mw, mh, varied = Framing.sizes(dims)
    if not mw then return nil, "pocas" end
    if varied then return nil, "tamanos" end
    if #samples < 6 then return nil, "pocas" end
    local cand, inks = {}, {}
    for _, s in ipairs(samples) do
        local b = s.box
        if b[4] - b[2] > 0.45 and b[3] - b[1] > 0.25 then cand[#cand + 1] = s; inks[#inks + 1] = s.ink or 0 end
    end
    -- láminas y fotos a sangre: mucha más tinta oscura que una página de texto → no definen el cuerpo
    local text = {}
    local maxInk = #cand > 0 and percentile(inks, 0.5) * 2.5 or 0
    for _, s in ipairs(cand) do
        if (s.ink or 0) <= maxInk or maxInk == 0 then text[#text + 1] = s end
    end
    if #text < 6 then return nil, "pocas" end
    local function boxFor(list)
        if #list < 3 then list = text end
        local L, T, R, B = {}, {}, {}, {}
        for _, s in ipairs(list) do
            L[#L + 1] = s.box[1]; T[#T + 1] = s.box[2]; R[#R + 1] = s.box[3]; B[#B + 1] = s.box[4]
        end
        -- percentil 5/95: tolera una página rara por lado (con ~16 páginas, el 3 % sería el mismo extremo).
        -- Holgura del 2 %: con tan pocas páginas no se conoce el extremo real y cortar texto es peor que perder un poco de zoom
        -- (un pie de foto llegaba al 90,5 % cuando el texto corrido acababa en el 89 %).
        local pad = 0.02
        return {
            math.max(0, percentile(L, 0.05) - pad), math.max(0, percentile(T, 0.05) - pad),
            math.min(1, percentile(R, 0.95) + pad), math.min(1, percentile(B, 0.95) + pad),
        }
    end
    local odd, even = {}, {}
    for _, s in ipairs(text) do
        if s.page % 2 == 1 then odd[#odd + 1] = s else even[#even + 1] = s end
    end
    local bo, be = boxFor(odd), boxFor(even)
    local function pts(b)
        return { x0 = b[1] * mw, y0 = b[2] * mh, x1 = b[3] * mw, y1 = b[4] * mh }
    end
    -- cuántas páginas medidas se salen de su caja (más de un 1 %): si son muchas, el libro no es uniforme
    local out = 0
    for _, s in ipairs(samples) do
        local b = (s.page % 2 == 1) and bo or be
        local sb = s.box
        if sb[1] < b[1] - 0.01 or sb[3] > b[3] + 0.01 or sb[2] < b[2] - 0.01 or sb[4] > b[4] + 0.01 then out = out + 1 end
    end
    local width = math.min(bo[3] - bo[1], be[3] - be[1])
    return {
        odd = pts(bo), even = pts(be),
        gain = 1 / math.max(bo[3] - bo[1], be[3] - be[1]), -- aumento mínimo respecto a la página entera
        outside = out / #samples, texts = #text, measured = #samples,
        margins = { odd = bo, even = be }, width = width,
    }
end

--- Pasa un bitmap de KOReader a un arreglo de grises (lectura directa de memoria; getPixel sería lentísimo).
function Framing.grayOf(bb, bw, bh)
    local BB = require("ffi/blitbuffer")
    local g = ffi.new("uint8_t[?]", bw * bh)
    local t = bb:getType()
    local data = ffi.cast("uint8_t*", bb.data)
    local stride = tonumber(bb.stride)
    if t == BB.TYPE_BB8 then
        for y = 0, bh - 1 do
            ffi.copy(g + y * bw, data + y * stride, bw)
        end
    elseif t == BB.TYPE_BBRGB32 or t == BB.TYPE_BBRGB24 then
        local step = (t == BB.TYPE_BBRGB32) and 4 or 3
        for y = 0, bh - 1 do
            local row, o = data + y * stride, y * bw
            for x = 0, bw - 1 do
                local px = row + x * step
                g[o + x] = math.floor((px[0] + px[1] + px[2]) / 3)
            end
        end
    else
        for y = 0, bh - 1 do
            for x = 0, bw - 1 do g[y * bw + x] = bb:getPixel(x, y):getColor8().a end
        end
    end
    return g
end

--- Mide el documento abierto (PDF/DjVu) SIN bloquear la pantalla: una página por turno del bucle de KOReader.
-- (Medir de golpe congelaba la app hasta 45 s y Android mostraba «no responde» a los 5 s.)
-- `progress(i, n)` se llama entre páginas; `done(resultado)` o `done(nil, motivo)` al terminar.
-- Devuelve una función `cancel()`; también se detiene sola si el documento deja de ser el abierto.
function Framing.measure(doc, progress, done, isOpen)
    local UIManager = require("ui/uimanager")
    local n = doc:getPageCount()
    if n < 8 then done(nil, "pocas"); return function() end end
    local want = math.min(40, n)
    local samples, dims = {}, {}
    local pages, seen = {}, {}
    for i = 0, want - 1 do
        local p = math.floor(1 + i * (n - 1) / (want - 1) + 0.5)
        if not seen[p] then
            seen[p] = true
            pages[#pages + 1] = p
            local d = doc:getNativePageDimensions(p)
            if d then dims[#dims + 1] = { w = d.w, h = d.h } end
        end
    end
    -- un escaneo con tamaños distintos no se puede encuadrar: se rechaza ya, sin pintar 40 páginas grandes
    local _, _, varied = Framing.sizes(dims)
    if varied then done(nil, "tamanos"); return function() end end

    local cancelled, t0, i = false, os.time(), 0
    local function finish(res, why)
        if not cancelled then done(res, why) end
    end
    local step
    local function stepBody()
        if cancelled then return end
        if isOpen and not isOpen() then cancelled = true; return end
        i = i + 1
        -- salida temprana: si tras 10 páginas casi ninguna da caja (escaneo con papel gris, mucho ruido) no se sigue,
        -- y nunca se mide más de ~45 s
        if i > 10 and #samples < 3 then return finish(nil, "pocas") end
        if i > #pages or os.time() - t0 > Framing.MAX_SECONDS then return finish(Framing.combine(samples, dims)) end
        if progress then progress(i, #pages) end
        local p = pages[i]
        local dim = doc:getNativePageDimensions(p)
        -- gamma y saturación explícitas: renderPage no admite nil en ellas
        local ok, tile = pcall(doc.renderPage, doc, p, nil, 1.1, 0, doc.GAMMA_NO_GAMMA or 1.0, 1.0)
        if not ok then require("logger").warn("Biblioteca encuadre: no se pudo pintar la página", p, tile) end
        if ok and tile and tile.bb then
            local bb = tile.bb
            local bw, bh = bb:getWidth(), bb:getHeight()
            local g = Framing.grayOf(bb, bw, bh)
            local x0, y0, x1, y1, ink = Framing.boxOf(g, bw, bh)
            if x0 and dim then
                samples[#samples + 1] = { page = p, box = { x0, y0, x1, y1 }, ink = ink, w = dim.w, h = dim.h }
            end
        end
        UIManager:scheduleIn(0.05, step) -- deja pasar los toques entre página y página
    end
    step = function()
        local ok, err = pcall(stepBody)
        if not ok then
            require("logger").err("Biblioteca encuadre:", err)
            finish(nil, "error")
        end
    end
    UIManager:scheduleIn(0.05, step)
    return function() cancelled = true end
end

----------------------------------------------------------------- guardar / quitar
--- ¿Tiene este libro un encuadre puesto por Biblioteca?
function Framing.current(path)
    local DocSettings = require("docsettings")
    if not DocSettings:hasSidecarFile(path) then return false end
    return DocSettings:open(path):readSetting("biblioteca_framing") == true
end

--- Guarda la caja como recorte manual del libro (conserva el resto de ajustes del modo de lectura).
function Framing.apply(path, result)
    local DocSettings = require("docsettings")
    local ds = DocSettings:open(path)
    ds:saveSetting("bbox", { odd = result.odd, even = result.even })
    ds:saveSetting("kopt_trim_page", 0)
    ds:saveSetting("zoom_mode", "contentwidth")
    ds:saveSetting("biblioteca_framing", true)
    ds:flush()
end

--- Quita el encuadre y vuelve al recorte automático.
function Framing.remove(path)
    local DocSettings = require("docsettings")
    local ds = DocSettings:open(path)
    ds:delSetting("bbox")
    ds:saveSetting("kopt_trim_page", 1)
    ds:delSetting("biblioteca_framing")
    ds:flush()
end

return Framing
