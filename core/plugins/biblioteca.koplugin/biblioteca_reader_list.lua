--[[--
La lista a pantalla completa (contenidos, notas, resultados).
Añade sus funciones a biblioteca_reader.
--]]
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

return function(R)

----------------------------------------------------------------- lista a pantalla completa
-- items = { { text, sub, right, depth, current, disabled, callback, hold } }. Se pagina;
-- al abrirse muestra la página del elemento marcado como `current`.
-- Con `keep_open` la lista no se cierra al tocar (menús con niveles): `items` y `title`
-- pueden ser funciones, y `on_back` decide qué hace «‹ Volver».
-- Interruptor (casilla) o círculo (opción única) en vez de los símbolos «☐ ☑ ● ○».
local function control(k, c)
    local PAPER, ACCENT = k.theme()
    if c.radio then
        local d = k.px(28)
        local dot = c.on and k.box(math.floor(d / 2), math.floor(d / 2), nil, { bg = ACCENT, radius = math.floor(d / 4) }) or nil
        return k.box(d, d, dot, { border = k.thin(2), border_color = c.on and ACCENT or k.BLACK, radius = math.floor(d / 2),
            align = "center", valign = "center" })
    end
    local W, H, m = k.px(54), k.px(30), k.px(4)
    local d = H - 2 * m
    local knob = k.box(d, d, nil, { bg = c.on and k.WHITE or k.BLACK, radius = math.floor(d / 2) })
    local inner = c.on and k.row(k.gap(W - d - m), knob) or k.row(k.gap(m), knob)
    return k.box(W, H, inner, { bg = c.on and ACCENT or PAPER, border = c.on and 0 or k.thin(2), radius = math.floor(H / 2), valign = "center" })
end

function R.list(o, page)
    local dlg
    local per -- filas por página (se calcula al dibujar)
    local function reopen(p) page = p; dlg:rebuild() end -- un solo refresco, sin cerrar
    local function value(v) if type(v) == "function" then return v() end return v end
    local function choose(fn)
        if o.keep_open then return fn() end
        UIManager:close(dlg)
        UIManager:nextTick(fn)
    end
    local function builder(k, SW, SH)
        local rows = value(o.items)
        local PAPER, ACCENT = k.theme()
        local M = k.px(28)
        local CW = SW - 2 * M
        local rowH = k.px(o.compact and 50 or 64)
        local headH, footH = k.px(64), k.px(70)
        per = math.max(3, math.floor((SH - headH - footH - k.px(10)) / rowH))
        local pages = math.max(1, math.ceil(#rows / per))
        if not page then
            page = 1
            for i, it in ipairs(rows) do if it.current then page = math.ceil(i / per) end end
        end
        page = math.max(1, math.min(pages, page))

        -- cabecera: ‹ Volver · título
        local back = k.txt("‹  Volver", "sansb", 15, { color = k.WHITE })
        local title = k.txt(value(o.title), "sansb", 13, { color = k.WHITE, max_width = CW - back:getSize().w - k.px(30) })
        local head = k.box(SW, headH, k.row(k.gap(M),
            k.tap(k.box(back:getSize().w + k.px(10), headH, back), function()
                if o.keep_open then return o.on_back() end
                UIManager:close(dlg)
                if o.on_back then o.on_back() end
            end),
            k.gap(CW - back:getSize().w - k.px(10) - title:getSize().w), title), { bg = ACCENT })

        local items = {}
        if #rows == 0 then
            items[#items + 1] = k.vs(40)
            items[#items + 1] = k.para(o.empty or "No hay nada aquí.", "serif", 17, CW, nil, { color = k.MUTED, bg = PAPER })
        end
        for i = (page - 1) * per + 1, math.min(#rows, page * per) do
            local it = rows[i]
            local indent = k.px(18) * math.min(4, it.depth or 0)
            local right = it.right and k.txt(it.right, it.right == "›" and "sansb" or "sans", it.right == "›" and 18 or 13, { color = k.MUTED }) or nil
            if it.control then
                local c = control(k, it.control)
                right = right and k.row(c, k.hs(14), right) or c
            end
            local rw = right and right:getSize().w + k.px(12) or 0
            local tw = CW - indent - rw
            local main = k.txt(it.text, it.current and "sansb" or "serif", it.depth and it.depth > 0 and 16 or 17,
                { color = it.disabled and k.SOFT or it.current and ACCENT or nil, max_width = tw })
            local body = main
            if it.sub then
                body = k.col(main, k.vs(2), k.txt(it.sub, "sans", 12, { color = k.MUTED, max_width = tw }))
            end
            local line = k.row(k.gap(indent), body, k.gap(tw - body:getSize().w + k.px(12)), right)
            items[#items + 1] = k.tap(k.box(CW, rowH, line, { bg = PAPER }), function()
                if it.callback and not it.disabled then choose(it.callback)
                elseif not o.keep_open then UIManager:close(dlg) end
            end, it.hold and function() choose(it.hold) end or nil)
            items[#items + 1] = k.rule(CW, k.thin(1))
        end
        items.align = "left"
        local list = k.box(SW, SH - headH - footH, k.row(k.gap(M), k.VG(items)), { bg = PAPER, valign = "top" })

        -- pie: paginador
        local foot
        if pages > 1 then
            local prev = k.button("‹", function() reopen(page - 1) end, { w = k.px(70), h = k.px(44) })
            local nxt = k.button("›", function() reopen(page + 1) end, { w = k.px(70), h = k.px(44) })
            local mid = k.txt("Página " .. page .. " de " .. pages, "sans", 14, { color = k.MUTED })
            local free = CW - 2 * k.px(70) - mid:getSize().w
            foot = k.row(prev, k.gap(free / 2), mid, k.gap(free - math.floor(free / 2)), nxt)
        else
            foot = k.txt(o.footer or "", "sans", 13, { color = k.MUTED, max_width = CW })
        end
        local footer = k.box(SW, footH, k.col(k.rule(SW, k.thin(2)), k.box(SW, footH - k.thin(2), k.row(k.gap(M), foot), { bg = PAPER })),
            { bg = PAPER, valign = "top" })
        return k.box(SW, SH, k.col(head, list, footer), { bg = PAPER, valign = "top" })
    end
    -- un menú no es modal: las ventanas que abren sus opciones van encima
    dlg = Dialogs.Custom:new{ position = "bottom", modal = not o.keep_open, builder = builder }
    dlg.goto_page = reopen
    dlg.current_page = function() return page or 1 end
    -- pasar página con los botones físicos o deslizando
    dlg.onNextPage = function() if page then reopen(page + 1) end; return true end
    dlg.onPrevPage = function() if page then reopen(page - 1) end; return true end
    local Device = require("device")
    if Device:hasKeys() then
        dlg.key_events = dlg.key_events or {}
        dlg.key_events.NextPage = { { Device.input.group.PgFwd } }
        dlg.key_events.PrevPage = { { Device.input.group.PgBack } }
    end
    local GestureRange = require("ui/gesturerange")
    dlg.ges_events.SwipeList = { GestureRange:new{ ges = "swipe", range = dlg.dimen } }
    dlg.onSwipeList = function(_, _, ges)
        if ges.direction == "west" then dlg.onNextPage()
        elseif ges.direction == "east" then dlg.onPrevPage() end
        return true
    end
    dlg.onPageButton = function(_, d) reopen((page or 1) + d) end -- botones laterales
    UIManager:show(dlg, "flashui")
    return dlg
end

end
