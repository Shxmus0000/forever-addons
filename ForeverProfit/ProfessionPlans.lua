local _, FP = ...

-- The companion owns routes. Forever Profit owns the workspace, inventory and
-- native purchase dialogs, so it can still load with the companion disabled.
local API = {WindowBackground = FP.WindowBackground, DialogHeading = FP.DialogHeading,
    Surface = FP.Surface, TabButton = FP.TabButton, Emphasize = FP.Emphasize}
ForeverProfitPlansAPI = API
API.AppendPrimaryItemPrices = FP.AppendPrimaryItemPrices

local function positiveInteger(value)
    return FP.Positive(value) and value == math.floor(value)
end

-- Notify open companion views once per redraw, never once per auction row.
-- A listener reads the committed market through the normal pricing functions.
local listeners, lastMarket, lastRevision = {}, nil, nil

function API.RegisterPriceListener(callback)
    if type(callback) == "function" then listeners[callback] = true end
end

function FP.RefreshPriceListeners()
    if not next(listeners) or not FP.market then return end
    local market = FP.AccountPlanning()
    if market == lastMarket and market.priceRevision == lastRevision then return end
    lastMarket, lastRevision = market, market.priceRevision
    for callback in pairs(listeners) do FP.Call(callback) end
end

-- Set Builder budgets use the current lowest buyout, without vendor substitution.
function API.AuctionUnit(itemID)
    if not FP.market or not positiveInteger(itemID) then return end
    local price = FP.GetAuctionPrice(itemID)
    if price and not price.stale and not price.incomplete then return price.unit, price.age end
end

local function validMaterials(needs)
    if not FP.db or type(needs) ~= "table" or not next(needs) then return false end
    for id, quantity in pairs(needs) do
        if not positiveInteger(id) or not positiveInteger(quantity) then return false end
    end
    return true
end

-- Older browsers supplied only combined totals, with no recipe identity.
function API.AddShoppingMaterials(needs)
    if not validMaterials(needs) then return false end
    local requests = FP.db.browserMaterials
    for id, quantity in pairs(needs) do requests[id] = (requests[id] or 0) + quantity end
    FP.QueueShoppingScan()
    FP.Refresh()
    return true
end

local function shoppingRecipe(recipe, crafts, totals)
    if type(recipe) ~= "table" or not positiveInteger(recipe.id) or type(recipe.name) ~= "string"
        or recipe.name == "" or (recipe.outputID ~= nil and not positiveInteger(recipe.outputID))
        or not positiveInteger(crafts) or crafts > 1000 or not validMaterials(totals) then return false end

    -- Snapshot the chosen ingredients. A new schematic or a different selection
    -- must never change the cost or quantities of an earlier request.
    local reagents = {}
    for id, total in pairs(totals) do
        if total % crafts ~= 0 then return false end
        reagents[#reagents + 1] = {itemID = id, quantity = total / crafts}
    end
    table.sort(reagents, function(a, b) return a.itemID < b.itemID end)
    local parts = {recipe.id, recipe.outputID or 0}
    for _, reagent in ipairs(reagents) do
        parts[#parts + 1] = reagent.itemID .. "=" .. reagent.quantity
    end
    return table.concat(parts, ":"), {
        id = recipe.id, name = recipe.name, outputID = recipe.outputID, reagents = reagents,
        icon = positiveInteger(recipe.icon) and recipe.icon or nil,
    }
end

function API.AddShoppingRecipe(recipe, crafts, totals)
    local key, snapshot = shoppingRecipe(recipe, crafts, totals)
    if not key then return false end
    local plans = FP.db.browserRecipes
    local count = (plans[key] and plans[key].crafts or 0) + crafts
    if count > 1000 then return false, "This recipe would exceed 1,000 crafts." end
    plans[key] = {browserKey = key, crafts = count, recipe = snapshot}
    FP.QueueShoppingScan()
    FP.Refresh()
    return true
end

-- Replace one profession atomically. Keep the sequence as well as the editable
-- rows: a recipe can occur on both sides of a training stop.
function API.AddShoppingPlan(profession, requests, supplies)
    if not FP.db or type(profession) ~= "string" or profession == "" or type(requests) ~= "table"
        or type(supplies) ~= "table" or (next(supplies) and not validMaterials(supplies))
        or (#requests == 0 and not next(supplies)) then return false end
    local route = {recipes = {}, batches = {}, supplies = FP.Copy(supplies)}
    for index, request in ipairs(requests) do
        if type(request) ~= "table" then return false end
        local key, recipe = shoppingRecipe(request.recipe, request.crafts, request.totals)
        if not key or (request.book ~= nil and not positiveInteger(request.book)) then return false end
        recipe.outputCount = request.recipe.outputCount or 1
        if not positiveInteger(recipe.outputCount) then return false end
        key = "plan:" .. profession .. ":" .. key
        local plan = route.recipes[key] or {browserKey = key, profession = profession, crafts = 0, recipe = recipe}
        plan.crafts = plan.crafts + request.crafts
        if plan.crafts > 1000 or plan.recipe.outputCount ~= recipe.outputCount then return false end
        plan.book, plan.lastBatch = request.book or plan.book, index
        route.recipes[key] = plan
        route.batches[index] = {key = key, crafts = request.crafts}
    end
    FP.db.skillPlans[profession] = route
    FP.QueueShoppingScan()
    FP.Refresh()
    return true
end

function API.OpenShopping()
    return FP.Navigate("shopping", nil, not FP.ahOpen)
end

-- Companion order cards use the same full-quantity reagent quote as the planner.
function API.MaterialCost(itemID, quantity)
    if not FP.market or not FP.Positive(quantity) then return end
    local price = FP.GetPrice(itemID, nil, "reagent", quantity)
    if not price or price.stale or price.incomplete then return end
    local cost, covered = FP.QuoteCost(price, quantity)
    if covered then return math.ceil(cost) end
end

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

local function scanBusy()
    return FP.scanner.job or FP.scanner.purchaseJob or FP.FullScanPending() or FP.DealBuyBusy()
        or FP.CancelBatchBusy()
end

local function scanPlan(targets)
    if FP.StartTargetScan("profession plan", nil, {targets = targets, purpose = "professionPlans"}) then
        return "Refreshing auction prices for " .. #targets .. " items."
    end
    return "The auction scan could not start. Try again when the auction house is ready."
end

function FP.PlanScanTick()
    if not FP.pendingPlanScan then return end
    if not FP.ahOpen then FP.pendingPlanScan = nil; return end
    if scanBusy() then return end
    local targets = FP.pendingPlanScan
    FP.pendingPlanScan = nil
    scanPlan(targets)
end

function API.RefreshPrices(needs, generated)
    FP.pendingPlanScan = nil
    if not FP.ahOpen then
        if not generated then return "Showing saved prices. Open the auction house for a fresh scan." end
        return
    end
    local targets = FP.ScanTargets("profession plan", nil, needs)
    if #targets == 0 then return "This range has no auction items." end
    local job = FP.scanner.job
    if job and (job.purpose == "professionPlans" or job.scope == "shopping") and #job.targets == #targets then
        local same = true
        for i, target in ipairs(targets) do
            if job.targets[i].identity ~= target.identity then same = false; break end
        end
        if same then return "Already scanning this plan." end
    end
    if scanBusy() then
        FP.pendingPlanScan = targets
        return "Plan scan queued until the auction house is free."
    end
    return scanPlan(targets)
end

local basket
local function checkoutButton()
    return basket.context and basket.context.buyLabel or "Buy entire plan"
end

local function report(message)
    basket.message = message
    FP.professionPlans.changed()
    FP.workflowNotice = nil
    FP.RefreshWorkflowUI()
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
                report(FP.ItemName(id) .. " / " .. book.seller .. ". Click " .. checkoutButton() .. " at the merchant.")
            elseif not FP.ahOpen then
                report("Open the auction house, then click " .. checkoutButton() .. " to continue.")
            elseif FP.Call(InCombatLockdown) then
                report("Click " .. checkoutButton() .. " after combat.")
            else
                local started = FP.StartPlanMaterialBuy(id, math.min(qty, FP.dealBuyLimit), basket)
                if FP.dealBuy and FP.dealBuy.checkout == basket and FP.DealBuyBusy() then
                    basket.job = FP.dealBuy
                    report("Buying " .. FP.ItemName(id) .. " / " .. qty .. " remaining.")
                elseif not started then
                    report("Could not open " .. FP.ItemName(id) .. ". Retry " .. checkoutButton() .. " or skip this material.")
                end
            end
            return
        end
    end
    basket.current, basket.finished = nil, true
    local skipped = 0
    for id in pairs(basket.skipped) do
        if outstanding(id, needs) > 0 then skipped = skipped + 1 else basket.skipped[id] = nil end
    end
    if skipped > 0 then
        report(skipped .. (skipped == 1 and " material skipped." or " materials skipped.") .. " Click " .. checkoutButton() .. " to retry.")
        return
    end
    for _, qty in pairs(needs) do
        if qty > 0 then
            report("Shopping list finished. Click " .. checkoutButton() .. " to recheck outstanding materials.")
            return
        end
    end
    basket.covered = true
    report("All materials covered. Collect any auction purchases from your mailbox.")
end

-- The guide and the purchase helper share one basket, one quote and one receipt handler.
function FP.PlanCheckoutStep()
    if not basket or not basket.guiding then return end
    local id, job = basket.current, basket.job
    local step = {checkout = basket, checkoutJob = job, stage = "Buy", itemID = id, enabled = true,
        title = id and ("Buy " .. FP.ItemName(id)) or "Profession plan checkout",
        progress = basket.context and (basket.context.profession .. " / target " .. basket.context.target) or "Profession plan",
        message = basket.message or "", action = "planReturn", label = "Return to skill plan"}
    step.canPause = not basket.vendorPending and not (job and job.pending)
    step.canSkip = step.canPause and id ~= nil and not (job and job.phase == "complete")
    if basket.finished then
        step.stage = "Done"
        step.label = "View craft order"
        if not basket.covered then
            step.title, step.action, step.label = "Review remaining materials", "planContinue", "Retry remaining materials"
        elseif basket.context then
            local collect = next(basket.needs(true)) ~= nil
            step.stage = collect and "Collect" or "Craft"
            step.title = collect and "Collect your profession materials" or "Materials ready for crafting"
            step.message = collect and "Collect the remaining materials from your mailbox, then follow the craft order." or
                "Your materials are in your bags. Follow the craft order in your skill plan."
        end
    elseif basket.vendorPending then
        step.enabled, step.label = false, "Waiting for merchant purchase"
    elseif job and job == FP.dealBuy then
        step.message = job.message or step.message
        step.progress = step.progress .. " / bought " .. job.done .. " of " .. job.requested
        if job.pending or job.phase == "scanning" or job.phase == "refreshing" or job.phase == "complete" then
            step.enabled = false
            step.label = job.pending and (job.pending.submitted and "Waiting for receipt" or "Confirm in WoW") or
                (job.phase == "complete" and "Preparing next material" or "Checking prices")
        elseif job.phase == "ready" and job.plan and job.plan.items[1] then
            local offer = job.plan.items[1]
            local ready, wait = FP.DealBuyReadiness(job)
            step.enabled, step.action = ready, "planOffer"
            step.quantity, step.cost, step.auctionID = offer.quantity, offer.buyoutAmount, offer.auctionID
            step.label = wait or ("Review " .. offer.quantity .. " for " .. FP.Money(offer.buyoutAmount))
        elseif job.phase == "paused" then
            step.action, step.label, step.enabled = "planRefresh", "Refresh material prices", FP.ahOpen
        end
    elseif id then
        local book = FP.professionPlans.vendorBooks[id]
        if book and merchantBook(id, book) then
            step.action, step.label = "planContinue", "Buy pattern from merchant"
        elseif not book and FP.ahOpen then
            step.action, step.label = "planContinue", "Continue checkout"
        end
    end
    return step
end

function FP.PlanCheckoutAction(step, control)
    if control == "skip" then
        if not step.canSkip then return false end
        API.Skip(basket.key)
        return true
    elseif control == "pause" then
        if not step.canPause then return false end
        basket.guiding = false
        if basket.job and FP.dealBuy == basket.job then
            credit(basket.job)
            FP.StopDealBuy()
            hideHelper()
            basket.job = nil
        end
        if basket.finished then FP.RefreshWorkflowUI()
        else report("Checkout paused. Click " .. checkoutButton() .. " to continue.") end
        return true
    end
    if step.action == "planOffer" then return FP.BuyNextDealAuction() end
    if step.action == "planRefresh" then return FP.RefreshDealBuy(true) end
    if step.action == "planContinue" then API.Buy(basket.key, basket.needs, basket.context); return true end
    basket.guiding = false
    return FP.OpenProfessionPlans(basket.context)
end

function FP.PlanOfferStillNeeded(job)
    if job.checkout ~= basket then return false end
    credit(job)
    if outstanding(job.key.itemID, basket.needs()) >= job.requested - job.done then return true end
    job.recheckPlan = true
    FP.StopDealBuy("Skill or inventory changed. Rechecking the remaining materials.")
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
            report("Merchant closed. Check your bags, then click " .. checkoutButton() .. " to continue.")
        end
        return
    end
    local job = basket.job
    if not job then return end
    credit(job)
    if job.phase == "complete" or job.recheckPlan and job.phase == "stopped" and not job.pending then
        basket.job = nil
        if job == FP.dealBuy then
            -- Let the previous dialog finish its native search refresh before handing the channel to the next material.
            if job.closePopup then FP.DealBuyTick() end
            hideHelper()
        end
        advance(false)
    elseif job.phase == "stopped" and not job.pending then
        basket.job = nil
        basket.guiding = false
        report("Checkout paused. Click " .. checkoutButton() .. " to continue.")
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

function API.Buy(key, needs, context)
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
        if not active.pending then FP.ShowDealBuyUI() end
        if not active.checkout or active.checkout.key ~= key then
            FP.Say(active.pending and "Finish the current purchase confirmation and wait for its receipt before switching plans." or
                "Close the current buyer before starting another plan.")
        end
        return
    end
    if basket and basket.key == key and basket.finished and next(basket.skipped) then
        -- Retry skipped lines with the original receipt limits, even if the mailbox is still updating.
        basket.skipped, basket.finished = {}, false
    end
    if not basket or basket.key ~= key or basket.finished then
        local initial, order = needs(), {}
        for id in pairs(initial) do order[#order + 1] = id end
        local books = FP.professionPlans.vendorBooks
        table.sort(order, function(a, b)
            if (books[a] ~= nil) ~= (books[b] ~= nil) then return books[a] == nil end
            return a < b
        end)
        basket = {key = key, needs = needs, context = context, initial = initial, order = order, received = {}, skipped = {}}
    end
    basket.guiding = true
    advance(true)
end
