-- Pruebas (sin dispositivo) de las distribuciones de teclado: cada archivo tiene la forma que espera
-- VirtualKeyboard, el ruso tiene 32 teclas de letra (la ё es variante de la е) sin repetir con su par mayúscula/minúscula, y todas
-- están registradas en lang_to_keyboard_layout. Se corre con tests/correr.sh.
local raiz = os.getenv("BOOX_RAIZ") or "."
local real_dofile = dofile
function dofile(p) return real_dofile(raiz .. "/core/" .. p) end -- los teclados se cargan unos a otros con rutas de KOReader
local dir = raiz .. "/core/frontend/ui/data/keyboardlayouts/"
local fallos, total = 0, 0
local function check(c, m) total = total + 1; if not c then fallos = fallos + 1; print("FALLA: " .. m) end end

local function texto(entry) if type(entry) == "table" then return entry[1] end return entry end

local layouts = {}
for f in io.popen("ls " .. dir):lines() do
    local name = f:match("^(%a+)_keyboard%.lua$")
    if name then layouts[#layouts + 1] = name end
end
check(#layouts >= 6, "hay al menos 6 distribuciones (de en es fr pt ru)")

for _, name in ipairs(layouts) do
    local ok, kb = pcall(loadfile(dir .. name .. "_keyboard.lua"))
    check(ok and type(kb) == "table", name .. ": carga")
    if ok then
        check(kb.min_layer == 1 and kb.max_layer >= 4, name .. ": al menos 4 capas")
        check(#kb.keys >= 4, name .. ": al menos cuatro filas")
        for r, row in ipairs(kb.keys) do
            for i, key in ipairs(row) do
                if not key.label then
                    check(#key >= kb.max_layer, string.format("%s fila %d tecla %d: %d capas", name, r, i, kb.max_layer))
                end
            end
        end
        local globe = false
        for _, row in ipairs(kb.keys) do for _, key in ipairs(row) do if key.label == "🌐" then globe = true end end end
        check(globe, name .. ": tiene la tecla del mundo")
    end
end

-- Ruso: 33 letras, sin repetir, mayúscula y minúscula emparejadas
local ru = loadfile(dir .. "ru_keyboard.lua")()
local seen, count = {}, 0
for r = 2, 4 do
    for _, key in ipairs(ru.keys[r]) do
        if not key.label and type(key[1]) == "table" and type(key[2]) == "table" then
            local up, low = key[1][1], key[2][1]
            if up:match("[\208\209]") then -- cirílico (UTF-8)
                count = count + 1
                check(not seen[low], "ruso: letra repetida " .. low); seen[low] = true
                check(key[1].north == low and key[2].north == up, "ruso: el deslizamiento cambia la caja de " .. low)
            end
        end
    end
end
check(count == 32, "ruso: 32 teclas de letra, más la ё como variante de la е (hay " .. count .. ")")
check(seen["ё"] == nil, "ruso: la ё va como variante de la е, no como tecla")
local e
for _, key in ipairs(ru.keys[2]) do if type(key[2]) == "table" and key[2][1] == "е" then e = key end end
check(e and e[2].south == "ё", "ruso: «е» ofrece «ё» hacia abajo")
check(ru.keys[5][4].label == "пробел", "ruso: la barra espaciadora dice «пробел»")

-- Registro en VirtualKeyboard
local src = io.open(raiz .. "/core/frontend/ui/widget/virtualkeyboard.lua"):read("*a")
for _, name in ipairs(layouts) do
    check(src:find(name .. '_keyboard"', 1, true) ~= nil, name .. ": registrada en lang_to_keyboard_layout")
end

print(string.format("teclado: %d comprobaciones, %d fallos", total, fallos))
os.exit(fallos == 0 and 0 or 1)
