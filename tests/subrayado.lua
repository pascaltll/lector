-- Pruebas (sin dispositivo) del menú de subrayado: el estilo ondulado existe en el núcleo (se dibuja y se ofrece),
-- y el menú usa los cuatro estilos y colores sin nombre. Se corre con tests/correr.sh.
local raiz = os.getenv("BOOX_RAIZ") or "."
local function leer(p) local f = assert(io.open(raiz .. "/" .. p)); local s = f:read("*a"); f:close(); return s end
local fallos, total = 0, 0
local function check(c, m) total = total + 1; if not c then fallos = fallos + 1; print("FALLA: " .. m) end end

local vista = leer("core/frontend/apps/reader/modules/readerview.lua")
local resalte = leer("core/frontend/apps/reader/modules/readerhighlight.lua")
local menu = leer("core/plugins/biblioteca.koplugin/biblioteca_selection.lua")
check(vista:find('drawer == "wavy"', 1, true), "readerview dibuja el estilo wavy")
check(resalte:find('"wavy"', 1, true), "readerhighlight ofrece el estilo wavy")
for _, st in ipairs({ "lighten", "underscore", "wavy", "strikeout" }) do
    check(menu:find('"' .. st .. '"', 1, true), "el menú ofrece el estilo " .. st)
end
for _, nombre in ipairs({ "Importante", "Duda", "Idea", "Vocabulario" }) do
    -- los nombres siguen en COLORS (la laptop etiqueta con ellos) pero ya no se dibujan en la pantalla
    check(not menu:find('k.txt%(c%[2%]'), "el menú no escribe el nombre del color " .. nombre)
end
local pie = leer("core/plugins/biblioteca.koplugin/biblioteca_footer.lua")
local nucleo = leer("core/frontend/apps/reader/modules/readerfooter.lua")
check(nucleo:find("skin.refresh_area", 1, true), "el núcleo pide a la skin la zona a refrescar")
check(pie:find("refresh_area", 1, true), "la barra del pie la ofrece")
check(not pie:find("k.bar(CW, barH, pct, ACCENT)", 1, true), "la barra del pie ya no usa pista gris")
local atras = leer("core/frontend/apps/reader/modules/readerback.lua")
local principal = leer("core/plugins/biblioteca.koplugin/main.lua")
check(atras:find("self.skin.leave", 1, true), "«Atrás» del núcleo consulta a la skin")
check(principal:find("back.skin", 1, true), "el plugin atiende «Atrás»")
check(principal:find('makeFalse("multiswipes_enabled")', 1, true), "los multideslizamientos quedan apagados por defecto")
-- cuadro de nota de un subrayado (biblioteca_dialogs_note.lua)
local nota = leer("core/plugins/biblioteca.koplugin/biblioteca_dialogs_note.lua")
local reglas = leer("core/plugins/biblioteca.koplugin/biblioteca_dialogs_restyle.lua")
local marcadores = leer("core/frontend/apps/reader/modules/readerbookmark.lua")
check(reglas:find('"ui/widget/inputdialog", Dialogs.Note', 1, true), "el InputDialog de varias líneas se sustituye por Dialogs.Note")
check(reglas:find("o.use_available_height", 1, true), "solo se sustituye el que pide todo el alto libre")
check(nota:find("function Note:addTextToInput", 1, true), "la nota atiende «Pegar» (addTextToInput)")
check(nota:find("function Note:getInputText", 1, true), "la nota devuelve lo escrito (getInputText)")
check(nota:find("function Note:onClose", 1, true), "Atrás cancela la nota")
check(marcadores:find("quote = annotation.text", 1, true), "KOReader pasa el texto subrayado al cuadro de nota")
check(not nota:find("DEPURACI", 1, true), "sin código de depuración en el cuadro de nota")
local resalte2 = leer("core/frontend/apps/reader/modules/readerhighlight.lua")
check(reglas:find('"ui/widget/textviewer", Dialogs.NoteView', 1, true), "la ventana «Nota» se sustituye por Dialogs.NoteView")
check(reglas:find("o.note_view", 1, true), "solo se sustituye el TextViewer que marca note_view")
check(resalte2:find("note_view = true, quote = anno.text", 1, true), "el núcleo marca la ventana «Nota» y pasa la cita")
check(nota:find("Dialogs.NoteView = NoteView", 1, true), "existe NoteView")
check(menu:find('"04_add_note", "Subrayar y anotar"', 1, true), "el botón de nota dice que también subraya")
check(principal:find('"highlight_note_marker", "sidemark"', 1, true), "los subrayados con nota llevan un lápiz al margen por defecto")
local vista = io.open((os.getenv("BOOX_RAIZ") or ".") .. "/core/frontend/apps/reader/modules/readerview.lua"):read("*a")
check(vista:find("local function lineColor", 1, true) and vista:find("lineThickness()", 1, true), "las líneas de subrayado/ondulado/tachado son gruesas y oscuras")
print(string.format("subrayado: %d comprobaciones, %d fallos", total, fallos))
os.exit(fallos == 0 and 0 or 1)
