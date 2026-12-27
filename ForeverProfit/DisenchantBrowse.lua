local _, FP = ...
local S = FP.scanner
local PAGE_LIMIT, ROW_LIMIT, CHECK_LIMIT = 8, 600, 16
-- Spend at most half the search budget before the final profit ranking.
local EARLY_LIMIT, PER_PAGE = 8, 2
local RESPONSE_TIMEOUT, SCAN_TIMEOUT = 20, 60
local LEAD_LIMIT, LEAD_AGE, LEAD_RECHECK = 256, 1800, 600

local function inNativeMode(name, frame)
    local ah, modes = AuctionHouseFrame, AuctionHouseFrameDisplayMode
    return ah and modes and modes[name] and ah.GetDisplayMode and ah:GetDisplayMode() == modes[name] and
        ah[frame] and ah[frame]:IsVisible()
end

local function equipmentKey(key)
    return type(key) == "table" and FP.Positive(key.itemID) and FP.Positive(key.itemLevel) and
        key.itemID == math.floor(key.itemID) and key.itemLevel == math.floor(key.itemLevel) and
        FP.Finite(key.itemSuffix or 0) and (key.itemSuffix or 0) == math.floor(key.itemSuffix or 0) and
        (key.battlePetSpeciesID or 0) == 0
end

function FP.AutomaticDisenchantVisible()
    return FP.DisenchantDealsVisible() and not (inNativeMode("Buy", "BrowseResultsFrame") or
        inNativeMode("ItemBuy", "ItemBuyFrame") or inNativeMode("CommoditiesBuy", "CommoditiesBuyFrame"))
end

function FP.NativeDisenchantDetail(key)
    return equipmentKey(key) and (S.nativeBrowseUsed or S.nativeBrowseOwner) and inNativeMode("ItemBuy", "ItemBuyFrame") and
        FP.KeyString(AuctionHouseFrame.ItemBuyFrame.itemKey) == FP.KeyString(key) and
        FP.DisenchantEligibility(key, nil, nil, "metadata") ~= false
end

local function browseLeads()
    if type(FP.market.disenchantBrowseLeads) ~= "table" then FP.market.disenchantBrowseLeads = {} end
    return FP.market.disenchantBrowseLeads
end

function FP.CaptureVisibleDisenchantGear(getEntry, first, last)
    if not FP.ahOpen or not S.nativeBrowseOwner or not inNativeMode("Buy", "BrowseResultsFrame") or
        not FP.Positive(first) or not FP.Positive(last) or last < first then return end
    local leads, now, changed = browseLeads(), time(), false
    for index = first, last do
        local row = getEntry(index)
        local key = type(row) == "table" and row.itemKey
        if equipmentKey(key) and FP.Positive(row.minPrice) and FP.Positive(row.totalQuantity) then
            local identity = FP.KeyString(key)
            local old = leads[identity]
            if old and now - old.seenAt < LEAD_AGE and old.minPrice == row.minPrice and old.totalQuantity == row.totalQuantity and
                now < (old.checkedAt or now) + LEAD_RECHECK then
                old.seenAt = now
            elseif FP.DisenchantEligibility(key, nil, nil, "metadata") ~= false then
                leads[identity] = {itemKey = FP.Copy(key), minPrice = row.minPrice, totalQuantity = row.totalQuantity, seenAt = now}
                changed = true
            end
        end
    end
    if not changed then return end
    S.nativeBrowseUsed = true
    local ordered = {}
    for identity, lead in pairs(leads) do
        if now - lead.seenAt >= LEAD_AGE then leads[identity] = nil
        else ordered[#ordered + 1] = identity end
    end
    if #ordered <= LEAD_LIMIT then return end
    table.sort(ordered, function(a, b)
        local firstSeen, secondSeen = leads[a].seenAt, leads[b].seenAt
        if firstSeen == secondSeen then return a < b end
        return firstSeen < secondSeen
    end)
    for i = 1, #ordered - LEAD_LIMIT do leads[ordered[i]] = nil end
end

function FP.MarkDisenchantBrowseChecked(identity, lead, success)
    local leads = FP.market.disenchantBrowseLeads
    local current = leads and leads[identity]
    if not current or (lead and current ~= lead) then return end
    if success then current.checkedAt, current.retryAt = time(), nil
    else current.retryAt = time() + 120 end
end

function FP.CanQuickDisenchantScan()
    local api = C_AuctionHouse
    return api and type(api.SendBrowseQuery) == "function" and type(api.GetBrowseResults) == "function" and
        type(api.HasFullBrowseResults) == "function"
end

local function resetRank(job)
    job.candidates, job.materials, job.pendingItems, job.rejected, job.cursor = {}, {}, {}, {}, 1
    job.rankCap, job.coldSingle = nil, nil
end

function FP.ResetDisenchantBrowse(job, now)
    job.phase, job.started, job.deadline, job.pages = "request", now, nil, 0
    job.rows, job.seen = {}, {}
    job.checked, job.perItem, job.checkCount = {}, {}, 0
    job.earlyRows, job.suspendedAt, job.pagesReplaced = nil, nil, nil
    job.materialsRequested, job.metadataDeadline, job.rankAgainAt = {}, nil, nil
    resetRank(job)
end

function FP.StartDisenchantBrowse(automatic)
    if not FP.ahOpen or S.job or S.purchaseJob or FP.DealBuyBusy() or FP.CancelBatchBusy() or FP.Call(InCombatLockdown) then return false end
    if not FP.CanQuickDisenchantScan() then
        FP.ScannerStatus("Quick scan is unavailable. Use Scan equipment for the full snapshot.")
        return false
    end
    FP.ResumeRecipeScan()
    FP.ReplaceLateFullScan()
    local job = {kind = "disenchantBrowse", purpose = "disenchantBrowse", autoGear = automatic, market = FP.market}
    FP.ResetDisenchantBrowse(job, GetTime())
    S.job = job
    S.quickGearUsed = true
    FP.ScannerStatus("Quick scan: browsing weapons and armour...")
    FP.ScanTick()
    return true
end

local function priceCap(settings)
    local cap = settings.disenchantDealMaxUnitPrice or math.huge
    if settings.disenchantWheelBuy or settings.disenchantDealAffordable then cap = math.min(cap, FP.Call(GetMoney) or 0) end
    return cap
end

function FP.RunAutomaticDisenchantChecks()
    if not S.autoGearVisit or S.stopAutoGear or S.purchaseJob or S.lateFull or FP.DealBuyBusy() or FP.CancelBatchBusy() or
        FP.Call(InCombatLockdown) or not FP.AutomaticDisenchantVisible() then return end
    local now = time()
    if now < (S.nextBrowseLeadCheck or 0) then return end
    S.nextBrowseLeadCheck = now + 2
    local cap, rows = priceCap(FP.db.settings), {}
    for identity, lead in pairs(FP.market.disenchantBrowseLeads or {}) do
        if now - lead.seenAt >= LEAD_AGE then FP.market.disenchantBrowseLeads[identity] = nil
        elseif not lead.checkedAt and now >= (lead.retryAt or 0) and lead.minPrice <= cap then
            rows[#rows + 1] = lead
        end
    end
    if #rows > 0 then
        local job = {kind = "disenchantBrowse", purpose = "disenchantBrowse", autoGear = true, browseCapture = true,
            market = FP.market}
        FP.ResetDisenchantBrowse(job, GetTime())
        job.phase, job.rows = "rank", rows
        S.job = job
        FP.ScannerStatus("Checking equipment seen while browsing the auction house.")
        return
    end
    if not S.recoverGear and not S.nativeBrowseUsed and not S.quickGearUsed and FP.CanQuickDisenchantScan() then
        FP.StartDisenchantBrowse(true)
    end
end

function FP.DisenchantBrowseEvent(event, added)
    local job = S.job
    if not job or job.kind ~= "disenchantBrowse" or job.external or
        (job.phase ~= "waiting" and job.phase ~= "waitingPage") then return end
    if S.purchaseJob and S.purchaseJob.external and S.purchaseJob.external.kind == "browse" then
        job.external = FP.Copy(S.purchaseJob.external)
        return
    end
    local rows = event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and added or nil
    if type(rows) ~= "table" then rows = FP.Call(C_AuctionHouse.GetBrowseResults) end
    if type(rows) ~= "table" then return end
    local singles = {}
    for _, result in ipairs(rows) do
        if #job.rows >= ROW_LIMIT then break end
        local key = type(result) == "table" and result.itemKey
        if equipmentKey(key) and FP.Positive(result.minPrice) and FP.Positive(result.totalQuantity) then
            local identity = FP.KeyString(key)
            local existing = job.seen[identity]
            if existing and result.minPrice < existing.minPrice then
                existing.minPrice, existing.totalQuantity = result.minPrice, result.totalQuantity
            elseif not existing then
                existing = {itemKey = FP.Copy(key), minPrice = result.minPrice, totalQuantity = result.totalQuantity}
                job.seen[identity], job.rows[#job.rows + 1] = existing, existing
            end
            if existing.totalQuantity == 1 and not existing.shortlisted then
                existing.shortlisted = true
                singles[#singles + 1] = existing
            end
        end
    end
    job.pages = job.pages + 1
    local api = C_AuctionHouse
    local finished = #job.rows >= ROW_LIMIT or job.pages >= PAGE_LIMIT or FP.Call(api.HasFullBrowseResults) == true
    job.phase = (finished or type(api.RequestMoreBrowseResults) ~= "function") and "rank" or "more"
    if job.phase == "more" and #singles > 0 and job.checkCount < EARLY_LIMIT then
        job.earlyRows, job.phase = singles, "rank"
    end
    resetRank(job)
    job.deadline = nil
    S.message = "Quick scan: " .. #job.rows .. " equipment variants found."
end

local function freshMaterialPrice(id)
    local price = FP.DisenchantMarketPrice(id)
    if price and not FP.DisenchantMaterialNeedsCheck(id, price) then return price end
end

local function rankGear(job, rows)
    local started = type(debugprofilestop) == "function" and debugprofilestop() or nil
    local stop = math.min(#rows, job.cursor + 31)
    job.rankCap = job.rankCap or priceCap(FP.db.settings)
    local cap = job.earlyRows and math.min(job.rankCap, FP.Call(GetMoney) or 0) or job.rankCap
    while job.cursor <= stop do
        local row = rows[job.cursor]
        local identity = FP.KeyString(row.itemKey)
        if not job.checked[identity] and row.minPrice <= cap then
            if not FP.IsDisenchantExcluded(row.itemKey.itemID) then
                local profit, reason = FP.AuctionDisenchantResult(row, job.materials, job.pendingItems, freshMaterialPrice)
                if FP.Positive(profit) then
                    job.candidates[#job.candidates + 1] = {itemID = row.itemKey.itemID, key = row.itemKey, dealEquipment = true,
                        identity = identity, price = row.minPrice, profit = profit, single = row.totalQuantity == 1,
                        browseLead = job.browseCapture and row or nil}
                elseif reason == "prices" and job.earlyRows and (not job.coldSingle or row.minPrice < job.coldSingle.minPrice) then
                    job.coldSingle = row
                elseif job.browseCapture then job.rejected[row] = false end
            elseif job.browseCapture then
                job.rejected[row] = true
            end
        end
        job.cursor = job.cursor + 1
        if started and debugprofilestop() - started >= 2 then break end
    end
end

local function runChecks(job, targets, scope)
    job.suspendedAt = GetTime()
    S.job = nil
    FP.StartTargetScan(scope, nil, {targets = targets, purpose = "disenchantDeals", quickGear = true,
        autoGear = job.autoGear, market = job.market, resumeDisenchantBrowse = job})
end

local function chooseGear(job, limit, singlesOnly, equipment)
    local settings = FP.db.settings
    equipment = equipment or {}
    local gold = singlesOnly and (FP.Call(GetMoney) or 0) or math.huge
    local minimum = settings.disenchantDealMinUnitProfit or 0
    local minimumReturn = settings.disenchantWheelBuy and settings.disenchantWheelMinReturn or 0
    table.sort(job.candidates, function(a, b)
        if singlesOnly and a.price ~= b.price then return a.price < b.price end
        if a.profit ~= b.profit then return a.profit > b.profit end
        if a.price ~= b.price then return a.price < b.price end
        return a.identity < b.identity
    end)
    for _, candidate in ipairs(job.candidates) do
        if #equipment >= limit then break end
        local id = candidate.itemID
        local qualifies = candidate.profit >= minimum and FP.DisenchantReturnPercent(candidate.profit, candidate.price) >= minimumReturn
        if candidate.browseLead and not qualifies then
            FP.MarkDisenchantBrowseChecked(candidate.identity, candidate.browseLead, false)
        elseif qualifies and not job.checked[candidate.identity] and (not singlesOnly or candidate.single) and
            candidate.price <= gold and (job.perItem[id] or 0) < 2 then
            equipment[#equipment + 1] = candidate
            job.perItem[id] = (job.perItem[id] or 0) + 1
            job.checked[candidate.identity], job.checkCount = true, job.checkCount + 1
        end
    end
    return equipment
end

local function startChecks(job)
    local settings = FP.db.settings
    local cap = priceCap(settings)
    if cap ~= job.rankCap then resetRank(job); return end
    local ids, targets = {}, {}
    local materials = job.materials
    if job.coldSingle then
        -- Price just the cheapest cold lead here. The final pass collects
        -- the remaining material types once all pages have arrived.
        materials = {}
        FP.AuctionDisenchantResult(job.coldSingle, materials, {}, freshMaterialPrice)
    end
    for id in pairs(materials) do
        if not job.materialsRequested[id] and FP.DisenchantMaterialNeedsCheck(id) then ids[#ids + 1] = id end
    end
    -- Don't hold up a ready single for unrelated materials or item metadata.
    if (job.earlyRows or #ids > 0 or next(job.pendingItems)) and job.checkCount < EARLY_LIMIT then
        local early = chooseGear(job, math.min(PER_PAGE, EARLY_LIMIT - job.checkCount), true)
        if #early > 0 then
            if job.earlyRows then job.earlyRows, job.phase = nil, "more" end
            resetRank(job)
            runChecks(job, early, "quick disenchant scan")
            return
        end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        job.materialsRequested[id] = true
        targets[#targets + 1] = {itemID = id, key = FP.ItemKey(id)}
    end
    if #targets > 0 then
        resetRank(job)
        runChecks(job, targets, "disenchant materials")
        return
    end
    if job.earlyRows then
        job.earlyRows, job.phase = nil, "more"
        return
    end
    if next(job.pendingItems) then
        local now = GetTime()
        -- On a cold cache, give item data a few seconds. Keep ready deals moving.
        job.metadataDeadline = job.metadataDeadline or now + (#job.candidates > 0 and .75 or 4)
        if now < job.metadataDeadline then
            job.rankAgainAt = math.min(now + 1, job.metadataDeadline)
            return
        end
    end
    for row, excluded in pairs(job.rejected) do FP.MarkDisenchantBrowseChecked(FP.KeyString(row.itemKey), row, excluded) end
    -- Reserve the rest for the highest estimated profits, even when a lot of
    -- low-margin singles are listed. A one-page scan also gets a fast first pair.
    local remaining = CHECK_LIMIT - job.checkCount
    local first = job.checkCount == 0 and chooseGear(job, PER_PAGE, true) or nil
    local equipment = chooseGear(job, remaining, false, first)
    job.completed = true
    S.job = nil
    if #equipment == 0 then
        local message = job.checkCount > 0 and ("Quick scan finished. Checked " .. job.checkCount .. " equipment variants.") or
            job.browseCapture and "No matching equipment in the saved browse results checked." or
            "Quick scan found no matching candidates in the equipment pages checked."
        if next(job.pendingItems) then message = message .. " Some item data is still loading." end
        FP.ScannerStatus(message)
        return
    end
    FP.StartTargetScan(job.browseCapture and "equipment seen on the AH" or "quick disenchant scan", nil,
        {targets = equipment, purpose = "disenchantDeals", quickGear = true, autoGear = job.autoGear, market = job.market})
end

function FP.DisenchantBrowseTick(job)
    local api, now = C_AuctionHouse, GetTime()
    if job.suspendedAt then job.started, job.suspendedAt = job.started + now - job.suspendedAt, nil end
    if job.pagesReplaced then
        -- A foreground browse owns the remaining pages. Only rank the
        -- equipment we already captured from our own query.
        job.phase, job.earlyRows, job.pagesReplaced = "rank", nil, nil
        resetRank(job)
    end
    if job.phase == "rank" then
        if job.rankAgainAt then
            if now < job.rankAgainAt then return end
            job.rankAgainAt = nil
            resetRank(job)
        end
        local rows = job.earlyRows or job.rows
        rankGear(job, rows)
        if job.cursor > #rows then startChecks(job) end
        if S.job ~= job or job.phase ~= "more" then return end
    end
    if now - job.started > SCAN_TIMEOUT or job.deadline and now >= job.deadline then
        FP.CancelScan("Quick scan timed out. Previous deals were kept.")
        return
    end
    if now < S.nextRequest or FP.Call(api.IsThrottledMessageSystemReady) ~= true then return end
    if job.phase == "request" then
        local rarity, order = Enum and Enum.AuctionHouseFilter, Enum and Enum.AuctionHouseSortOrder
        job.phase, job.deadline = "waiting", now + RESPONSE_TIMEOUT
        if not FP.ScannerRequest(api.SendBrowseQuery, {searchString = "", sorts = {{sortOrder = order and order.Price or 0, reverseSort = false}},
            filters = rarity and {rarity.UncommonQuality, rarity.RareQuality, rarity.EpicQuality} or {},
            itemClassFilters = {{classID = 2}, {classID = 4}}}) then
            FP.CancelScan("The server could not start Quick scan. Previous deals were kept.")
        end
    elseif job.phase == "more" then
        job.phase, job.deadline = "waitingPage", now + RESPONSE_TIMEOUT
        local ok, full = FP.ScannerRequest(api.RequestMoreBrowseResults)
        if not ok then FP.CancelScan("The next equipment page was unavailable. Previous deals were kept.")
        elseif full == true and job.phase == "waitingPage" then FP.DisenchantBrowseEvent() end
    end
end
