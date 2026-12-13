-- Pruebas (sin dispositivo) del encuadre por libro: la caja del cuerpo de texto ignora números de página,
-- texto lateral, bandas grises a sangre y decoración clara; una caja por paridad; escaneos no se encuadran.
-- Se corre con tests/correr.sh.
package.path = (os.getenv("BOOX_RAIZ") or ".") .. "/core/plugins/biblioteca.koplugin/?.lua;" .. package.path
local ffi = require("ffi")
local Framing = require("biblioteca_framing")
local fallos, total = 0, 0
local function check(c, m) total = total + 1; if not c then fallos = fallos + 1; print("FALLA: " .. m) end end
local function cerca(a, b, tol) return a and math.abs(a - b) <= tol end

local W, H = 400, 560
local function pagina()
    local g = ffi.new("uint8_t[?]", W * H); ffi.fill(g, W * H, 255); return g
end
local function rect(g, x0, y0, x1, y1, v) for y = y0, y1 do for x = x0, x1 do g[y * W + x] = v end end end
-- «texto»: líneas de 3 px de alto cada 8 px, con huecos de palabras
local function texto(g, x0, y0, x1, y1)
    for y = y0, y1, 8 do
        local x = x0
        while x < x1 do
            local w = math.min(14 + (x % 5), x1 - x); rect(g, x, y, x + w, y + 2, 20); x = x + w + 4
        end
    end
end

-- 1. página normal: cuerpo 60..340 x 80..480, con número de página, texto lateral, banda gris y número fantasma
local g = pagina()
rect(g, 0, 0, 24, H - 1, 140)                   -- banda gris a sangre a la izquierda
rect(g, 200, 20, 380, 60, 228)                  -- número fantasma (gris muy claro: no es tinta)
texto(g, 60, 80, 340, 480)
rect(g, 190, 520, 210, 526, 10)                 -- número de página (abajo, estrecho)
rect(g, 36, 200, 38, 330, 30)                   -- texto lateral girado (tira estrecha)
local x0, y0, x1, y1 = Framing.boxOf(g, W, H)
check(x0 and cerca(x0, 60 / W, 0.02) and cerca(x1, 340 / W, 0.03), "caja horizontal del cuerpo (" .. tostring(x0) .. "," .. tostring(x1) .. ")")
check(y0 and cerca(y0, 80 / H, 0.02) and cerca(y1, 483 / H, 0.03), "caja vertical sin número de página (" .. tostring(y0) .. "," .. tostring(y1) .. ")")

-- 1b. pestaña oscura pegada al borde (semicírculo de un lomo) a media altura: no es cuerpo
g = pagina(); texto(g, 60, 80, 340, 480); rect(g, 0, 250, 9, 310, 60); rect(g, W - 10, 250, W - 1, 310, 60)
x0, y0, x1, y1 = Framing.boxOf(g, W, H)
check(x0 and cerca(x0, 60 / W, 0.02) and cerca(x1, 340 / W, 0.03), "la pestaña del borde no ensancha la caja (" .. tostring(x0) .. "," .. tostring(x1) .. ")")

-- 2. página en blanco: no hay caja
check(Framing.boxOf(pagina(), W, H) == nil, "una página en blanco no da caja")

-- 3. dos columnas con calle: la caja abarca las dos
g = pagina(); texto(g, 40, 70, 190, 500); texto(g, 215, 70, 360, 500)
x0, y0, x1, y1 = Framing.boxOf(g, W, H)
check(x0 and cerca(x0, 40 / W, 0.02) and cerca(x1, 360 / W, 0.03), "dos columnas: la caja abarca ambas")

-- 4. combinar: 20 páginas del mismo tamaño, cuerpo casi igual → una caja por paridad
local muestras = {}
for p = 1, 40, 2 do
    local izq = (p % 4 == 1) and 0.18 or 0.16
    muestras[#muestras + 1] = { page = p, box = { izq, 0.10, 0.90, 0.92 }, w = 580, h = 790 }
    muestras[#muestras + 1] = { page = p + 1, box = { 0.10, 0.10, 0.84, 0.92 }, w = 580, h = 790 }
end
muestras[#muestras + 1] = { page = 41, box = { 0.0, 0.3, 1.0, 0.6 }, w = 580, h = 790 } -- lámina: no es página de texto
for i, s in ipairs(muestras) do s.ink = 0.04 end
muestras[#muestras + 1] = { page = 43, box = { 0.0, 0.12, 0.55, 0.9 }, ink = 0.13, w = 580, h = 790 } -- foto a sangre: mucha tinta
local r = Framing.combine(muestras)
check(r ~= nil, "se combina un libro uniforme")
if r then
    check(r.odd.x0 < r.even.x0 + 580 * 0.2 and r.odd.x0 > 0, "caja de impares en puntos")
    check(cerca(r.even.x0, 0.08 * 580, 8) and cerca(r.even.x1, 0.86 * 580, 8), "caja de pares ≈ 8 %–86 % (con holgura del 2 %)")
    check(r.gain > 1.1 and r.gain < 1.5, "aumento razonable (" .. tostring(r.gain) .. ")")
    check(r.texts >= 20, "páginas de texto contadas")
    check(cerca(r.odd.x0, 0.14 * 580, 12), "la foto a sangre no arrastra la caja de impares (x0 = " .. tostring(r.odd.x0) .. ")")
end

-- 5. escaneo con tamaños distintos: no se encuadra
local var = {}
for p = 1, 30 do var[#var + 1] = { page = p, box = { 0.1, 0.1, 0.9, 0.9 }, w = 400 + (p % 5) * 40, h = 640 } end
local rv, motivo = Framing.combine(var)
check(rv == nil and motivo == "tamanos", "tamaños de página distintos → no se encuadra")

-- 5b. escaneo donde casi ninguna página da caja: el motivo debe ser el tamaño, no «pocas»
local dimsVar, pocas = {}, {}
for p = 1, 30 do dimsVar[#dimsVar + 1] = { w = 400 + (p % 5) * 40, h = 640 } end
for p = 1, 3 do pocas[#pocas + 1] = { page = p, box = { 0.1, 0.1, 0.9, 0.9 }, w = 400, h = 640 } end
local rv2, motivo2 = Framing.combine(pocas, dimsVar)
check(rv2 == nil and motivo2 == "tamanos", "con tamaños distintos el motivo es el tamaño aunque casi no haya cajas")

-- 6. pocas páginas de texto
local poc = {}
for p = 1, 10 do poc[#poc + 1] = { page = p, box = { 0.1, 0.4, 0.9, 0.5 }, w = 580, h = 790 } end
local rp, mp = Framing.combine(poc)
check(rp == nil and mp == "pocas", "sin páginas de texto no se encuadra")

-- 7. el módulo guarda el recorte manual de KOReader
local f = assert(io.open((os.getenv("BOOX_RAIZ") or ".") .. "/core/plugins/biblioteca.koplugin/biblioteca_framing.lua")); local src = f:read("*a"); f:close()
check(src:find('"kopt_trim_page", 0', 1, true) and src:find("bbox", 1, true), "apply guarda bbox y recorte manual")
check(src:find('delSetting("bbox")', 1, true), "remove borra el encuadre")

print(string.format("encuadre: %d comprobaciones, %d fallos", total, fallos))
os.exit(fallos == 0 and 0 or 1)
