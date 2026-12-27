local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted
local dealSorts = {{key = "profit", label = "Profit / item (highest)", deLabel = "Avg profit (highest)"},
    {key = "cost", label = "Buyout (lowest)"}, {key = "name", label = "Item name (A-Z)"}}

local function sortIndex(setting)
    for i, sort in ipairs(dealSorts) do if FP.db.settings[setting] == sort.key then return i end end
    return 1
end

local function stackNote(row)
    if not row.unitPurchaseQuantity then return "Recheck to confirm the stack size at this unit price." end
    if (row.unitPurchaseQuantity or 1) > 1 then return "Lowest unit price requires buying a stack of " .. row.unitPurchaseQuantity .. "." end
end

local function availableText(row)
    if row.needsRecheck or row.scanFailed or not FP.Positive(row.unitAvailable) then return FP.ColorText("--", "warning") end
    return FP.ColorText(row.unitAvailable, "price")
end

local function age(at)
    if not at then return "Not scanned" end
    if time() < at then return "Clock changed / rescan" end
    return math.floor((time() - at) / 60) .. "m ago"
end

local function buyTop(f)
    if f.capError or f.returnError or f.minReturn:HasFocus() or not FP.db.settings.disenchantWheelBuy then return end
    if f.page ~= 1 then
        f.page, f.selected = 1, nil
        FP.RefreshVendorDealsUI()
    elseif f.topDeal then FP.BuyDisenchantFromWheel(f.topDeal)
    elseif f.wheelCandidate and not FP.DisenchantWheelWaiting() then
        FP.CheckDisenchantWheelTop(f.wheelCandidate, true)
    end
end

function FP.CreateVendorDealsPanel(parent, mode, embedded)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    local de = mode == "disenchant"
    f.de, f.embedded, f.pageSize = de, embedded, embedded and 4 or 6
    f:SetSize(embedded and 784 or 800, embedded and 472 or 568); FP.Background(f); f.page = 1
    local function navigate(detail)
        if embedded then FP.SelectAuctionDeals(detail) else FP.Navigate("deals", detail, true) end
    end
    if embedded then
        f.title = FP.PageTitle(f, de and "Disenchanting deals" or "Vendor deals", de and "disenchant" or "vendor", de and 280 or 420)
    else
        f.vendorTab = FP.TabButton(f, "Vendor deals", 12, -5, 148, function() navigate("vendor") end)
        f.disenchantTab = FP.TabButton(f, "Disenchanting", 166, -5, 148, function() navigate("disenchant") end)
        f.vendorTab:SetSelected(not de); f.disenchantTab:SetSelected(de)
    end
    f.minimumSetting = de and "disenchantDealMinUnitProfit" or "vendorDealMinUnitProfit"
    if de then f.disenchantBags = FP.Button(f, "Disenchant items", f:GetWidth() - 174, -5, 160, function() FP.ShowDisenchantQueue() end) end
    f.affordableSetting = de and "disenchantDealAffordable" or "vendorDealAffordable"
    f.sortSetting = de and "disenchantDealSort" or "vendorDealSort"
    local start = de and FP.StartDisenchantDealScan or FP.StartVendorDealScan
    local recheck = de and FP.RecheckDisenchantDeals or FP.RecheckVendorDeals
    local find = de and FP.FindDisenchantDeal or FP.FindVendorDeal
    local body = CreateFrame("Frame", nil, f); body:SetPoint("TOPLEFT", 0, -38); body:SetSize(f:GetWidth(), f:GetHeight() - 38)
    -- The auction page omits the duplicate heading and two rows, retaining the
    -- normal font size and keeping all actions above the native money bar.
    local function y(value) return value + (embedded and (value <= -397 and 97 or 33) or 0) end
    local function width(value) return value - (embedded and 16 or 0) end
    local function label(text, x, top, w, font, color) return FP.Label(body, text, x, y(top), w, font, color) end
    local function button(text, x, top, w, fn) return FP.Button(body, text, x, y(top), w, fn) end
    FP.Surface(body, 10, y(-169), width(779), 23, "header")
    FP.Surface(body, 10, y(-431), width(779), 70)
    if not embedded then FP.Label(body, de and "Disenchanting deals" or "Vendor deals", 12, -10, 450, "GameFontNormalLarge", gold) end
    label(de and "Buy equipment for less than its expected disenchant material value, after the AH cut." or
        "Buy below vendor value, then collect the item and sell it to a merchant.", 12, -33, width(775), nil, muted)
    f.scan = button(de and "Scan equipment" or "Scan full AH", 12, -58, 145, start)
    f.recheck = button("Recheck deals", 167, -58, 145, function()
        recheck(nil, de and FP.db.settings.disenchantDealMaxUnitPrice or nil)
    end)
    f.scan:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, de and "Scan equipment" or "Scan full AH", de and
            "Prices disenchant materials first, then checks weapons and armour from the same auction snapshot." or
            "Checks all item types for buyouts below their vendor value.")
    end)
    f.scan:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    f.recheck:SetScript("OnEnter", function(self)
        if de and FP.db.settings.disenchantDealMaxUnitPrice then
            FP.ShowHelpTooltip(self, "Recheck matches", "Refreshes old material prices first, then rechecks known items within your cap. Reuses material prices for up to 10 minutes. Scan equipment to discover new listings.")
            return
        end
        FP.ShowHelpTooltip(self, "Recheck deals", "Refreshes known deals, including ones removed by an earlier check. Failed checks keep their previous prices. " ..
            (de and "Reuses material prices for up to 10 minutes and refreshes older prices before equipment." or "Use a full scan to discover new items."))
    end)
    f.recheck:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    f.stop = button("Stop", 322, -58, 80, function()
        if de then FP.scanner.stopAutoGear = true end
        FP.CancelScan()
    end)
    if de then
        f.lastScan = FP.Label(f, "", 330, -11, width(286), nil, muted)
        f.lastScan:SetWordWrap(false)
        f.quickScan = button("Quick scan", 412, -58, 130, function() FP.StartDisenchantBrowse() end)
        f.quickScan:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Quick scan", "Check cheap single listings as pages arrive, then rank the remaining gear. Works during the full scan cooldown.")
        end)
        f.quickScan:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
        f.skip = button("Skip", 412, -58, 130, function() FP.SkipDisenchantSingle(f.pause) end)
        f.skip:Hide()
        f.pauseSingles = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
        f.pauseSingles:SetSize(26, 26); f.pauseSingles:SetPoint("TOPLEFT", 552, y(-58))
        f.pauseLabel = label("Pause on singles", 581, -65, 180)
        f.pauseSingles:SetScript("OnClick", function(self)
            FP.db.settings.disenchantPauseSingles = self:GetChecked() == true
            if not self:GetChecked() then FP.scanner.singlePause = nil end
            FP.RefreshVendorDealsUI()
        end)
        f.pauseSingles:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Pause on singles", "When only one item is available at the lowest verified price, the scan gives you four seconds to buy or skip. The auction stays open to other buyers. No purchase happens on timeout.")
        end)
        f.pauseSingles:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
        f.buyOne = button("Buy one", 408, -141, 175, function() FP.ReviewDisenchantSingle(f.pause) end)
        FP.Emphasize(f.buyOne)
        f.buyOne:Hide()
    else f.lastScan = label("", 420, -65, width(367), nil, muted) end
    f.status = label("", 12, -89, width(775), nil, muted); f.status:SetWordWrap(false)
    label("Find", 12, -121, 35)
    f.search = FP.Entry(body, 49, y(-114), de and 103 or 135)
    f.search:SetScript("OnTextChanged", function() f.page, f.selected = 1, nil; FP.RefreshVendorDealsUI() end)
    label(de and "Min profit (g)" or "Min / item (gold)", de and 164 or 196, -121, de and 82 or 104)
    f.minimum = FP.Entry(body, de and 249 or 304, y(-114), de and 55 or 60)
    f.appliedMinimum = FP.db.settings[f.minimumSetting] or 0
    f.minimum:SetText(tostring(f.appliedMinimum / 10000))
    f.minimum:SetScript("OnEnterPressed", function(self)
        local value = tonumber(self:GetText())
        if not FP.Finite(value) or value < 0 or value > 100000000 then
            f.inputError = "Enter a minimum profit in gold, zero or higher."; FP.RefreshVendorDealsUI(); return
        end
        FP.db.settings[f.minimumSetting] = math.floor(value * 10000 + 0.5)
        f.inputError, f.page, f.selected = nil, 1, nil; self:ClearFocus(); FP.RefreshVendorDealsUI()
    end)
    if de then
        f.capLabel = label("Max cost (g)", 317, -121, 71)
        f.cap = FP.Entry(body, 394, y(-114), 62)
        f.cap:SetMaxLetters(14)
        f.appliedCap = FP.db.settings.disenchantDealMaxUnitPrice
        f.cap:SetText(FP.GoldCapText(f.appliedCap))
        local function applyCap(self)
            local ok, value = FP.ParseGoldCap(self:GetText())
            f.capError = not ok and value or nil
            if not ok then FP.RefreshVendorDealsUI(); return false end
            if FP.db.settings.disenchantDealMaxUnitPrice ~= value then
                FP.db.settings.disenchantDealMaxUnitPrice = value
                f.appliedCap, f.page, f.selected = value, 1, nil
                if FP.dealBuy and FP.dealBuy.mode == "disenchant" and FP.DealBuyBusy() then
                    FP.StopDealBuy("The price cap changed. Review a new purchase.")
                end
            end
            FP.RefreshVendorDealsUI()
            return true
        end
        f.cap:SetScript("OnEditFocusGained", function() f.capBeforeEdit = f.appliedCap end)
        f.cap:SetScript("OnTextChanged", function(self, userInput) if userInput then applyCap(self) end end)
        f.cap:SetScript("OnEnterPressed", function(self) if applyCap(self) then self:ClearFocus() end end)
        f.cap:SetScript("OnEditFocusLost", applyCap)
        f.cap:SetScript("OnEscapePressed", function(self)
            self:SetText(FP.GoldCapText(f.capBeforeEdit)); applyCap(self); self:ClearFocus()
        end)
        f.cap:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Maximum buyout per item", "The table updates as you type. The scan checks matching prices first. 0.25 means 25 silver per item. Clear the field to include every price.")
        end)
        f.cap:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.returnLabel = label("Min return %", 467, -121, 73)
        f.minReturn = FP.Entry(body, 542, y(-114), 43)
        f.minReturn:SetMaxLetters(7)
        f.appliedReturn = FP.db.settings.disenchantWheelMinReturn
        f.minReturn:SetText(tostring(f.appliedReturn))
        local function applyReturn(self)
            local value = FP.ParseDisenchantReturn(self:GetText())
            f.returnError = not value and "Enter a minimum return from 0 to 10000 percent." or nil
            if value and value ~= f.appliedReturn then
                f.appliedReturn, f.page, f.selected = value, 1, nil
                FP.SetDisenchantWheelMinReturn(value)
            end
            FP.RefreshVendorDealsUI()
            return value ~= nil
        end
        f.minReturn:SetScript("OnEnterPressed", function(self) if applyReturn(self) then self:ClearFocus() end end)
        f.minReturn:SetScript("OnEditFocusLost", applyReturn)
        f.minReturn:SetScript("OnEscapePressed", function(self)
            self:SetText(tostring(f.appliedReturn)); self:ClearFocus()
        end)
        f.minReturn:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Minimum estimated return", "Expected profit after the AH cut as a percentage of your buyout. Enter 25 to require at least 25s estimated profit on a 1g buyout. Enter 0 to clear this filter.")
        end)
        f.minReturn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.wheel = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
        f.wheel:SetSize(26, 26); f.wheel:SetPoint("TOPLEFT", 600, y(-142))
        f.wheelLabel = label("Scroll buys one", 629, -148, 130)
        f.wheel:SetScript("OnClick", function(self)
            FP.db.settings.disenchantWheelBuy = self:GetChecked() == true
            FP.RefreshVendorDealsUI()
            if self:GetChecked() then FP.CheckDisenchantWheelTop(f.topDeal or f.wheelCandidate) end
        end)
        f.wheel:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Scroll buys one", "Scroll down over the table or the buy button to buy one item from the top row. Verified deals move to the top while the scan checks other candidates. If the price changes, the list updates before you can buy again. WoW may require a confirmation click.")
        end)
        f.wheel:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.buyTop = button("Scroll to buy top", 408, -141, 175, function() buyTop(f) end)
        FP.SetBuyWheelAction(f.buyTop, function() buyTop(f) end)
        f.buyTop:SetScript("OnEnter", function(self)
            local top = f.topDeal
            if top then FP.ShowHelpTooltip(self, top.name, "Buyout " .. FP.Money(top.unit) .. " / Estimated profit " ..
                FP.Money(top.averageProfit) .. " per item") end
        end)
        f.buyTop:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.buyTop:Hide()
    end
    f.affordable = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
    f.affordable:SetSize(26, 26); f.affordable:SetPoint("TOPLEFT", de and 467 or 374, y(-114))
    f.affordableLabel = label(de and "Can afford" or "Can afford a purchase", de and 497 or 404, -121, de and 83 or 132)
    f.affordableLabel:SetWordWrap(false)
    f.appliedAffordable = FP.db.settings[f.affordableSetting] == true
    f.affordable:SetChecked(f.appliedAffordable)
    f.affordable:SetScript("OnClick", function(self)
        FP.db.settings[f.affordableSetting] = self:GetChecked() == true
        f.page, f.selected = 1, nil; FP.RefreshVendorDealsUI()
    end)
    f.sort = button("", de and 592 or 548, -114, width(de and 196 or 240), function()
        FP.db.settings[f.sortSetting] = dealSorts[sortIndex(f.sortSetting) % #dealSorts + 1].key
        f.page, f.selected = 1, nil; FP.RefreshVendorDealsUI()
    end)
    f.sort:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, de and "Sort disenchanting deals" or "Sort vendor deals",
            "Click to cycle: highest " .. (de and "average " or "") .. "profit per item, lowest unit buyout, or item name.")
    end)
    f.sort:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    f.summary = label("", 12, -148, de and 575 or width(775), nil, gold)
    f.summary:SetWordWrap(false)
    local columns = de and {{"ITEM", 18, 250}, {"BUYOUT / ITEM", 290, 108}, {"DE NET / ITEM", 410, 108},
        {"AVG PROFIT / DE", 530, 118}, {"EST. / 100", 660, width(123)}} or
        {{"ITEM", 18, 300}, {"BUYOUT / ITEM", 330, 135}, {"VENDOR / ITEM", 480, 135}, {"PROFIT / ITEM", 630, width(155)}}
    for index, spec in ipairs(columns) do
        local column = label(spec[1], spec[2], -174, spec[3], nil, gold)
        column:SetWordWrap(false)
        if de and index == #columns then f.returnHeader = column end
    end
    f.rows = {}
    if de then
        f.wheelArea = CreateFrame("Frame", nil, body)
        f.wheelArea:SetPoint("TOPLEFT", 12, y(-196))
        f.wheelArea:SetSize(width(776), f.pageSize * 32)
        f.wheelArea:EnableMouseWheel(false)
        f.wheelArea:SetScript("OnMouseWheel", function(self, delta)
            if delta < 0 and self:IsVisible() then buyTop(f) end
        end)
    end
    for i = 1, f.pageSize do
        local row = CreateFrame("Button", nil, body)
        row:SetPoint("TOPLEFT", 12, y(-196 - (i - 1) * 32)); row:SetSize(width(776), 31)
        FP.StyleRow(row, i)
        row.icon = FP.CreateItemIcon(row, 26, 6, -2)
        row.name = FP.Label(row, "", 38, -1, de and 224 or 268); row.name:SetWordWrap(false)
        row.status = FP.Label(row, "", 38, -16, de and 224 or 268, nil, muted); row.status:SetWordWrap(false)
        row.cost = FP.Label(row, "", de and 278 or 318, -1, de and 108 or 135); row.cost:SetWordWrap(false)
        row.available = FP.Label(row, "", de and 278 or 318, -16, de and 108 or 135, nil, muted); row.available:SetWordWrap(false)
        row.vendor = FP.Label(row, "", de and 398 or 468, -8, de and 108 or 135); row.vendor:SetWordWrap(false)
        row.profit = FP.Label(row, "", de and 518 or 618, -8, de and 118 or width(153)); row.profit:SetWordWrap(false)
        if de then row.profit100 = FP.Label(row, "", 648, -8, width(123)); row.profit100:SetWordWrap(false) end
        row:SetScript("OnClick", function()
            f.selected = row.identity
            if f.pause and row.identity ~= f.pause.row.identity then FP.SkipDisenchantSingle(f.pause) end
            FP.RefreshVendorDealsUI()
        end)
        row.fpShiftDetails = de
        if de then
            FP.SetBuyWheelAction(row, function() buyTop(f) end)
        end
        row:SetScript("OnEnter", function(self)
            if not self.data or not GameTooltip then return end
            local lines = {}; FP.TooltipSection(lines, FP.ItemLabel(self.data.itemID, self.data.name, self.data.link))
            FP.TooltipRow(lines, self.data.liveScan and "Found at this price so far" or "Available at this price", availableText(self.data), "price")
            if self.data.liveScan then
                FP.TooltipNote(lines, "Scan in progress. Prices and quantities may change as more listings are read.", "warning")
                if self.data.cachedMaterials then FP.TooltipNote(lines, "Some material values use recent cached AH prices.", "muted") end
            end
            if self.data.needsRecheck or self.data.scanFailed or not FP.Positive(self.data.unitAvailable) then
                FP.TooltipNote(lines, "Recheck this item to refresh its available quantity.", "warning")
            end
            if de then
                local estimate, reason = self.data.estimate, self.data.reason
                if not self.data.liveScan then estimate, reason = FP.DisenchantEstimate(self.data.key, self.data.link, FP.DisenchantMarketPrice) end
                local details = FP.DisenchantTooltipLines(estimate, reason, {hasCost = true, cost = self.data.unit,
                    basis = "Scanned AH", expanded = FP.Call(IsShiftKeyDown) == true, compact = true})
                if details[1] then details[1].gap = true end
                for _, line in ipairs(details) do lines[#lines + 1] = line end
                if self.data.depthLimited then FP.TooltipNote(lines, "Only the 100 cheapest price bands are included.", "warning") end
            else
                FP.TooltipSection(lines, "Vendor deal / per item", "vendor")
                FP.TooltipRow(lines, "Buyout / item", FP.CostText(self.data.unit))
                FP.TooltipRow(lines, "Vendor sale / item", FP.MoneyText(self.data.unitVendor, "vendor"))
                FP.TooltipRow(lines, "Profit / item", FP.ProfitText(self.data.unitProfit, self.data.unit), nil, "body")
            end
            local note = stackNote(self.data)
            if note then FP.TooltipNote(lines, note, "warning") end
            if de and not FP.Call(IsShiftKeyDown) then FP.TooltipNote(lines, "Hold Shift for yields and costs.") end
            FP.ShowTooltip(self, lines)
        end)
        row:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
        f.rows[i] = row
    end
    f.previous = button("Previous", 12, -397, 105, function() f.page, f.selected = f.page - 1, nil; FP.RefreshVendorDealsUI() end)
    f.pages = label("", 136, -404, width(493))
    f.next = button("Next", width(682), -397, 105, function() f.page, f.selected = f.page + 1, nil; FP.RefreshVendorDealsUI() end)
    f.details = label("", 12, -438, width(548)); f.details:SetSpacing(3)
    f.find = button("Find on AH", width(580), -468, 100, function()
        if f.current then find(f.current.identity) end
    end)
    f.checkSelected = button("Recheck", width(687), -468, 100, function()
        if f.current then recheck(f.current.identity) end
    end)
    do
        label("Qty", width(580), -442, 38)
        f.buyQuantity = FP.Entry(body, width(620), y(-435), 65, "1")
        f.buy = button("Buy", width(694), -435, 93, function()
            if f.current then
                if f.pause and f.current.identity == f.pause.row.identity and FP.DealBuyQuantity(f.buyQuantity:GetText()) == 1 then
                    FP.ReviewDisenchantSingle(f.pause)
                    return
                end
                f.buyQuantity:ClearFocus()
                FP.StartDealBuy(f.current.identity, f.buyQuantity:GetText(), de and "disenchant" or "vendor", true)
            end
        end)
        f.buy:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Buy selected quantity", "Recent complete listings open WoW's confirmation immediately. Otherwise, the helper checks prices first. You confirm every purchase in WoW.", "ANCHOR_TOP")
        end)
        f.buy:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
        FP.Emphasize(f.buy)
        f.buyQuantity:SetScript("OnTextChanged", function() FP.RefreshVendorDealsUI() end)
        f.buyQuantity:SetScript("OnEnterPressed", function(self) self:ClearFocus();FP.RefreshVendorDealsUI() end)
    end
    f.footer = FP.Label(body, de and "100 assumes the same unit prices and excludes lost deposits. Yields vary; materials still need to sell." or
        "Prices and profit are per item. Profit = vendor sale minus buyout; no AH selling fees apply.", 12, embedded and -405 or -508, width(775), nil, muted)
    return f
end

function FP.SingleDisenchantPanel(row)
    local host = AuctionHouseFrame and AuctionHouseFrame.ForeverProfitDeals
    local embedded = host and host.disenchant
    local panel = embedded and embedded:IsVisible() and embedded or FP.frame and FP.frame.disenchantDeals
    if not FP.ahOpen or not panel or not panel:IsVisible() or panel.page ~= 1 or FP.Call(InCombatLockdown) or
        panel.capError or panel.inputError or panel.returnError or panel.cap:HasFocus() or panel.minimum:HasFocus() or
        panel.minReturn:HasFocus() or panel.search:HasFocus() or panel.buyQuantity:HasFocus() or
        FP.DealBuyQuantity(panel.buyQuantity:GetText()) ~= 1 then return end
    if row and not row.name:lower():find(panel.search:GetText():lower(), 1, true) then return end
    return panel
end

local function refresh(f)
    if not f or not f:IsVisible() then return end
    local de, running = f.de, FP.scanner.job ~= nil or FP.FullScanActive()
    local db = FP.market[de and "disenchantDeals" or "vendorDeals"]
    local live = FP.LiveDealDatabase(de and "disenchantDeals" or "vendorDeals")
    -- Another host may have changed the shared filters. Update committed values
    -- without replacing text the player is currently editing on every refresh.
    local minimum, affordable = FP.db.settings[f.minimumSetting] or 0, FP.db.settings[f.affordableSetting] == true
    if f.appliedMinimum ~= minimum then
        f.appliedMinimum = minimum; f.minimum:SetText(tostring(minimum / 10000))
        f.inputError, f.page, f.selected = nil, 1, nil
    end
    if f.appliedAffordable ~= affordable then
        f.appliedAffordable = affordable; f.affordable:SetChecked(affordable)
        f.page, f.selected = 1, nil
    end
    local cap = de and FP.db.settings.disenchantDealMaxUnitPrice or nil
    if f.cap and f.appliedCap ~= cap then
        f.appliedCap, f.capError = cap, nil; f.cap:SetText(FP.GoldCapText(cap))
        f.page, f.selected = 1, nil
    end
    local wheel = de and FP.db.settings.disenchantWheelBuy == true
    if de then
        local minimumReturn = FP.db.settings.disenchantWheelMinReturn
        if f.appliedReturn ~= minimumReturn then
            f.appliedReturn, f.returnError, f.page, f.selected = minimumReturn, nil, 1, nil
            f.minReturn:SetText(tostring(minimumReturn))
        end
        if f.appliedWheel ~= wheel then
            f.appliedWheel, f.page, f.selected = wheel, 1, nil
            f.wheel:SetChecked(wheel)
        end
        f.affordable:SetShown(not wheel); f.affordableLabel:SetShown(not wheel)
        f.minReturn:SetShown(wheel); f.returnLabel:SetShown(wheel)
        f.returnHeader:SetText(wheel and "EST. RETURN" or "EST. / 100")
        f.sort:SetEnabled(not wheel)
    end
    local rows = (de and FP.DisenchantDealRows or FP.VendorDealRows)(f.search:GetText(), minimum, affordable, cap, wheel)
    local preview
    if wheel then
        local kept = 0
        for _, row in ipairs(rows) do
            if FP.DisenchantWheelMaterialPreview(row) then preview = preview or row
            else kept = kept + 1; rows[kept] = row end
        end
        for i = #rows, kept + 1, -1 do rows[i] = nil end
    end
    local count, missing = #rows, 0
    for _, number in pairs(live and live.missing or db and db.missing or {}) do missing = missing + number end
    local queued = 0
    if de then missing, queued = FP.DisenchantDealProgress() end
    local recovering = de and FP.scanner.job and FP.scanner.job.purpose == "gearRecovery"
    local quick = de and FP.QuickDisenchantScanActive()
    local provisional = live or recovering or quick or de and queued > 0
    f.summary:SetText(wheel and (count .. " single-item deals" .. (provisional and " so far" or "") ..
        (cap and (" / Max " .. FP.GoldCapText(cap) .. "g") or "")) or
        provisional and (FP.ColorText(count .. " found so far", "positive") .. " / Per-item estimates.") or
        (count .. " item variants / Prices and " .. (de and "expected " or "") .. "profit are per item."))
    local sort = dealSorts[wheel and 1 or sortIndex(f.sortSetting)]
    f.sort:SetText("Sort: " .. (de and sort.deLabel or sort.label))
    local scanName = db and db.equipmentOnly and "Equipment scan" or "Full scan"
    f.lastScan:SetText(provisional and FP.ColorText(recovering and "Recovering missing gear" or quick and "Quick scan in progress" or
        live and "Best found so far" or "Valuing gear", "warning") or
        ((db and db.partial and FP.ColorText(scanName .. " (partial): ", "warning") or scanName .. ": ") .. age(db and db.fullAt)))
    local wait = FP.FullScanWait()
    f.scan:SetText(wait > 0 and ("Full scan: " .. math.ceil(wait / 60) .. "m") or de and "Scan equipment" or "Scan full AH")
    local busy = FP.CancelBatchBusy() or FP.DealBuyBusy()
    if de then
        local pause = FP.scanner.singlePause
        f.pause, f.singleCandidate = nil, nil
        if pause and FP.SingleDisenchantPanel(pause.row) == f then
            for index, row in ipairs(rows) do
                if row.identity == pause.row.identity and row.unit == pause.row.unit and row.estimate.net == pause.row.estimate.net then
                    table.insert(rows, 1, table.remove(rows, index))
                    f.pause, f.selected = pause, row.identity
                    break
                end
            end
        end
        if live and not wheel and FP.db.settings.disenchantPauseSingles then
            local money = FP.Call(GetMoney) or 0
            for _, row in ipairs(rows) do
                if row.liveScan and row.unitAvailable == 1 and row.unitPurchaseQuantity == 1 and row.unit <= money and
                    not row.needsRecheck and (not f.singleCandidate or row.unit < f.singleCandidate.unit) then
                    f.singleCandidate = row
                end
            end
        end
        f.pauseSingles:SetChecked(FP.db.settings.disenchantPauseSingles)
        f.quickScan:SetShown(not f.pause)
        f.quickScan:SetEnabled(FP.ahOpen and not running and not busy and FP.CanQuickDisenchantScan() and not FP.Call(InCombatLockdown))
        f.skip:SetShown(f.pause ~= nil)
        f.buyOne:SetShown(f.pause ~= nil and not wheel)
        f.summary:SetWidth((wheel or f.pause) and 390 or 575)
        if f.pause then
            f.skip:SetText("Skip (" .. f.pause.seconds .. "s)")
            f.summary:SetText("1 at " .. FP.CostText(f.pause.row.unit) .. " / Est. profit " .. FP.ProfitText(f.pause.row.averageProfit))
        end
        local ready
        f.wheelCandidate = wheel and (rows[1] or preview) or nil
        if wheel and (quick or f.pause) then
            ready = FP.DisenchantWheelRowReady(rows[1])
        elseif wheel then
            for index, row in ipairs(rows) do
                if FP.DisenchantWheelRowReady(row) then
                    ready = true
                    if index == 1 then f.wheelCandidate = preview and preview.averageProfit > row.averageProfit and preview or rows[2] or row
                    else table.insert(rows, 1, table.remove(rows, index)) end
                    break
                end
            end
        end
        local waiting = FP.DisenchantWheelInputWaiting() or FP.DisenchantWheelWaiting() and not ready
        f.topDeal = wheel and rows[1] or nil
        f.buyTop:SetShown(wheel)
        f.wheelArea:EnableMouseWheel(wheel and FP.ahOpen)
        local buyer = FP.dealBuy
        local confirm = buyer and buyer.inline and buyer.phase == "confirming" and buyer.pending
        f.buyTop:SetText(confirm and "Click WoW Buyout" or busy and "Waiting for purchase..." or
            waiting and "Checking top deal..." or f.page > 1 and "Back to top deal" or
            ready and "Ready: scroll to buy" or not f.topDeal and preview and "Checking materials..." or "Scroll to check price")
        f.buyTop:SetEnabled(FP.ahOpen and not f.capError and not f.returnError and not busy and not waiting and
            (f.topDeal ~= nil or f.wheelCandidate ~= nil) and not FP.Call(InCombatLockdown))
    end
    f.scan:SetEnabled(FP.ahOpen and not running and not busy and wait == 0)
    if de then f.recheck:SetText(cap and "Recheck matches" or "Recheck deals") end
    f.recheck:SetEnabled(FP.ahOpen and not running and not busy and (de and FP.HasDisenchantRecheck() or not de and FP.HasVendorRecheck()))
    f.stop:SetEnabled(running or FP.FullScanPending())
    local status = FP.scanner.message
    if not FP.ahOpen then status = "Visit an auctioneer to scan or buy. These are cached opportunities."
    elseif not running and not db and not FP.scanner.fullFailure and not (de and (FP.scanner.quickGearUsed or FP.scanner.nativeBrowseUsed)) then
        status = wait > 0 and ("Full scan is on cooldown for " .. math.ceil(wait / 60) .. " minutes.") or
            (de and "Scan equipment to compare weapons and armour with enchanting material prices." or
                "Scan the full AH to discover items with buyouts below vendor value.")
    end
    if missing > 0 then status = status .. " / " .. missing .. (de and " variants need item/material data." or " listings need vendor data.") end
    if queued > 0 then status = status .. " / Valuing " .. queued .. " item variants." end
    if db and db.partial and not running and not status:find("Full scan saved:", 1, true) then
        status = "Partial scan: " .. db.partial.rows .. " listings unresolved. " .. status
    end
    local buyer = FP.dealBuy
    if f.pause then
        status = FP.ColorText("Only one at this price", "positive") .. " / " .. f.pause.row.name .. " / " ..
            (wheel and "Scroll to buy or skip." or "Buy one to review in WoW, or skip.")
    end
    if de and FP.ahOpen and buyer and buyer.inline and FP.DealBuyBusy() and buyer.message then status = buyer.message end
    f.status:SetText(f.capError or (wheel and f.returnError) or f.inputError or status)
    local pageSize = f.pageSize
    local pages = math.max(1, math.ceil(count / pageSize))
    -- Follow the selected identity when new results change the sort order.
    -- Explicit page/filter changes clear selection so navigation still works.
    if not wheel and (live or f.liveSelection) and f.selected then
        for i, row in ipairs(rows) do if row.identity == f.selected then f.page = math.ceil(i / pageSize); break end end
    end
    f.liveSelection = live ~= nil or f.liveSelection and queued > 0
    f.page = math.max(1, math.min(pages, f.page))
    f.current = nil
    for i = (f.page - 1) * pageSize + 1, math.min(count, f.page * pageSize) do
        local row = rows[i]
        if row.identity == f.selected then f.current = row; break end
    end
    if not f.current then f.current = rows[(f.page - 1) * pageSize + 1]; f.selected = f.current and f.current.identity end
    for i, button in ipairs(f.rows) do
        local row = rows[(f.page - 1) * pageSize + i]
        button:SetShown(row ~= nil); button.identity = row and row.identity; button.data = row
        if de then button:EnableMouseWheel(wheel and FP.ahOpen and row ~= nil) end
        if row then
            button.icon:SetTexture(FP.ItemIcon(row.itemID, row.link))
            FP.PaintRow(button, f.selected == row.identity, i)
            button.name:SetText(row.name)
            button.status:SetText(f.pause and i == 1 and FP.ColorText("Verified / 1 at this price", "positive") or
                (de and not row.liveScan and (row.estimate.floor and "Conservative / " or "Estimated / ") or "") .. FP.VendorDealStatus(row))
            button.cost:SetText(FP.CostText(row.unit))
            button.available:SetText((row.liveScan and "Found: " or "At price: ") .. availableText(row))
            button.vendor:SetText(FP.MoneyText(de and row.estimate.net or row.unitVendor, de and "estimate" or "price"))
            button.profit:SetText(FP.ProfitText(de and row.averageProfit or row.unitProfit))
            if de then
                button.profit100:SetText(wheel and FP.ProfitPercent(FP.DisenchantReturnPercent(row.averageProfit, row.unit)) or
                    FP.ProfitText(row.profit100))
            end
        end
    end
    f.previous:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages)
    f.pages:SetText("Page " .. f.page .. " / " .. pages .. " / available gold " .. FP.MoneyText(FP.Call(GetMoney)))
    local row = f.current
    if row and de then
        local note = stackNote(row)
        f.details:SetText("Buyout / item: " .. FP.CostText(row.unit) .. " / DE net: " .. FP.MoneyText(row.estimate.net, "estimate") ..
            "\nAvg profit / DE: " .. FP.ProfitText(row.averageProfit) .. " / " .. FP.ProfitPercent(FP.DisenchantReturnPercent(row.averageProfit, row.unit)) ..
            "\nEst. profit / 100: " .. FP.ProfitText(row.profit100) .. " / same unit prices" ..
            "\n" .. (row.liveScan and FP.ColorText(row.cachedMaterials and "Live estimate / includes cached material prices." or
                "Live estimate / prices and quantities may change.", "warning") or
                note and FP.ColorText(note, "warning") or "Hover for yields. Buy checks current prices for your quantity."))
    elseif row then
        local note = stackNote(row)
        f.details:SetText("Buyout / item: " .. FP.CostText(row.unit) .. " / Vendor sale: " .. FP.MoneyText(row.unitVendor, "price") ..
            "\nProfit / item: " .. FP.ProfitText(row.unitProfit) .. " / " .. FP.ProfitPercent(row.unitProfit / row.unit * 100) ..
            "\nCheapest purchase: " .. FP.CostText(row.minimumCost) ..
            "\n" .. (row.liveScan and FP.ColorText("Live result / more listings may be found.", "warning") or
                note and FP.ColorText(note, "warning") or "Choose a quantity and Buy to review current listings."))
    else
        f.details:SetText(live and "Looking for deals. Matches appear here as listings and prices are read." or
            not db and (de and "Scan equipment to find deals." or "Scan the full AH to find deals.") or
            (count == 0 and "No deals match. Recheck deals to refresh known items, or clear the filters." or "Select an item."))
    end
    f.find:SetEnabled(FP.ahOpen and not busy and row ~= nil)
    f.checkSelected:SetEnabled(FP.ahOpen and not running and not busy and row ~= nil)
    do
        if f.buyIdentity ~= (row and row.identity) then
            f.buyIdentity = row and row.identity;f.buyQuantity:SetText("1")
        end
        local quantity = FP.DealBuyQuantity(f.buyQuantity:GetText())
        f.buy:SetEnabled(FP.ahOpen and not f.capError and not busy and not FP.Call(InCombatLockdown) and row ~= nil and quantity ~= nil)
        if not quantity and row then f.status:SetText("Enter a whole buy quantity from 1 to " .. FP.dealBuyLimit .. ".") end
    end
end

function FP.DisenchantDealsVisible()
    local host = AuctionHouseFrame and AuctionHouseFrame.ForeverProfitDeals
    local embedded = host and host.disenchant
    local standalone = FP.frame and FP.frame.disenchantDeals
    return embedded and embedded:IsVisible() or standalone and standalone:IsVisible()
end

function FP.VisibleDisenchantWheelTop()
    local host = AuctionHouseFrame and AuctionHouseFrame.ForeverProfitDeals
    local embedded = host and host.disenchant
    local panel = embedded and embedded:IsVisible() and embedded or FP.frame and FP.frame.disenchantDeals
    if panel and panel:IsVisible() and not panel.capError and not panel.cap:HasFocus() and
        not panel.returnError and not panel.minReturn:HasFocus() then
        return panel.topDeal, panel.wheelCandidate
    end
end

function FP.RefreshVendorDealsUI()
    if FP.frame then refresh(FP.frame.deals); refresh(FP.frame.disenchantDeals) end
    local host = AuctionHouseFrame and AuctionHouseFrame.ForeverProfitDeals
    if host then refresh(host.vendor); refresh(host.disenchant) end
end
