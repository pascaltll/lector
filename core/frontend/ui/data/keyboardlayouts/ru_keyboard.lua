-- Teclado ruso (ЙЦУКЕН). Lector: no venía en esta copia de KOReader.
-- Parte del teclado inglés para conservar la fila de números, las capas de símbolos, Shift, Retroceso,
-- la barra espaciadora y las teclas de flechas, y sustituye las letras de las filas 2 a 4.
-- Cada tecla es { MAYÚSCULA, minúscula, símbolo, símbolo con Shift }; `north` es lo que sale al deslizar hacia
-- arriba (la otra caja) y `south` una variante (aquí, «ё» en la «е»).
local ru_keyboard = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
local keys = ru_keyboard.keys

local function letter(up, low, symbol, symbol_shift, south)
    return {
        { up, north = low },
        { low, north = up, south = south },
        symbol, symbol_shift,
    }
end

-- Símbolos de las capas 3 y 4: se reutilizan los de la tecla inglesa que ocupaba el mismo sitio;
-- donde el ruso tiene más letras que el inglés (no hay tecla inglesa) se ponen signos sueltos.
local function row_from(old, offset, letters, extra_symbols, souths)
    local row, extra = {}, 0
    for i, pair in ipairs(letters) do
        local o = old[i + offset]
        local s3, s4
        if o and o[3] ~= nil then
            s3, s4 = o[3], o[4]
        else -- no había tecla inglesa con símbolos en este sitio (o era Retroceso)
            extra = extra + 1
            s3, s4 = unpack(extra_symbols[extra])
        end
        row[i] = letter(pair[1], pair[2], s3, s4, souths and souths[i])
    end
    return row
end

local second = keys[2]
local third = keys[3]
local fourth = keys[4]
local comma = third[10] -- coma/punto y coma con su ventana de signos (ya existe en el teclado inglés)
local shift, backspace = fourth[1], fourth[#fourth]

keys[2] = row_from(second, 0, {
    { "Й", "й" }, { "Ц", "ц" }, { "У", "у" }, { "К", "к" }, { "Е", "е" }, { "Н", "н" },
    { "Г", "г" }, { "Ш", "ш" }, { "Щ", "щ" }, { "З", "з" }, { "Х", "х" }, { "Ъ", "ъ" },
}, { { "<", "<" }, { ">", ">" } }, { [5] = "ё" })

keys[3] = row_from(third, 0, {
    { "Ф", "ф" }, { "Ы", "ы" }, { "В", "в" }, { "А", "а" }, { "П", "п" }, { "Р", "р" },
    { "О", "о" }, { "Л", "л" }, { "Д", "д" }, { "Ж", "ж" }, { "Э", "э" },
}, { { "#", "#" }, { "@", "@" } })
-- la 10.ª tecla inglesa era la coma: se quita de su sitio y se añade al final de la fila
keys[3][#keys[3] + 1] = comma

local letters4 = row_from(fourth, 1, {
    { "Я", "я" }, { "Ч", "ч" }, { "С", "с" }, { "М", "м" }, { "И", "и" }, { "Т", "т" },
    { "Ь", "ь" }, { "Б", "б" }, { "Ю", "ю" },
}, { { "'", "'" }, { '"', '"' } })
keys[4] = { shift }
for _, key in ipairs(letters4) do keys[4][#keys[4] + 1] = key end
keys[4][#keys[4] + 1] = backspace

-- KOReader reparte el ancho según las 10 teclas de la fila de números. Las filas rusas llevan 12 teclas, así
-- que cada una mide menos para que la fila entera ocupe lo mismo: 10 unidades en total.
keys[2].width = 10 / 12
keys[3].width = 10 / 12
shift.width, backspace.width = 1.0, 1.0 -- dos teclas de una unidad + nueve letras de 8/9 = 10
keys[4].width = 8 / 9

keys[5][4].label = "пробел"

return ru_keyboard
