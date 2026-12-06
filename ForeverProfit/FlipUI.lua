local _, FP = ...

function FP.CreateFlipPanel(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetSize(784, 472); FP.Background(f)
    f.page, f.lines, f.rows = 1, {}, {}
    FP.flipFrame = f
    FP.PageTitle(f, "Auction flips", "shopping")
    FP.Label(f, "Scan the whole auction house for buyouts below comparable listings.", 12, -41, 756, nil, FP.Palette.muted)
    f.scan = FP.Button(f, "Scan market", 12, -64, 120, function()
        f.message, FP.flipBatchMessage = nil, nil
        if not FP.StartFullScan() then f.message = FP.scanner.message end
        FP.RefreshFlipUI()
    end)
    FP.Label(f, "Budget (g)", 156, -71, 73)
    f.budget = FP.Entry(f, 233, -64, 83); f.budget:SetMaxLetters(14)
    f.arm = FP.Button(f, "Arm scroll buying", 326, -64, 156, function()
        local gold = tonumber(f.budget:GetText())
        if not FP.Positive(gold) or gold > 100000000 or math.floor(gold * 10000 + .5) == 0 then
            f.message = "Enter the total gold available for this queue."
        elseif FP.StartFlipBatch(f.rows, math.floor(gold * 10000 + .5)) then
            f.budget:ClearFocus(); f.message = nil
        else f.message = "Finish the current AH action or close its purchase helper first." end
        FP.RefreshFlipUI()
    end)
    f.status = FP.Label(f, "", 12, -103, 758, nil, FP.Palette.muted)
    FP.Surface(f, 10, -130, 762, 24, "header")
    for _, column in ipairs({{"ITEM", 18, 228}, {"QTY", 248, 42}, {"BUY COST", 300, 97},
        {"RESALE / ITEM", 408, 105}, {"EST. PROFIT", 524, 112}}) do
        FP.Label(f, column[1], column[2], -136, column[3], nil, FP.Palette.heading)
    end
    for i = 1, 7 do
        local line = CreateFrame("Button", nil, f)
        f.lines[i] = line
        line:SetPoint("TOPLEFT", 12, -156 - (i - 1) * 37); line:SetSize(760, 36)
        FP.StyleRow(line, i)
        line.icon = line:CreateTexture(nil, "ARTWORK"); line.icon:SetPoint("TOPLEFT", 6, -5); line.icon:SetSize(26, 26)
        line.name = FP.Label(line, "", 38, -4, 190); line.name:SetWordWrap(false)
        line.variant = FP.Label(line, "", 38, -21, 190, "GameFontDisableSmall", FP.Palette.muted)
        line.quantity = FP.Label(line, "", 236, -11, 42)
        line.cost = FP.Label(line, "", 288, -11, 97); line.cost:SetWordWrap(false)
        line.resale = FP.Label(line, "", 396, -11, 105); line.resale:SetWordWrap(false)
        line.profit = FP.Label(line, "", 512, -11, 112); line.profit:SetWordWrap(false)
        line.review = FP.Button(line, "Review", 646, -6, 106, function()
            if line.offer then FP.StartFlipAuctionBuy(line.offer, FP.Call(GetMoney), true) end
            FP.RefreshFlipUI()
        end)
        line:SetScript("OnEnter", function(self)
            if not GameTooltip or not self.offer then return end
            local key = self.offer.key
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetItemKey then GameTooltip:SetItemKey(key.itemID, key.itemLevel, key.itemSuffix, key.battlePetSpeciesID)
            else GameTooltip:SetItemByID(key.itemID) end
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    f.pages = FP.Label(f, "", 12, -431, 500, nil, FP.Palette.muted)
    f.prev = FP.Button(f, "Previous", 574, -423, 92, function() f.page = f.page - 1; FP.RefreshFlipUI() end)
    f.next = FP.Button(f, "Next", 676, -423, 92, function() f.page = f.page + 1; FP.RefreshFlipUI() end)
    FP.Label(f, "Estimates include the AH cut. Actual sale prices and relisting costs can vary.", 12, -454, 756, nil, FP.Palette.muted)
    return f
end

function FP.RefreshFlipUI()
    local f = FP.flipFrame
    if not f or not f:IsVisible() then return end
    local market, cut = FP.market, FP.db.settings.cut
    local at = market.lastFullScan or market.lastPartialScan
    local fresh = FP.FlipSnapshotFresh(at)
    local live = FP.ActiveFlipPreview()
    local preview = live or (market.lastPartialScan and FP.PartialFlipPreview(at))
    if preview then
        if preview ~= f.preview then f.page = 1 end
        f.preview, f.rows = preview, preview.rows
    elseif f.preview or market ~= f.market or market.quotes ~= f.quotes or fresh ~= f.fresh or at ~= f.at or cut ~= f.cut then
        f.preview, f.market, f.quotes, f.fresh, f.at, f.cut = nil, market, market.quotes, fresh, at, cut
        f.rows, f.page = FP.FlipRows(at), 1
    end
    local pages = math.max(1, math.ceil(#f.rows / #f.lines))
    f.page = math.max(1, math.min(pages, f.page))
    local batch, scan = FP.flipBatch, FP.scanner.job
    local available = FP.ahOpen and not batch and not FP.DealBuyBusy() and not FP.CancelBatchBusy() and not FP.Call(InCombatLockdown)
    local cooldown = FP.ahOpen and FP.FullScanWait() or 0
    f.scan:SetEnabled(available and not scan and cooldown <= 0)
    f.arm:SetEnabled(available and #f.rows > 0)
    f.prev:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages)
    local message = batch and "Scroll buying is armed. Use the purchase strip to buy or stop." or FP.flipBatchMessage or f.message
    if live then message = #f.rows .. " found so far. " .. FP.scanner.message
    elseif scan and scan.kind == "full" then message = FP.scanner.message
    elseif not message then
        message = not FP.ahOpen and "Visit an auctioneer to scan and buy." or
            not at and "Scan market to discover flips." or not fresh and "Market snapshot expired. Scan again." or
            #f.rows == 0 and "No candidates met the profit and listing checks." or
            (market.lastPartialScan and "Partial snapshot" or "Snapshot") .. " from " .. math.floor((time() - at) / 60) .. "m ago."
    end
    if cooldown > 0 and not scan then message = message .. " Full scan cooldown " .. math.ceil(cooldown / 60) .. "m." end
    f.status:SetText(message)
    f.pages:SetText(#f.rows .. (live and " preliminary candidates" or " candidates") .. " / page " .. f.page .. " of " .. pages)
    for i, line in ipairs(f.lines) do
        local offer = f.rows[(f.page - 1) * #f.lines + i]
        line.offer = offer; line:SetShown(offer ~= nil)
        if offer then
            local key = offer.key
            line.name:SetText(FP.ItemName(key.itemID)); line.icon:SetTexture(FP.ItemIcon(key.itemID))
            line.variant:SetText((key.itemSuffix or 0) ~= 0 and "Variant " .. key.itemSuffix or "")
            line.quantity:SetText(offer.quantity); line.cost:SetText(FP.CostText(offer.cost))
            line.resale:SetText(FP.MoneyText(offer.resale, "price")); line.profit:SetText(FP.ProfitText(offer.profit))
            line.review:SetEnabled(available and FP.FlipSnapshotFresh(offer.at))
        end
    end
end

function FP.RefreshFlipWheel()
    local batch, f = FP.flipBatch, FP.flipWheel
    if not batch then if f then f:Hide() end; return end
    if not f then
        f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        f:SetSize(536, 85); f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetClampedToScreen(true); FP.Background(f)
        f.item = FP.Label(f, "", 12, -8, 510); f.item:SetWordWrap(false)
        f.budget = FP.Label(f, "", 12, -28, 510, nil, FP.Palette.muted)
        f.buy = FP.Button(f, "Preparing buyout", 12, -50, 414, FP.BuyFlipWithWheel)
        FP.SetBuyWheelAction(f.buy, FP.BuyFlipWithWheel)
        f.stop = FP.Button(f, "Stop", 434, -50, 90, function() FP.StopFlipBatch() end)
        FP.flipWheel = f
    end
    if f.anchor ~= AuctionHouseFrame then
        f.anchor = AuctionHouseFrame; f:ClearAllPoints(); f:SetPoint("BOTTOM", f.anchor or UIParent, "BOTTOM", 0, 53)
    end
    local job = batch.job
    local pending, _, cost = FP.FlipWheelOffer()
    local remaining = batch.budget - batch.spent - (job and job.spent or 0)
    f.item:SetText(job and (job.name .. " / " .. batch.index .. " of " .. #batch.rows) or "Checking auction flips")
    f.budget:SetText("Budget left " .. FP.CostText(remaining))
    f.buy:SetEnabled(pending ~= nil)
    f.buy:SetText(pending and ("Scroll down to buy " .. pending.offer.quantity .. " for " .. FP.Money(cost)) or
        job and job.phase == "waiting" and "Waiting for purchase receipt" or "Preparing next buyout")
    f:Show()
end
