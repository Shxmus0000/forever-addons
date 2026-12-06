local _, FP = ...
local S = FP.scanner
local PAGE_LIMIT, ROW_LIMIT, CHECK_LIMIT = 8, 600, 16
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
    job.rankCap = nil
end

function FP.ResetDisenchantBrowse(job, now)
    job.phase, job.started, job.deadline, job.pages = "request", now, nil, 0
    job.rows, job.seen = {}, {}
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
    for _, result in ipairs(rows) do
        if #job.rows >= ROW_LIMIT then break end
        local key = type(result) == "table" and result.itemKey
        if equipmentKey(key) and FP.Positive(result.minPrice) and FP.Positive(result.totalQuantity) then
            local identity = FP.KeyString(key)
            local existing = job.seen[identity]
            if existing and result.minPrice < existing.minPrice then
                existing.minPrice, existing.totalQuantity = result.minPrice, result.totalQuantity
            elseif not existing then
                local row = {itemKey = FP.Copy(key), minPrice = result.minPrice, totalQuantity = result.totalQuantity}
                job.seen[identity], job.rows[#job.rows + 1] = row, row
            end
        end
    end
    job.pages = job.pages + 1
    local api = C_AuctionHouse
    local finished = #job.rows >= ROW_LIMIT or job.pages >= PAGE_LIMIT or FP.Call(api.HasFullBrowseResults) == true
    job.phase = (finished or type(api.RequestMoreBrowseResults) ~= "function") and "rank" or "more"
    job.deadline = nil
    S.message = "Quick scan: " .. #job.rows .. " equipment variants found."
end

local function freshMaterialPrice(id)
    local price = FP.DisenchantMarketPrice(id)
    if price and not FP.DisenchantMaterialNeedsCheck(id, price) then return price end
end

local function rankGear(job)
    local started = type(debugprofilestop) == "function" and debugprofilestop() or nil
    local stop = math.min(#job.rows, job.cursor + 31)
    job.rankCap = job.rankCap or priceCap(FP.db.settings)
    while job.cursor <= stop do
        local row = job.rows[job.cursor]
        if row.minPrice <= job.rankCap then
            if not FP.IsDisenchantExcluded(row.itemKey.itemID) then
                local profit = FP.AuctionDisenchantResult(row, job.materials, job.pendingItems, freshMaterialPrice)
                if FP.Positive(profit) then
                    job.candidates[#job.candidates + 1] = {itemID = row.itemKey.itemID, key = row.itemKey, dealEquipment = true,
                        identity = FP.KeyString(row.itemKey), price = row.minPrice, profit = profit, browseLead = job.browseCapture and row or nil}
                elseif job.browseCapture then job.rejected[row] = false end
            elseif job.browseCapture then
                job.rejected[row] = true
            end
        end
        job.cursor = job.cursor + 1
        if started and debugprofilestop() - started >= 2 then break end
    end
end

local function startChecks(job)
    local settings = FP.db.settings
    local cap = priceCap(settings)
    if cap ~= job.rankCap then resetRank(job); return end
    local ids, targets = {}, {}
    for id in pairs(job.materials) do
        if not job.materialsRequested[id] and FP.DisenchantMaterialNeedsCheck(id) then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        job.materialsRequested[id] = true
        targets[#targets + 1] = {itemID = id, key = FP.ItemKey(id)}
    end
    if #targets > 0 then
        resetRank(job)
        S.job = nil
        FP.StartTargetScan("disenchant materials", nil, {targets = targets, purpose = "disenchantDeals", quickGear = true,
            autoGear = job.autoGear, market = job.market, resumeDisenchantBrowse = job})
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
    local minimum = settings.disenchantDealMinUnitProfit or 0
    local minimumReturn = settings.disenchantWheelBuy and settings.disenchantWheelMinReturn or 0
    table.sort(job.candidates, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        if a.price ~= b.price then return a.price < b.price end
        return a.identity < b.identity
    end)
    for row, excluded in pairs(job.rejected) do FP.MarkDisenchantBrowseChecked(FP.KeyString(row.itemKey), row, excluded) end
    local equipment, selected = {}, {}
    for _, candidate in ipairs(job.candidates) do
        local itemID = candidate.itemID
        local qualifies = candidate.profit >= minimum and FP.DisenchantReturnPercent(candidate.profit, candidate.price) >= minimumReturn
        if candidate.browseLead and not qualifies then
            FP.MarkDisenchantBrowseChecked(candidate.identity, candidate.browseLead, false)
        elseif qualifies and (selected[itemID] or 0) < 2 then
            equipment[#equipment + 1] = candidate
            selected[itemID] = (selected[itemID] or 0) + 1
            if #equipment == CHECK_LIMIT then break end
        end
    end
    job.completed = true
    S.job = nil
    if #equipment == 0 then
        local message = job.browseCapture and "No matching equipment in the saved browse results checked." or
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
    if job.phase == "rank" then
        if job.rankAgainAt then
            if now < job.rankAgainAt then return end
            job.rankAgainAt = nil
            resetRank(job)
        end
        rankGear(job)
        if job.cursor > #job.rows then startChecks(job) end
        return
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
