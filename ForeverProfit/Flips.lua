local _, FP = ...
local SNAPSHOT_AGE, MIN_PROFIT, MIN_RETURN = 900, 500, 0.20

local function estimateFlip(observation, cheap, comparison, support, limit)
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

function FP.FlipEstimate(observation, limit)
    if not observation.complete then return end
    local levels = observation.levels or {}
    return estimateFlip(observation, levels[1], levels[2], levels[3], limit)
end

function FP.FlipSnapshotFresh(at)
    return FP.Positive(at) and time() >= at and time() - at <= math.min(SNAPSHOT_AGE, FP.db.settings.maxAge)
end

local function rankFlips(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.identity < b.identity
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
    table.sort(rows, rankFlips)
    return rows
end

function FP.QueueFlipPreview(job, identity)
    local preview = job.flipPreview
    if not preview or preview.queued[identity] then return end
    preview.tail = preview.tail + 1
    preview.queue[preview.tail], preview.queued[identity] = identity, true
end

function FP.ActiveFlipPreview()
    local job = FP.scanner.job
    if not job or job.kind ~= "full" or job.equipmentOnly or not job.liveDeals or job.liveDeals.market ~= FP.market or
        not FP.FlipSnapshotFresh(job.at) then return end
    local preview = job.flipPreview
    if not preview then
        -- Opening the panel midway through a scan also picks up the resolved rows.
        preview = {queue = {}, queued = {}, offers = {}, rows = {}, head = 1, tail = 0,
            nextRefresh = 0, cut = FP.db.settings.cut}
        job.flipPreview = preview
        for identity in pairs(job.snapshot) do FP.QueueFlipPreview(job, identity) end
    end
    return preview, job
end

local function previewEstimate(observation)
    if observation.complete then return FP.FlipEstimate(observation) end
    -- Only three bands are needed. Inspect the collecting observation without
    -- sorting it or converting it to a complete market price.
    local low, middle, high = math.huge, math.huge, math.huge
    local tiers = observation.tiers or {}
    for unit in pairs(tiers) do
        if unit < low then low, middle, high = unit, low, middle
        elseif unit < middle then middle, high = unit, middle
        elseif unit < high then high = unit end
    end
    if high == math.huge then return end
    return estimateFlip(observation, {unit = low, quantity = tiers[low]}, {unit = middle}, {unit = high})
end

function FP.RecordFlipPreview(job, identity)
    local preview, quote = job.flipPreview, job.snapshot[identity]
    if not preview or not quote then return end
    local offer
    if not (job.purchasedItems and job.purchasedItems[quote.itemKey.itemID]) then offer = previewEstimate(quote) end
    if offer then offer.identity = identity end
    if preview.offers[identity] or offer then preview.changed = true end
    preview.offers[identity] = offer
end

local function previewRows(preview, excluded, purchased)
    local rows = {}
    for _, offer in pairs(preview.offers) do
        local id = offer.key.itemID
        if not (excluded and excluded[id]) and not (purchased and purchased[id]) then rows[#rows + 1] = offer end
    end
    table.sort(rows, rankFlips)
    return rows
end

function FP.FlipPreviewTick()
    local panel = FP.flipFrame
    if not panel or not panel:IsVisible() then return end
    local preview, job = FP.ActiveFlipPreview()
    if not preview then return end
    if preview.cut ~= FP.db.settings.cut then
        preview.cut = FP.db.settings.cut
        for identity in pairs(job.snapshot) do FP.QueueFlipPreview(job, identity) end
    end
    local start = type(debugprofilestop) == "function" and debugprofilestop()
    local limit = math.min(preview.tail, preview.head + 119)
    while preview.head <= limit do
        local identity = preview.queue[preview.head]
        preview.queue[preview.head], preview.queued[identity] = nil, nil
        preview.head = preview.head + 1
        FP.RecordFlipPreview(job, identity)
        if start and debugprofilestop() - start >= 2 then break end
    end
    if preview.head > preview.tail then preview.queue, preview.head, preview.tail = {}, 1, 0 end
    local now = GetTime()
    if now >= preview.nextRefresh then
        preview.nextRefresh = now + .4
        if preview.changed then preview.rows, preview.changed = previewRows(preview, nil, job.purchasedItems), nil end
        FP.RefreshFlipUI()
    end
end

function FP.SavePartialFlipPreview(job, incomplete, partial)
    local preview = job.flipPreview
    if not preview then return end
    -- A partial snapshot may be unsuitable for the shared price cache. Keep
    -- the resolved variants available in Flips for fresh per-item checks.
    FP.partialFlipPreview = partial and {market = FP.market, visit = FP.cancelVisit, at = job.at, cut = preview.cut,
        rows = previewRows(preview, incomplete, job.purchasedItems)} or nil
end

function FP.PartialFlipPreview(at)
    local preview = FP.partialFlipPreview
    if preview and preview.market == FP.market and preview.visit == FP.cancelVisit and preview.at == at and preview.cut == FP.db.settings.cut and
        FP.FlipSnapshotFresh(at) then return preview end
end

function FP.InvalidatePartialFlipItem(itemID)
    local preview = FP.partialFlipPreview
    if not preview or preview.market ~= FP.market then return end
    for index = #preview.rows, 1, -1 do
        if preview.rows[index].key.itemID == itemID then table.remove(preview.rows, index) end
    end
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
