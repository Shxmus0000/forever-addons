local _, FP = ...

local function store()
    if not FP.db then return end
    if type(FP.db.auctionSearch) ~= "table" then FP.db.auctionSearch = {} end
    local db = FP.db.auctionSearch
    if type(db.presets) ~= "table" then db.presets = {} end
    if type(db.remember) ~= "boolean" then db.remember = true end
    return db
end

local function context()
    local s = FP.AuctionSearchState()
    return s, s and s.searchBar, AuctionHouseFrame and AuctionHouseFrame.CategoriesList
end

local function level(value)
    return FP.Finite(value) and math.max(0, math.min(999, math.floor(value))) or 0
end

-- Store names as well as indices: a client update must not select a different
-- category merely because its position changed. Invalid paths fall back to All.
local function categoryPath(categories)
    if not categories or not categories.GetSelectedCategory then return {} end
    local indices = {categories:GetSelectedCategory()}
    local entries, path = AuctionCategories or {}, {}
    for _, index in ipairs(indices) do
        local entry = entries[index]
        if not entry or not entry.name then return {} end
        path[#path + 1] = {index = index, name = entry.name}
        entries = entry.subCategories or {}
    end
    return path
end

local function categoryIndices(path)
    local entries, indices = AuctionCategories or {}, {}
    for _, saved in ipairs(type(path) == "table" and path or {}) do
        if #indices >= 3 or type(saved) ~= "table" or type(saved.name) ~= "string" then return {} end
        local index = saved.index
        if not entries[index] or entries[index].name ~= saved.name then
            index = nil
            for i, entry in ipairs(entries) do if entry.name == saved.name then index = i; break end end
        end
        if not index then return {} end
        indices[#indices + 1] = index
        entries = entries[index].subCategories or {}
    end
    return indices
end

local function allowedFilters()
    local allowed = {}
    for id in pairs(AUCTION_HOUSE_DEFAULT_FILTERS or {}) do if type(id) == "number" then allowed[id] = true end end
    for _, group in ipairs(FP.Call(C_AuctionHouse.GetFilterGroups) or {}) do
        for _, id in ipairs(group.filters or {}) do if type(id) == "number" then allowed[id] = true end end
    end
    return allowed
end

function FP.CaptureAuctionSearch()
    local s, bar, categories = context()
    if not s or not bar or not bar.SearchBox or not g_auctionHouseFilters then return end
    local native, filters = g_auctionHouseFilters, {}
    for id, value in pairs(native.filters or {}) do
        if type(id) == "number" and type(value) == "boolean" then filters[id] = value end
    end
    return {query = bar.SearchBox:GetText() or "", category = categoryPath(categories),
        minLevel = level(native.minLevel), maxLevel = level(native.maxLevel), filters = filters,
        disenchant = FP.db.settings.auctionDisenchantProfit == true,
        sort = FP.db.settings.auctionDisenchantSort,
        minPrice = FP.db.settings.auctionSearchMinPrice, maxPrice = FP.db.settings.auctionSearchMaxPrice}
end

function FP.RememberAuctionSearch()
    local s = FP.AuctionSearchState()
    if not s or s.restoring then return end
    s.restorePending = nil
    local saved, db = FP.CaptureAuctionSearch(), store()
    if not saved or not db then return end
    s.sessionQuery = saved.query
    if db.remember then db.last = saved end
end

function FP.ApplyAuctionSearch(saved)
    local s, bar, categories = context()
    if not s or not bar or not bar.SearchBox or type(saved) ~= "table" then return false end
    s.restoring, s.restorePending = true, nil
    local filters = FP.Copy(AUCTION_HOUSE_DEFAULT_FILTERS or {})
    for id in pairs(allowedFilters()) do
        if type(saved.filters) == "table" and type(saved.filters[id]) == "boolean" then filters[id] = saved.filters[id] end
    end
    g_auctionHouseFilters = {filters = filters, minLevel = level(saved.minLevel), maxLevel = level(saved.maxLevel)}
    if categories and categories.SetSelectedCategory then categories:SetSelectedCategory(unpack(categoryIndices(saved.category))) end
    s.sessionQuery = type(saved.query) == "string" and saved.query or ""
    bar.SearchBox:SetText(s.sessionQuery)
    -- Loading a preset only sets controls. It never sends an auction query.
    s.browse:Reset(); s.awaitingPreset = true
    if not FP.SetAuctionSearchPrices(saved.minPrice, saved.maxPrice) then FP.SetAuctionSearchPrices(nil, nil) end
    FP.SetAuctionDisenchantSort(saved.sort)
    FP.SetAuctionDisenchantProfit(saved.disenchant == true)
    bar:UpdateClearFiltersButton()
    s.restoring = nil
    FP.RememberAuctionSearch()
    return true
end

function FP.RestoreAuctionSearchSession()
    local s = FP.AuctionSearchState()
    if not s or not s.restorePending or s.restoring then return end
    s.restorePending = nil
    local db = store()
    if db.remember and type(db.last) == "table" then FP.ApplyAuctionSearch(db.last) end
end

function FP.AuctionSearchPresetNames()
    local names = {}
    for name, saved in pairs(store().presets) do
        if type(name) == "string" and type(saved) == "table" then names[#names + 1] = name end
    end
    table.sort(names, function(a, b) return a:lower() == b:lower() and a < b or a:lower() < b:lower() end)
    return names
end

function FP.SaveAuctionSearchPreset(name)
    name = type(name) == "string" and name:gsub("[%c|]", ""):match("^%s*(.-)%s*$") or ""
    if name == "" or #name > 40 then return false, "Enter a name of 1-40 characters." end
    local ok, reason = FP.CommitAuctionSearchPrices(); if not ok then return false, reason end
    local db, saved = store(), FP.CaptureAuctionSearch()
    if not saved then return false, "Open the auction search first." end
    if not db.presets[name] and #FP.AuctionSearchPresetNames() >= 20 then return false, "20 saved filters. Delete one before adding another." end
    db.presets[name] = saved
    return true, "Saved: " .. name, name
end

function FP.LoadAuctionSearchPreset(name)
    return FP.ApplyAuctionSearch(store().presets[name])
end

function FP.DeleteAuctionSearchPreset(name)
    if not name or not store().presets[name] then return false end
    store().presets[name] = nil
    return true
end

function FP.AuctionSearchPresetSummary(saved)
    if not saved then return "Save the current search, category, level range and filters." end
    local parts = {saved.query ~= "" and ("Search: " .. saved.query) or "All item names"}
    local names = {}; for _, entry in ipairs(saved.category or {}) do names[#names + 1] = entry.name end
    parts[#parts + 1] = #names > 0 and table.concat(names, " > ") or "All categories"
    if saved.minLevel > 0 or saved.maxLevel > 0 then parts[#parts + 1] = "Level " .. saved.minLevel .. "-" .. (saved.maxLevel > 0 and saved.maxLevel or "any") end
    local enabled = 0; for _, value in pairs(saved.filters or {}) do if value then enabled = enabled + 1 end end
    if enabled > 0 then parts[#parts + 1] = enabled .. " native filters" end
    if saved.minPrice or saved.maxPrice then parts[#parts + 1] = "Price " .. FP.Money(saved.minPrice or 0) .. " to " .. (saved.maxPrice and FP.Money(saved.maxPrice) or "any") end
    if saved.disenchant then parts[#parts + 1] = "Profitable DE only" end
    if saved.sort then parts[#parts + 1] = saved.sort == "desc" and "Highest DE profit" or "Lowest DE profit" end
    return table.concat(parts, " / ")
end

function FP.ShowAuctionSearchPresets()
    local s = FP.AuctionSearchState(); if not s then return end
    FP.RestoreAuctionSearchSession()
    local f = s.presetsFrame
    if not f then
        f = CreateFrame("Frame", nil, AuctionHouseFrame, "BackdropTemplate"); s.presetsFrame = f
        f:SetSize(470, 450); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true); f:EnableMouse(true); FP.WindowBackground(f)
        FP.Label(f, "Saved search filters", 20, -20, 400, "GameFontNormalLarge", FP.Palette.heading)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", -3, -3)
        close:SetScript("OnClick", function() f:Hide() end)
        FP.Label(f, "Name", 20, -59, 48)
        f.name = FP.Entry(f, 74, -52, 215, ""); f.name:SetMaxLetters(40)
        f.save = FP.Button(f, "Save / update", 302, -52, 148, function()
            local ok, message, name = FP.SaveAuctionSearchPreset(f.name:GetText())
            if ok then
                f.selected = name
                for i, savedName in ipairs(FP.AuctionSearchPresetNames()) do if savedName == name then f.page = math.ceil(i / 5); break end end
            end
            f.message = message; f.name:ClearFocus(); f.refresh()
        end)
        f.rows, f.page = {}, 1
        for index = 1, 5 do
            local row = FP.TabButton(f, "", 20, -92 - (index - 1) * 30, 430, function()
                f.selected = f.rows[index].presetName; f.name:SetText(f.selected); f.message = nil; f.refresh()
            end)
            row.caption:SetJustifyH("LEFT"); f.rows[index] = row
        end
        f.previous = FP.Button(f, "Previous", 20, -250, 94, function() f.page = f.page - 1; f.refresh() end)
        f.pageLabel = FP.Label(f, "", 130, -256, 200)
        f.next = FP.Button(f, "Next", 356, -250, 94, function() f.page = f.page + 1; f.refresh() end)
        f.summary = FP.Label(f, "", 20, -286, 430, nil, FP.Palette.muted); f.summary:SetHeight(44)
        f.load = FP.Button(f, "Load filters", 20, -338, 135, function()
            if FP.LoadAuctionSearchPreset(f.selected) then f.message = "Loaded. Press Search to update the results." end
            f.refresh()
        end)
        f.delete = FP.Button(f, "Delete", 169, -338, 90, function()
            FP.DeleteAuctionSearchPreset(f.selected); f.selected = nil; f.message = "Deleted saved filter."; f.refresh()
        end)
        f.remember = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        f.remember:SetPoint("TOPLEFT", 20, -374); f.remember:SetSize(24, 24)
        FP.Label(f, "Remember last-used search", 48, -380, 392)
        f.remember:SetScript("OnClick", function(self)
            local db = store(); db.remember = self:GetChecked() == true
            if db.remember then FP.RememberAuctionSearch() else db.last = nil end
        end)
        f.status = FP.Label(f, "", 20, -411, 430, nil, FP.Palette.price)
        function f.refresh()
            local names = FP.AuctionSearchPresetNames()
            local pages = math.max(1, math.ceil(#names / 5)); f.page = math.max(1, math.min(pages, f.page))
            for i, row in ipairs(f.rows) do
                local name = names[(f.page - 1) * 5 + i]; row.presetName = name; row:SetShown(name ~= nil)
                if name then row:SetText(name); row:SetSelected(name == f.selected) end
            end
            f.pageLabel:SetText(#names .. " saved / page " .. f.page .. " of " .. pages)
            f.previous:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages)
            local selected = f.selected and store().presets[f.selected]
            f.load:SetEnabled(selected ~= nil); f.delete:SetEnabled(selected ~= nil)
            f.summary:SetText(FP.AuctionSearchPresetSummary(selected))
            f.remember:SetChecked(store().remember)
            f.status:SetText(f.message or "Saved for this character. Loading does not start a scan.")
        end
    end
    f:Show(); f.refresh()
end

function FP.AttachAuctionSearchPresets(s)
    local bar = s.searchBar
    if not bar or not bar.SearchBox or not bar.FilterButton then return end
    s.restorePending = true
    bar.SearchBox:HookScript("OnTextChanged", function(_, userInput) if userInput then FP.RememberAuctionSearch() end end)
    -- Keep Find-item helpers' programmatic text across tab changes, without
    -- overwriting a player's saved setup with an automatic helper search.
    if bar.SetSearchText then hooksecurefunc(bar, "SetSearchText", function(_, text) s.sessionQuery = text end) end
    if bar.StartSearch then hooksecurefunc(bar, "StartSearch", function() FP.CommitAuctionSearchPrices(); FP.RememberAuctionSearch() end) end
    if bar.StartFavoritesSearch then hooksecurefunc(bar, "StartFavoritesSearch", function() s.restorePending = nil end) end
    if bar.UpdateClearFiltersButton then hooksecurefunc(bar, "UpdateClearFiltersButton", FP.RememberAuctionSearch) end
    local categories = AuctionHouseFrame.CategoriesList
    if categories and categories.OnFilterClicked then hooksecurefunc(categories, "OnFilterClicked", FP.RememberAuctionSearch) end
    bar:HookScript("OnShow", function()
        if not s.restorePending and s.sessionQuery ~= nil then bar.SearchBox:SetText(s.sessionQuery) end
    end)
end
