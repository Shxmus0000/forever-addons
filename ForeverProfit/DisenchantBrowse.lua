local _, FP = ...
local S = FP.scanner
local PAGE_LIMIT, ROW_LIMIT, CHECK_LIMIT = 8, 600, 16
local RESPONSE_TIMEOUT, SCAN_TIMEOUT = 20, 60

function FP.CanQuickDisenchantScan()
    local api = C_AuctionHouse
    return api and type(api.SendBrowseQuery) == "function" and type(api.GetBrowseResults) == "function" and
        type(api.HasFullBrowseResults) == "function"
end

function FP.ResetDisenchantBrowse(job, now)
    job.phase, job.started, job.deadline, job.pages = "request", now, nil, 0
    job.rows, job.seen = {}, {}
    job.candidates, job.materials, job.pendingItems, job.cursor = {}, {}, {}, 1
end

function FP.StartDisenchantBrowse()
    if not FP.ahOpen or S.job or S.purchaseJob or FP.DealBuyBusy() or FP.CancelBatchBusy() or FP.Call(InCombatLockdown) then return false end
    if not FP.CanQuickDisenchantScan() then
        FP.ScannerStatus("Quick scan is unavailable. Use Scan equipment for the full snapshot.")
        return false
    end
    FP.ResumeRecipeScan()
    FP.ReplaceLateFullScan()
    local job = {kind = "disenchantBrowse", purpose = "disenchantBrowse"}
    FP.ResetDisenchantBrowse(job, GetTime())
    S.job = job
    S.quickGearUsed = true
    FP.ScannerStatus("Quick scan: browsing weapons and armour...")
    FP.ScanTick()
    return true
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
        local identity = type(key) == "table" and FP.KeyString(key)
        if identity and FP.Positive(key.itemLevel) and (key.battlePetSpeciesID or 0) == 0 and
            FP.Positive(result.minPrice) and FP.Positive(result.totalQuantity) and not job.seen[identity] then
            job.seen[identity] = true
            job.rows[#job.rows + 1] = {itemKey = FP.Copy(key), minPrice = result.minPrice, totalQuantity = result.totalQuantity}
        end
    end
    job.pages = job.pages + 1
    local api = C_AuctionHouse
    local finished = #job.rows >= ROW_LIMIT or job.pages >= PAGE_LIMIT or FP.Call(api.HasFullBrowseResults) == true
    job.phase = (finished or type(api.RequestMoreBrowseResults) ~= "function") and "rank" or "more"
    job.deadline = nil
    S.message = "Quick scan: " .. #job.rows .. " equipment variants found."
end

local function rankGear(job)
    local started = type(debugprofilestop) == "function" and debugprofilestop() or nil
    local stop = math.min(#job.rows, job.cursor + 31)
    while job.cursor <= stop do
        local row = job.rows[job.cursor]
        if not FP.IsDisenchantExcluded(row.itemKey.itemID) then
            local profit, missing = FP.AuctionDisenchantResult(row, job.materials, job.pendingItems)
            if FP.Positive(profit) or missing == "data" or missing == "prices" then
                job.candidates[#job.candidates + 1] = {itemID = row.itemKey.itemID, key = row.itemKey, dealEquipment = true,
                    identity = FP.KeyString(row.itemKey), price = row.minPrice, profit = profit}
            end
        end
        job.cursor = job.cursor + 1
        if started and debugprofilestop() - started >= 2 then break end
    end
end

local function startChecks(job)
    local settings = FP.db.settings
    local cap = settings.disenchantDealMaxUnitPrice
    local minimum = settings.disenchantDealMinUnitProfit or 0
    if settings.disenchantWheelBuy or settings.disenchantDealAffordable then
        cap = math.min(cap or math.huge, FP.Call(GetMoney) or 0)
    end
    table.sort(job.candidates, function(a, b)
        if a.profit ~= b.profit then return (a.profit or -math.huge) > (b.profit or -math.huge) end
        if a.price ~= b.price then return a.price < b.price end
        return a.identity < b.identity
    end)
    local equipment, materials, selected = {}, {}, {}
    for _, candidate in ipairs(job.candidates) do
        local itemID = candidate.itemID
        if (not cap or candidate.price <= cap) and (not candidate.profit or candidate.profit >= minimum) and (selected[itemID] or 0) < 2 then
            equipment[#equipment + 1] = candidate
            selected[itemID] = (selected[itemID] or 0) + 1
            for _, id in ipairs(FP.DisenchantMaterials(candidate.key, nil, "metadata")) do materials[id] = true end
            if #equipment == CHECK_LIMIT then break end
        end
    end
    job.completed = true
    S.job = nil
    if #equipment == 0 then
        FP.ScannerStatus("Quick scan found no matching candidates in the equipment pages checked.")
        return
    end
    local ids, targets = {}, {}
    for id in pairs(materials) do if FP.DisenchantMaterialNeedsCheck(id) then ids[#ids + 1] = id end end
    table.sort(ids)
    for _, id in ipairs(ids) do targets[#targets + 1] = {itemID = id, key = FP.ItemKey(id)} end
    for _, target in ipairs(equipment) do targets[#targets + 1] = target end
    FP.StartTargetScan("quick disenchant scan", nil, {targets = targets, purpose = "disenchantDeals", quickGear = true})
end

function FP.DisenchantBrowseTick(job)
    local api, now = C_AuctionHouse, GetTime()
    if job.phase == "rank" then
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
