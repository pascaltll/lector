-- Fusión de tres vías del catálogo (pura). uso: luajit fusion.lua
package.path = (arg[0]:match("^(.*)/[^/]*$") or ".") .. "/../../core/plugins/biblioteca.koplugin/?.lua;" .. package.path
local M = require("biblioteca_catalog")
local fails, total = 0, 0
local function check(cond, label) total = total + 1; if not cond then fails = fails + 1; print("  FALLA: " .. label) else print("  ok: " .. label) end end

local base = { version = 1, books = { a = { title = "A", progress = 0.2, read_at = 10, read_by = "x" }, b = { title = "B" } },
    positions = {}, removed = {} }
local function merge(ours_edit, theirs_edit)
    local ours, theirs = M.copy(base), M.copy(base)
    ours_edit(ours); theirs_edit(theirs)
    return M.merge(base, ours, theirs), ours, theirs
end

print("1. cambios en libros distintos se suman")
local r = merge(function(o) o.books.a.progress, o.books.a.read_at = 0.5, 20 end, function(t) t.books.b.progress, t.books.b.read_at = 0.9, 30 end)
check(r.books.a.progress == 0.5 and r.books.b.progress == 0.9, "los dos cambios están")

print("2. dos cambios de progreso del mismo libro: gana la hora más reciente (y como grupo)")
r = merge(function(o) o.books.a.progress, o.books.a.read_at, o.books.a.read_by = 0.5, 20, "A" end,
          function(t) t.books.a.progress, t.books.a.read_at, t.books.a.read_by = 0.8, 25, "B" end)
check(r.books.a.progress == 0.8 and r.books.a.read_by == "B" and r.books.a.read_at == 25, "gana B (25 > 20), sin mezclar campos")
r = merge(function(o) o.books.a.progress, o.books.a.read_at, o.books.a.read_by = 0.5, 30, "A" end,
          function(t) t.books.a.progress, t.books.a.read_at, t.books.a.read_by = 0.8, 25, "B" end)
check(r.books.a.progress == 0.5 and r.books.a.read_by == "A", "gana A si leyó después")

print("3. título cambiado por uno y progreso por otro: se conservan los dos")
r = merge(function(o) o.books.a.title = "Nuevo título" end, function(t) t.books.a.progress, t.books.a.read_at = 0.9, 40 end)
check(r.books.a.title == "Nuevo título" and r.books.a.progress == 0.9, "título y progreso")

print("4. lápida de otro y restauración nuestra de otra clave")
r = merge(function(o) o.removed["libros/x"] = nil end, function(t) t.removed["libros/y"] = { at = 5, by = "B" } end)
check(r.removed["libros/y"] and r.removed["libros/y"].at == 5, "la lápida de B sobrevive")

print("5. restaurar (borrar la lápida) frente a una lápida que otro dejó intacta")
base.removed["libros/z"] = { at = 1, by = "A" }
r = merge(function(o) o.removed["libros/z"] = nil end, function(t) t.books.b.title = "B2" end)
check(r.removed["libros/z"] == nil and r.books.b.title == "B2", "la restauración se aplica y lo de B también")
base.removed["libros/z"] = nil

print("6. un libro nuevo nuestro y otro nuevo de otro")
r = merge(function(o) o.books.nuevo1 = { title = "N1" } end, function(t) t.books.nuevo2 = { title = "N2" } end)
check(r.books.nuevo1 and r.books.nuevo2, "los dos libros nuevos")

print("7. posiciones de PDF: gana la hora más reciente cuando las dos cambian")
r = merge(function(o) o.positions["libros/p.pdf"] = { page = 5, time = 100 } end, function(t) t.positions["libros/p.pdf"] = { page = 9, time = 200 } end)
check(r.positions["libros/p.pdf"].page == 9, "gana la de time 200")

print("8. campos sueltos: updated lo pone quien guarda; version no se pierde")
r = merge(function(o) o.updated, o.updated_by = 99, "A" end, function(t) t.updated, t.updated_by = 50, "B" end)
check(r.updated == 99 and r.updated_by == "A" and r.version == 1, "updated de quien guarda")

print("9. no modifica los originales")
local ours, theirs = M.copy(base), M.copy(base)
ours.books.a.progress = 0.7; theirs.books.b.title = "T"
local snap = M.copy(theirs); M.merge(base, ours, theirs)
check(theirs.books.b.title == "T" and theirs.books.a.progress == snap.books.a.progress, "theirs intacto")

print("10. secciones que no existían")
r = M.merge({ version = 1 }, { version = 1, annotations = { ["k"] = { { id = 1 } } } }, { version = 1, epub_marks = { z = {} } })
check(r.annotations.k and r.epub_marks.z, "se crean y se conservan")

print(string.format("\n%d comprobaciones, %d fallos", total, fails))
os.exit(fails == 0 and 0 or 1)
