local _, FP = ...

local function integer(value) return FP.Positive(value) and value == math.floor(value) end

-- Commodities buy from the cheapest price bands in order. Stop before an
-- unprofitable or ownership-uncertain band; it cannot be skipped by the buyer.
local function commodityPlan(rows, key, quantity, gold, vendor, maxUnitPrice)
    local plan = {items = {}, quantity = 0, cost = 0, profit = 0, requested = quantity}
    if not FP.DealBuyQuantity(quantity) or not FP.Finite(gold) then return plan end
    local bands = {}
    for _, row in ipairs(rows or {}) do
        if not integer(row.unitPrice) then return plan end
        bands[#bands + 1] = row
    end
    table.sort(bands, function(a, b) return a.unitPrice < b.unitPrice end)
    for _, row in ipairs(bands) do
        if not integer(row.quantity) or (vendor and row.unitPrice >= vendor) or (maxUnitPrice and row.unitPrice > maxUnitPrice) or
            row.containsOwnerItem ~= false or row.containsAccountItem ~= false then break end
        local count = math.min(row.quantity, quantity - plan.quantity, math.floor((gold - plan.cost) / row.unitPrice))
        if count <= 0 then break end
        plan.quantity, plan.cost = plan.quantity + count, plan.cost + count * row.unitPrice
        if plan.quantity == quantity then break end
    end
    if vendor then plan.profit = vendor * plan.quantity - plan.cost end
    if plan.quantity > 0 then
        plan.items[1] = {commodity = true, itemKey = key, quantity = plan.quantity, buyoutAmount = plan.cost, profit = plan.profit}
    end
    return plan
end

function FP.CommodityDealPurchasePlan(rows, key, vendor, quantity, gold)
    if not FP.Positive(vendor) then return commodityPlan({}, key, quantity, gold) end
    return commodityPlan(rows, key, quantity, gold, vendor)
end

function FP.CommodityMaterialPurchasePlan(rows, key, quantity, gold, maxUnitPrice)
    return commodityPlan(rows, key, quantity, gold, nil, maxUnitPrice)
end

function FP.OpenCommodityDealBuy(job, offer)
    local ah = AuctionHouseFrame
    local popup = ah and ah.BuyDialog
    if not popup or type(ah.StartCommoditiesPurchase) ~= "function" then return false, "Use Find on AH to buy this commodity." end
    if popup:IsShown() or FP.Call(StaticPopup_FindVisible, "BUYOUT_AUCTION") then return false, "Finish the open purchase confirmation first." end
    FP.PurchaseHooks()
    job.pending.popup, job.pending.at = popup, GetTime()
    -- The commodity dialog belongs to the AH frame. Reveal it instead of
    -- covering its controls with our main menu or purchase helper.
    local f = FP.dealBuyFrame
    if f then f.suspended = true;f:Hide() end
    job.resumeDeals = FP.frame and FP.frame:IsShown()
    if job.resumeDeals then FP.frame:Hide() end
    local ok, reason = pcall(ah.StartCommoditiesPurchase, ah, offer.itemKey.itemID, offer.quantity,
        math.ceil(offer.buyoutAmount / offer.quantity), offer.buyoutAmount)
    local intent = FP.commodityPurchaseIntent
    if not job.pending then
        if intent then intent.dismissed = true end
        return false, job.message
    end
    if not ok or not FP.DealBuyNativePopup(job.pending) then
        FP.RejectDealBuy(job, reason or "The commodity confirmation did not open. Refresh prices and try again.")
        return false, job.message
    end
    return true, popup, intent
end

local function finish(job, pending, intent)
    if not intent or intent ~= pending.intent or not intent.confirmed or intent.recorded ~= pending.offer.quantity then return end
    local cost = pending.quotedCost
    -- A successful receipt proves quantity; never invent the amount spent if
    -- this client's final quote was missing.
    if not FP.Positive(cost) then return end
    job.pending, job.closePopup, job.plan = nil, pending, nil
    job.done, job.spent = job.done + pending.offer.quantity, job.spent + cost
    if job.phase == "stopped" then FP.UpdateDealBuy(job, "Stopped. The last purchase was confirmed.")
    elseif job.done >= job.requested then
        job.phase = "complete";FP.UpdateDealBuy(job, job.mode == "vendor" and
            "Quantity purchased. Collect your items from mail, then sell to a vendor." or "Quantity purchased. Collect your materials from mail.")
    else
        job.phase = "paused";FP.UpdateDealBuy(job, "Available quantity purchased. Refresh prices to check the remaining quantity.")
    end
end

function FP.CommodityDealBuySubmitted(id, quantity, intent)
    local job = FP.dealBuy
    local pending = job and job.pending
    if not pending or not pending.offer.commodity or id ~= job.key.itemID or quantity ~= pending.offer.quantity then return end
    pending.submitted, pending.at, pending.intent = true, GetTime(), intent
    if job.phase == "confirming" then
        if pending.errorAt == GetTime() then
            job.phase, job.closePopup = "paused", pending
            FP.UpdateDealBuy(job, "The server reported a problem. Check the purchase before starting another batch.")
        else job.phase = "waiting";FP.UpdateDealBuy(job, "Waiting for the server to confirm your purchase...") end
    end
    finish(job, pending, intent)
end

function FP.CommodityDealBuyEvent(job, event, a, b)
    local pending = job.pending
    if job.phase == "stopped" then
        if (event == "COMMODITY_PURCHASED" and a == job.key.itemID) or event == "COMMODITY_PURCHASE_SUCCEEDED" then
            finish(job, pending, FP.commodityPurchaseIntent)
        elseif event == "COMMODITY_PURCHASE_FAILED" then
            FP.RejectDealBuy(job, "The purchase failed. Reopen the buyer to retry.")
        end
        return
    end
    if event == "COMMODITY_PRICE_UPDATED" and not pending.submitted and FP.DealBuyNativePopup(pending) then
        if not integer(a) or not integer(b) or b > pending.offer.buyoutAmount or b > (FP.Call(GetMoney) or 0) or
            (job.mode == "vendor" and b >= job.estimate.net * pending.offer.quantity) then
            FP.RejectDealBuy(job, "The server quote changed. Refresh prices and review the new cost before buying.")
        else pending.quotedCost = b end
    elseif (event == "COMMODITY_PURCHASED" and a == job.key.itemID) or event == "COMMODITY_PURCHASE_SUCCEEDED" then
        finish(job, pending, FP.commodityPurchaseIntent)
    elseif event == "COMMODITY_PURCHASE_FAILED" then
        FP.RejectDealBuy(job, "The purchase failed. Refresh prices to retry.")
    elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
        if not pending.submitted then FP.RejectDealBuy(job, "This quantity is no longer available. Refresh prices to try again.")
        else
            job.phase, job.closePopup = "paused", pending
            FP.UpdateDealBuy(job, "The server could not confirm the purchase. Check your mail before starting another batch.")
        end
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        pending.errorAt = GetTime()
        if pending.submitted then
            job.phase, job.closePopup = "paused", pending
            FP.UpdateDealBuy(job, "The server reported a problem. Check the purchase before starting another batch.")
        end
    elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and a == "ForeverProfit" and
        (tostring(b or ""):find("ConfirmCommoditiesPurchase", 1, true) or tostring(b or ""):find("StartCommoditiesPurchase", 1, true)) then
        if pending.intent then pending.intent.dismissed = true end
        job.closePopup, job.pending, job.phase, job.plan = pending, nil, "paused", nil
        FP.UpdateDealBuy(job, "The client blocked the purchase; nothing was counted. Refresh prices to retry, or use Find on AH.")
    end
end
