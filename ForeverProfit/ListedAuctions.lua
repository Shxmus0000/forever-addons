local _, FP = ...
FP.listed = {snapshots = {}, checks = {}, nextCheck = 0}

function FP.OwnedAuctions()
    return FP.Call(C_AuctionHouse and C_AuctionHouse.GetOwnedAuctions) or {}
end

function FP.IsSoldAuction(auction)
    return Enum and Enum.AuctionStatus and auction.status == Enum.AuctionStatus.Sold
end

local function sameRows(a, b)
    if #a ~= #b then return false end
    for i, row in ipairs(a) do
        local other = b[i]
        if row.unit ~= other.unit or row.quantity ~= other.quantity or row.auctionID ~= other.auctionID or
            row.competitorQuantity ~= other.competitorQuantity or row.own ~= other.own or
            row.ownershipUncertain ~= other.ownershipUncertain then return false end
    end
    return true
end

function FP.RecordCompetition(key, commodity, rows)
    key = FP.AuctionKey(key, commodity)
    local identity = FP.KeyString(key)
    FP.listed.checks[identity] = nil
    if commodity then
        for id, check in pairs(FP.listed.checks) do
            if check.key.itemID == key.itemID then FP.listed.checks[id] = nil end
        end
    end
    local previous = FP.listed.snapshots[identity]
    local context, at = FP.DepositScope(), time()
    if previous and previous.context ~= context then previous = nil end
    local repeatEvent = previous and GetTime() - (previous.seenAt or 0) < 1 and
        at - previous.at <= 1 and sameRows(previous.rows, rows)
    FP.listed.snapshots[identity] = {key = key, commodity = commodity, rows = rows,
        at = at, seenAt = GetTime(), context = context,
        previous = previous and (repeatEvent and previous.previous or (not repeatEvent and previous.rows)) or nil}
end

function FP.CompetitionCheck(key, status, reason)
    key = FP.AuctionKey(key)
    local identity = FP.KeyString(key)
    if identity then FP.listed.checks[identity] = {key = key, status = status, reason = reason, at = time()} end
end

function FP.CompetitionSnapshot(key)
    if not FP.KeyString(key) then return end
    local commodity = FP.listed.snapshots[FP.KeyString(FP.AuctionKey(key, true))]
    if commodity and commodity.commodity then return commodity end
    return FP.listed.snapshots[FP.KeyString(key)]
end

function FP.OwnAuctionUnitPrice(auction, snapshot)
    if not FP.Positive(auction.buyoutAmount) or not FP.Positive(auction.quantity) then return nil end
    if not snapshot.commodity then return FP.ItemAuctionAmounts(auction, auction.itemKey) end
    -- Some clients expose a commodity unit price here, others expose its total.
    -- Resolve against actual owned search rows; never guess when both fit.
    local candidates = {}
    for _, row in ipairs(snapshot.rows) do
        if row.own and FP.Positive(auction.auctionID) and row.auctionID == auction.auctionID then return row.unit end
        if row.own and (row.unit == auction.buyoutAmount or row.unit * auction.quantity == auction.buyoutAmount) then
            candidates[row.unit] = true
        end
    end
    -- A confirmed post records the actual unit price even if grouped search
    -- results contain two owned price bands matching the unit/stack candidates.
    -- Merely observing an old auction does not establish its price units.
    local posted = FP.LedgerDB().auctions[auction.auctionID]
    if posted and not posted.observed and posted.commodity and posted.itemID == auction.itemKey.itemID and
        (not posted.itemKey or FP.KeyString(FP.AuctionKey(posted.itemKey, true)) == FP.KeyString(FP.AuctionKey(auction.itemKey, true))) and
        FP.Positive(posted.buyout) and FP.Positive(posted.quantity) and auction.quantity <= posted.quantity then
        local unit = posted.buyout / posted.quantity
        if auction.buyoutAmount == unit or auction.buyoutAmount == unit * auction.quantity or
            auction.buyoutAmount == posted.buyout then return unit end
    end
    local value, count = nil, 0
    for price in pairs(candidates) do value, count = price, count + 1 end
    if count == 1 then return value end
end

function FP.AuctionCompetition(auction)
    local state = {auction = auction, status = "Scan needed", severity = -1}
    if FP.IsSoldAuction(auction) then
        state.status, state.payout = "Sold", FP.AuctionPayout(auction)
        state.listingID = FP.PayoutIdentity(auction)
        return state
    end
    if FP.listed.ownedReady == false then state.status = FP.listed.awaitOwned and "Refreshing owned auctions" or "Refresh listed auctions"; return state end
    if not FP.Positive(auction.buyoutAmount) then state.status = "Bid only"; return state end
    local snapshot = FP.CompetitionSnapshot(auction.itemKey)
    local check = FP.listed.checks[FP.KeyString(FP.AuctionKey(auction.itemKey))]
    if check then
        state.status = check.status == "failed" and "Check failed / retry" or "Checking listings..."
        state.checkReason = check.reason
        state.age = snapshot and time() - snapshot.at
        return state
    end
    if not snapshot or snapshot.context ~= FP.DepositScope() then return state end
    state.age = time() - snapshot.at
    if not FP.SellingFresh(snapshot.at) then state.status = "Old check / rescan"; return state end
    local unit = FP.OwnAuctionUnitPrice(auction, snapshot)
    if not unit then state.status = "Own price unresolved / rescan"; return state end
    state.unit, state.cheaper, state.auctions, state.equal, state.total = unit, 0, 0, 0, 0
    for _, row in ipairs(snapshot.rows) do
        state.total = state.total + row.quantity
        state.ownershipUncertain = state.ownershipUncertain or row.ownershipUncertain
        local quantity = row.competitorQuantity or 0
        if quantity > 0 then
            state.lowest = math.min(state.lowest or row.unit, row.unit)
            if row.unit < unit then
                state.cheaper = state.cheaper + quantity; state.auctions = state.auctions + 1
            elseif row.unit == unit then state.equal = state.equal + quantity end
        end
    end
    local settings = FP.db.sellSettings
    state.percent = state.total > 0 and 100 * state.cheaper / state.total or 0
    state.severity = 0
    if state.cheaper > 0 then
        local measure = snapshot.commodity and state.percent or state.auctions
        local warn = snapshot.commodity and settings.commodityWarn or settings.itemWarn
        local high = snapshot.commodity and settings.commodityHigh or settings.itemHigh
        state.severity = measure > high and 2 or (measure > warn and 1 or 0)
        state.status = "Undercut: " .. state.cheaper .. " cheaper item(s)"
        if snapshot.previous then
            local oldLow
            for _, row in ipairs(snapshot.previous) do
                if (row.competitorQuantity or 0) > 0 then oldLow = math.min(oldLow or row.unit, row.unit) end
            end
            state.newLower = not oldLow or (state.lowest < oldLow)
        end
    else state.status = state.equal > 0 and "No cheaper / same-price competition" or "No cheaper listings" end
    if snapshot.previous then
        local oldCheaper, oldEqual = 0, 0
        for _, row in ipairs(snapshot.previous) do
            local quantity = row.competitorQuantity or 0
            if row.unit < unit then oldCheaper = oldCheaper + quantity
            elseif row.unit == unit then oldEqual = oldEqual + quantity end
        end
        state.moreCheaper = math.max(0, state.cheaper - oldCheaper)
        state.moreEqual = math.max(0, state.equal - oldEqual)
    end
    if state.ownershipUncertain then
        state.status = state.cheaper > 0 and ("At least " .. state.cheaper .. " cheaper / ownership incomplete") or "Ownership incomplete / rescan"
        if state.cheaper == 0 then state.severity = -1 end
    end
    return state
end

function FP.ListedAuctionRows()
    local rows = {}
    for _, auction in ipairs(FP.OwnedAuctions()) do rows[#rows + 1] = FP.AuctionCompetition(auction) end
    table.sort(rows, function(a, b)
        local function rank(s)
            if s.cheaper and s.cheaper > 0 then return 4 + s.severity end
            if s.severity == -1 and s.status ~= "Sold" and s.status ~= "Bid only" then return 3 end
            if s.status == "Sold" then return 0 end
            return 1
        end
        if rank(a) ~= rank(b) then return rank(a) > rank(b) end
        if a.payout and b.payout then
            local aDue, bDue = a.payout.due or math.huge, b.payout.due or math.huge
            if aDue ~= bDue then return aDue < bDue end
        end
        return a.auction.auctionID < b.auction.auctionID
    end)
    return rows
end

function FP.StartListedScan(automatic)
    if not FP.ahOpen then return false end
    if FP.listed.ownedReady == false then
        FP.scanner.message = "Refresh your listed auctions before checking competitors."; FP.Refresh(); return false
    end
    local targets, seen = {}, {}
    for _, auction in ipairs(FP.OwnedAuctions()) do
        local key = FP.AuctionKey(auction.itemKey)
        local identity = FP.KeyString(key)
        if identity and not FP.IsSoldAuction(auction) and FP.Positive(auction.buyoutAmount) and not seen[identity] then
            seen[identity] = true
            targets[#targets + 1] = {key = key, itemID = key.itemID, identity = identity}
        end
    end
    -- Verify all owned listings first, then fetch conversion alternatives.
    for _, auction in ipairs(FP.OwnedAuctions()) do
        local key = FP.AuctionKey(auction.itemKey)
        if key and not FP.IsSoldAuction(auction) and FP.Positive(auction.buyoutAmount) then
            FP.AddEssenceScanTarget(targets, seen, key.itemID)
        end
    end
    FP.listed.nextCheck = GetTime() + 60
    if #targets == 0 then
        FP.scanner.message = "No active buyout auctions to check."; FP.Refresh(); return false
    end
    return FP.StartTargetScan("listed", nil, {targets = targets, automatic = automatic, purpose = "listed"})
end

function FP.ListedViewVisible()
    if FP.frame and FP.frame:IsVisible() then
        return FP.frame.selling and FP.frame.selling:IsVisible() and FP.frame.selling.mode == "listed"
    end
    local ah = AuctionHouseFrame
    return ah and ah:IsVisible() and ((ah.ForeverProfitSelling and ah.ForeverProfitSelling:IsVisible() and ah.ForeverProfitSelling.mode == "listed") or
        (ah.AuctionsFrame and ah.AuctionsFrame:IsVisible() and not FP.Call(ah.AuctionsFrame.IsDisplayingBids, ah.AuctionsFrame)))
end

function FP.SellingViewVisible()
    if FP.frame and FP.frame:IsVisible() then return FP.frame.selling and FP.frame.selling:IsVisible() end
    local ah = AuctionHouseFrame
    return FP.ListedViewVisible() or (ah and ah:IsVisible() and
        ((ah.ForeverProfitSelling and ah.ForeverProfitSelling:IsVisible()) or
        (ah.ItemSellFrame and ah.ItemSellFrame:IsVisible()) or
        (ah.CommoditiesSellFrame and ah.CommoditiesSellFrame:IsVisible())))
end

function FP.ListedTick()
    if FP.FullScanActive() or FP.DealBuyBusy() then return end
    if FP.CancelBatchBusy and FP.CancelBatchBusy() then return end
    if not FP.ahOpen or not FP.SellingViewVisible() or FP.scanner.job then return end
    if FP.listed.needOwned then FP.RefreshOwnedAuctions(); return end
    if FP.listed.awaitOwned then
        if GetTime() < FP.listed.awaitOwned then return end
        FP.listed.awaitOwned = nil
        FP.listed.paused = true
        FP.scanner.message = "Your auction list did not refresh. Click Refresh list to retry."; FP.Refresh(); return
    end
    if FP.db.sellSettings.autoListed and not FP.listed.paused and FP.listed.ownedReady == true and
        time() - (FP.listed.ownedAt or time()) >= 60 then FP.RefreshOwnedAuctions(); return end
    if not FP.ListedViewVisible() then return end
    if FP.listed.ownedReady == false then return end
    if not FP.db.sellSettings.autoListed or FP.listed.paused or GetTime() < FP.listed.nextCheck then return end
    local ah = AuctionHouseFrame
    if ah.AuctionsFrame and ah.AuctionsFrame:IsVisible() and ah.AuctionsFrame.AllAuctionsList and not ah.AuctionsFrame.AllAuctionsList:IsVisible() then return end
    FP.StartListedScan(true)
end

function FP.RefreshOwnedAuctions()
    if FP.FullScanActive() or FP.DealBuyBusy() then return false end
    if not C_AuctionHouse or type(C_AuctionHouse.QueryOwnedAuctions) ~= "function" then FP.listed.needOwned = nil; return false end
    if not FP.ahOpen or FP.scanner.job or GetTime() < (FP.listed.nextOwned or 0) then return false end
    if FP.Call(C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady) ~= true then return false end
    FP.listed.nextOwned = GetTime() + 5
    FP.listed.nextCheck, FP.listed.paused = 0, false
    FP.listed.needOwned, FP.listed.awaitOwned = nil, GetTime() + 10
    FP.listed.ownedReady = false
    FP.Call(C_AuctionHouse.QueryOwnedAuctions, {})
    return true
end

function FP.CancelOwnedAuction(auctionID)
    if not FP.ahOpen or not StaticPopup_Show then return false end
    for _, auction in ipairs(FP.OwnedAuctions()) do
        if auction.auctionID == auctionID and not FP.IsSoldAuction(auction) and
            FP.Call(C_AuctionHouse.CanCancelAuction, auctionID) == true then
            -- Blizzard's confirmation owns the action and current cancellation cost.
            StaticPopup_Show("CANCEL_AUCTION", nil, nil, {auctionID = auctionID})
            return true
        end
    end
    return false
end

function FP.FindCompetition(key, ceiling, own)
    if not FP.ahOpen then return false end
    FP.pendingCompetition = ceiling and {key = key, ceiling = ceiling, own = own, untilTime = GetTime() + 20} or nil
    local opened = FP.FindOnAH(key.itemID, nil, key)
    if not opened then FP.pendingCompetition = nil end
    return opened
end

function FP.ApplyCompetitionQuantity(itemID)
    local pending = FP.pendingCompetition
    if not pending or pending.key.itemID ~= itemID then return end
    if GetTime() > pending.untilTime then FP.pendingCompetition = nil; return end
    if FP.Call(C_AuctionHouse.HasFullCommoditySearchResults, itemID) ~= true then return end
    local quantity = 0
    for i = 1, FP.Call(C_AuctionHouse.GetNumCommoditySearchResults, itemID) or 0 do
        local row = FP.Call(C_AuctionHouse.GetCommoditySearchResultInfo, itemID, i)
        if row and (row.unitPrice < pending.ceiling or (not pending.own and row.unitPrice == pending.ceiling)) then
            quantity = quantity + math.max(0, row.quantity - (row.numOwnerItems or 0))
        end
    end
    FP.pendingCompetition = nil
    local event = AuctionHouseFrameMixin and AuctionHouseFrameMixin.Event and AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged
    if quantity > 0 and event and AuctionHouseFrame and AuctionHouseFrame.TriggerEvent then
        local ah = AuctionHouseFrame
        C_Timer.After(0, function()
            if FP.ahOpen and AuctionHouseFrame == ah and ah.CommoditiesBuyFrame and ah.CommoditiesBuyFrame:IsVisible() then
                ah:TriggerEvent(event, quantity)
            end
        end)
    end
end
