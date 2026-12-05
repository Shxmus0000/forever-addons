local _, FP = ...

-- The companion owns routes. Forever Profit owns the workspace, inventory and
-- native purchase dialogs, so it can still load with the companion disabled.
local API = {WindowBackground = FP.WindowBackground, DialogHeading = FP.DialogHeading,
    Surface = FP.Surface, TabButton = FP.TabButton, Emphasize = FP.Emphasize}
ForeverProfitPlansAPI = API

function API.Register(provider)
    FP.professionPlans = provider
    if FP.frame then FP.RefreshNavigationTabs(FP.frame) end
    local panel = FP.nativeProfessionPage and FP.nativeProfessionPage.ForeverProfitDetails
    if panel then panel.skillPlan:Show() end
    if FP.db then FP.Refresh() end
end

function FP.OpenProfessionPlans(context)
    return FP.Navigate("planning", "professionPlans", true, context)
end
API.Open = FP.OpenProfessionPlans

function API.CountStock(id)
    local stock = FP.InventoryAvailability(id, false)
    return stock.bags + stock.mail + stock.incoming
end

function API.RefreshPrices(needs)
    if not FP.ahOpen then return "Showing saved prices. Open the auction house for a fresh scan." end
    if FP.DealBuyBusy() or FP.scanner.job or FP.FullScanPending() then return "A scan or purchase is in progress." end
    local targets = {}
    for id in pairs(needs) do
        if not FP.professionPlans.vendorBooks[id] then targets[#targets + 1] = {itemID = id, key = FP.ItemKey(id)} end
    end
    if #targets == 0 then return "This range needs no auction purchases." end
    table.sort(targets, function(a, b) return a.itemID < b.itemID end)
    if FP.StartTargetScan("profession plan", nil, {targets = targets, purpose = "professionPlans"}) then
        return "Refreshing auction prices for " .. #targets .. " materials."
    end
    return "The auction scan could not start. Try again when the auction house is ready."
end

local basket
local function report(message)
    basket.message = message
    FP.professionPlans.changed()
end

function API.Status(key)
    if basket and basket.key == key then return basket.message end
end

local function outstanding(id, needs)
    return math.min(needs[id] or 0, basket.initial[id] - (basket.received[id] or 0))
end

local function credit(job)
    local delta = job.done - (job.checkoutCredited or 0)
    if delta > 0 then
        local id = job.key.itemID
        basket.received[id] = (basket.received[id] or 0) + delta
        job.checkoutCredited = job.done
    end
end

local function hideHelper()
    local f = FP.dealBuyFrame
    if f and f:IsShown() then f.suspended = true; f:Hide(); f.suspended = nil end
end

local function merchantBook(id, book)
    if not MerchantFrame or not MerchantFrame:IsShown() then return end
    for slot = 1, FP.Call(GetMerchantNumItems) or 0 do
        if tonumber((FP.Call(GetMerchantItemLink, slot) or ""):match("item:(%d+)")) == id then
            local info = FP.MerchantSlotInfo(slot)
            if info and info.isPurchasable and not info.hasExtendedCost and not info.currencyID and
                info.stackCount == 1 and (info.numAvailable == -1 or FP.Positive(info.numAvailable)) and
                FP.Positive(info.price) and info.price <= book.cost and info.price <= (FP.Call(GetMoney) or 0) then
                return slot
            end
        end
    end
end

local function advance(playerClick)
    local needs = basket.needs()
    for _, id in ipairs(basket.order) do
        local qty = outstanding(id, needs)
        if qty > 0 and not basket.skipped[id] then
            basket.current = id
            local book = FP.professionPlans.vendorBooks[id]
            if book then
                local slot = merchantBook(id, book)
                if playerClick and slot and type(BuyMerchantItem) == "function" and not FP.Call(InCombatLockdown) then
                    basket.vendorPending = {id = id, before = FP.BagCount(id)}
                    local ok = pcall(BuyMerchantItem, slot, 1)
                    if ok then report("Waiting for " .. FP.ItemName(id) .. " to arrive in your bags."); return end
                    basket.vendorPending = nil
                end
                report(FP.ItemName(id) .. " / " .. book.seller .. ". Click Buy entire plan at the merchant.")
            elseif not FP.ahOpen then
                report("Open the auction house, then click Buy entire plan to continue.")
            elseif FP.Call(InCombatLockdown) then
                report("Click Buy entire plan after combat.")
            else
                local started = FP.StartPlanMaterialBuy(id, math.min(qty, FP.dealBuyLimit), basket)
                if FP.dealBuy and FP.dealBuy.checkout == basket and FP.DealBuyBusy() then
                    basket.job = FP.dealBuy
                    report("Buying " .. FP.ItemName(id) .. " / " .. qty .. " remaining.")
                elseif not started then
                    report("Could not open " .. FP.ItemName(id) .. ". Retry Buy entire plan or skip this material.")
                end
            end
            return
        end
    end
    basket.current, basket.finished = nil, true
    local skipped = 0
    for id in pairs(basket.skipped) do if outstanding(id, needs) > 0 then skipped = skipped + 1 end end
    if skipped > 0 then report(skipped .. (skipped == 1 and " material skipped." or " materials skipped.") .. " Click Buy entire plan to retry.")
    elseif next(needs) then report("Shopping list finished. Click Buy entire plan to recheck outstanding materials.")
    else report("All materials covered. Collect auction purchases from your mailbox.") end
end

function FP.PlanOfferStillNeeded(job)
    if job.checkout ~= basket then return false end
    credit(job)
    if outstanding(job.key.itemID, basket.needs()) >= job.requested - job.done then return true end
    FP.StopDealBuy("Skill or inventory changed. Reopen Buy entire plan to review the remaining quantity.")
    report(job.message)
    return false
end

function FP.PlanCheckoutTick()
    if not basket then return end
    if basket.vendorPending then
        local p = basket.vendorPending
        if FP.BagCount(p.id) > p.before then
            basket.received[p.id] = (basket.received[p.id] or 0) + 1
            basket.vendorPending = nil
            advance(false)
        elseif not MerchantFrame or not MerchantFrame:IsShown() then
            basket.vendorPending = nil
            report("Merchant closed. Check your bags, then click Buy entire plan to continue.")
        end
        return
    end
    local job = basket.job
    if not job then return end
    credit(job)
    if job.phase == "complete" then
        basket.job = nil
        if job == FP.dealBuy then hideHelper() end
        advance(false)
    elseif job.phase == "stopped" and not job.pending then
        basket.job = nil
        report("Checkout paused. Click Buy entire plan to continue.")
    end
end

function API.Skip(key)
    if not basket or basket.key ~= key or not basket.current or basket.vendorPending then return end
    local job = basket.job
    if job then
        if job.pending then report("Finish the open purchase confirmation first."); return end
        credit(job)
        if FP.dealBuy == job then FP.StopDealBuy(); hideHelper() end
        basket.job = nil
    end
    basket.skipped[basket.current] = true
    advance(false)
end

function API.CanSkip(key)
    return basket and basket.key == key and basket.current and not basket.vendorPending
end

function FP.SkipCurrentPlanMaterial()
    if basket then API.Skip(basket.key) end
end

function API.Buy(key, needs)
    if basket and basket.vendorPending then report("Waiting for the merchant purchase."); return end
    local active = FP.dealBuy
    -- A newly generated range supersedes its old unsubmitted basket. Keep any
    -- purchase already on the server attached to the original receipt handler.
    if active and basket and active.checkout == basket and basket.key ~= key and not active.pending then
        credit(active)
        if FP.DealBuyBusy() then FP.StopDealBuy() end
        hideHelper()
        basket.job = nil
    else
        FP.PlanCheckoutTick()
        active = FP.dealBuy
    end
    if active and (active.pending or FP.DealBuyBusy()) then
        FP.ShowDealBuyUI()
        if not active.checkout or active.checkout.key ~= key then FP.Say("Close the current buyer before starting another plan.") end
        return
    end
    if not basket or basket.key ~= key or basket.finished then
        local initial, order = needs(), {}
        for id in pairs(initial) do order[#order + 1] = id end
        local books = FP.professionPlans.vendorBooks
        table.sort(order, function(a, b)
            if (books[a] ~= nil) ~= (books[b] ~= nil) then return books[a] == nil end
            return a < b
        end)
        basket = {key = key, needs = needs, initial = initial, order = order, received = {}, skipped = {}}
    end
    advance(true)
end
