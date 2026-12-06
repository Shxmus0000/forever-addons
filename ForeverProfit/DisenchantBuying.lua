local _, FP = ...
local QUOTE_AGE, ACK_TIMEOUT = 30, 12
local liveRows
FP.dealBuyLimit = 200

local function integer(value) return FP.Positive(value) and value == math.floor(value) end
function FP.DealBuyQuantity(value)
    value = tonumber(value)
    return integer(value) and value <= FP.dealBuyLimit and value or nil
end

function FP.DealBuyBusy()
    local job = FP.dealBuy
    return job ~= nil and job.phase ~= "complete" and job.phase ~= "stopped"
end

local function current(job)
    return FP.ahOpen and job.market == FP.marketKey and job.character == FP.CharacterKey() and job.visit == FP.cancelVisit
end

local function quoteExpired(job)
    local now = GetTime()
    return not job.quotedAt or now < job.quotedAt or now - job.quotedAt > QUOTE_AGE or
        job.materialsUntil and now > job.materialsUntil
end

function FP.DealBuyQuoteCurrent(job)
    return current(job) and not quoteExpired(job)
end

-- Share the click handler's readiness checks with the visible button. A ready
-- price plan does not mean the auction server can accept the next request yet.
function FP.DealBuyReadiness(job)
    if not job or job.phase ~= "ready" or job.pending or not current(job) or
        not (job.plan and job.plan.items[1]) then return false end
    if FP.Call(InCombatLockdown) then return false, "Unavailable in combat" end
    if quoteExpired(job) then return false, "Refresh prices" end
    if not FP.ScanAllowsDealBuy() or FP.CancelBatchBusy() or
        FP.Call(C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady) ~= true then
        return false, "Waiting for AH..."
    end
    return true
end

local function update(job, message)
    if message then job.message = message end
    if job.phase == "complete" or job.phase == "stopped" or job.phase == "paused" and not job.pending then
        job.nextConfirmation = nil
        FP.ReleasePurchaseScanHold()
    end
    if FP.RefreshDealBuyUI then FP.RefreshDealBuyUI() end
    if FP.RefreshAuctionBuyControls then FP.RefreshAuctionBuyControls() end
    if (job.phase == "complete" or job.phase == "stopped") and FP.RefreshVendorDealsUI then FP.RefreshVendorDealsUI() end
    if job.maxUnitPrice and (job.phase == "complete" or job.phase == "stopped") then FP.RefreshWishlistUI() end
end
FP.UpdateDealBuy = update

-- Individual auctions are indivisible. Choose the greatest affordable quantity
-- up to the request, then the cheapest combination of whole auctions for it.
function FP.ItemPurchasePlan(rows, key, quantity, gold, excluded, valueForRow, maxUnitPrice)
    local plan = {items = {}, quantity = 0, cost = 0, profit = 0, requested = quantity}
    if not FP.DealBuyQuantity(quantity) then return plan end
    local identity, candidates, seen = FP.KeyString(key), {}, {}
    gold = FP.Finite(gold) and math.max(0, gold) or 0
    for _, row in ipairs(rows or {}) do
        local unit, purchaseQuantity = FP.ItemAuctionAmounts(row, key)
        if purchaseQuantity and purchaseQuantity ~= row.quantity then
            row = FP.Copy(row); row.quantity, row.grouped = purchaseQuantity, true
        end
        local value = valueForRow and valueForRow(row)
        local eligible = unit and integer(row.quantity) and row.quantity <= quantity and
            integer(row.buyoutAmount) and row.buyoutAmount <= gold and
            (not maxUnitPrice or unit <= maxUnitPrice) and
            (not valueForRow or (FP.Positive(value) and row.buyoutAmount < value * row.quantity)) and
            row.containsOwnerItem == false and row.containsAccountItem == false and
            (not row.itemKey or FP.KeyString(row.itemKey) == identity) and not (excluded and excluded[row.auctionID])
        if integer(row.auctionID) then
            local old = seen[row.auctionID]
            -- Conflicting entries for the same auction cannot safely be bought.
            if old and (not eligible or old.quantity ~= row.quantity or old.buyoutAmount ~= row.buyoutAmount or old.itemLink ~= row.itemLink) then old.conflict = true
            elseif not old and eligible then
                local offer = {auctionID = row.auctionID, quantity = row.quantity, buyoutAmount = row.buyoutAmount,
                    grouped = row.grouped,
                    itemKey = key, itemLink = row.itemLink, containsOwnerItem = false, containsAccountItem = false,
                    profit = valueForRow and (value * row.quantity - row.buyoutAmount) or 0}
                candidates[#candidates + 1], seen[row.auctionID] = offer, offer
            elseif not old then seen[row.auctionID] = {conflict = true}
            end
        end
    end
    local function cheaper(a, b)
        local x, y = a.buyoutAmount / a.quantity, b.buyoutAmount / b.quantity
        if x ~= y then return x < y end
        if a.buyoutAmount ~= b.buyoutAmount then return a.buyoutAmount < b.buyoutAmount end
        return a.auctionID < b.auctionID
    end
    table.sort(candidates, cheaper)
    local singles = true
    for _, offer in ipairs(candidates) do if not offer.conflict and offer.quantity ~= 1 then singles = false;break end end
    if singles then
        -- Equipment normally sells one item per auction: no combination search needed.
        for _, offer in ipairs(candidates) do
            if not offer.conflict then
                if plan.quantity == quantity or plan.cost + offer.buyoutAmount > gold then break end
                plan.items[#plan.items + 1] = offer
                plan.quantity, plan.cost = plan.quantity + 1, plan.cost + offer.buyoutAmount
                plan.profit = plan.profit + offer.profit
            end
        end
        return plan
    end
    local costs, used, maximum = {[0] = {cost = 0}}, {}, 0
    for _, offer in ipairs(candidates) do
        local size = offer.quantity
        if not offer.conflict and (used[size] or 0) < math.floor(quantity / size) then
            used[size] = (used[size] or 0) + 1
            for count = math.min(quantity, maximum + size), size, -1 do
                local previous = costs[count - size]
                local cost = previous and previous.cost + offer.buyoutAmount
                if cost and cost <= gold and (not costs[count] or cost < costs[count].cost) then
                    costs[count] = {cost = cost, offer = offer, previous = previous}
                    maximum = math.max(maximum, count)
                end
            end
        end
    end
    plan.quantity, plan.cost = maximum, costs[maximum].cost
    local node = costs[maximum]
    while node.offer do
        plan.items[#plan.items + 1] = node.offer;plan.profit = plan.profit + node.offer.profit;node = node.previous
    end
    table.sort(plan.items, cheaper)
    return plan
end

function FP.DealPurchasePlan(rows, key, net, quantity, gold, excluded, valueForRow)
    return FP.ItemPurchasePlan(FP.Positive(net) and rows or {}, key, quantity, gold, excluded,
        valueForRow or function() return net end)
end

function FP.WantsDealBuyResults(key, commodity)
    if not FP.DealBuyBusy() then return false end
    local job, identity = FP.dealBuy, FP.KeyString(key)
    local keyType
    if job.maxUnitPrice then keyType = commodity end
    if (job.mode == "vendor" or job.checkout or job.maxUnitPrice) and
        FP.KeyString(FP.AuctionKey(job.key, keyType)) == identity then
        job.key, job.identity = FP.Copy(key), identity
    end
    return job.identity == identity
end

function FP.CaptureDealBuyResults(key, rows, commodity)
    if not FP.WantsDealBuyResults(key, commodity) then return end
    local job = FP.dealBuy
    if (job.mode == "vendor" or job.checkout or job.maxUnitPrice) and type(commodity) == "boolean" then job.commodity = commodity end
    job.rows, job.quotedAt, job.dirty = rows, GetTime(), true
end

local function estimate(job)
    if job.mode == "item" then return {complete = true} end
    if job.mode == "vendor" then
        local facts = FP.ItemFacts(job.link or job.key.itemID)
        if FP.Positive(facts.sellPrice) then return {net = facts.sellPrice, complete = true} end
        return nil, "Vendor value is still loading. Refresh prices before buying."
    end
    local result, reason = FP.DisenchantEstimate(job.key, job.link, FP.DisenchantMarketPrice)
    if not result or not result.complete or not FP.Positive(result.net) then
        return nil, reason or "Refresh enchanting material prices before buying."
    end
    return result
end

local function replan(job)
    local result, reason = estimate(job)
    if not result then job.phase, job.plan = "paused", nil;update(job, reason);return false end
    job.materialsUntil = nil
    for _, outcome in ipairs(result.outcomes or {}) do
        local age = outcome.price and outcome.price.age
        if not FP.Finite(age) or age < 0 or age > QUOTE_AGE then
            job.phase, job.plan = "paused", nil
            update(job, "Enchanting material prices need refreshing before buying.");return false
        end
        job.materialsUntil = math.min(job.materialsUntil or math.huge, GetTime() + QUOTE_AGE - age)
    end
    job.estimate = result
    local quantity = job.requested - job.done
    local gold, cap = FP.Call(GetMoney), job.maxUnitPrice
    if job.flip then
        local flip = FP.FlipLiveEstimate(job)
        if not flip then
            job.phase, job.plan = "paused", nil
            update(job, "Current listings no longer support this flip."); return false
        end
        quantity = math.min(quantity, flip.quantity)
        gold, cap = math.min(FP.Finite(gold) and gold or 0, job.budget - job.spent), flip.unit
        job.liveFlip = flip
    end
    if job.mode == "item" and job.commodity then
        job.plan = FP.CommodityMaterialPurchasePlan(job.rows, job.key, quantity, gold, cap)
    elseif job.mode == "item" then
        job.plan = FP.ItemPurchasePlan(job.rows, job.key, quantity, gold, job.attempted, nil, cap)
    elseif job.commodity then
        job.plan = FP.CommodityDealPurchasePlan(job.rows, job.key, result.net, job.requested - job.done, FP.Call(GetMoney))
    else
        local function vendorValue(row)
            local facts = FP.ItemFacts(row.itemLink or job.key.itemID)
            if (facts.classID == 2 or facts.classID == 4) and not row.itemLink then return nil end
            return facts.sellPrice
        end
        job.plan = FP.DealPurchasePlan(job.rows, job.key, result.net, job.requested - job.done,
            FP.Call(GetMoney), job.attempted, job.mode == "vendor" and vendorValue or nil)
    end
    job.dirty = nil
    if job.flip and not FP.FlipPlanWorthBuying(job.plan, job.liveFlip) then
        job.phase, job.plan = "paused", nil
        update(job, "No purchases fit the remaining budget and profit threshold."); return false
    end
    if job.plan.quantity == 0 then
        job.phase = "paused";update(job, job.maxUnitPrice and
            "No current buyouts fit your price cap, quantity and available gold. Refresh prices to check again." or job.mode == "item" and
            "No whole auctions fit your remaining quantity and available gold. Refresh prices, or close to change the quantity." or
            "No profitable whole auctions fit your remaining quantity and available gold. Refresh prices or close.")
    else
        job.phase = "ready"
        if job.maxUnitPrice then
            local partial = job.plan.quantity < job.requested - job.done
            update(job, partial and "Only part of your quantity fits your cap, available listings and gold." or
                "Ready to review the buyout in WoW.")
        else update(job, job.plan.quantity < job.requested - job.done and
            (job.mode == "item" and "Only part of your quantity fits the available whole auctions and your gold. No extra items will be bought." or
                "Only part of your quantity fits the profitable auctions and available gold. Each Buy button shows its exact cost.") or
            (job.commodity and "Ready. Click Buy to review this quantity in WoW's purchase confirmation." or
                "Ready. Click Buy, then accept WoW's buyout confirmation. The next auction is prepared after purchase.")) end
    end
    return job.phase == "ready"
end

function FP.DealBuyNativePopup(pending)
    if not pending or not pending.popup then return nil end
    if pending.offer.commodity then
        local popup = AuctionHouseFrame and AuctionHouseFrame.BuyDialog
        if popup == pending.popup and popup:IsShown() and popup.itemID == pending.offer.itemKey.itemID and
            popup.quantity == pending.offer.quantity then return popup end
    elseif FP.ItemBuyoutPopup(pending.offer) == pending.popup and pending.popup.data == pending.popupData then return pending.popup end
end

local function closeConfirmation(pending)
    local popup = FP.DealBuyNativePopup(pending)
    if popup then
        FP.closingDealBuy = pending.offer.itemKey
        local ok, reason = pcall(popup.Hide, popup)
        FP.closingDealBuy = nil
        if not ok then FP.lastError = reason end
    end
end

function FP.IsDealBuyRefresh(request, key)
    local job = FP.dealBuy
    if request == "RefreshCommoditySearchResults" then key = {itemID = key} end
    if (request ~= "SendSearchQuery" and request ~= "RefreshCommoditySearchResults" and request ~= "RefreshItemSearchResults") or not job or
        FP.KeyString(FP.AuctionKey(key)) ~= job.identity then return false end
    return job.pending ~= nil or job.closePopup ~= nil or job.refreshAfterPurchase or FP.KeyString(FP.closingDealBuy) == job.identity
end

local function dismissUnsent(job)
    local pending = job.pending
    if pending and not pending.submitted then
        if pending.intent then pending.intent.dismissed = true end
        closeConfirmation(pending);job.pending = nil
    end
end

function FP.RejectDealBuy(job, message)
    local pending = job.pending
    if pending and pending.intent then pending.intent.dismissed = true end
    job.pending, job.phase, job.plan = nil, "paused", nil
    closeConfirmation(pending)
    update(job, message)
end

function FP.StopDealBuy(message)
    local job = FP.dealBuy; if not job then return end
    closeConfirmation(job.pending)
    dismissUnsent(job)
    closeConfirmation(job.closePopup);job.closePopup = nil
    job.phase, job.plan = "stopped", nil
    FP.CancelDealBuyScan(job.scan)
    update(job, message or "Stopped. Confirmed purchases remain counted; no more buyouts will be sent.")
end

local function materialTargets(job, force)
    local targets, ids = {}, job.mode == "disenchant" and FP.DisenchantMaterials(job.key, job.link) or {}
    table.sort(ids)
    for _, id in ipairs(ids) do
        local price = FP.DisenchantMarketPrice(id)
        if force or not price or price.stale or price.age < 0 or price.age > QUOTE_AGE then
            targets[#targets + 1] = {itemID = id, key = FP.ItemKey(id)}
        end
    end
    return targets
end

function FP.RefreshDealBuy(forceMaterials)
    local job = FP.dealBuy
    if not job or job.phase == "complete" or job.phase == "stopped" or job.pending or not current(job) or
        FP.Call(InCombatLockdown) or FP.CancelBatchBusy() then return false end
    closeConfirmation(job.closePopup);job.closePopup = nil
    if FP.IsScanActive(job.scan) then return false end
    job.nextConfirmation = nil
    local targets = materialTargets(job, forceMaterials == true)
    targets[#targets + 1] = {itemID = job.key.itemID, key = job.key, link = job.link}
    job.phase, job.plan, job.rows, job.quotedAt, job.dirty = "scanning", nil, nil, nil, nil
    job.message = job.mode == "item" and "Checking all current listings for this item..." or
        job.mode == "vendor" and "Checking current listings and vendor value..." or
        (#targets > 1 and "Checking missing or old material prices and current item listings..." or
            "Reusing recent material prices; checking current item listings...")
    local started, scan = FP.StartTargetScan("deal purchase", nil, {targets = targets, purpose = "dealBuy"})
    if not started then
        job.phase = "paused";update(job, FP.scanner.message);return false
    end
    job.scan = scan
    update(job);return true
end

local function prepareRecent(job)
    local recent = FP.lastBuySearch
    if not recent or recent.market ~= FP.market or recent.visit ~= FP.cancelVisit or recent.identity ~= job.identity or
        recent.commodity ~= job.commodity or GetTime() < recent.at or GetTime() - recent.at > QUOTE_AGE or
        FP.SharedObservation(job.identity) ~= recent.observation or not recent.observation.complete or
        not FP.ScanAllowsDealBuy() or #materialTargets(job) > 0 then return false end
    local rows = liveRows(job)
    if not rows then return false end
    job.rows, job.quotedAt = rows, recent.at
    return replan(job)
end

local function startBuy(group, quantity, mode, identity, reviewNow)
    quantity = FP.DealBuyQuantity(quantity)
    if not quantity or not group or not FP.ahOpen or FP.Call(InCombatLockdown) or FP.CancelBatchBusy() then return false end
    local previous = FP.dealBuy
    if previous and previous.phase == "stopped" and (previous.commodity or previous.flip) and previous.pending and
        previous.pending.submitted and current(previous) then
        FP.ShowDealBuyUI();update(previous, "The previous purchase is still unconfirmed. Check your mail before buying another batch.")
        return false
    end
    if FP.DealBuyBusy() then FP.ShowDealBuyUI();return false end
    if not AuctionHouseFrame or type(AuctionHouseFrame.StartItemBuyout) ~= "function" or type(StaticPopup_FindVisible) ~= "function" then
        FP.ScannerStatus("The buyout confirmation is unavailable. Use Find on AH.");return false
    end
    local attempts = FP.dealBuyAttempts
    if not attempts or not current(attempts) then
        attempts = {ids = {}, market = FP.marketKey, character = FP.CharacterKey(), visit = FP.cancelVisit}
        FP.dealBuyAttempts = attempts
    end
    FP.dealBuy = {identity = identity, key = FP.Copy(group.key), link = group.link, name = group.name,
        mode = mode, commodity = group.commodity == true, checkout = group.checkout, maxUnitPrice = group.maxUnitPrice,
        flip = group.flip, budget = group.budget,
        requested = quantity, done = 0, spent = 0, phase = "paused", attempted = attempts.ids,
        market = FP.marketKey, character = FP.CharacterKey(), visit = FP.cancelVisit}
    FP.HoldScanForPurchase()
    FP.ShowDealBuyUI()
    if prepareRecent(FP.dealBuy) then
        -- This shortcut only applies to the initial player click. Later popups
        -- require a successful receipt and the separate opt-in setting below.
        if reviewNow == true and FP.DealBuyReadiness(FP.dealBuy) then FP.BuyNextDealAuction() end
        return true
    end
    return FP.RefreshDealBuy()
end

function FP.StartDealBuy(identity, quantity, mode, reviewNow)
    mode = mode or "disenchant"
    if mode ~= "disenchant" and mode ~= "vendor" then return false end
    local db = FP.market and (mode == "vendor" and FP.market.vendorDeals or FP.market.disenchantDeals)
    local displayed = FP.DealDisplayRows(mode == "vendor" and "vendorDeals" or "disenchantDeals")
    local group = displayed[identity] or db and (mode == "vendor" and db.rows or db.groups)[identity]
    if mode == "disenchant" and group and FP.DisenchantEligibility(group.key, group.link) == false then
        FP.ScannerStatus("This item cannot be disenchanted."); return false
    end
    return startBuy(group, quantity, mode, identity, reviewNow)
end

function FP.StartAuctionItemBuy(key, quantity, reviewNow)
    local identity = FP.KeyString(key)
    local info = identity and FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
    if not info or info.isCommodity ~= false then return false end
    return startBuy({key = key, name = info.itemName or FP.ItemName(key.itemID)}, quantity, "item", identity, reviewNow)
end

function FP.StartCappedAuctionBuy(entry)
    if not entry or not integer(entry.maxUnitPrice) then return false end
    local key = FP.AuctionKey(entry.key)
    if not key then return false end
    local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
    return startBuy({key = key, link = entry.link, name = entry.name, maxUnitPrice = entry.maxUnitPrice,
        commodity = info and info.isCommodity}, entry.quantity, "item", FP.KeyString(key), true)
end

function FP.StartFlipAuctionBuy(candidate, budget, reviewNow)
    if not FP.FlipSnapshotFresh(candidate.at) or not FP.Positive(budget) then return end
    local key = FP.AuctionKey(candidate.key)
    if not key then return end
    local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
    local previous = FP.dealBuy
    startBuy({key = key, name = FP.ItemName(key.itemID), maxUnitPrice = candidate.unit,
        commodity = info and info.isCommodity, flip = candidate, budget = budget}, candidate.quantity, "item", FP.KeyString(key), reviewNow)
    if FP.dealBuy ~= previous then return FP.dealBuy end
end

function FP.StartPlanMaterialBuy(id, quantity, checkout)
    local key = FP.ItemKey(id)
    if not key then
        FP.Call(C_Item and C_Item.RequestLoadItemDataByID, id)
        return false
    end
    key = FP.AuctionKey(key)
    local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
    return startBuy({key = key, name = FP.ItemName(id), checkout = checkout, commodity = info and info.isCommodity},
        quantity, "item", FP.KeyString(key), false)
end

liveRows = function(job)
    local api, rows = C_AuctionHouse, {}
    local identity = job.commodity and job.key.itemID or job.key
    if FP.Call(job.commodity and api.HasFullCommoditySearchResults or api.HasFullItemSearchResults, identity) ~= true then return nil end
    local count = FP.Call(job.commodity and api.GetNumCommoditySearchResults or api.GetNumItemSearchResults, identity)
    if not FP.Finite(count) or count < 0 or count ~= math.floor(count) then return nil end
    for index = 1, count do
        local row = FP.Call(job.commodity and api.GetCommoditySearchResultInfo or api.GetItemSearchResultInfo, identity, index)
        if not row then return nil end
        rows[#rows + 1] = row
    end
    return rows
end

-- This button opens the native confirmation. Only a player click on Blizzard's
-- Accept button submits a buyout; events and timers merely prepare the next offer.
function FP.BuyNextDealAuction()
    local job = FP.dealBuy
    if not job or job.phase ~= "ready" or job.pending or not current(job) or FP.Call(InCombatLockdown) then return false end
    if job.checkout and not FP.PlanOfferStillNeeded(job) then return false end
    if quoteExpired(job) then
        job.phase = "paused";update(job, "These listings need refreshing before another purchase.");return false
    end
    if not FP.DealBuyReadiness(job) then
        -- Readiness can change between a frame update and the click. Show the
        -- same waiting state; never queue a purchase or submit it from a timer.
        update(job);return false
    end
    local offered = job.plan and job.plan.items[1]
    local rows = liveRows(job)
    if not offered or not rows then job.phase = "paused";update(job, "Listings are incomplete. Refresh prices before buying.");return false end
    job.rows = rows
    if not replan(job) then return false end
    local fresh = job.plan.items[1]
    if fresh.auctionID ~= offered.auctionID or fresh.quantity ~= offered.quantity or fresh.buyoutAmount ~= offered.buyoutAmount then
        update(job, "Listings or prices changed. Review the updated Buy button.");return false
    end
    job.nextConfirmation = nil
    local nextOffer
    if not job.commodity and not job.maxUnitPrice then
        -- Grouped auctions expose a new auction ID after each receipt. Recheck
        -- those groups and only offer another copy at the same or lower price.
        nextOffer = fresh.grouped and FP.Copy(fresh) or job.plan.items[2] and FP.Copy(job.plan.items[2])
    end
    job.pending, job.phase = {offer = fresh, nextOffer = nextOffer}, "confirming"
    update(job, "Accept the buyout in WoW's confirmation, or cancel to return here.")
    local ok, popup, intent
    if job.commodity then ok, popup, intent = FP.OpenCommodityDealBuy(job, fresh)
    else ok, popup, intent = FP.OpenItemBuyoutConfirmation(fresh) end
    if ok then
        if job.pending then job.pending.popup, job.pending.popupData, job.pending.intent = popup, popup.data, intent end
    else
        job.pending, job.phase = nil, "paused"
        update(job, tostring(popup or "The buyout confirmation did not open. Refresh prices and try again."))
    end
    return ok
end

function FP.DealBuySubmitted(auctionID, amount)
    local job = FP.dealBuy
    local pending = job and job.pending
    if not pending or pending.offer.auctionID ~= auctionID or pending.offer.buyoutAmount ~= amount then return end
    pending.submitted, pending.at = true, GetTime()
    job.attempted[auctionID] = true
    if job.phase == "confirming" then
        if pending.errorAt == GetTime() then
            job.phase = "paused";update(job, "The server reported a problem. Check the purchase before starting another batch.")
        else job.phase = "waiting";update(job, "Waiting for the server to confirm your purchase...") end
    end
end

function FP.DealBuyEvent(event, id, action)
    local job = FP.dealBuy; if not job then return end
    if event == "AUCTION_HOUSE_CLOSED" or event == "PLAYER_REGEN_DISABLED" then
        FP.StopDealBuy(event == "AUCTION_HOUSE_CLOSED" and "Auction house closed." or "Buying stopped in combat.");return
    end
    local pending = job.pending
    if pending then
        if pending.offer.commodity then FP.CommodityDealBuyEvent(job, event, id, action);return end
        local offer = pending.offer
        local receipt = FP.itemPurchaseIntents and FP.itemPurchaseIntents[offer.auctionID]
        local confirmed = (event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and id == offer.auctionID) or
            (event == "ITEM_PURCHASED" and id == job.key.itemID and receipt and receipt.recorded == offer.quantity)
        if confirmed then
            local advance = pending.nextOffer and FP.db.settings.chainBuyConfirmations == true and
                job.phase ~= "stopped" and job.phase ~= "paused" and not pending.errorAt and
                {offer = pending.nextOffer, grouped = offer.grouped, popup = pending.popup}
            job.attempted[offer.auctionID] = true
            job.pending = nil;job.done, job.spent = job.done + offer.quantity, job.spent + offer.buyoutAmount
            if job.phase == "stopped" then update(job, "Stopped. The last purchase was confirmed.")
            elseif job.done >= job.requested then
                job.phase, job.plan = "complete", nil;update(job, "Quantity purchased. Collect your items from the mailbox.")
            elseif offer.grouped then
                job.phase, job.plan, job.refreshAfterPurchase = "refreshing", nil, true
                job.nextConfirmation = advance or nil
                update(job, "Refreshing the remaining grouped listings before the next purchase...")
            else
                job.phase, job.dirty = "ready", true
                if replan(job) then job.nextConfirmation = advance or nil end
            end
        elseif job.phase ~= "stopped" and (event == "AUCTION_HOUSE_SHOW_ERROR" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") then
            pending.errorAt = GetTime()
            if pending.intent then pending.intent.errorAt = GetTime() end
            if pending.submitted then
                job.phase = "paused";update(job, "The server reported a problem. Check the purchase before starting another batch.")
            end
        elseif job.phase ~= "stopped" and (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and
            id == "ForeverProfit" and tostring(action or ""):find("PlaceBid", 1, true) then
            if pending.intent then pending.intent.dismissed = true end
            -- Let the native OnClick finish before closing its spinner. A blocked
            -- call was never sent and must not leave a permanent pending purchase.
            job.closePopup, job.pending, job.phase, job.plan = pending, nil, "paused", nil
            job.attempted[offer.auctionID] = nil
            update(job, "The client blocked the buyout; nothing was counted. Refresh prices to retry, or use Find on AH.")
        end
    elseif event == "PLAYER_MONEY" and job.phase == "ready" then job.dirty = true end
end

local function prepareNextConfirmation(job)
    local nextConfirmation = job.nextConfirmation
    if not nextConfirmation then return end
    if FP.db.settings.chainBuyConfirmations ~= true or not FP.dealBuyFrame or not FP.dealBuyFrame:IsVisible() then
        job.nextConfirmation = nil;return
    end
    -- Never reuse Accept or submit a buyout from here. Wait for the previous
    -- native dialog to close, then prepare UI for a separate player click.
    if nextConfirmation.popup and nextConfirmation.popup:IsShown() then return end
    if not FP.DealBuyReadiness(job) then return end
    local rows = liveRows(job)
    if not rows then job.phase = "paused";update(job, "Listings are incomplete. Refresh prices before buying.");return end
    job.rows = rows
    if not replan(job) then return end
    local fresh, expected = job.plan.items[1], nextConfirmation.offer
    local matches = fresh.quantity == expected.quantity and
        (nextConfirmation.grouped and fresh.buyoutAmount <= expected.buyoutAmount or
        not nextConfirmation.grouped and fresh.auctionID == expected.auctionID and fresh.buyoutAmount == expected.buyoutAmount)
    job.nextConfirmation = nil
    if not matches then update(job, "The next listing changed. Review the updated Buy button.");return end
    FP.BuyNextDealAuction()
end

function FP.DealBuyTick()
    local job = FP.dealBuy
    if job and job.closePopup then closeConfirmation(job.closePopup);job.closePopup = nil end
    if not job or job.phase == "stopped" or job.phase == "complete" then return end
    if not current(job) then FP.StopDealBuy("Auction house closed or character changed.");return end
    if job.refreshAfterPurchase and not FP.IsScanActive(job.scan) then
        local nextConfirmation = job.nextConfirmation
        if FP.RefreshDealBuy() then job.refreshAfterPurchase = nil;job.nextConfirmation = nextConfirmation end
        return
    end
    if job.phase == "scanning" and not FP.IsScanActive(job.scan) then
        if job.scan and job.scan.completed and job.scan.failures == 0 and job.rows then replan(job)
        else job.phase = "paused";update(job, "The price check did not complete. Refresh prices to try again.") end
    elseif job.phase == "confirming" and job.pending then
        local pending = job.pending
        if job.commodity and not pending.quotedCost and GetTime() - (pending.at or GetTime()) >= ACK_TIMEOUT then
            FP.RejectDealBuy(job, "The server did not provide a purchase quote. Refresh prices to try again.");return
        end
        if not FP.DealBuyNativePopup(pending) then
            dismissUnsent(job)
            if job.flip then job.flipCancelled = true end
            if quoteExpired(job) then
                job.phase = "paused";update(job, "Buyout cancelled. Refresh prices before buying again.")
            else replan(job);update(job, "Buyout cancelled. No purchase was submitted. You can choose Buy again.") end
        elseif pending.intent then
            -- The player can leave the confirmation open. Receipt freshness starts
            -- at Accept, not when the popup first appeared.
            pending.intent.at = GetTime()
            local listing = FP.purchaseListings and FP.purchaseListings[pending.offer.auctionID]
            if listing then listing.at = GetTime() end
        end
    elseif job.phase == "waiting" and job.pending and GetTime() - job.pending.at >= ACK_TIMEOUT then
        if job.commodity then job.closePopup = job.pending end
        job.phase = "paused";update(job, "No purchase confirmation yet. Check your mail before starting another batch.")
    elseif job.phase == "ready" then
        if job.dirty then replan(job)
        elseif quoteExpired(job) then
            job.phase = "paused";update(job, "These listings need refreshing before another purchase.")
        end
    end
    if job.phase == "ready" then
        prepareNextConfirmation(job)
        local ready, reason = FP.DealBuyReadiness(job)
        if job.displayBuyReady ~= ready or job.displayBuyWait ~= reason then update(job) end
    end
end
