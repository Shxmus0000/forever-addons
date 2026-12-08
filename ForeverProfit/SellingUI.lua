local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted

local function potentialHelp(parent, label)
    local help = CreateFrame("Frame", nil, parent)
    help:SetAllPoints(label); help:EnableMouse(true)
    help:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, "Potential auction proceeds",
            FP.PotentialPayoutText(FP.PotentialPayoutTotal()) ..
            "\nIf all this character's active listings sell at their listed buyout, after your AH cut setting and including known deposit refunds." ..
            "\nBid-only listings use the displayed bid amount. Unpriced listings are excluded; + refunds means some deposits were not recorded." ..
            "\nUnsold items are not money on its way. Sold payments and gold last seen in your mailbox are shown separately.")
    end)
    help:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    return help
end

local function combinedHelp(parent, label)
    local help = CreateFrame("Frame", nil, parent)
    help:SetAllPoints(label); help:EnableMouse(true)
    help:SetScript("OnEnter", function(self)
        local total = parent.payoutTotals
        if not total then return end
        FP.ShowHelpTooltip(self, "Combined potential gold",
            FP.PotentialPayoutText(total.potential) .. "\n" .. FP.PayoutTotalText(total.incoming) ..
            "\n" .. FP.MailboxGoldText(false, total.mailbox) .. "\n" .. FP.BagGoldText(total) ..
            "\nCombined = potential on way + money on its way + gold ready in the mailbox." ..
            "\nTotal incl. bags = Combined + this character's carried gold. Bag items and alt gold are not included." ..
            "\nThese estimates assume active listings sell. Partial totals add only known amounts; cached data is last seen. Unrecorded deposit refunds are extra.")
    end)
    help:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    return help
end

local function renderPayoutTotals(panel, incoming, mailbox, refreshPotential)
    -- Reuse unsold prices during clock/money redraws. A new owned-list revision
    -- must replace them before adding new sold payouts, including partial sales.
    if refreshPotential or not panel.potentialAmounts or panel.potentialOwnedRevision ~= FP.listed.ownedRevision then
        panel.potentialAmounts = FP.PotentialPayoutTotal()
        panel.potentialOwnedRevision = FP.listed.ownedRevision
    end
    local compact = panel.payoutCompact
    local total = FP.CombinedPayoutTotal(panel.potentialAmounts, incoming, mailbox)
    panel.payoutTotals = total
    panel.potentialTotal:SetText(FP.PotentialPayoutText(total.potential, compact))
    if compact then panel.status:SetText(FP.PayoutTotalText(incoming, true) .. "\n" .. FP.MailboxGoldText(true, mailbox))
    else
        panel.payoutTotal:SetText(FP.PayoutTotalText(incoming))
        panel.mailboxTotal:SetText(FP.MailboxGoldText(false, mailbox))
    end
    panel.bagTotal:SetText(FP.BagGoldText(total))
    panel.combinedTotal:SetText(FP.CombinedPayoutText(total))
    panel.withBagsTotal:SetText(FP.CombinedPayoutText(total, true))
end

function FP.OpenSellSettingsView()
    local f = FP.sellSettingsFrame
    if not f then
        f = FP.Dialog("Selling and listed-auction settings", 580, 576); FP.sellSettingsFrame = f
        FP.CreateSectionTabs(f, "settings", 18, -48, "selling")
        f.inputs = {}
        local fields = {{"No competitors: history markup (%)", "noCompetitionMargin", 500},
            {"Hold below history (%)", "holdPercent", 100}, {"Cheap outliers: maximum items to skip", "skipCheapCount", 100},
            {"Cheap outliers: minimum price gap (%)", "skipGapPercent", 500},
            {"Items: warning above competing auctions", "itemWarn", 1000}, {"Items: high alert above auctions", "itemHigh", 1000},
            {"Commodities: warning above cheaper share (%)", "commodityWarn", 100},
            {"Commodities: high alert above share (%)", "commodityHigh", 100}}
        for i, spec in ipairs(fields) do
            FP.Label(f, spec[1], 18, -92 - (i - 1) * 34, 425)
            f.inputs[spec[2]] = FP.Entry(f, 456, -84 - (i - 1) * 34, 90)
        end
        f.autoPrice = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        f.autoPrice:SetPoint("TOPLEFT", 14, -363); f.autoPrice:SetSize(28, 28)
        FP.Label(f, "Suggest prices in the native Sell form", 46, -371, 480)
        f.autoListed = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        f.autoListed:SetPoint("TOPLEFT", 14, -397); f.autoListed:SetSize(28, 28)
        FP.Label(f, "Refresh sold totals and listed prices every minute", 46, -405, 480)
        FP.Label(f, "Every cheaper listing stays visible. Thresholds change colour and sorting.\nPrice suggestions preserve prices you type. Posting uses Blizzard's buttons.", 18, -443, 530, nil, muted)
        f.error = FP.Label(f, "", 18, -491, 530)
        FP.Button(f, "Save", 407, -525, 140, function()
            local values = {}
            for _, spec in ipairs(fields) do
                local n = tonumber(f.inputs[spec[2]]:GetText())
                if not n or n ~= n or n < 0 or n > spec[3] then f.error:SetText("Enter a number from 0 to " .. spec[3] .. " for " .. spec[1]); return end
                values[spec[2]] = math.floor(n)
            end
            if values.itemHigh < values.itemWarn or values.commodityHigh < values.commodityWarn then
                f.error:SetText("High-alert thresholds must be at least the warning thresholds."); return
            end
            for name, value in pairs(values) do FP.db.sellSettings[name] = value end
            FP.db.sellSettings.autoPrice = f.autoPrice:GetChecked() == true
            FP.db.sellSettings.autoListed = f.autoListed:GetChecked() == true
            FP.listed.paused, FP.listed.nextCheck = false, 0
            f:Hide(); FP.Refresh()
        end)
    end
    for name, field in pairs(f.inputs) do field:SetText(tostring(FP.db.sellSettings[name])) end
    f.autoPrice:SetChecked(FP.db.sellSettings.autoPrice); f.autoListed:SetChecked(FP.db.sellSettings.autoListed)
    f.error:SetText(""); f:Show()
end

function FP.OpenAuctionSelling(mode)
    if not FP.ahOpen or not FP.AttachAuctionUI() then return false end
    local panel = AuctionHouseFrame.ForeverProfitSelling
    panel.mode, panel.page, panel.selected = mode or "inventory", 1, nil
    AuctionHouseFrame:SetDisplayMode(FP.sellingMode)
    if panel.mode == "listed" or FP.listed.ownedReady ~= true then FP.listed.needOwned = true; FP.RefreshOwnedAuctions() end
    FP.Refresh(); return true
end

local function listedColour(state)
    if state.payout then return "|cff8cdaa0" .. state.payout.status .. "|r" end
    local colour = state.severity < 0 and "muted" or "positive"
    if (state.cheaper or 0) > 0 then
        colour = state.severity >= 2 and "negative" or (state.severity == 1 and "warning" or "heading")
    end
    return FP.ColorText(state.status, colour)
end

function FP.CreateSellingPanel(ah, embedded)
    local f = CreateFrame("Frame", nil, ah, "BackdropTemplate")
    f:SetSize(784, 472); FP.Background(f)
    f.mode, f.page = "inventory", 1
    f.embedded = embedded
    f.title = FP.PageTitle(f, "Selling tools", "selling")
    FP.Surface(f, 10, -86, 206, 64)
    FP.Surface(f, 220, -86, 550, 64)
    FP.Surface(f, 12, -151, 446, 21, "header")
    FP.Surface(f, 470, -151, 300, 275)
    FP.Surface(f, 10, -426, 762, 40, "header")
    f.cancelActive = FP.Button(f, "Cancel all active", 576, -5, 194, function() FP.ShowCancelAll(nil, true) end)
    f.cancelActive:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, "Cancel all active auctions",
            "Review all this character's active auctions across every page and item type, including auctions hidden by the current view. The review shows fees and recorded deposits lost. Sold listings are excluded.")
    end)
    f.cancelActive:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    f.inventory = FP.TabButton(f, "Items in bags", 12, -39, 130, function() FP.ShowSellingTools("inventory") end)
    f.listed = FP.TabButton(f, "Listed auctions", 150, -39, 135, function() FP.ShowSellingTools("listed") end)
    f.scan = FP.Button(f, "Scan prices", 294, -39, 131, function()
        FP.listed.paused = false
        if f.mode == "listed" then FP.StartListedScan(false) else FP.StartSellingScan() end
    end)
    f.stop = FP.Button(f, "Stop", 434, -39, 74, function()
        if FP.CancelBatchBusy() then FP.StopCancelBatch() else FP.CancelScan() end
    end)
    FP.Button(f, "Selling settings", 517, -39, 136, FP.ShowSellSettings)
    f.refreshOwned = FP.Button(f, "Refresh list", 662, -39, 108, function() FP.RefreshOwnedAuctions(); FP.Refresh() end)
    f.status = FP.Label(f, "", 12, -72, 756, nil, muted)
    f.status:SetWordWrap(false)
    f.showIgnored = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.showIgnored:SetPoint("TOPLEFT", 10, -96); f.showIgnored:SetSize(26, 26)
    f.ignoredLabel = FP.Label(f, "Show ignored items", 41, -104, 170)
    f.showIgnored:SetScript("OnClick", function(self)
        FP.db.sellSettings[f.mode == "listed" and "payoutsOnly" or "showIgnored"] = self:GetChecked() == true
        f.page, f.selected = 1, nil; FP.Refresh()
    end)
    f.summary = FP.Label(f, "", 224, -88, 540, nil, muted)
    f.potentialTotal = FP.Label(f, "", 224, -104, 540, nil, gold); f.potentialTotal:SetWordWrap(false)
    f.potentialHelp = potentialHelp(f, f.potentialTotal)
    f.payoutTotal = FP.Label(f, "", 224, -121, 540, nil, gold); f.payoutTotal:SetWordWrap(false)
    f.mailboxTotal = FP.Label(f, "", 224, -138, 540, nil, gold); f.mailboxTotal:SetWordWrap(false)
    f.bagTotal = FP.Label(f, "", 12, -130, 205, nil, gold); f.bagTotal:SetWordWrap(false)
    FP.Label(f, "ITEM / STATUS", 18, -155, 295, nil, gold)
    f.column = FP.Label(f, "VALUE / QUANTITY", 315, -155, 145, nil, gold)
    f.rows = {}
    for i = 1, 7 do
        local row = CreateFrame("Button", nil, f); row:SetPoint("TOPLEFT", 12, -176 - (i - 1) * 31); row:SetSize(446, 30)
        FP.StyleRow(row, i)
        row.icon = FP.CreateItemIcon(row, 26, 6, -3)
        row.name = FP.Label(row, "", 38, -2, 262); row.name:SetWordWrap(false)
        row.state = FP.Label(row, "", 38, -18, 262, nil, muted); row.state:SetWordWrap(false)
        row.value = FP.Label(row, "", 303, -7, 138); row.value:SetWordWrap(false)
        row:SetScript("OnClick", function() f.selected = row.identity; FP.Refresh() end)
        f.rows[i] = row
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    f.detailScroll = scroll
    scroll:SetPoint("TOPLEFT", 478, -155); scroll:SetSize(274, 235)
    f.content = CreateFrame("Frame", nil, scroll); f.content:SetSize(274, 235); scroll:SetScrollChild(f.content)
    f.details = FP.Label(f.content, "", 0, 0, 270); f.details:SetSpacing(3)
    f.primary = FP.Button(f, "Prepare sale", 478, -399, 134, function()
        if not f.current then return end
        if f.mode == "listed" then FP.CancelOwnedAuction(f.current.auction.auctionID)
        else FP.OpenSaleItem(f.current.identity) end
    end)
    FP.Emphasize(f.primary); FP.Emphasize(f.cancelActive, "negative")
    f.secondary = FP.Button(f, "Ignore", 622, -399, 143, function()
        if not f.current then return end
        if f.mode == "listed" then
            local state = f.current
            if FP.IsSoldAuction(state.auction) then return end
            FP.FindCompetition(state.auction.itemKey, state.unit, true)
        else
            FP.db.sellIgnored[f.current.identity] = not f.current.ignored or nil; FP.Refresh()
        end
    end)
    f.cancelAll = FP.Button(f, "Cancel all", 478, -399, 134, function()
        if FP.CancelBatchBusy() then FP.StopCancelBatch()
        elseif f.current then FP.ShowCancelAll(f.current.auction) end
    end)
    f.cancelContinue = FP.Button(f, "Continue", 622, -399, 143, FP.ContinueCancelBatch)
    f.prev = FP.Button(f, "Previous", 12, -401, 100, function() f.page = f.page - 1; FP.Refresh() end)
    f.pages = FP.Label(f, "", 126, -408, 200)
    f.next = FP.Button(f, "Next", 352, -401, 100, function() f.page = f.page + 1; FP.Refresh() end)
    f.combinedTotal = FP.Label(f, "", 12, -430, 370, nil, gold); f.combinedTotal:SetWordWrap(false)
    f.withBagsTotal = FP.Label(f, "", 400, -430, 370, nil, gold); f.withBagsTotal:SetWordWrap(false)
    f.combinedHelp, f.withBagsHelp = combinedHelp(f, f.combinedTotal), combinedHelp(f, f.withBagsTotal)
    f.footer = FP.Label(f, "Prices are estimates. Buy, post and confirm cancellations using Blizzard's controls.", 12, -448, 755, nil, muted)
    f:SetScript("OnShow", function() FP.RefreshSellingUI() end)
    return f
end

local function saleDetails(row)
    if not row then return "Select an item to see prices and selling advice." end
    return table.concat({"|cffdfb66b" .. FP.ItemLabel(row.itemID) .. "|r", row.count .. " in bags", row.essenceAdvice or row.advice,
        (row.reason or "") .. (row.essence and ("\n\n" .. FP.EssenceSaleDetails(row.essence)) or ""),
        "", "Suggested price / item: " .. FP.MoneyText(row.price), "Vendor / item: " .. FP.MoneyText(row.vendor),
        "Disenchant / item (estimate): " .. FP.MoneyText(row.disenchant and row.disenchant.net, "estimate"),
        "Vendor total: " .. FP.MoneyText(row.vendorTotal), "AH first sale: " .. FP.MoneyText(row.firstNet),
        "Deposit / all items: " .. FP.CostText(row.deposit), FP.DurationName(FP.db.settings.duration),
        "AH after " .. FP.db.settings.failedListings .. " failed listing(s): " .. FP.MoneyText(row.net),
        "History / item: " .. FP.MoneyText(row.baseline) .. " (" .. row.samples .. " observations)",
        "", FP.DisenchantDetails(row.disenchant, row.disenchantReason),
        "", "Prepare sale opens the native form. Review quantity, duration and price before posting."}, "\n")
end

local function listedDetails(state)
    if not state then return "Select an auction. Scan to compare its price with current competitors." end
    local row = state.auction
    if state.payout then return FP.PayoutDetails(row, state.payout) end
    local lines = {"|cffdfb66b" .. FP.ItemLabel(row.itemKey.itemID) .. "|r", "Auction " .. row.auctionID .. " / quantity " .. row.quantity, state.status}
    if state.checkReason then lines[#lines + 1] = FP.ColorText(state.checkReason, "warning") end
    if state.newLower then lines[#lines + 1] = FP.ColorText("New lower price since the previous check.", "warning") end
    lines[#lines + 1] = "Your price / item: " .. FP.MoneyText(state.unit)
    lines[#lines + 1] = "Lowest competitor: " .. FP.MoneyText(state.lowest)
    if state.cheaper then
        lines[#lines + 1] = state.cheaper .. " cheaper units / " .. state.auctions .. " listing rows"
        lines[#lines + 1] = string.format("Cheaper share: %.1f%% / same-price units: %d", state.percent, state.equal)
    end
    if (state.moreCheaper or 0) > 0 then lines[#lines + 1] = FP.ColorText("Cheaper quantity: +" .. state.moreCheaper .. " since previous check.", "warning") end
    if (state.moreEqual or 0) > 0 then lines[#lines + 1] = FP.ColorText("Same-price quantity: +" .. state.moreEqual .. " since previous check.", "warning") end
    lines[#lines + 1] = state.age and ("Checked " .. math.max(0, state.age) .. " seconds ago") or "No complete current check"
    lines[#lines + 1] = row.timeLeftSeconds and ("Time left: " .. math.ceil(row.timeLeftSeconds / 60) .. " minutes") or "Time left: client band " .. tostring(row.timeLeft or "unknown")
    local cost = FP.ahOpen and FP.Call(C_AuctionHouse.GetCancelCost, row.auctionID)
    lines[#lines + 1] = "Additional cancellation cost: " .. FP.CostText(cost)
    lines[#lines + 1] = "Cancelling also loses the original deposit. Items return by mail; collect them before relisting."
    lines[#lines + 1] = "Same-price listings are shown separately; this does not predict the order of future sales."
    local essence = FP.EssenceSaleComparison(row.itemKey.itemID, row.quantity)
    if essence then
        lines[#lines + 1] = "\n" .. FP.EssenceSaleDetails(essence)
        lines[#lines + 1] = "Listed items must be cancelled and collected before conversion."
    end
    return table.concat(lines, "\n")
end

function FP.RenderSellingTools(f)
    local listed = f.mode == "listed"
    f.inventory:SetSelected(not listed); f.listed:SetSelected(listed)
    local rows = listed and FP.ListedAuctionRows() or FP.SellingInventory()
    local listedCount, soldCount, undercuts = #rows, 0, 0
    if listed then
        local filtered = {}
        for _, row in ipairs(rows) do
            if row.payout then soldCount = soldCount + 1 end
            if (row.cheaper or 0) > 0 then undercuts = undercuts + 1 end
            if not FP.db.sellSettings.payoutsOnly or row.payout then filtered[#filtered+1] = row end
        end
        rows = filtered
    end
    local pages = math.max(1, math.ceil(#rows / 7)); f.page = math.max(1, math.min(f.page, pages))
    f.pages:SetText(#rows .. " items / page " .. f.page .. " of " .. pages)
    f.prev:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages)
    f.showIgnored:Show(); f.ignoredLabel:Show()
    f.ignoredLabel:SetText(listed and "Sold payouts only" or "Show ignored items")
    f.showIgnored:SetChecked(listed and FP.db.sellSettings.payoutsOnly or (not listed and FP.db.sellSettings.showIgnored))
    f.column:SetText(listed and "PRICE / PAYOUT" or "VALUE / QUANTITY")
    f.scan:SetText(listed and "Check undercuts" or "Scan bag prices")
    local cancelling = FP.CancelBatchBusy()
    f.cancelActive:SetShown(listed); f.cancelActive:SetEnabled(listed and FP.CanReviewCancelAllActive())
    f.scan:SetEnabled(FP.ahOpen and not FP.scanner.job and not cancelling and not (listed and FP.listed.awaitOwned))
    f.stop:SetEnabled(FP.scanner.job ~= nil or cancelling)
    f.refreshOwned:Show(); f.refreshOwned:SetEnabled(FP.ahOpen and not FP.DealBuyBusy() and (not cancelling or FP.cancelBatch.paused))
    f.status:SetText(not FP.ahOpen and "Visit the auction house to scan, post or cancel auctions. Prices and mail totals are cached." or cancelling and FP.cancelNotice or (listed and FP.listed.awaitOwned and "Refreshing your current listed auctions...") or
        (FP.scanner.job and FP.scanner.message) or (listed and FP.cancelNotice) or FP.scanner.message)
    f.current = nil
    for _, row in ipairs(rows) do
        if (listed and (row.listingID or row.auction.auctionID) or row.identity) == f.selected then f.current = row end
    end
    if not f.current then f.current = rows[(f.page - 1) * 7 + 1]; f.selected = f.current and (listed and (f.current.listingID or f.current.auction.auctionID) or f.current.identity) end
    if listed then f.summary:SetText(undercuts .. " undercut / " .. soldCount .. " sold / " .. listedCount .. " listings")
    else
        local vendor, auction = FP.BagValueLabels()
        f.summary:SetText(vendor .. "     " .. auction)
    end
    renderPayoutTotals(f, FP.SoldPayoutTotal(true), FP.MailboxGold(), true)
    for i, frame in ipairs(f.rows) do
        local row = rows[(f.page - 1) * 7 + i]; frame:SetShown(row ~= nil)
        frame.data = row
        if row then
            frame.identity = listed and (row.listingID or row.auction.auctionID) or row.identity
            frame.icon:SetTexture(FP.ItemIcon(listed and row.auction.itemKey.itemID or row.itemID, listed and row.auction.itemLink or row.link))
            FP.PaintRow(frame, frame.identity == f.selected, i)
            frame.name:SetText(FP.ItemName(listed and row.auction.itemKey.itemID or row.itemID) ..
                (listed and (" x" .. row.auction.quantity) or ""))
            frame.state:SetText(row.payout and ("|cff8cdaa0Sold #" .. row.auction.auctionID .. "|r") or (listed and listedColour(row) or row.essenceAdvice or row.advice))
            frame.value:SetText(row.payout and row.payout.short or (listed and FP.MoneyText(row.unit) or (FP.MoneyText(row.value) .. " / " .. row.count)))
        end
    end
    f.details:SetText(listed and not f.current and FP.db.sellSettings.payoutsOnly and
        "No sold payouts in the current auction list. Use Refresh list to check for newly sold listings." or
        (listed and listedDetails(f.current) or saleDetails(f.current)))
    f.footer:SetText("Combined = potential + on way + mailbox. Total incl. bags adds carried gold. Estimates include unsold auctions.")
    local detailHeight, actionY = listed and 205 or 235, listed and -369 or -399
    f.detailScroll:SetHeight(detailHeight); f.content:SetHeight(math.max(detailHeight, f.details:GetStringHeight() + 12))
    f.primary:ClearAllPoints(); f.primary:SetPoint("TOPLEFT", 478, actionY)
    f.secondary:ClearAllPoints(); f.secondary:SetPoint("TOPLEFT", 622, actionY)
    local sold = f.current and f.current.payout ~= nil
    f.primary:SetText(listed and (sold and "Sold" or "Cancel auction") or "Prepare sale")
    f.secondary:SetText(listed and (sold and "Collect at mailbox" or "View competitors") or (f.current and f.current.ignored and "Unignore" or "Ignore"))
    f.primary:SetEnabled(FP.ahOpen and not cancelling and f.current ~= nil and (not listed or (not FP.IsSoldAuction(f.current.auction) and FP.Call(C_AuctionHouse.CanCancelAuction, f.current.auction.auctionID) == true)))
    f.secondary:SetEnabled(not cancelling and f.current ~= nil and not sold and (not listed or FP.ahOpen))
    f.cancelAll:SetShown(listed and (not sold or cancelling)); f.cancelAll:SetText(cancelling and "Stop cancelling" or "Cancel this item")
    f.cancelAll:SetEnabled(cancelling or (listed and f.current ~= nil and not sold and FP.CancelAllPlan(f.current.auction) ~= nil))
    f.cancelContinue:SetShown(listed and cancelling and FP.cancelBatch.paused == true)
    f.cancelContinue:SetEnabled(FP.listed.ownedReady == true and not FP.Call(InCombatLockdown) and
        FP.Call(C_AuctionHouse.HasFullOwnedAuctionResults) == true)
end

local SIDE_WIDTH, SIDE_ROW_HEIGHT, SIDE_ROWS = 344, 34, 16
local adviceRole = {Auction = "positive", Vendor = "heading", Disenchant = "estimate", Keep = "price",
    Hold = "warning", Ignored = "muted", ["Scan needed"] = "warning", ["Check fees"] = "warning"}
local bagFilters = {{"all", "All items"}, {"Auction", "Auction"}, {"Vendor", "Vendor"}, {"Disenchant", "Disenchant"},
    {"Keep", "Keep"}, {"Hold", "Hold"}, {"missing", "Needs data"}, {"Ignored", "Ignored"}}
local auctionFilters = {{"all", "All auctions"}, {"undercut", "Undercut"}, {"sold", "Sold"}}

local function sideIdentity(row, listed)
    return listed and (row.listingID or row.auction.auctionID) or row.identity
end

local function sideUnitValue(row, listed)
    if listed then return row.unit end
    if row.advice == "Vendor" then return row.vendor end
    if row.advice == "Disenchant" then return row.disenchant and row.disenchant.net end
    return row.price or row.vendor
end

local function sideTooltip(frame, row, listed)
    if not row or not GameTooltip then return end
    local lines = {}
    local expanded = FP.Call(IsShiftKeyDown) == true
    if listed and expanded then
        lines = FP.TooltipFromText(listedDetails(row))
    elseif listed then
        FP.TooltipSection(lines, FP.ItemLabel(row.auction.itemKey.itemID))
        FP.TooltipNote(lines, row.status, "body")
        if row.unit then FP.TooltipRow(lines, "Your price / item", FP.MoneyText(row.unit)) end
        if row.lowest then FP.TooltipRow(lines, "Lowest competitor", FP.MoneyText(row.lowest)) end
        FP.TooltipNote(lines, row.checkReason, "warning")
    else
        FP.TooltipSection(lines, FP.ItemLabel(row.itemID, nil, row.link))
        FP.TooltipRow(lines, "Selling advice", FP.ColorText(row.essenceAdvice or row.advice, adviceRole[row.advice]))
        FP.TooltipNote(lines, row.reason)
        if row.price then FP.TooltipRow(lines, "AH / item", FP.MoneyText(row.price)) end
        if row.vendor and (expanded or row.advice == "Vendor") then
            FP.TooltipRow(lines, "Vendor / item", FP.MoneyText(row.vendor, "vendor"))
        end
        if expanded then
            for _, line in ipairs(FP.EssenceTooltipLines(row.essence, true)) do lines[#lines + 1] = line end
        end
        if row.disenchant then
            local estimate, reason = FP.DisenchantEstimate(row.key, row.link, FP.DisenchantMarketPrice)
            local details = FP.DisenchantTooltipLines(estimate, reason, {compact = true, expanded = expanded})
            if details[1] then details[1].gap = true end
            for _, line in ipairs(details) do lines[#lines + 1] = line end
        end
        FP.TooltipNote(lines, row.count .. " in bags. Click to prepare the native Sell form.")
    end
    if not expanded and (listed or row.disenchant or row.essence) then FP.TooltipNote(lines, "Hold Shift for full breakdown.") end
    FP.ShowTooltip(frame, lines, "ANCHOR_LEFT")
end

local function sideRow(frame, row, listed, selected)
    frame.data = row; frame:SetShown(row ~= nil)
    if not row then return end
    local id = listed and row.auction.itemKey.itemID or row.itemID
    local facts = FP.ItemFacts((not listed and row.link) or id)
    frame.icon:SetTexture(FP.ItemIcon(id, not listed and row.link or nil, facts.icon))
    local r, g, b = FP.Call(C_Item and C_Item.GetItemQualityColor or GetItemQualityColor, facts.quality or 1)
    frame.name:SetText(facts.name or FP.ItemName(id)); frame.name:SetTextColor(r or 1, g or 1, b or 1)
    frame.quantity:SetText("x" .. (listed and row.auction.quantity or row.count))
    frame.price:SetText(FP.MoneyText(sideUnitValue(row, listed), not listed and row.advice == "Disenchant" and "estimate" or "price"))
    frame.advice:SetText(listed and (row.payout and FP.ColorText(row.payout.short, "positive") or listedColour(row)) or
        FP.ColorText(row.essenceAdvice or row.advice, adviceRole[row.advice]))
    FP.PaintRow(frame, selected, frame.index)
end

function FP.RenderSellSideRows(side)
    local rows = side.filtered or {}
    local maximum = math.max(0, #rows - side.visibleRows)
    side.offset = math.floor(math.max(0, math.min(side.offset or 0, maximum)) + .5)
    side.binding = true
    side.scrollbar:SetMinMaxValues(0, maximum); side.scrollbar:SetValue(side.offset)
    side.scrollbar:SetShown(maximum > 0); side.binding = nil
    for index, frame in ipairs(side.rows) do
        local row = index <= side.visibleRows and rows[side.offset + index] or nil
        sideRow(frame, row, side.isListed, row and sideIdentity(row, side.isListed) == side.selected)
    end
    side.empty:SetShown(#rows == 0)
    side.empty:SetText(side.filter == "all" and (side.isListed and "No auctions to display." or "No auctionable items in your bags.") or
        "No items match this filter.\nChoose Filters to show all items.")
end

function FP.FilterSellSide(side)
    local filtered, total = {}, 0
    for _, row in ipairs(side.sourceRows or {}) do
        local match
        if side.isListed then
            match = side.filter == "all" or (side.filter == "undercut" and (row.cheaper or 0) > 0) or (side.filter == "sold" and row.payout ~= nil)
        else
            match = (side.filter == "all" and (not row.ignored or FP.db.sellSettings.showIgnored)) or side.filter == row.advice or
                (side.filter == "missing" and (row.advice == "Scan needed" or row.advice == "Check fees"))
        end
        if match then filtered[#filtered + 1] = row; total = total + (row.value or 0) end
    end
    side.filtered = filtered
    side.total:SetText(side.isListed and (#filtered .. " listed auctions") or (#filtered .. " shown / advice value: " .. FP.MoneyText(total)))
    if not side.isListed then
        local vendor, auction = FP.BagValueLabels()
        side.vendorValue:SetText(vendor); side.auctionValue:SetText(auction)
    end
    side.filters:SetText(side.filter == "all" and "Filters" or "Filters *")
    FP.RenderSellSideRows(side)
end

local function createSellSide(ah)
    local side = CreateFrame("Frame", nil, ah, "BackdropTemplate")
    side:SetSize(SIDE_WIDTH, ah:GetHeight()); side:SetPoint("TOPLEFT", ah, "TOPRIGHT", 10, 0)
    side:SetClampedToScreen(true); FP.WindowBackground(side)
    side.offset, side.filter, side.visibleRows = 0, "all", 10
    side.title = FP.PageTitle(side, "Forever Profit", "logo", 194)
    side.filters = FP.Button(side, "Filters", 246, -10, 86, function() side.filterMenu:SetShown(not side.filterMenu:IsShown()) end)
    side.activity = FP.Label(side, "", 12, -42, 320, nil, muted); side.activity:SetWordWrap(false)
    FP.Label(side, "ITEM / QUANTITY", 12, -63, 205, nil, gold)
    local heading = FP.Label(side, "UNIT VALUE", 220, -63, 96, nil, gold); heading:SetJustifyH("RIGHT")
    side.empty = FP.Label(side, "", 16, -106, 296, nil, muted)
    side.rows = {}
    for i = 1, SIDE_ROWS do
        local row = CreateFrame("Button", nil, side)
        row.index = i; row:SetPoint("TOPLEFT", 10, -84 - (i - 1) * SIDE_ROW_HEIGHT); row:SetSize(310, SIDE_ROW_HEIGHT - 1)
        row.background = row:CreateTexture(nil, "BACKGROUND"); row.background:SetAllPoints()
        row.bg = row.background; FP.StyleRow(row, i)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(28, 28); row.icon:SetPoint("TOPLEFT", 3, -2); row.icon:SetTexCoord(.07, .93, .07, .93)
        row.name = FP.Label(row, "", 38, -1, 164); row.name:SetWordWrap(false)
        row.quantity = FP.Label(row, "", 38, -17, 94, nil, muted)
        row.price = FP.Label(row, "", 204, -1, 102); row.price:SetJustifyH("RIGHT"); row.price:SetWordWrap(false)
        row.advice = FP.Label(row, "", 138, -17, 168); row.advice:SetJustifyH("RIGHT"); row.advice:SetWordWrap(false)
        row:SetScript("OnClick", function(self)
            local data = self.data; if not data then return end
            side.filterMenu:Hide()
            side.selected = sideIdentity(data, side.isListed)
            if side.isListed then
                FP.ShowSellingTools("listed")
                local tools = FP.frame and FP.frame:IsVisible() and FP.frame.selling or ah.ForeverProfitSelling
                if tools then tools.selected = side.selected; FP.Refresh() end
            else FP.OpenSaleItem(data.identity); FP.RenderSellSideRows(side) end
        end)
        row.fpShiftDetails = true
        row:SetScript("OnEnter", function(self) sideTooltip(self, self.data, side.isListed) end)
        row:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
        side.rows[i] = row
    end
    side.scrollbar = CreateFrame("Slider", nil, side, "BackdropTemplate")
    local slider = side.scrollbar
    slider:SetPoint("TOPLEFT", 326, -85); slider:SetWidth(8); slider:SetOrientation("VERTICAL")
    FP.Background(slider); slider:SetValueStep(1); slider:SetObeyStepOnDrag(true)
    local thumb = slider:CreateTexture(nil, "ARTWORK"); thumb:SetSize(8, 28); thumb:SetColorTexture(.72, .57, .32, 1); slider:SetThumbTexture(thumb)
    slider:SetScript("OnValueChanged", function(_, value)
        if not side.binding then side.offset = math.floor(value + .5); FP.RenderSellSideRows(side) end
    end)
    local function wheel(_, delta)
        side.offset = (side.offset or 0) - delta * 3; FP.RenderSellSideRows(side)
    end
    side:EnableMouseWheel(true); side:SetScript("OnMouseWheel", wheel)
    slider:EnableMouseWheel(true); slider:SetScript("OnMouseWheel", wheel)
    side.total = FP.Label(side, "", 12, 0, 320, nil, gold); side.total:SetWordWrap(false)
    side.vendorValue = FP.Label(side, "", 12, 0, 320)
    side.auctionValue = FP.Label(side, "", 12, 0, 320)
    side.potentialTotal = FP.Label(side, "", 12, 0, 320, nil, gold); side.potentialTotal:SetWordWrap(false)
    side.potentialHelp = potentialHelp(side, side.potentialTotal)
    side.status = FP.Label(side, "", 12, 0, 320, nil, muted); side.status:SetHeight(34); side.status:SetSpacing(2); side.status:SetWordWrap(false)
    side.payoutCompact = true
    side.bagTotal = FP.Label(side, "", 12, 0, 320, nil, gold); side.bagTotal:SetWordWrap(false)
    side.combinedTotal = FP.Label(side, "", 12, 0, 320, nil, gold); side.combinedTotal:SetWordWrap(false)
    side.withBagsTotal = FP.Label(side, "", 12, 0, 320, nil, gold); side.withBagsTotal:SetWordWrap(false)
    side.combinedHelp, side.withBagsHelp = combinedHelp(side, side.combinedTotal), combinedHelp(side, side.withBagsTotal)
    side.open = FP.Button(side, "Selling tools", 12, 0, 154, function() FP.ShowSellingTools(side.isListed and "listed" or "inventory") end)
    side.scan = FP.Button(side, "Scan prices", 176, 0, 156, function()
        if FP.scanner.job then FP.CancelScan(); return end
        FP.listed.paused = false
        if side.isListed then FP.StartListedScan(false) else FP.StartSellingScan() end
    end)
    side.filterMenu = CreateFrame("Frame", nil, side, "BackdropTemplate")
    local menu = side.filterMenu; menu:SetSize(320, 128); menu:SetPoint("TOPRIGHT", side, "TOPRIGHT", -12, -36)
    menu:SetFrameStrata("FULLSCREEN_DIALOG"); menu:EnableMouse(true); FP.Background(menu); menu.buttons = {}; menu:Hide()
    for index = 1, 8 do
        local button = FP.Button(menu, "", 8 + ((index - 1) % 2) * 155, -8 - math.floor((index - 1) / 2) * 29, 149, function(self)
            side.filter, side.offset = self.filter, 0; menu:Hide(); FP.FilterSellSide(side)
        end)
        menu.buttons[index] = button
    end
    menu:SetScript("OnShow", function()
        local choices = side.isListed and auctionFilters or bagFilters
        for i, button in ipairs(menu.buttons) do
            local choice = choices[i]; button:SetShown(choice ~= nil)
            if choice then button.filter = choice[1]; button:SetText((side.filter == choice[1] and "> " or "") .. choice[2]) end
        end
        menu:SetHeight(16 + math.ceil(#choices / 2) * 29)
    end)
    side:HookScript("OnHide", function() menu:Hide() end)
    local function resize(height, deferRows)
        side:SetHeight(height)
        local extra = side.isListed and 0 or 26
        side.visibleRows = math.max(1, math.min(SIDE_ROWS, math.floor((height - 262 - extra) / SIDE_ROW_HEIGHT)))
        side.vendorValue:SetShown(not side.isListed); side.auctionValue:SetShown(not side.isListed)
        slider:SetHeight(side.visibleRows * SIDE_ROW_HEIGHT - 4)
        for _, spec in ipairs({{side.vendorValue, 12, height - 200}, {side.auctionValue, 12, height - 185},
            {side.total, 12, height - 170}, {side.potentialTotal, 12, height - 151}, {side.status, 12, height - 132},
            {side.bagTotal, 12, height - 94}, {side.combinedTotal, 12, height - 75}, {side.withBagsTotal, 12, height - 56},
            {side.open, 12, height - 32}, {side.scan, 176, height - 32}}) do
            spec[1]:ClearAllPoints(); spec[1]:SetPoint("TOPLEFT", spec[2], -spec[3])
        end
        if not deferRows then FP.RenderSellSideRows(side) end
    end
    resize(ah:GetHeight())
    FP.RegisterLayoutPanel(side, "selling", "Selling inventory", ah, resize, 356)
    side.fpLayoutPanel.topOffset = 0
    return side
end

function FP.AttachSellingUI()
    local ah = AuctionHouseFrame
    if not ah or FP.nativeSellingAttached == ah then return end
    FP.nativeSellingAttached = ah
    local side = createSellSide(ah)
    ah.ForeverProfitSellSide = side
    for _, name in ipairs({"ItemSellFrame", "CommoditiesSellFrame"}) do
        local frame = ah[name]
        if frame and type(frame.UpdatePriceSelection) == "function" then
            local input = frame.PriceInput and frame.PriceInput.MoneyInputFrame
            for _, field in ipairs({"GoldBox", "SilverBox", "CopperBox"}) do
                if input and input[field] then
                    input[field]:HookScript("OnTextChanged", function(_, userInput)
                        if userInput then frame.fpPriceEdited = true; frame.fpUserAmount = frame.PriceInput:GetAmount() end
                    end)
                end
            end
            if frame.SetItem then
                hooksecurefunc(frame, "SetItem", function(self, location)
                    local guid = location and FP.Call(C_Item and C_Item.GetItemGUID, location)
                    if not guid or guid ~= self.fpItemGUID then self.fpPriceEdited, self.fpUserAmount = nil, nil end
                    self.fpItemGUID = guid
                end)
            end
            hooksecurefunc(frame, "UpdatePriceSelection", function(self)
                local location = self:GetItem()
                local guid = location and FP.Call(C_Item and C_Item.GetItemGUID, location)
                if guid ~= self.fpItemGUID then self.fpPriceEdited, self.fpUserAmount = nil, nil; self.fpItemGUID = guid end
                if self.fpPriceEdited and self.fpUserAmount ~= nil then
                    if self.PriceInput:GetAmount() ~= self.fpUserAmount then self.PriceInput:SetAmount(self.fpUserAmount) end
                    return
                end
                local key = location and FP.Call(C_AuctionHouse.GetItemKeyFromItem, location)
                local info = key and FP.DepositItemInfo(key)
                if info then
                    local observation = FP.ReadSearchResults(key, info.isCommodity)
                    if observation then FP.SaveObservation(observation); FP.ApplySaleSuggestion(self, false) end
                end
            end)
        end
    end
    local function hookList(list, sellFrame)
        if not list or type(list.OnEnterListLine) ~= "function" then return end
        hooksecurefunc(list, "OnEnterListLine", function(_, line, data)
            line.fpCompetition = data
            if line.fpDoubleClick then return end
            line.fpDoubleClick = true
            if sellFrame then
                line:HookScript("OnMouseDown", function() sellFrame.fpPriceEdited = true end)
                line:HookScript("OnClick", function() sellFrame.fpUserAmount = sellFrame.PriceInput:GetAmount() end)
            end
            line:HookScript("OnDoubleClick", function(self)
                local row = self.fpCompetition
                if row then
                    local key = row.itemKey or FP.ItemKey(row.itemID)
                    if key then FP.FindCompetition(key, row.unitPrice, row.containsOwnerItem) end
                end
            end)
        end)
    end
    hookList(ah.ItemSellList, ah.ItemSellFrame); hookList(ah.CommoditiesSellList, ah.CommoditiesSellFrame)
    if ah.AuctionsFrame then hookList(ah.AuctionsFrame.ItemList); hookList(ah.AuctionsFrame.CommoditiesList) end
end

function FP.RefreshSellingUI()
    if FP.frame and FP.frame.selling and FP.frame.selling:IsVisible() then FP.RenderSellingTools(FP.frame.selling) end
    local ah = AuctionHouseFrame
    if not FP.db or not ah or not ah:IsVisible() then return end
    if FP.frame and FP.frame:IsVisible() then
        if ah.ForeverProfitSellSide then FP.LayoutSetShown(ah.ForeverProfitSellSide, false) end
        return
    end
    local tools = ah.ForeverProfitSelling
    if tools and tools:IsVisible() then FP.RenderSellingTools(tools) end
    local side = ah.ForeverProfitSellSide
    if not side then return end
    local listed = FP.ListedViewVisible() and not (tools and tools:IsVisible())
    local selling = (ah.ItemSellFrame and ah.ItemSellFrame:IsVisible()) or (ah.CommoditiesSellFrame and ah.CommoditiesSellFrame:IsVisible())
    FP.LayoutSetShown(side, listed or selling)
    if not listed and not selling then return end
    if side.isListed ~= listed then
        side.filter, side.offset, side.selected = "all", 0, nil; side.filterMenu:Hide()
        side.isListed = listed
        side.fpLayoutPanel.resize(side:GetHeight(), true)
    end
    side.sourceRows = listed and FP.ListedAuctionRows() or FP.SellingInventory(true)
    side.activity:SetText(FP.scanner.job and FP.scanner.message or (listed and "Your listed auctions" or "Items in bags / selling advice"))
    if selling then
        for _, name in ipairs({"ItemSellFrame", "CommoditiesSellFrame"}) do
            local frame = ah[name]
            local location = frame and frame:IsVisible() and FP.Call(frame.GetItem, frame)
            local key = location and FP.Call(C_AuctionHouse.GetItemKeyFromItem, location)
            if key then side.selected = FP.KeyString(key) end
        end
    end
    renderPayoutTotals(side, FP.SoldPayoutTotal(true), FP.MailboxGold(), true)
    side.scan:SetEnabled(not FP.CancelBatchBusy() and not FP.DealBuyBusy())
    side.scan:SetText(FP.scanner.job and "Stop scan" or (listed and "Check undercuts" or "Scan prices"))
    FP.FilterSellSide(side)
end

-- Countdown ticks reuse displayed records. Rebuilding SellingInventory also
-- prices every learned recipe to protect reagents, which belongs on data updates.
function FP.RefreshPayoutClocks()
    local ah, main = AuctionHouseFrame, FP.frame
    local panels = {main and main.selling or false, ah and ah.ForeverProfitSelling or false}
    local incoming, mailbox
    local function totals()
        incoming = incoming or FP.SoldPayoutTotal(true)
        mailbox = mailbox or FP.MailboxGold()
    end
    for _, panel in ipairs(panels) do
        if panel and panel:IsVisible() then
            totals(); renderPayoutTotals(panel, incoming, mailbox)
            for _, frame in ipairs(panel.rows) do
                local row = frame.data
                if frame:IsVisible() and row and row.payout then
                    row.payout = FP.AuctionPayout(row.auction); frame.value:SetText(row.payout.short)
                end
            end
            if panel.current and panel.current.payout then
                panel.current.payout = FP.AuctionPayout(panel.current.auction)
                panel.details:SetText(listedDetails(panel.current))
                panel.content:SetHeight(math.max(panel.detailScroll:GetHeight(), panel.details:GetStringHeight() + 12))
            end
        end
    end
    local side = ah and ah.ForeverProfitSellSide
    if side and side:IsVisible() then
        totals(); renderPayoutTotals(side, incoming, mailbox)
        for _, button in ipairs(side.rows) do
            local row = button.data
            if button:IsVisible() and row and row.payout then
                row.payout = FP.AuctionPayout(row.auction)
                sideRow(button, row, true, sideIdentity(row, true) == side.selected)
            end
        end
    end
end
