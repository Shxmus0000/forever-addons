local _, FP = ...
local queue, initialized
local MATERIAL_FRESH_SECONDS = 600
local RECOVERY_BATCH = 32
local RECOVERY_FRESH_SECONDS = 30 * 60

function FP.DisenchantMaterialMaxAge()
    return math.min(MATERIAL_FRESH_SECONDS, FP.db.settings.maxAge)
end

local function recoveryMaxAge()
    return math.min(RECOVERY_FRESH_SECONDS, FP.db.settings.maxAge)
end

local function recoveryFresh(at, now)
    return FP.Finite(at) and now >= at and now - at <= recoveryMaxAge()
end

local function recoveredEmptySince(db, itemID, at)
    local record = db and db.gearRecovery and db.gearRecovery[itemID]
    return record and not FP.Positive(record.unit) and record.at >= at
end

local function database()
    local db = FP.market and FP.market.disenchantDeals
    if db and not db.watch then
        db.watch = {}
        -- Migrate the last visible deals, plus keys removed by an old recheck.
        -- Do not turn every equipment listing in a full snapshot into a query.
        for id, row in pairs(db.rows) do db.watch[id] = {key = row.key, link = row.link} end
        for id in pairs(db.checked) do
            if not db.groups[id] then
                local item, level, suffix, pet = id:match("^(%d+):(%d+):(%-?%d+):(%d+)$")
                if item then db.watch[id] = {key = {itemID = tonumber(item), itemLevel = tonumber(level),
                    itemSuffix = tonumber(suffix), battlePetSpeciesID = tonumber(pet)}} end
            end
        end
    end
    if db and db.yieldVersion ~= FP.disenchantYieldVersion then
        -- Exact auction prices survive a loot-table change; derived profits do not.
        db.yieldVersion, db.rows, db.unresolved, db.materials = FP.disenchantYieldVersion, {}, {}, {}
        for _, group in pairs(db.groups) do group.materialIDs = nil end
        for _, candidate in pairs(db.watch) do candidate.materialIDs, candidate.profit = nil, nil end
        initialized = nil
    end
    return db
end

local function schedule(db, identity, reset)
    if not queue or queue.db ~= db or queue.market ~= FP.market then
        queue = {db = db, market = FP.market, tasks = {}, queued = {}, byItem = {}, head = 1, tail = 0}
    end
    local group = db.groups[identity]
    if group then
        queue.byItem[group.key.itemID] = queue.byItem[group.key.itemID] or {}
        queue.byItem[group.key.itemID][identity] = true
    end
    local task = queue.queued[identity]
    if task then task.due = 0; if reset then task.expires = nil end; return end
    queue.tail = queue.tail + 1
    task = {id = identity, due = 0}
    queue.tasks[queue.tail], queue.queued[identity] = task, task
end

function FP.RefreshDisenchantItem(itemID)
    local db = database()
    local ids = queue and queue.db == db and queue.market == FP.market and queue.byItem[itemID]
    for id in pairs(ids or {}) do
        if db.unresolved[id] == "Item data loading" then schedule(db, id, false) end
    end
end

local function all(db)
    db.pricingRevision = (db.pricingRevision or 0) + 1
    -- Keep the last verified figures visible while bounded valuation catches up.
    -- They are explicitly marked as updating and purchase helpers recheck prices.
    for _, row in pairs(db.rows) do row.updating = true end
    for identity in pairs(db.groups) do schedule(db, identity, true) end
    db.nextExpiry = nil
end

function FP.NewDisenchantDealScan()
    FP.market.disenchantDealSequence = (FP.market.disenchantDealSequence or 0) + 1
    return {sequence = FP.market.disenchantDealSequence, at = time(), groups = {}, facts = {}, owners = FP.DealAccountOwners()}
end

function FP.CollectDisenchantDeal(scan, key, link, quantity, cost, uncertain, purchaseQuantity)
    if not scan or not FP.Positive(quantity) or quantity ~= math.floor(quantity) or not FP.Positive(cost) then return end
    local identity = FP.KeyString(key)
    if not identity or FP.IsDisenchantExcluded(key.itemID) or (key.battlePetSpeciesID or 0) ~= 0 then return end
    local facts = scan.facts[key.itemID] or FP.ItemFacts(key.itemID); scan.facts[key.itemID] = facts
    if FP.DisenchantEligibility(key, link, facts, "metadata") == false then return end
    local group = scan.groups[identity]
    if not group then
        group = FP.NewObservation(key, scan.at, scan.source or "Full scan")
        group.key, group.link, group.name = key, link, facts.name or FP.ItemName(key.itemID)
        group.minimums, group.sequence, group.recovered = {}, scan.sequence, scan.recovered
        scan.groups[identity] = group
    end
    local unit = cost / quantity
    local liveChanged = not group.unit or unit <= group.unit or (uncertain and not group.ownershipUncertain)
    group.link = group.link or link
    group.ownershipUncertain = group.ownershipUncertain or uncertain
    FP.AddListing(group, unit, quantity)
    local minimum = unit * (purchaseQuantity or quantity)
    group.minimums[unit] = math.min(group.minimums[unit] or minimum, minimum)
    if scan.live and scan.live.purchasedItems and scan.live.purchasedItems[key.itemID] then group.needsRecheck = true end
    if scan.live and liveChanged then FP.QueueLiveDisenchant(scan.live.disenchantDeals, identity) end
end

function FP.CollectDisenchantReplicate(scan, key, link, quantity, cost, owner, fullName)
    local own, uncertain = FP.DealSeller(scan, owner, fullName)
    if not own then FP.CollectDisenchantDeal(scan, key, link, quantity, cost, uncertain) end
end

local function mergeMissingEquipment(db, scan)
    local missing = scan.missingEquipment
    local previous = db.missingEquipment or {}
    local coverage = db.gearRecovery or {}
    db.gearRecovery = coverage
    local now = time()
    -- Only results from a complete broad recovery can seed legacy coverage.
    for _, group in pairs(db.groups) do
        if group.source == "Recovered gear" and FP.Positive(group.unit) and recoveryFresh(group.at, now) then
            local itemID = group.key.itemID
            local latest = coverage[itemID]
            if not latest or group.at > latest.at then
                coverage[itemID] = {at = group.at, unit = group.unit}
            elseif group.at == latest.at and FP.Positive(latest.unit) then
                latest.unit = math.min(latest.unit, group.unit)
            end
        end
    end
    for id, record in pairs(coverage) do
        if not recoveryFresh(record.at, now) and not (missing and missing[id]) then coverage[id] = nil end
    end
    for id, entry in pairs(missing or {}) do
        local old = previous[id]
        entry.snapshotAt = scan.at
        entry.lastAttempt = old and old.lastAttempt or coverage[id] and coverage[id].at
    end
    db.missingEquipment = missing
    return missing
end

local function materialValuesMatch(row)
    if not row.estimate or row.cut ~= FP.db.settings.cut then return false end
    for _, outcome in ipairs(row.estimate.outcomes) do
        local price = FP.DisenchantMarketPrice(outcome.itemID)
        if not price or price.stale or price.unit ~= outcome.price.unit then return false end
    end
    return true
end

function FP.CommitDisenchantDeals(scan, identity, count)
    local db = database() or {groups = {}, checked = {}, rows = {}, unresolved = {}, materials = {}, watch = {},
        pricingRevision = 0, yieldVersion = FP.disenchantYieldVersion}
    FP.market.disenchantDeals = db
    if identity then
        if (db.checked[identity] or 0) > scan.sequence then return end
        db.groups[identity], db.checked[identity] = scan.groups[identity], scan.sequence
        if db.groups[identity] then
            if db.rows[identity] then db.rows[identity].updating = true end
        else db.rows[identity] = nil end
        db.unresolved[identity] = nil
        schedule(db, identity, true)
        local live = FP.LiveDealDatabase("disenchantDeals")
        if live then FP.QueueLiveDisenchant(live, identity) end
    else
        local groups, checked, watch = scan.groups, {}, {}
        local previousRows, preview = db.rows, scan.live and scan.live.disenchantDeals
        local missing, carried, now = mergeMissingEquipment(db, scan), {}, time()
        for id in pairs(groups) do checked[id] = scan.sequence end
        for id, sequence in pairs(db.checked) do
            if sequence > scan.sequence then groups[id], checked[id] = db.groups[id], sequence end
        end
        -- Missing links cannot identify a fresh auction variant. Keep recent
        -- exact records only where the new snapshot has no row for that key.
        for id, group in pairs(db.groups) do
            if not checked[id] and missing and missing[group.key.itemID] and not group.ownershipUnverified and
                recoveryFresh(group.at, now) and not recoveredEmptySince(db, group.key.itemID, group.at) then
                group.cachedRecovery, group.needsRecheck = true, true
                groups[id], checked[id], carried[id] = group, scan.sequence, true
            end
        end
        for id, candidate in pairs(db.watch) do
            if (db.checked[id] or 0) > scan.sequence or (scan.partial and (scan.partial.unknown > 0 or
                scan.incompleteItems and scan.incompleteItems[candidate.key.itemID])) then watch[id] = candidate end
        end
        db.groups, db.checked, db.rows, db.unresolved = groups, checked, {}, {}
        -- Keep visible candidates through the handoff to full-depth valuation,
        -- but only when the now-committed material quotes support their values.
        for id, row in pairs(preview and preview.rows or {}) do
            if (checked[id] or 0) == scan.sequence and materialValuesMatch(row) then
                row.liveScan, row.cachedMaterials, row.updating = nil, nil, true
                row.needsRecheck = groups[id].needsRecheck
                db.rows[id] = row
            end
        end
        for id, row in pairs(previousRows) do
            if (checked[id] or 0) > scan.sequence then db.rows[id] = row
            elseif carried[id] and materialValuesMatch(row) then
                row.cachedRecovery, row.needsRecheck = true, true
                row.validUntil = math.min(row.validUntil, groups[id].at + recoveryMaxAge())
                db.rows[id] = row
            end
        end
        scan.live = nil
        db.fullAt, db.scanned, db.materials, db.watch = scan.at, count, {}, watch
        db.pricesDirty = nil
        db.equipmentOnly = scan.equipmentOnly
        db.partial = scan.partial
        queue = nil; all(db)
    end
    initialized = db
    db.lastCut, db.lastMaxAge = FP.db.settings.cut, FP.db.settings.maxAge
end

function FP.BeginDisenchantSearch(key)
    local db, identity = database(), FP.KeyString(key)
    local job = FP.ActiveSearchScan()
    local buying = job and job.purpose == "dealBuy" and FP.dealBuy and FP.dealBuy.mode == "disenchant" and FP.dealBuy.identity == identity
    local native = FP.NativeDisenchantDetail(key)
    local target = job and job.purpose == "disenchantDeals" and job.current and job.current.dealEquipment and
        FP.KeyString(job.current.key) == identity and job.current
    if not identity or not ((db and (db.groups[identity] or db.watch[identity])) or FP.disenchantDealFocus == identity or
        target or buying or native) then return end
    local scan = FP.NewDisenchantDealScan()
    local previous = db and db.groups[identity]
    local quick = target and job.quickGear
    scan.source = (native or target and target.browseLead) and "Seen on AH" or quick and "Quick scan" or "Rechecked"
    scan.recovered = native or quick or previous and previous.recovered
    return scan
end

function FP.NotifyDisenchantPrice(observation)
    local job = FP.scanner and FP.scanner.job
    if job and job.liveDeals then FP.NotifyLiveDealPrice(job, observation.itemKey.itemID) end
    local db = database()
    -- Coalesce repeated result events instead of restarting thousands of
    -- valuations inside every AH callback.
    if db and db.materials[observation.itemKey.itemID] then
        db.pricesDirty = db.pricesDirty or {}
        db.pricesDirty[observation.itemKey.itemID] = true
        for _, row in pairs(db.rows) do
            for _, outcome in ipairs(row.estimate and row.estimate.outcomes or {}) do
                if outcome.itemID == observation.itemKey.itemID then row.updating = true; break end
            end
        end
    end
end

-- Deal searches use actual market quotes, never a manual override or merchant
-- purchase price. The normal recipe DE estimator keeps its preferences.
function FP.DisenchantMarketPrice(id)
    local observation = FP.SharedObservation(FP.KeyString({itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0}))
    if not observation or not observation.complete or not FP.Positive(observation.unit) then return end
    local age = time() - observation.at
    FP.NotePriceDeadline(observation.at + FP.db.settings.maxAge + 1)
    return {unit = observation.unit, source = observation.source, age = age,
        stale = age < 0 or age > FP.db.settings.maxAge, at = observation.at}
end

function FP.DisenchantDealEstimate(key, link, getPrice, options)
    local estimate, reason = FP.DisenchantEstimate(key, link, getPrice or FP.DisenchantMarketPrice, options)
    if estimate and estimate.source == "Observed" then
        return nil, "Only limited disenchant observations are available for this item."
    end
    return estimate, reason
end

local function evaluate(db, group, getPrice)
    if group.cachedRecovery and not recoveryFresh(group.at, time()) then return end
    if not group.link then
        local link = group.recovered and FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeySampleLink, group.key) or
            FP.ItemFacts(group.key.itemID).link
        if link and FP.KeyString(FP.ItemKey(group.key.itemID, link)) == FP.KeyString(group.key) then group.link = link
        elseif not (group.recovered and C_TooltipInfo and type(C_TooltipInfo.GetItemKey) == "function") then
            FP.Call(C_Item and C_Item.RequestLoadItemDataByID, group.key.itemID); return nil, "Item data is loading.", true
        end
    end
    local estimate, reason = FP.DisenchantDealEstimate(group.key, group.link, getPrice)
    if not estimate then return nil, reason, reason == "Item data is loading." end
    for _, outcome in ipairs(estimate.outcomes) do db.materials[outcome.itemID] = true end
    group.materialIDs = {}; for _, outcome in ipairs(estimate.outcomes) do group.materialIDs[#group.materialIDs + 1] = outcome.itemID end
    if not estimate.complete or not FP.Positive(estimate.net) then return nil, reason, false end
    if group.tiers then
        FP.FinishObservation(group)
        local minimums = {}
        for _, band in ipairs(group.levels) do minimums[band.unit] = group.minimums[band.unit] end
        group.minimums = minimums
    end
    local row = {identity = FP.KeyString(group.key), key = group.key, itemID = group.key.itemID, link = group.link, name = group.name,
        at = group.at, sequence = group.sequence, source = group.source, quantity = 0, cost = 0, vendor = 0, profit = 0,
        estimate = estimate, reason = reason, pricingRevision = db.pricingRevision, ownershipUncertain = group.ownershipUncertain,
        needsRecheck = group.needsRecheck, scanFailed = group.scanFailed, ownershipUnverified = group.ownershipUnverified,
        cachedRecovery = group.cachedRecovery, cut = FP.db.settings.cut}
    local retained = 0
    for _, band in ipairs(group.levels or {}) do
        retained = retained + band.quantity
        if estimate.net > band.unit then
            row.quantity, row.cost = row.quantity + band.quantity, row.cost + band.unit * band.quantity
            row.minimumCost = math.min(row.minimumCost or math.huge, group.minimums[band.unit] or band.unit * band.quantity)
            if not row.unit or band.unit < row.unit then row.unit, row.unitAvailable = band.unit, band.quantity
            elseif band.unit == row.unit then row.unitAvailable = row.unitAvailable + band.quantity end
        end
    end
    row.depthLimited = retained < group.quantity
    if row.quantity == 0 then return end
    row.gross, row.vendor = estimate.gross * row.quantity, estimate.net * row.quantity
    row.profit, row.vendorMin, row.vendorMax = row.vendor - row.cost, estimate.net, estimate.net
    -- The comparison is for one item at the cheapest unit price. Keep the
    -- available-depth totals separate; 100 is a projection, not a batch quote.
    local projection = FP.DisenchantProjection(estimate, row.unit, 100)
    row.averageProfit, row.profit100 = projection.average, projection.profit
    row.unitPurchaseQuantity = math.max(1, math.floor((group.minimums[row.unit] or row.unit) / row.unit + 0.5))
    row.materialAge = 0
    for _, outcome in ipairs(estimate.outcomes) do
        row.materialAge = math.max(row.materialAge, outcome.price.age)
        local expiry = outcome.price.at + FP.db.settings.maxAge
        row.validUntil = math.min(row.validUntil or expiry, expiry)
    end
    if group.cachedRecovery then row.validUntil = math.min(row.validUntil, group.at + recoveryMaxAge()) end
    return row
end

local function updateDealRow(db, identity, group)
    local row, reason, loading = evaluate(db, group)
    -- A missing tooltip can be temporary. Keep the previous quote labelled
    -- for recheck until metadata recovers or a new valuation replaces it.
    if row or not loading then db.rows[identity] = row
    elseif db.rows[identity] then db.rows[identity].updating = true end
    db.unresolved[identity] = reason and (loading and "Item data loading" or
        (reason:find("Scan missing", 1, true) and "Material prices needed" or nil)) or nil
    if row then
        db.nextExpiry = math.min(db.nextExpiry or row.validUntil, row.validUntil)
        db.watch[identity] = {key = group.key, link = group.link, materialIDs = group.materialIDs, profit = row.averageProfit}
    end
    return row, loading
end

function FP.RefreshCheckedDisenchantDeal(identity, job)
    local db = database()
    local group = db and db.groups[identity]
    if group then
        local row = updateDealRow(db, identity, group)
        if row and job then FP.OfferDisenchantSingle(job, row) end
    end
    FP.RefreshVendorDealsUI()
end

function FP.RetireDisenchantSingle(quote)
    local db = database()
    if not db or not quote.dealGroup or db.groups[quote.identity] ~= quote.dealGroup then return end
    -- The only copy at the reviewed price is gone. Retain the watch entry
    -- for Recheck, but don't promote a more expensive tier from the old quote.
    FP.CommitDisenchantDeals(FP.NewDisenchantDealScan(), quote.identity)
    if FP.recentDisenchantQuotes then FP.recentDisenchantQuotes[quote.identity] = nil end
    if FP.lastBuySearch == quote then FP.lastBuySearch = nil end
end

function FP.RecordDisenchantWheelCopy(identity, checkedGroup, unit)
    local db = database()
    local group = db and db.groups[identity]
    local first = group and group.levels and group.levels[1]
    if not first or group ~= checkedGroup or first.unit ~= unit or first.quantity <= 1 then return false end
    -- The receipt proves this exact unit left the checked band. A separate
    -- live cache read has already verified at least one other single at it.
    first.quantity, group.quantity = first.quantity - 1, group.quantity - 1
    group.needsRecheck = nil
    local row = updateDealRow(db, identity, group)
    return row ~= nil and row.unit == unit and row.unitPurchaseQuantity == 1
end

function FP.QueueLiveDisenchant(db, identity)
    if db.queued[identity] then return end
    db.tail = db.tail + 1; db.tasks[db.tail], db.queued[identity] = identity, true
end

function FP.BeginLiveDealScan(job)
    local live = {market = FP.market, changed = true, nextRefresh = 0, purchasedItems = job.purchasedItems}
    job.liveDeals = live
    if job.vendorDeals then
        local scan = job.vendorDeals
        live.vendorDeals = {rows = scan.rows, missing = scan.missing, sequence = scan.sequence}
        scan.live = live
    end
    local scan = job.disenchantDeals
    live.disenchantDeals = {rows = {}, materials = {}, unresolved = {}, sequence = scan.sequence,
        groups = scan.groups, byMaterial = {}, tasks = {}, queued = {}, head = 1, tail = 0,
        retry = {}, expires = {}, dirtyMaterials = {}, pricingRevision = 0,
        lastCut = FP.db.settings.cut, lastMaxAge = FP.db.settings.maxAge}
    if job.equipmentOnly then live.disenchantDeals.valued = {} end
    scan.live = live
    live.materials = job.materials or FP.DisenchantScanMaterials()
end

function FP.NotifyLiveDealPrice(job, itemID)
    local live = job.liveDeals
    if live and live.materials[itemID] then live.disenchantDeals.dirtyMaterials[itemID] = true end
end

local function liveMaterialPrice(job, itemID)
    local id = FP.KeyString({itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0})
    local observation = job.snapshot[id]
    local shared = FP.SharedObservation(id)
    -- A newer empty/incomplete check is evidence too: never revive its old
    -- material price from the full snapshot just because it has no buyout.
    if FP.ObservationTime(shared) > job.at or (shared and job.concurrentPrices and job.concurrentPrices[id] == shared) then
        return FP.DisenchantMarketPrice(itemID)
    end
    local cached
    if job.equipmentOnly and job.phase == "materials" then
        -- A partially read list only knows its cheapest price so far. Keep
        -- using a recent complete quote while the snapshot is still collecting.
        cached = FP.DisenchantMarketPrice(itemID)
        if cached and not cached.stale and cached.age <= FP.DisenchantMaterialMaxAge() then
            cached.cached = true
            return cached
        end
    end
    if observation and FP.Positive(observation.unit) then
        local age = time() - observation.at
        return {unit = observation.unit, at = observation.at, age = age, source = "Live scan (partial)",
            stale = age < 0 or age > FP.db.settings.maxAge, live = true}
    end
    if job.equipmentOnly and job.materials[itemID] and job.phase ~= "materials" then return end
    cached = cached or FP.DisenchantMarketPrice(itemID)
    if job.equipmentOnly and cached and (cached.stale or cached.age > FP.DisenchantMaterialMaxAge()) then return end
    if cached then cached.cached = true end
    return cached
end

function FP.DisenchantMaterialNeedsCheck(itemID, price)
    price = price or FP.DisenchantMarketPrice(itemID)
    if not price or price.stale or price.age > FP.DisenchantMaterialMaxAge() then return true end
    local job = FP.scanner and FP.scanner.job
    if job and job.equipmentOnly and job.liveDeals and job.phase ~= "materials" and job.materials[itemID] then
        local scanned = liveMaterialPrice(job, itemID)
        return not scanned or scanned.stale or scanned.unit ~= price.unit
    end
    return false
end

function FP.LiveDisenchantRowCurrent(row)
    local job = FP.scanner and FP.scanner.job
    if not row.liveScan or not job or not job.liveDeals then return true end
    for _, outcome in ipairs(row.estimate.outcomes) do
        local price, previous = liveMaterialPrice(job, outcome.itemID), outcome.price
        if not price or price.stale or price.unit ~= previous.unit or price.at ~= previous.at then return false end
    end
    return true
end

function FP.DisenchantWheelMaterialPreview(row)
    local job = FP.scanner.job
    if not row.liveScan or not job or job.phase ~= "materials" then return false end
    for _, outcome in ipairs(row.estimate.outcomes) do
        if outcome.price.live then return true end
    end
    return false
end

local function liveTick(job)
    local live = job.liveDeals; if not live or live.market ~= FP.market then return end
    FP.LiveVendorDealsTick(job.vendorDeals)
    local db, now = live.disenchantDeals, GetTime()
    if db.lastCut ~= FP.db.settings.cut or db.lastMaxAge ~= FP.db.settings.maxAge then
        db.lastCut, db.lastMaxAge = FP.db.settings.cut, FP.db.settings.maxAge
        for id in pairs(db.groups) do FP.QueueLiveDisenchant(db, id) end
    end
    for itemID in pairs(db.dirtyMaterials) do
        for id in pairs(db.byMaterial[itemID] or {}) do FP.QueueLiveDisenchant(db, id) end
    end
    db.dirtyMaterials = {}
    for id, retry in pairs(db.retry) do
        if now >= retry.due then db.retry[id] = nil; FP.QueueLiveDisenchant(db, id) end
    end
    local started = type(debugprofilestop) == "function" and debugprofilestop() or nil
    local stop = math.min(db.tail, db.head + 19)
    while db.head <= stop do
        local id = db.tasks[db.head]; db.tasks[db.head], db.queued[id] = nil, nil; db.head = db.head + 1
        local committed = database()
        local checked = committed and (committed.checked[id] or 0) > db.sequence
        local group = db.groups[id]
        if checked then group = committed.groups[id] end
        -- Only the cheapest band is needed for the per-item preview. Never
        -- finish/sort the collecting group: later listings still add to tiers.
        local quantity = group and group.tiers and group.tiers[group.unit] or 0
        if checked or quantity > 0 then
            local view = group
            if not checked then
                view = {key = group.key, link = group.link, name = group.name, at = group.at, sequence = group.sequence,
                    source = group.source, quantity = quantity, ownershipUncertain = group.ownershipUncertain, needsRecheck = group.needsRecheck,
                    levels = {{unit = group.unit, quantity = quantity}}, minimums = {[group.unit] = group.minimums[group.unit]}}
            end
            local row, reason, loading
            if view then row, reason, loading = evaluate(checked and committed or db, view,
                checked and FP.DisenchantMarketPrice or function(itemID) return liveMaterialPrice(job, itemID) end) end
            for _, itemID in ipairs(view and view.materialIDs or {}) do
                db.byMaterial[itemID] = db.byMaterial[itemID] or {}; db.byMaterial[itemID][id] = true
            end
            local target = checked and committed or db
            target.rows[id] = row
            if db.valued and not checked and not loading then db.valued[id] = true end
            target.unresolved[id] = loading and "Item data loading" or reason and reason:find("Scan missing", 1, true) and "Material prices needed" or nil
            if row and checked then
                committed.watch[id] = {key = group.key, link = group.link, materialIDs = group.materialIDs, profit = row.averageProfit}
            elseif row then
                row.liveScan = true
                for _, outcome in ipairs(row.estimate.outcomes) do if outcome.price.cached then row.cachedMaterials = true end end
            end
            db.expires[id] = db.expires[id] or now + 20
            if loading and now < db.expires[id] then db.retry[id] = {due = now + 1} end
            live.changed = true
        end
        if started and debugprofilestop() - started >= 2 then break end
    end
    if db.head > db.tail then db.tasks, db.head, db.tail = {}, 1, 0 end
    if live.changed and now >= live.nextRefresh then
        live.changed, live.nextRefresh = nil, now + (job.equipmentOnly and .15 or .5)
        if FP.RefreshVendorDealsUI then FP.RefreshVendorDealsUI() end
    end
end

function FP.DisenchantValuationActive()
    if FP.FullScanActive() then
        local job = FP.scanner.job
        return job and job.equipmentOnly and job.liveDeals ~= nil
    end
    return queue and queue.market == FP.market and queue.db.equipmentOnly and queue.head <= queue.tail
end

function FP.DisenchantDealsTick()
    if FP.FullScanActive() then
        local job = FP.scanner and FP.scanner.job
        if job and job.liveDeals then liveTick(job) end
        return
    end
    local db = database(); if not db then queue, initialized = nil, nil; return end
    if initialized ~= db or db.lastCut ~= FP.db.settings.cut or db.lastMaxAge ~= FP.db.settings.maxAge or
        (db.nextExpiry and time() > db.nextExpiry) then
        initialized, db.pricesDirty = db, nil
        db.lastCut, db.lastMaxAge = FP.db.settings.cut, FP.db.settings.maxAge; all(db)
    elseif db.pricesDirty then
        local materials = db.pricesDirty; db.pricesDirty = nil
        db.pricingRevision = (db.pricingRevision or 0) + 1
        for id, group in pairs(db.groups) do
            local affected = not group.materialIDs
            for _, itemID in ipairs(group.materialIDs or {}) do if materials[itemID] then affected = true; break end end
            if affected then
                if db.rows[id] then db.rows[id].updating = true end
                schedule(db, id, true)
            end
        end
    end
    if not queue or queue.db ~= db or queue.market ~= FP.market or queue.head > queue.tail then return end
    local changed, now = false, GetTime()
    local started = db.equipmentOnly and type(debugprofilestop) == "function" and debugprofilestop() or nil
    local stop = math.min(queue.tail, queue.head + 19)
    while queue.head <= stop do
        local task = queue.tasks[queue.head]; queue.tasks[queue.head] = nil; queue.head = queue.head + 1
        queue.queued[task.id] = nil
        local group = db.groups[task.id]
        if group then
            local retry
            if now < task.due then retry = true else
                -- Waiting behind other equipment must not consume this item's
                -- metadata retry allowance before its first read.
                task.expires = task.expires or now + 20
                local row, loading = updateDealRow(db, task.id, group)
                if loading and now < task.expires then
                    task.due, retry = now + 1, true
                end
                changed = true
                if FP.disenchantDealFocus == task.id then
                    FP.disenchantDealFocus = nil
                    FP.Say(row and ("DE estimate after AH cut: " .. FP.Money(row.estimate.net) .. " per item. Individual yields vary.") or
                        "No confirmed profitable disenchant estimate for this item at the current prices.")
                end
            end
            if retry then queue.tail = queue.tail + 1; queue.tasks[queue.tail], queue.queued[task.id] = task, task end
        end
        if started and debugprofilestop() - started >= 2 then break end
    end
    if queue.head > queue.tail then queue.tasks, queue.head, queue.tail = {}, 1, 0 end
    if changed and FP.RefreshVendorDealsUI and (not db.equipmentOnly or queue.tail == 0 or now >= (queue.nextRefresh or 0)) then
        queue.nextRefresh = now + .15
        FP.RefreshVendorDealsUI()
    end
end

function FP.ParseDisenchantReturn(value)
    local percent = tonumber(value)
    if FP.Finite(percent) and percent >= 0 and percent <= 10000 then return percent end
end

function FP.DisenchantReturnPercent(profit, cost)
    return profit * 100 / cost
end

function FP.DisenchantDealRows(search, minimum, affordable, cap, wheel)
    local db = database()
    local source, rows = FP.DealDisplayRows("disenchantDeals"), {}
    search = (search or ""):lower(); minimum = FP.Finite(minimum) and math.max(0, minimum) or 0
    local money = FP.Call(GetMoney) or 0
    local minimumReturn = FP.db.settings.disenchantWheelMinReturn
    for _, row in pairs(source) do
        if not row.ownershipUnverified and row.cut == FP.db.settings.cut and time() <= row.validUntil and
            not recoveredEmptySince(db, row.itemID, row.at) and
            FP.Positive(row.averageProfit) and row.averageProfit >= minimum and (not cap or row.unit <= cap) and
            (not wheel or (row.unitPurchaseQuantity == 1 and row.unit <= money and
                FP.DisenchantReturnPercent(row.averageProfit, row.unit) >= minimumReturn)) and
            (search == "" or row.name:lower():find(search, 1, true)) and (not affordable or row.minimumCost <= money) and
            FP.DisenchantEligibility(row.key, row.link, nil, "cached") == true and FP.LiveDisenchantRowCurrent(row) then rows[#rows + 1] = row end
    end
    local sort = wheel and "profit" or FP.db.settings.disenchantDealSort
    table.sort(rows, function(a, b)
        if sort == "cost" and a.unit ~= b.unit then return a.unit < b.unit end
        if sort == "name" and a.name ~= b.name then return a.name < b.name end
        if a.averageProfit ~= b.averageProfit then return a.averageProfit > b.averageProfit end
        if a.unit ~= b.unit then return a.unit < b.unit end
        return a.identity < b.identity
    end)
    return rows
end

function FP.DisenchantDealProgress()
    local live = FP.LiveDealDatabase("disenchantDeals")
    local db = live or database(); local missing, queued = 0, 0
    if db then for _ in pairs(db.unresolved) do missing = missing + 1 end end
    if live then for _ in pairs(live.queued) do queued = queued + 1 end
    elseif queue and queue.db == db then for _ in pairs(queue.queued) do queued = queued + 1 end end
    return missing, queued
end

function FP.StartDisenchantDealScan() return FP.StartFullScan({equipmentOnly = true}) end

function FP.RecordDisenchantGearRecovery(itemID, entry, at, unit)
    local db = database()
    local missing = db and db.missingEquipment
    if not missing or missing[itemID] ~= entry then return end
    db.gearRecovery = db.gearRecovery or {}
    db.gearRecovery[itemID] = {at = at, unit = unit}
    missing[itemID] = nil
end

local function needsRecovery(entry, coverage, now)
    if not coverage or not recoveryFresh(coverage.at, now) then return true end
    if FP.Positive(coverage.unit) then return entry.unit < coverage.unit end
    -- A later snapshot can show stock for a base item we last found empty.
    return entry.snapshotAt and entry.snapshotAt > coverage.at
end

function FP.CanRecoverDisenchantGear()
    local db = database()
    return db and db.missingEquipment and next(db.missingEquipment) ~= nil and
        C_AuctionHouse and type(C_AuctionHouse.SendSellSearchQuery) == "function"
end

function FP.RecoverMissingDisenchantGear(firstBatch)
    if not FP.CanRecoverDisenchantGear() then return false end
    local db, now, targets = database(), time(), {}
    for id, missing in pairs(db.missingEquipment) do
        local coverage = db.gearRecovery and db.gearRecovery[id]
        if not FP.IsDisenchantExcluded(id) and needsRecovery(missing, coverage, now) then
            targets[#targets + 1] = {itemID = id, key = {itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0},
                recovery = missing}
        end
    end
    if #targets == 0 then
        if firstBatch ~= true then FP.ScannerStatus("Missing gear prices were checked recently. Use Recheck deals for live prices on known matches.") end
        return false
    end
    table.sort(targets, function(a, b)
        local left, right = a.recovery, b.recovery
        local leftAt, rightAt = left.lastAttempt or 0, right.lastAttempt or 0
        if leftAt ~= rightAt then return leftAt < rightAt end
        if left.unit ~= right.unit then return left.unit < right.unit end
        return a.itemID < b.itemID
    end)
    if firstBatch == true then
        for i = #targets, RECOVERY_BATCH + 1, -1 do targets[i] = nil end
    end
    return FP.StartTargetScan("missing gear", nil, {targets = targets, purpose = "gearRecovery"})
end

function FP.HasDisenchantRecheck()
    local db = database()
    return db and (next(db.watch) or next(db.groups) or next(db.materials)) ~= nil
end

function FP.RecheckDisenchantDeals(identity, cap)
    local db, materials, targets = database(), {}, {}; if not db then return false end
    local candidates = identity and {[identity] = db.groups[identity] or db.watch[identity]} or db.watch
    for id, candidate in pairs(candidates) do
        local group = db.groups[id] or candidate
        local unit = group.unit or db.rows[id] and db.rows[id].unit
        if (not cap or not FP.Positive(unit) or unit <= cap) and FP.DisenchantEligibility(group.key, group.link, nil, "cached") ~= false then
            targets[#targets + 1] = {itemID = group.key.itemID, key = group.key, link = group.link, identity = id,
                dealEquipment = true, profit = db.rows[id] and db.rows[id].averageProfit or candidate.profit or 0}
            for _, material in ipairs(group.materialIDs or FP.DisenchantMaterials(group.key, group.link)) do materials[material] = true end
        end
    end
    if cap and #targets == 0 and next(candidates) then
        FP.ScannerStatus("No saved deals match this cap. Scan equipment for new deals or clear the cap to recheck all known items.")
        return false
    end
    -- With no priced deals yet, refresh the small material set and revalue the
    -- saved equipment. Never silently launch thousands of item searches.
    if not identity and #targets == 0 then
        for material in pairs(db.materials) do materials[material] = true end
        if not next(materials) and next(db.groups) then materials = FP.DisenchantScanMaterials() end
    end
    if #targets > 0 and not next(materials) then materials = FP.DisenchantScanMaterials() end
    table.sort(targets, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.identity < b.identity
    end)
    local sorted = {}; for id in pairs(materials) do sorted[#sorted + 1] = id end; table.sort(sorted)
    local checks = {}
    for _, id in ipairs(sorted) do
        if FP.DisenchantMaterialNeedsCheck(id) then
            local key = FP.ItemKey(id); checks[#checks + 1] = {itemID = id, key = key, identity = FP.KeyString(key)}
        end
    end
    for _, target in ipairs(targets) do checks[#checks + 1] = target end
    if #checks == 0 then
        FP.ScannerStatus(#sorted > 0 and "Material prices are current. Scan equipment to discover new deals." or
            "Scan equipment to find disenchantable items first.")
        return false
    end
    return FP.StartTargetScan("disenchant deals", nil, {targets = checks, purpose = "disenchantDeals"})
end

function FP.FindDisenchantDeal(identity)
    local db = database(); local row = db and db.rows[identity]
    if not row or row.ownershipUnverified or row.updating or db.pricesDirty or row.cut ~= FP.db.settings.cut or time() > row.validUntil or
        FP.DisenchantEligibility(row.key, row.link) ~= true then
        FP.ScannerStatus("Recheck this disenchant estimate before opening it."); return false
    end
    FP.disenchantDealFocus = identity
    if not FP.FindOnAH(row.itemID, 1, row.key) then FP.disenchantDealFocus = nil;return false end
    return true
end

function FP.InvalidateDisenchantDeals(itemID)
    local live = FP.LiveDealDatabase("disenchantDeals")
    for _, row in pairs(live and live.rows or {}) do if row.itemID == itemID then row.needsRecheck = true end end
    local db = database(); if not db then return end
    for id, group in pairs(db.groups) do
        if group.key.itemID == itemID then group.needsRecheck = true;if db.rows[id] then db.rows[id].needsRecheck = true end end
    end
end
