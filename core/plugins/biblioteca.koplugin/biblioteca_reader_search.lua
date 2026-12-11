--[[--
Buscar dentro del libro y recorrer los resultados.
Añade sus funciones a biblioteca_reader.
--]]
local UIManager = require("ui/uimanager")
local Dialogs = require("biblioteca_dialogs")

return function(R)

----------------------------------------------------------------- Buscar en el libro
function R.searchDialog(ui)
    local dlg
    local last = ui.doc_settings and ui.doc_settings:readSetting("fulltext_search_last_search_text") or ""
    local function go()
        local text = dlg:getInputText()
        if not text or text == "" then return end
        UIManager:close(dlg)
        UIManager:nextTick(function() ui.search:searchCallback(nil, text) end)
    end
    dlg = Dialogs.Entry:new{
        title = "Buscar en el libro",
        description = "Encuentra todas las veces que aparece una palabra o frase.",
        input = last, input_hint = "Palabra o frase",
        buttons = { {
            { text = "Cancelar", callback = function() UIManager:close(dlg) end },
            { text = "Buscar", is_enter_default = true, callback = go },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

----------------------------------------------------------------- Resultados de búsqueda
-- KOReader busca (en un proceso aparte) y guarda los resultados en ui.search; aquí solo
-- cambia cómo se muestran. `enabled()` permite volver a la lista original.
local function context(it, n_before)
    local before = (it.prev_text or ""):gsub("%s+", " ")
    if #before > n_before then before = "…" .. before:sub(-n_before):gsub("^[\128-\191]+", "") end
    local word = (it.matched_word_prefix or "") .. (it.matched_text or "") .. (it.matched_word_suffix or "")
    local after = (it.next_text or ""):gsub("%s+", " ")
    return before .. word .. after
end

--- Lleva al resultado `i` y lo marca, como hace KOReader (gotoResultsItem), sin su barra.
local function showResult(self, item)
    if self.ui.rolling then
        self.ui.link:addCurrentLocationToStack()
        self.ui.rolling:onGotoXPointer(item.start, item.start) -- marca la línea
        self.ui.document:getTextFromXPointers(item.start, item["end"], true) -- subraya
    else
        if not self.skim_mode then
            self.skim_mode = true
            self.ui.paging:enterSkimMode() -- página entera
        end
        local page = item.start
        local boxes = {}
        for i, b in ipairs(item.boxes or {}) do boxes[i] = self.ui.document:nativeToPageRectTransform(page, b) end
        self.ui.link:onGotoLink({ page = page - 1 })
        self.view.highlight.temp[page] = boxes
    end
end

--- Barra de abajo para ir de un resultado a otro:  ↺ Volver · ‹ · 3 de 12 · › · ✕
local function resultBar(self, index)
    local results = self.result_menu.item_table
    local item = results[index]
    local pageno = self.ui.rolling and self.ui.document:getPageFromXPointer(item.start) or item.start
    local dlg
    local function go(i) UIManager:close(dlg); UIManager:nextTick(function() self:gotoResultsItem(i) end) end
    dlg = Dialogs.Custom:new{
        tap_close_callback = function() self:restorePageView() end,
        builder = function(k, SW)
            local PAPER, ACCENT = k.theme()
            local M = k.px(20)
            local CW = SW - 2 * M
            local h, g = k.px(48), k.px(8)
            local function btn(label, w, cb, hold, o)
                o = o or {}
                local t = k.txt(label, o.bold and "sansb" or "sans", o.size or 15,
                    { color = o.off and k.SOFT or (o.primary and k.WHITE or nil), max_width = w - k.px(8) })
                return k.tap(k.box(w, h, t, { border = o.primary and 0 or k.thin(1.5), align = "center",
                    bg = o.primary and ACCENT or PAPER }), not o.off and cb or function() end, not o.off and hold or nil)
            end
            local side, arrow = k.px(104), k.px(64)
            local mid = CW - 2 * side - 2 * arrow - 4 * g
            local row = k.row(
                btn("↺ Volver", side, function()
                    UIManager:close(dlg); self:restorePageView(); self:onGoToStartPage()
                end),
                k.gap(g),
                btn("‹", arrow, function() go(index - 1) end, function() go(1) end, { size = 24, off = index <= 1 }),
                k.gap(g),
                btn(index .. " de " .. #results .. "  ·  p. " .. pageno, mid, function()
                    UIManager:close(dlg)
                    self.findall_results_item_index = index
                    UIManager:nextTick(function() self:onShowFindAllResults() end)
                end, nil, { bold = true, primary = true }),
                k.gap(g),
                btn("›", arrow, function() go(index + 1) end, function() go(#results) end, { size = 24, off = index >= #results }),
                k.gap(g),
                btn("✕", side, function() dlg:dismiss() end))
            local items = {
                k.vs(12),
                k.txt("«" .. (self.last_search_text or "") .. "»  ·  " .. context(item, 40), "serif", 14,
                    { color = k.MUTED, max_width = CW }),
                k.vs(10), row, k.vs(14),
            }
            items.align = "left"
            return k.sheet(SW, M, items)
        end,
    }
    UIManager:show(dlg)
end

function R.hookSearch(ui, enabled)
    local s = ui.search
    if not s or s._biblioteca then return end
    s._biblioteca = true
    local orig = s.onShowFindAllResults
    s.onShowFindAllResults = function(self, not_cached)
        if not enabled() or not self.last_search_hash or not self.findall_results then
            return orig(self, not_cached)
        end
        local results = self.findall_results
        local cur = self.ui:getCurrentPage()
        local pages = {}
        for i, it in ipairs(results) do
            pages[i] = self.ui.rolling and self.ui.document:getPageFromXPointer(it.start) or it.start
        end
        -- Se abre en el resultado del que se viene, o en el primero desde la página actual.
        local want = self.findall_results_item_index
        if not want then
            for i, p in ipairs(pages) do if p >= cur then want = i; break end end
            want = want or #pages
        end
        local items = {}
        for i, it in ipairs(results) do
            local pageno = pages[i]
            items[i] = {
                text = context(it, 28), right = tostring(pageno),
                current = i == want,
                callback = function()
                    self.result_menu = { item_table = results } -- lo que gotoResultsItem espera
                    self:gotoResultsItem(i)
                end,
            }
        end
        R.list({ title = "«" .. (self.last_search_text or "") .. "» · " .. #items, items = items, compact = true,
            footer = #items == 1 and "1 resultado" or (#items .. " resultados") }, nil)
        self:showErrorNotification(#results)
    end
    -- Ir a un resultado: la misma navegación que KOReader, con nuestra barra.
    local orig_goto = s.gotoResultsItem
    s.gotoResultsItem = function(self, index)
        if not enabled() or not self.result_menu or not self.result_menu.item_table then
            return orig_goto(self, index)
        end
        local item = self.result_menu.item_table[index]
        if not item then return end
        local ok, err = pcall(showResult, self, item)
        if not ok then
            require("logger").warn("Biblioteca: resultado de búsqueda sin adaptar:", err)
            return orig_goto(self, index)
        end
        resultBar(self, index)
    end
end

end
