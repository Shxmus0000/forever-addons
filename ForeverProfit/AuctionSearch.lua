local _, FP = ...

local help = "Profitable only hides losses and items with unknown yields or prices. The column estimates profit at the browse price after the AH cut. " ..
    "Only supported, disenchantable equipment with current material prices is included. " ..
    "Browse prices can be starting bids; open the item to confirm its buyout and quantity before buying. " ..
    "Yields are averages, and lost material deposits are not included."

local function state()
    local ah = AuctionHouseFrame
    return ah and ah.BrowseResultsFrame and ah.BrowseResultsFrame.ForeverProfitFilter
end
FP.AuctionSearchState = state

local function active(s)
    return s and FP.db and FP.db.settings.auctionDisenchantProfit == true
end

local function sorted()
    local mode = FP.db and FP.db.settings.auctionDisenchantSort
    return mode == "desc" or mode == "asc"
end

local function priceFiltered()
    local settings = FP.db and FP.db.settings
    return settings and (settings.auctionSearchMinPrice ~= nil or settings.auctionSearchMaxPrice ~= nil)
end

local function customRows(s) return active(s) or sorted() or priceFiltered() end

local function priceMatches(row)
    if not priceFiltered() then return true end
    if not row or not FP.Positive(row.minPrice) then return false end
    local settings = FP.db.settings
    return (not settings.auctionSearchMinPrice or row.minPrice >= settings.auctionSearchMinPrice) and
        (not settings.auctionSearchMaxPrice or row.minPrice <= settings.auctionSearchMaxPrice)
end

local function goldInput(value)
    return value and (string.format("%.4f", value / 10000):gsub("0+$", ""):gsub("%.$", "")) or ""
end

-- A separate template avoids leaking text or scripts into Blizzard's cell pools.
ForeverProfitAuctionProfitCellMixin = {}
function ForeverProfitAuctionProfitCellMixin:Init(_, s) self.profitState = s end
function ForeverProfitAuctionProfitCellMixin:Populate(row)
    local value = self.profitState.values[row]
    local text = FP.ColorText("--", "muted")
    if value then
        if value.profit ~= nil then text = FP.ProfitText(value.profit)
        elseif value.missing == "prices" then text = FP.ColorText("Scan", "warning")
        elseif value.missing == "data" then text = FP.ColorText("Loading", "muted") end
    else text = FP.ColorText("Checking", "muted") end
    self.Text:SetText(text)
end
function ForeverProfitAuctionProfitCellMixin:OnLineEnter() end
function ForeverProfitAuctionProfitCellMixin:OnLineLeave() end

local function priceSignature(p)
    return p and table.concat({p.at or 0, p.unit or 0, p.stale and "old" or "fresh"}, ":") or "missing"
end

local browseEstimateOptions = {mode = "cached", skipVendor = true}
-- Browse prices are starting prices, not verified individual buyout quotes.
-- Keep the native rows intact so selection, favourites and sorting still agree.
function FP.AuctionDisenchantResult(row, materials, pendingItems, getPrice)
    if type(row) ~= "table" or not FP.KeyString(row.itemKey) or
        not FP.Positive(row.totalQuantity) or not FP.Positive(row.minPrice) then return end
    local key = row.itemKey
    local estimate, reason = FP.DisenchantDealEstimate(key, nil, getPrice, browseEstimateOptions)
    if not estimate then
        if reason == "Item data is loading." then pendingItems[key.itemID] = true; return nil, "data" end
        return
    end
    if materials then
        for _, outcome in ipairs(estimate.outcomes) do
            if materials[outcome.itemID] == nil then materials[outcome.itemID] = priceSignature(outcome.price) end
        end
    end
    if not estimate.complete or not FP.Positive(estimate.net) then return nil, "prices" end
    return estimate.net - row.minPrice
end

local function invalidate(s, newSearch)
    s.rows, s.values, s.materials, s.pendingItems = {}, {}, {}, {}
    local prices = {}
    s.getPrice = function(id)
        if prices[id] == nil then prices[id] = FP.DisenchantMarketPrice(id) or false end
        return prices[id] or nil
    end
    s.cursor, s.needPrices, s.needData = 1, 0, 0
    s.dirty, s.checkAt, s.lastDisplayed, s.metadataChanged = true, nil, 0, nil
    s.cut, s.maxAge = FP.db.settings.cut, FP.db.settings.maxAge
    if newSearch then s.awaiting, s.failed, s.requestAt, s.retries = nil, nil, nil, 0 end
    s.list:DirtyScrollFrame()
end

local function clearIndicator(s)
    local bar = s.searchBar
    if customRows(s) and bar and bar.FilterButton.ClearFiltersButton then bar.FilterButton.ClearFiltersButton:Show() end
end

function FP.SetAuctionSearchPrices(minimum, maximum)
    for _, value in pairs({minimum, maximum}) do
        if not FP.Finite(value) or value < 0 or value > 1000000000000 then return false, "Enter a valid non-negative price." end
    end
    if minimum and maximum and minimum > maximum then return false, "Minimum price must not exceed maximum price." end
    local settings = FP.db.settings
    settings.auctionSearchMinPrice = minimum and math.floor(minimum + .5) or nil
    settings.auctionSearchMaxPrice = maximum and math.floor(maximum + .5) or nil
    local s = state(); if not s then return true end
    s.priceError = nil
    s.minimum:SetText(goldInput(settings.auctionSearchMinPrice)); s.maximum:SetText(goldInput(settings.auctionSearchMaxPrice))
    invalidate(s, true)
    if s.searchBar and s.searchBar.UpdateClearFiltersButton then s.searchBar:UpdateClearFiltersButton() end
    if FP.RememberAuctionSearch then FP.RememberAuctionSearch() end
    FP.AuctionSearchTick()
    return true
end

function FP.CommitAuctionSearchPrices()
    local s = state(); if not s then return true end
    local values = {}
    for i, edit in ipairs({s.minimum, s.maximum}) do
        local text = edit:GetText():match("^%s*(.-)%s*$")
        if text ~= "" then
            local value = tonumber(text)
            if not FP.Finite(value) then s.priceError = "Prices use gold, e.g. 0.50 = 50s."; return false, s.priceError end
            values[i] = value * 10000
        end
    end
    if values[1] == FP.db.settings.auctionSearchMinPrice and values[2] == FP.db.settings.auctionSearchMaxPrice then
        s.priceError = nil; return true
    end
    local ok, reason = FP.SetAuctionSearchPrices(values[1], values[2]); s.priceError = reason
    return ok, reason
end

local function updateHeaders(s)
    if s.profitHeader then s.profitHeader:UpdateArrow() end
    -- Suppress the native arrow while profit controls the displayed order.
    if sorted() and s.browse.headers then
        for _, header in ipairs(s.browse.headers) do if header.owner == s.browse then header:SetArrowState(nil) end end
    end
end

local function sortRows(s)
    if not sorted() then return end
    local descending = FP.db.settings.auctionDisenchantSort == "desc"
    table.sort(s.rows, function(a, b)
        local av, bv = s.values[a], s.values[b]
        if av.profit ~= bv.profit then
            if av.profit == nil then return false end
            if bv.profit == nil then return true end
            if descending then return av.profit > bv.profit end
            return av.profit < bv.profit
        end
        return av.index < bv.index
    end)
end

local function showRow(s, value)
    return value.inRange and (not active(s) or FP.Positive(value.profit))
end

local function applyView(s)
    s.rows = {}
    for index = 1, math.min(s.cursor - 1, s.count()) do
        local row = s.entry(index)
        local value = s.values[row]
        if value and showRow(s, value) then s.rows[#s.rows + 1] = row end
    end
    sortRows(s)
    s.list:DirtyScrollFrame()
end

function FP.SetAuctionDisenchantSort(mode)
    if not FP.db then return end
    FP.db.settings.auctionDisenchantSort = (mode == "desc" or mode == "asc") and mode or nil
    local s = state(); if not s then return end
    applyView(s)
    if s.browse.UpdateHeaders then s.browse:UpdateHeaders() else updateHeaders(s) end
    if s.searchBar and s.searchBar.UpdateClearFiltersButton then s.searchBar:UpdateClearFiltersButton() end
    if FP.RememberAuctionSearch then FP.RememberAuctionSearch() end
    FP.AuctionSearchTick()
end

function FP.SetAuctionDisenchantProfit(value)
    if not FP.db then return end
    FP.db.settings.auctionDisenchantProfit = value == true
    local s = state(); if not s then return end
    applyView(s)
    s.check:SetChecked(value == true)
    if s.searchBar and s.searchBar.UpdateClearFiltersButton then s.searchBar:UpdateClearFiltersButton() end
    clearIndicator(s)
    if FP.RememberAuctionSearch then FP.RememberAuctionSearch() end
    FP.AuctionSearchTick()
end

function FP.ScanAuctionDisenchantMaterials()
    local s = state(); if not s then return false end
    local targets = {}
    for id in pairs(s.materials) do
        local key = FP.ItemKey(id)
        targets[#targets + 1] = {itemID = id, key = key, identity = FP.KeyString(key)}
    end
    table.sort(targets, function(a, b) return a.itemID < b.itemID end)
    if #targets == 0 then return false end
    return FP.StartTargetScan("disenchant materials", nil, {targets = targets})
end

local function status(s)
    s.scan:SetEnabled(not s.awaitingPreset and next(s.materials) ~= nil and not FP.scanner.job and
        not FP.FullScanActive() and not FP.DealBuyBusy() and not FP.CancelBatchBusy() and not FP.Call(InCombatLockdown))
    local text
    if s.priceError then text = FP.ColorText(s.priceError, "warning")
    elseif s.awaitingPreset then text = "Filters loaded. Press Search to update results."
    elseif not s.browse.searchStarted then text = "Run an auction search."
    else
        local parts = {active(s) and FP.ColorText(#s.rows .. " profitable", "positive") or
            priceFiltered() and ("Profit filter off / " .. #s.rows .. " in price range") or ("Profit filter off / " .. s.count() .. " results")}
        if sorted() then parts[#parts + 1] = FP.db.settings.auctionDisenchantSort == "asc" and "Lowest profit first" or "Highest profit first" end
        local unknown = s.needPrices + s.needData
        if unknown > 0 then parts[#parts + 1] = FP.ColorText(unknown .. " need checks", "warning") end
        if s.failed then parts[#parts + 1] = FP.ColorText("Search again", "warning")
        elseif s.dirty then parts[#parts + 1] = "Checking..."
        elseif not s.full() then parts[#parts + 1] = customRows(s) and "Loading more" or "More available" end
        text = table.concat(parts, " / ")
    end
    if s.status:GetText() ~= text then s.status:SetText(text) end
end

function FP.AuctionSearchWorkPending()
    local s = state()
    return FP.ahOpen and s and s.dirty and not s.awaitingPreset and s.browse.searchStarted and s.browse:IsVisible()
end

function FP.AuctionSearchTick()
    local s = state()
    if not s or not FP.db or not FP.ahOpen or not s.browse:IsVisible() then return end
    if FP.RestoreAuctionSearchSession then FP.RestoreAuctionSearchSession() end
    s.check:SetChecked(active(s))
    local now, count = GetTime(), s.count()
    if s.awaitingPreset or not s.browse.searchStarted then status(s); return end
    if not s.dirty and (not s.checkAt or now >= s.checkAt) then
        s.checkAt = now + 1
        local changed = s.cut ~= FP.db.settings.cut or s.maxAge ~= FP.db.settings.maxAge
        for id, signature in pairs(s.materials) do
            if priceSignature(FP.DisenchantMarketPrice(id)) ~= signature then changed = true; break end
        end
        if changed or s.metadataChanged or (s.needData > 0 and (s.retries or 0) < 3) then
            s.retries = (s.retries or 0) + 1; invalidate(s)
        end
    end
    if s.dirty then
        local began = debugprofilestop and debugprofilestop()
        for _ = 1, 20 do
            if s.cursor > count then s.dirty = false; s.checkAt = now + 1; break end
            local row = s.entry(s.cursor)
            local matches = priceMatches(row)
            local profit, missing
            if matches then profit, missing = FP.AuctionDisenchantResult(row, s.materials, s.pendingItems, s.getPrice) end
            if row then
                local value = {profit = profit, missing = missing, index = s.cursor, inRange = matches}
                s.values[row] = value
                if showRow(s, value) then s.rows[#s.rows + 1] = row end
            end
            if missing == "prices" then s.needPrices = s.needPrices + 1 end
            if missing == "data" then s.needData = s.needData + 1 end
            s.cursor = s.cursor + 1
            if began and debugprofilestop() - began >= 2 then break end
        end
        if s.cursor > count then s.dirty = false; s.checkAt = now + 1 end
        -- Sort once per completed result batch, not once per 20 valuations.
        if not s.dirty then sortRows(s) end
        if not s.dirty or now >= (s.nextListRefresh or 0) then
            s.nextListRefresh = now + 0.15
            s.list:DirtyScrollFrame()
        end
    end
    -- Native paging compares visible indices against the unfiltered row count.
    -- With zero matches its scroll callback never runs, so page here as well.
    if s.awaiting and now - s.awaiting >= 15 then s.awaiting, s.failed = nil, true end
    if customRows(s) and not s.dirty and not s.full() and not s.awaiting and not s.failed and
        (sorted() or #s.rows - (s.lastDisplayed or 0) < 30) and now >= (s.requestAt or 0) and
        not FP.DealBuyBusy() and not FP.scanner.purchaseJob and not FP.CancelBatchBusy() and
        (not FP.scanner.job or FP.scanner.job.kind == "full" or
            (FP.scanner.job.external and FP.scanner.job.external.kind == "browse")) and
        not FP.Call(InCombatLockdown) and FP.Call(C_AuctionHouse.IsThrottledMessageSystemReady) == true and
        type(C_AuctionHouse.RequestMoreBrowseResults) == "function" then
        s.awaiting, s.requestAt, s.requestCount = now, now + 1, count
        local ok = pcall(C_AuctionHouse.RequestMoreBrowseResults)
        if not ok then s.awaiting, s.failed = nil, true end
    end
    status(s)
end

function FP.AuctionSearchFilterEvent(event, itemID)
    local s = state(); if not s then return end
    if event == "GET_ITEM_INFO_RECEIVED" and s.pendingItems[itemID] then
        -- Finish the current pass before revisiting newly loaded rows.
        s.metadataChanged, s.checkAt = true, 0
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then s.awaiting, s.failed = nil, true
    elseif event == "AUCTION_HOUSE_CLOSED" then
        invalidate(s, true); s.restorePending = true
        if s.presetsFrame then s.presetsFrame:Hide() end
    end
end

local function attachColumn(s)
    local list = s.list
    if not list.SetTableBuilderLayout or not list.tableBuilderLayoutFunction then return end
    local nativeLayout = list.tableBuilderLayoutFunction
    local proxy = {
        fpProfitState = s,
        RegisterHeader = function(_, header) s.profitHeader = header end,
        GetSortOrderState = function()
            if not sorted() then return end
            return FP.db.settings.auctionDisenchantSort == "desc" and AuctionHouseSortOrderState.PrimaryReversed or AuctionHouseSortOrderState.PrimarySorted
        end,
        SetSortOrder = function()
            FP.SetAuctionDisenchantSort(FP.db.settings.auctionDisenchantSort == "desc" and "asc" or "desc")
        end,
    }
    list:SetTableBuilderLayout(function(builder)
        nativeLayout(builder)
        local columns = builder:GetColumns()
        local tail = columns[#columns]
        if tail and not tail:GetHeaderFrame() then tail:SetDisplayUnderPreviousHeader(true) end
        local column = builder:AddUnsortableFixedWidthColumn(s.browse, 0, 110, 6, 6, "Est. DE profit", "ForeverProfitAuctionProfitCellTemplate", s)
        -- Reuse the native header's normal script, with a private sort owner.
        -- Its next pooled Init restores the normal owner; no script leaks.
        column:GetHeaderFrame():Init(proxy, "Est. DE profit", "disenchant")
        local header = column:GetHeaderFrame()
        if not header.fpProfitHelp then
            header.fpProfitHelp = true
            header:HookScript("OnEnter", function(self)
                if self.owner and self.owner.fpProfitState then
                    FP.ShowHelpTooltip(self, "Estimated disenchant profit per item",
                        "Click to sort highest profit first; click again for lowest first. Unknown values sort last.\n\n" .. help, "ANCHOR_BOTTOM")
                end
            end)
            header:HookScript("OnLeave", function(self)
                if self.owner and self.owner.fpProfitState and GameTooltip then GameTooltip:Hide() end
            end)
        end
        updateHeaders(s)
    end)
end

function FP.AttachAuctionSearchFilter()
    local ah = AuctionHouseFrame
    local browse = ah and ah.BrowseResultsFrame
    local list = browse and browse.ItemList
    if not list or browse.ForeverProfitFilter or not list.SetDataProvider or
        not list.getEntry or not list.getNumEntries or not browse.UpdateBrowseResults then return end
    local s = CreateFrame("Frame", nil, browse)
    browse.ForeverProfitFilter = s
    s:SetPoint("TOPLEFT", 0, 0); s:SetPoint("TOPRIGHT", 0, 0); s:SetHeight(54)
    s.browse, s.list, s.searchBar = browse, list, ah.SearchBar
    s.entry, s.count, s.full = list.getEntry, list.getNumEntries, list.hasFullResultsFunc or function() return true end
    s.check = CreateFrame("CheckButton", nil, s, "UICheckButtonTemplate")
    s.check:SetPoint("TOPLEFT", 0, 0); s.check:SetSize(24, 24)
    s.check:SetHitRectInsets(0, -118, 0, 0)
    FP.Label(s, "Profitable only", 26, -6, 120, nil, FP.Palette.heading)
    s.status = FP.Label(s, "", 2, -33, 440, "GameFontHighlightSmall", FP.Palette.muted)
    s.status:SetWordWrap(false)
    s.presets = FP.Button(s, "Saved filters", 454, -27, 114, function() FP.CommitAuctionSearchPrices(); FP.ShowAuctionSearchPresets() end)
    s.presets:ClearAllPoints(); s.presets:SetPoint("TOPRIGHT", 0, -27)
    FP.Label(s, "Min g", 154, -6, 38, nil, FP.Palette.cost)
    FP.Label(s, "Max g", 286, -6, 38, nil, FP.Palette.cost)
    s.minimum = FP.Entry(s, 198, -1, 78, goldInput(FP.db.settings.auctionSearchMinPrice))
    s.maximum = FP.Entry(s, 330, -1, 78, goldInput(FP.db.settings.auctionSearchMaxPrice))
    for _, edit in ipairs({s.minimum, s.maximum}) do
        edit:SetScript("OnEnterPressed", function(self) FP.CommitAuctionSearchPrices(); self:ClearFocus(); status(s) end)
        edit:SetScript("OnEditFocusLost", function() FP.CommitAuctionSearchPrices(); status(s) end)
        edit:SetScript("OnEscapePressed", function(self)
            s.minimum:SetText(goldInput(FP.db.settings.auctionSearchMinPrice)); s.maximum:SetText(goldInput(FP.db.settings.auctionSearchMaxPrice))
            s.priceError = nil; self:ClearFocus(); status(s)
        end)
        edit:SetScript("OnEnter", function(self) FP.ShowHelpTooltip(self, "Item price range",
            "Minimum / maximum browse price per item, in gold. For example, 0.50 is 50 silver and 0.0001 is 1 copper. Blank means no limit. Press Enter to apply. Browse prices can be starting bids; confirm the buyout before purchasing.", "ANCHOR_BOTTOM") end)
        edit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    s.scan = FP.Button(s, "Scan materials", 454, -1, 114, FP.ScanAuctionDisenchantMaterials)
    s.scan:ClearAllPoints(); s.scan:SetPoint("TOPRIGHT", 0, -1)
    local function resize() s.status:SetWidth(math.max(30, browse:GetWidth() - 132)) end
    browse:HookScript("OnSizeChanged", resize); resize()
    s.check:SetScript("OnClick", function(self) FP.SetAuctionDisenchantProfit(self:GetChecked()) end)
    for _, control in ipairs({s.check, s.scan}) do
        control:SetScript("OnEnter", function(self) FP.ShowHelpTooltip(self, "Disenchant profit", help, "ANCHOR_BOTTOM") end)
        control:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    -- Preserve the native bottom/right anchors and make space for the filter row.
    local points = {}
    for i = 1, list:GetNumPoints() do points[i] = {list:GetPoint(i)} end
    list:ClearAllPoints()
    for _, point in ipairs(points) do
        if point[1]:find("TOP", 1, true) then point[5] = (point[5] or 0) - 54 end
        list:SetPoint(unpack(point))
    end
    invalidate(s, true)
    local nativeStarted = list.searchStartedFunc
    list:SetDataProvider(function() if s.awaitingPreset then return false, "Press Search to apply these filters." end; return nativeStarted() end,
        function(index) if customRows(s) then return s.rows[index] end; return s.entry(index) end,
        function() if customRows(s) then return #s.rows end; return s.count() end,
        function() if customRows(s) then return (s.failed or s.full()) and not s.dirty end; return s.full() end)
    local function paging(last)
        if s.awaitingPreset then return end
        if list.GetScrollBoxDataIndexBegin then
            FP.CaptureVisibleDisenchantGear(list.getEntry, list:GetScrollBoxDataIndexBegin(), last)
        end
        if customRows(s) then s.lastDisplayed = last or 0
        elseif s.nativePaging then s.nativePaging(last) end
    end
    s.nativePaging = list.refreshCallback; list.refreshCallback = paging
    hooksecurefunc(list, "SetRefreshCallback", function(_, callback) s.nativePaging = callback; list.refreshCallback = paging end)
    hooksecurefunc(browse, "UpdateBrowseResults", function(_, added)
        -- A query may briefly show the previous list while switching to Buy.
        -- Begin capturing only after Blizzard populates the new results.
        FP.scanner.nativeBrowseOwner = FP.ahOpen and not FP.scanner.addonBrowseRequest
        local stalled = s.awaiting and s.count() <= s.requestCount and not s.full()
        s.awaiting, s.failed = nil, nil
        if added and s.cursor <= s.count() then s.dirty = true
        else invalidate(s, true) end
        if stalled then s.failed = true end
    end)
    hooksecurefunc(browse, "OnBrowseSearchStarted", function() s.awaitingPreset = nil; invalidate(s, true) end)
    local function applyPendingSearch()
        if s.awaitingPreset then s.awaitingPreset = nil; invalidate(s, true) end
    end
    if ah.SendBrowseQuery then
        -- Blizzard can register its browse callback before the addon's hook.
        hooksecurefunc(ah, "SendBrowseQuery", applyPendingSearch)
    end
    hooksecurefunc(browse, "Reset", function() invalidate(s, true) end)
    browse:HookScript("OnShow", function() invalidate(s, true); clearIndicator(s); status(s) end)
    if browse.SetupTableBuilder then hooksecurefunc(browse, "SetupTableBuilder", function() attachColumn(s) end) end
    attachColumn(s)
    if browse.UpdateHeaders then hooksecurefunc(browse, "UpdateHeaders", function() updateHeaders(s) end) end
    if browse.SetSortOrder then hooksecurefunc(browse, "SetSortOrder", function() FP.SetAuctionDisenchantSort(nil) end) end
    if s.searchBar and s.searchBar.FilterButton then
        local bar, dropdown = s.searchBar, s.searchBar.FilterButton
        if Menu and Menu.ModifyMenu then
            Menu.ModifyMenu("MENU_AUCTION_HOUSE_SEARCH_FILTER", function(owner, root)
                if owner == dropdown then
                    root:CreateCheckbox("Profitable disenchants only", function() return active(s) end,
                        function() FP.SetAuctionDisenchantProfit(not active(s)) end)
                end
            end)
        end
        if dropdown.Reset then hooksecurefunc(dropdown, "Reset", function()
            FP.SetAuctionSearchPrices(nil, nil)
            FP.SetAuctionDisenchantSort(nil); FP.SetAuctionDisenchantProfit(false)
        end) end
        if bar.UpdateClearFiltersButton then hooksecurefunc(bar, "UpdateClearFiltersButton", function() clearIndicator(s) end) end
        if bar.StartFavoritesSearch then hooksecurefunc(bar, "StartFavoritesSearch", applyPendingSearch) end
        bar:HookScript("OnShow", function() clearIndicator(s) end)
    end
    if FP.AttachAuctionSearchPresets then FP.AttachAuctionSearchPresets(s) end
    status(s)
end
