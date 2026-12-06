local _, FP = ...
local SNAPSHOT_AGE, MIN_PROFIT, MIN_RETURN = 900, 500, 0.20

function FP.FlipEstimate(observation, limit)
    if not observation.complete then return end
    local levels = observation.levels or {}
    local cheap, comparison, support = levels[1], levels[2], levels[3]
    if not cheap or not comparison or not support or not FP.Positive(cheap.unit) or not FP.Positive(cheap.quantity) or
        not FP.DealBuyQuantity(math.min(cheap.quantity or 0, FP.dealBuyLimit)) or
        not FP.Positive(comparison.unit) or not FP.Positive(support.unit) or
        cheap.unit >= comparison.unit or comparison.unit >= support.unit then return end
    local resale = comparison.unit
    if resale * (1 - FP.db.settings.cut) < cheap.unit * (1 + MIN_RETURN) then return end
    local baseline, samples = FP.SaleBaseline(observation.itemKey)
    if samples >= 3 and FP.Positive(baseline) then resale = math.min(resale, baseline) end
    if limit then resale = math.min(resale, limit) end
    resale = math.floor(resale)
    local quantity = math.min(cheap.quantity, FP.dealBuyLimit)
    local net = math.floor(resale * (1 - FP.db.settings.cut))
    local cost = math.ceil(cheap.unit * quantity)
    local profit = net * quantity - cost
    if profit < MIN_PROFIT or profit < cost * MIN_RETURN then return end
    return {key = observation.itemKey, at = observation.at, unit = cheap.unit, unitNet = net,
        quantity = quantity, cost = cost, resale = resale, profit = profit}
end

function FP.FlipSnapshotFresh(at)
    return FP.Positive(at) and time() >= at and time() - at <= math.min(SNAPSHOT_AGE, FP.db.settings.maxAge)
end

function FP.FlipRows(at)
    local rows = {}
    if not FP.FlipSnapshotFresh(at) then return rows end
    for identity, quote in pairs(FP.market.quotes) do
        if quote.at == at and quote.source == "Full AH scan" and FP.KeyString(quote.itemKey) == identity then
            local candidate = FP.FlipEstimate(quote)
            if candidate then
                candidate.identity = identity
                rows[#rows + 1] = candidate
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.identity < b.identity
    end)
    return rows
end

function FP.FlipLiveEstimate(job)
    local observation = FP.NewObservation(job.key)
    local identity, seen = FP.KeyString(job.key), {}
    for _, row in ipairs(job.rows or {}) do
        if (not row.itemID or row.itemID == job.key.itemID) and (not row.itemKey or FP.KeyString(row.itemKey) == identity) then
            local unit
            if job.commodity then unit = row.unitPrice else unit = FP.ItemAuctionAmounts(row, job.key) end
            if FP.Positive(unit) and FP.Positive(row.quantity) and not job.attempted[row.auctionID] then
                if row.containsOwnerItem == false and row.containsAccountItem == false then
                    local previous = not job.commodity and seen[row.auctionID]
                    if previous then
                        if previous.buyoutAmount ~= row.buyoutAmount or previous.quantity ~= row.quantity or previous.itemLink ~= row.itemLink then return end
                    else
                        FP.AddListing(observation, unit, row.quantity)
                        if not job.commodity and row.auctionID then seen[row.auctionID] = row end
                    end
                elseif row.containsOwnerItem ~= true and row.containsAccountItem ~= true then
                    -- Unverified offers can change both the cheapest price and the resale comparison.
                    return
                end
            end
        end
    end
    local estimate = FP.FlipEstimate(FP.FinishObservation(observation), job.flip.resale)
    if estimate and estimate.unit <= job.maxUnitPrice then return estimate end
end

function FP.FlipPlanWorthBuying(plan, estimate)
    local profit = estimate.unitNet * plan.quantity - plan.cost
    return profit >= MIN_PROFIT and profit >= plan.cost * MIN_RETURN
end

local function current(batch)
    return FP.ahOpen and FP.market == batch.market and FP.cancelVisit == batch.visit and not FP.Call(InCombatLockdown)
end

function FP.StopFlipBatch(message, keepDialog)
    local batch = FP.flipBatch
    if not batch then return end
    FP.flipBatch, FP.flipBatchMessage = nil, message or "Scroll buying stopped."
    if keepDialog then FP.Say(FP.flipBatchMessage) end
    if not keepDialog and batch.job and FP.dealBuy == batch.job then
        FP.StopDealBuy()
        FP.dealBuyFrame:Hide()
    end
    FP.RefreshFlipWheel()
    FP.RefreshFlipUI()
end

function FP.StartFlipBatch(rows, budget)
    local pending = FP.dealBuy and FP.dealBuy.pending
    if FP.flipBatch or not FP.ahOpen or FP.Call(InCombatLockdown) or FP.CancelBatchBusy() or FP.DealBuyBusy() or
        (pending and pending.submitted) or not FP.Positive(budget) or budget ~= math.floor(budget) or #rows == 0 then return false end
    FP.flipBatch = {rows = FP.Copy(rows), budget = budget, spent = 0, purchased = 0, index = 0,
        market = FP.market, visit = FP.cancelVisit}
    FP.flipBatchMessage = nil
    FP.RefreshFlipWheel()
    FP.RefreshFlipUI()
    return true
end

function FP.FlipWheelOffer()
    local batch = FP.flipBatch
    local job = batch and batch.job
    local pending = job and job.pending
    if not batch or not current(batch) or not job or job ~= FP.dealBuy or job.phase ~= "confirming" or not pending or
        pending.submitted or pending.wheelTried or pending.errorAt or not FP.DealBuyQuoteCurrent(job) or
        FP.Call(C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady) ~= true then return end
    local popup = FP.DealBuyNativePopup(pending)
    if not popup then return end
    local cost = pending.offer.commodity and pending.quotedCost or pending.offer.buyoutAmount
    if pending.offer.commodity and not pending.quotedCost then return end
    if not FP.Positive(cost) or cost > batch.budget - batch.spent - job.spent or cost > (FP.Call(GetMoney) or 0) then return end
    local button
    if pending.offer.commodity then button = popup.BuyNowButton
    else button = popup.GetButton1 and popup:GetButton1() end
    if button and button:IsVisible() and button:IsEnabled() and type(button.Click) == "function" then return pending, button, cost end
end

function FP.BuyFlipWithWheel()
    local pending, button = FP.FlipWheelOffer()
    if not pending then return false end
    local aspect = Enum and Enum.ForbiddenAspect and Enum.ForbiddenAspect.ScriptedInput
    if FP.Call(button.HasAccessConstraints, button) or (aspect and FP.Call(button.HasAnyForbiddenAspects, button, aspect)) then
        FP.StopFlipBatch("WoW requires a click on its purchase confirmation for this offer.", true)
        return false
    end
    pending.wheelTried = true
    local job, done = FP.dealBuy, FP.dealBuy.done
    local ok = pcall(button.Click, button, "LeftButton")
    if not ok or (not pending.submitted and job.done == done) then
        FP.StopFlipBatch("WoW did not accept scroll buying. Use its purchase button if the confirmation is still open.", true)
        return false
    end
    FP.RefreshFlipWheel()
    return true
end

function FP.FlipBatchTick()
    local batch = FP.flipBatch
    if not batch then return end
    if not current(batch) then FP.StopFlipBatch(); return end
    local job = batch.job
    if job then
        if FP.dealBuy ~= job or job.phase == "stopped" or job.flipCancelled then FP.StopFlipBatch(); return end
        if job.phase == "paused" and job.pending then
            FP.StopFlipBatch("Purchase receipt is unresolved. Check the result before arming again.", true); return
        end
        if job.phase == "complete" or job.phase == "paused" then
            batch.spent, batch.purchased = batch.spent + job.spent, batch.purchased + job.done
            batch.job = nil
            FP.StopDealBuy(); FP.dealBuyFrame:Hide()
        elseif job.phase == "ready" and FP.DealBuyReadiness(job) then
            FP.BuyNextDealAuction()
        elseif job.phase == "confirming" and not FP.DealBuyQuoteCurrent(job) then
            FP.StopFlipBatch("The purchase quote expired. Arm again to recheck the listings."); return
        end
    else
        if FP.DealBuyBusy() or FP.CancelBatchBusy() then FP.StopFlipBatch("Another auction action took over."); return end
        batch.index = batch.index + 1
        local candidate, remaining = batch.rows[batch.index], batch.budget - batch.spent
        if not candidate or remaining <= 0 then
            FP.StopFlipBatch("Queue finished. Bought " .. batch.purchased .. " items for " .. FP.Money(batch.spent) .. "."); return
        end
        if not FP.FlipSnapshotFresh(candidate.at) then FP.StopFlipBatch("The market snapshot expired. Scan again for new candidates."); return end
        batch.job = FP.StartFlipAuctionBuy(candidate, remaining)
    end
    FP.RefreshFlipWheel()
end
