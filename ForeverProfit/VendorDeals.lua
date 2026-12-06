local _, FP = ...
local MAX_AGE, METADATA_WAIT = 300, 20
local pending = {}
local displayDirty, nextDisplay = false, 0

local function watchList(db)
    if not db.watch then
        db.watch = {}
        for id, key in pairs(db.keys) do
            if db.rows[id] or not db.missing[id] then db.watch[id] = key end
        end
    end
    for id, row in pairs(db.rows) do db.watch[id] = row.key end
    return db.watch
end

local function normalized(name) return type(name) == "string" and name:lower():gsub("%s", "") or nil end

local function accountOwners()
    local owners, market = {}, FP.AccountMarket()
    local realm = FP.Call(GetRealmName) or ""
    local function add(name)
        if not name or name == "" then return end
        owners[normalized(name)] = true
        if not name:find("-", 1, true) then owners[normalized(name .. "-" .. realm)] = true end
    end
    local name, playerRealm = FP.Call(UnitFullName, "player")
    add(name); if name then add(name .. "-" .. (playerRealm or realm)) end
    for _, source in ipairs({market.inventory or {}, market.planning or {}}) do
        for _, character in pairs(source.characters or {}) do add(character.name) end
    end
    return owners
end
FP.DealAccountOwners = accountOwners
function FP.DealSeller(scan, owner, fullName)
    local seller = normalized(fullName and fullName ~= "" and fullName or owner)
    return seller and scan.owners[seller] == true, not seller or seller == ""
end

function FP.NewVendorDealScan(at)
    FP.market.vendorDealSequence = (FP.market.vendorDealSequence or 0) + 1
    return {at = at or time(), sequence = FP.market.vendorDealSequence, rows = {}, keys = {}, missing = {},
        pending = {}, pendingByListing = {}, facts = {}, unavailable = {}, commodities = {}, owners = accountOwners()}
end

local function addListing(scan, listing, copies)
    local key, quantity, cost = listing.key, listing.quantity, listing.cost
    local identity = FP.KeyString(key)
    if not identity or not FP.Positive(quantity) or quantity ~= math.floor(quantity) or not FP.Positive(cost) then return true end
    local item = listing.link or key.itemID
    if scan.unavailable and scan.unavailable[item] then return false end
    local facts = scan.facts[item] or FP.ItemFacts(item)
    if not listing.link and (facts.classID == 2 or facts.classID == 4) then
        local link = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeySampleLink, key)
        if link and FP.KeyString(FP.ItemKey(key.itemID, link)) == identity then
            listing.link, item = link, link
            facts = scan.facts[item] or FP.ItemFacts(item)
        end
    end
    if not facts.name or not FP.Finite(facts.sellPrice) or facts.sellPrice < 0 then
        if scan.unavailable then scan.unavailable[item] = true end
        return false
    end
    -- Gear needs its own link: the base item may have a different vendor value.
    if (facts.classID == 2 or facts.classID == 4) and not listing.link then return false end
    scan.facts[item] = facts
    local vendor = facts.sellPrice * quantity
    if not FP.Finite(vendor) or vendor <= cost then return true end
    scan.keys[identity] = key
    local row = scan.rows[identity]
    if not row then
        row = {identity = identity, key = key, itemID = key.itemID, link = listing.link, name = facts.name,
            at = scan.at, sequence = scan.sequence, source = scan.source or "Full scan", quantity = 0, cost = 0,
            vendor = 0, profit = 0, listings = 0, commodity = listing.commodity}
        scan.rows[identity] = row
    end
    copies = copies or listing.copies or 1
    row.quantity, row.cost, row.vendor = row.quantity + quantity * copies, row.cost + cost * copies, row.vendor + vendor * copies
    row.profit, row.listings = row.vendor - row.cost, row.listings + copies
    local unit, purchaseQuantity = cost / quantity, listing.purchaseQuantity or (listing.commodity and 1 or quantity)
    if not row.unit or unit < row.unit then row.unitAvailable = quantity * copies
    elseif unit == row.unit then row.unitAvailable = (row.unitAvailable or 0) + quantity * copies end
    -- Keep the vendor value paired with the offer supplying the cheapest unit
    -- price. Different links in one AH group can have different vendor values.
    if not row.unit or unit < row.unit or (unit == row.unit and (facts.sellPrice > row.unitVendor or
        (facts.sellPrice == row.unitVendor and purchaseQuantity < row.unitPurchaseQuantity))) then
        row.unit, row.unitVendor, row.unitProfit = unit, facts.sellPrice, facts.sellPrice - unit
        row.unitPurchaseQuantity, row.link = purchaseQuantity, listing.link
    end
    row.vendorMin = math.min(row.vendorMin or facts.sellPrice, facts.sellPrice)
    row.vendorMax = math.max(row.vendorMax or facts.sellPrice, facts.sellPrice)
    local minimum = unit * purchaseQuantity
    row.minimumCost = math.min(row.minimumCost or minimum, minimum)
    row.ownershipUncertain = row.ownershipUncertain or listing.ownershipUncertain
    if scan.live then row.liveScan = true; scan.live.changed = true end
    if scan.live and scan.live.purchasedItems and scan.live.purchasedItems[key.itemID] then row.needsRecheck = true end
    if scan.partial and (scan.partial.unknown > 0 or (scan.incompleteItems and scan.incompleteItems[key.itemID])) then row.needsRecheck = true end
    return true
end

-- A live view belongs to the received snapshot, never to SavedVariables. A
-- cancelled/replaced scan simply falls back to the last committed database.
function FP.LiveDealDatabase(kind)
    local job = FP.scanner and FP.scanner.job
    local live = job and job.liveDeals
    return live and live.market == FP.market and live[kind] or nil
end

function FP.DealDisplayRows(kind)
    local db, live = FP.market[kind], FP.LiveDealDatabase(kind)
    if not live then return db and db.rows or {}, nil end
    local rows = {}
    for id, row in pairs(live.rows) do
        if not db or (db.checked[id] or 0) <= live.sequence then rows[id] = row end
    end
    -- A newer foreground check wins, including a checked-empty tombstone.
    for id, row in pairs(db and db.rows or {}) do
        if (db.checked[id] or 0) > live.sequence or (live.valued and not live.valued[id] and not rows[id]) then rows[id] = row end
    end
    return rows, live
end

function FP.LiveVendorDealsTick(scan)
    if not scan or not scan.live then return end
    local now = GetTime()
    if now < (scan.liveRetryAt or 0) then return end
    if not scan.liveCursor then scan.liveCursor = 1; scan.unavailable = {} end
    local stop = math.min(#scan.pending, scan.liveCursor + 19)
    while scan.liveCursor <= stop do
        local listing = scan.pending[scan.liveCursor]
        local copies = (listing.copies or 1) - (listing.liveCopies or 0)
        if copies > 0 and addListing(scan, listing, copies) then
            listing.liveCopies = (listing.liveCopies or 0) + copies
            local id = FP.KeyString(listing.key)
            scan.missing[id] = math.max(0, (scan.missing[id] or 0) - copies)
            if scan.missing[id] == 0 then scan.missing[id] = nil end
        end
        scan.liveCursor = scan.liveCursor + 1
    end
    if scan.liveCursor > #scan.pending then scan.liveCursor, scan.liveRetryAt = nil, now + 1 end
end

function FP.CollectVendorDeal(scan, key, link, quantity, cost, commodity, ownershipUncertain, purchaseQuantity)
    if not scan then return end
    local listing = {key = key, link = link, quantity = quantity, cost = cost,
        commodity = commodity, ownershipUncertain = ownershipUncertain, purchaseQuantity = purchaseQuantity}
    if not addListing(scan, listing) then
        local identity = FP.KeyString(key)
        if not identity then return end
        scan.keys[identity] = key
        scan.missing[identity] = (scan.missing[identity] or 0) + 1
        local pendingKey = table.concat({identity, link or "", quantity, cost, purchaseQuantity or quantity}, "\031")
        local existing = scan.pendingByListing[pendingKey]
        if existing then existing.copies = (existing.copies or 1) + 1
        else scan.pendingByListing[pendingKey] = listing; scan.pending[#scan.pending + 1] = listing end
        if not scan.requested then scan.requested = {} end
        if not scan.requested[key.itemID] then
            scan.requested[key.itemID] = true; FP.Call(C_Item and C_Item.RequestLoadItemDataByID, key.itemID)
        end
    end
end

function FP.CollectVendorReplicate(scan, key, link, quantity, cost, owner, fullName)
    if not scan then return end
    local seller = normalized(fullName and fullName ~= "" and fullName or owner)
    if seller and scan.owners[seller] then return end
    local identity = FP.KeyString(key)
    local commodity = scan.commodities[identity]
    if commodity == nil then
        local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
        commodity = info and info.isCommodity == true
        if info then scan.commodities[identity] = commodity end
    end
    FP.CollectVendorDeal(scan, key, link, quantity, cost, commodity, not seller or seller == "")
end

local function reportFind(db, identity)
    if FP.vendorDealFocus ~= identity then return end
    FP.vendorDealFocus = nil
    local row = db.rows[identity]
    if row then
        FP.Say("Vendor deal: " .. row.name .. ". Vendor value / item: " .. FP.Money(row.unitVendor or row.vendorMin) ..
            ". Review the current buyout before buying.")
    elseif (db.missing[identity] or 0) > 0 then FP.Say("Vendor value is still loading. Recheck this deal before buying.")
    else FP.Say("That item no longer has a confirmed buyout below its vendor value.") end
end

function FP.CommitVendorDeals(scan, identity, count)
    displayDirty = true
    if scan.live then
        for _, row in pairs(scan.rows) do row.liveScan = nil end
        local pendingEntries = {}
        for _, listing in ipairs(scan.pending) do
            listing.copies = (listing.copies or 1) - (listing.liveCopies or 0)
            listing.liveCopies = nil
            if listing.copies > 0 then pendingEntries[#pendingEntries + 1] = listing end
        end
        scan.pending, scan.live = pendingEntries, nil
    end
    local db = FP.market.vendorDeals or {rows = {}, checked = {}, keys = {}, missing = {}}
    FP.market.vendorDeals = db
    watchList(db)
    if not identity then
        -- A completed search (including an empty one) wins over an older full
        -- snapshot, even when both happened in the same wall-clock second.
        local rows, checked, keys, missing, watch = scan.rows, {}, scan.keys, scan.missing, {}
        for id in pairs(keys) do checked[id] = scan.sequence end
        for id, sequence in pairs(db.checked) do
            if sequence > scan.sequence then
                rows[id], checked[id], keys[id], missing[id] = db.rows[id], sequence, db.keys[id], db.missing[id]
            end
        end
        for id, key in pairs(db.watch) do
            if (db.checked[id] or 0) > scan.sequence or (scan.partial and (scan.partial.unknown > 0 or
                scan.incompleteItems and scan.incompleteItems[key.itemID])) then watch[id] = key end
        end
        db.rows, db.checked, db.keys, db.missing = rows, checked, keys, missing
        db.fullAt, db.scanned = scan.at, count
        db.partial = scan.partial
        db.watch = watch; watchList(db)
    elseif (db.checked[identity] or 0) <= scan.sequence then
        local previous = db.rows[identity]
        db.rows[identity], db.checked[identity] = scan.rows[identity], scan.sequence
        db.keys[identity], db.missing[identity] = scan.keys[identity], scan.missing[identity]
        if not db.rows[identity] and scan.missing[identity] and previous then
            previous.scanFailed = "Vendor value is loading. Recheck before buying."
            db.rows[identity] = previous
        end
        if db.rows[identity] then db.watch[identity] = db.rows[identity].key end
        reportFind(db, identity)
    end
    if #scan.pending > 0 then
        pending[#pending + 1] = {scan = scan, entries = scan.pending, index = 1, retry = {}, market = FP.market, db = db,
            deadline = GetTime() + METADATA_WAIT, retryAt = 0}
    end
    scan.pending, scan.pendingByListing, scan.facts, scan.unavailable, scan.owners, scan.requested = nil, nil, {}, nil, nil, nil
    scan.commodities = nil
end

function FP.BeginVendorSearch(key)
    local identity, db = FP.KeyString(key), FP.market.vendorDeals
    local job = FP.ActiveSearchScan()
    local buying = job and job.purpose == "dealBuy" and FP.dealBuy and FP.dealBuy.mode == "vendor" and FP.dealBuy.identity == identity
    if not identity or not ((db and (db.rows[identity] or db.missing[identity] or watchList(db)[identity])) or FP.vendorDealFocus == identity or
        (job and job.purpose == "vendorDeals") or buying) then return end
    local scan = FP.NewVendorDealScan()
    scan.source, scan.keys[identity] = "Rechecked", key
    return scan
end

function FP.VendorDealsTick()
    if FP.FullScanActive() then return end
    if displayDirty and GetTime() >= nextDisplay then
        displayDirty, nextDisplay = false, GetTime() + .5
        if FP.RefreshVendorDealsUI then FP.RefreshVendorDealsUI() end
    end
    if #pending == 0 then return end
    local changed, now, budget = false, GetTime(), 20
    -- Twenty metadata reads at most, with a one-second retry interval. No
    -- periodic work remains once metadata resolves or its deadline expires.
    for index = #pending, 1, -1 do
        local work = pending[index]
        local scan, db = work.scan, work.db
        if work.market ~= FP.market or FP.market.vendorDeals ~= db or now >= work.deadline then table.remove(pending, index)
        elseif now >= work.retryAt and budget > 0 then
            while budget > 0 and work.index <= #work.entries do
                local listing = work.entries[work.index]
                local identity = FP.KeyString(listing.key)
                work.index, budget = work.index + 1, budget - 1
                if db.checked[identity] == scan.sequence then
                    if addListing(scan, listing) then
                        db.rows[identity] = scan.rows[identity]
                        if db.rows[identity] then watchList(db)[identity] = db.rows[identity].key end
                        db.missing[identity] = math.max(0, (db.missing[identity] or 0) - (listing.copies or 1))
                        if db.missing[identity] == 0 then db.missing[identity] = nil end
                        changed = true
                    else work.retry[#work.retry + 1] = listing end
                end
            end
            if work.index > #work.entries then
                work.entries, work.index, work.retry, work.retryAt = work.retry, 1, {}, now + 1
                if #work.entries == 0 then table.remove(pending, index) end
            end
        end
    end
    if changed then FP.Refresh() end
end

local function restoreUnitValues(row)
    -- Older snapshots can recover quantity only when every retained offer was
    -- at the same unit price. Mixed bands require a recheck for their depth.
    if not row.unitAvailable and FP.Positive(row.quantity) and FP.Positive(row.unit) and FP.Finite(row.cost) and
        math.abs(row.cost - row.unit * row.quantity) < 0.000001 then row.unitAvailable = row.quantity end
    if row.unitProfit ~= nil then return FP.Positive(row.unitProfit) end
    -- Old snapshots did not retain the vendor value/stack at the cheapest unit
    -- price. A uniform vendor value is recoverable without another item lookup;
    -- mixed values need a recheck rather than combining unrelated offers.
    if row.vendorMin == row.vendorMax and FP.Positive(row.vendorMin) and FP.Positive(row.unit) then
        row.unitVendor, row.unitProfit = row.vendorMin, row.vendorMin - row.unit
        if row.commodity == true or row.minimumCost == row.unit then row.unitPurchaseQuantity = 1 end
        return FP.Positive(row.unitProfit)
    end
end

function FP.VendorDealRows(search, minimumProfit, affordable)
    local source, live = FP.DealDisplayRows("vendorDeals")
    local db, rows = live or FP.market.vendorDeals, {}
    search = (search or ""):lower()
    minimumProfit = FP.Finite(minimumProfit) and math.max(0, minimumProfit) or 0
    local money = FP.Call(GetMoney) or 0
    for _, row in pairs(source) do
        local priced = restoreUnitValues(row)
        if not priced then db.missing[row.identity] = math.max(db.missing[row.identity] or 0, 1) end
        if priced and not row.ownershipUnverified and row.unitProfit >= minimumProfit and (search == "" or row.name:lower():find(search, 1, true)) and
            (not affordable or row.minimumCost <= money) then rows[#rows + 1] = row end
    end
    local sort = FP.db.settings.vendorDealSort
    table.sort(rows, function(a, b)
        if sort == "cost" and a.unit ~= b.unit then return a.unit < b.unit end
        if sort == "name" and a.name ~= b.name then return a.name < b.name end
        if a.unitProfit ~= b.unitProfit then return a.unitProfit > b.unitProfit end
        if a.unit ~= b.unit then return a.unit < b.unit end
        return a.identity < b.identity
    end)
    return rows
end

function FP.VendorDealStatus(row)
    if row.liveScan and row.needsRecheck then return FP.ColorText("Purchased / recheck availability", "warning") end
    if row.liveScan then return FP.ColorText("Live / scan in progress", "warning") end
    if row.cachedRecovery then return "Saved gear price / recheck" end
    if row.updating then return "Updating material values" end
    if row.scanFailed then return "Check failed / previous price" end
    if row.needsRecheck then return "Purchase made / recheck" end
    if time() < row.at or time() - row.at > MAX_AGE then return "Old scan / recheck" end
    if row.ownershipUncertain then return "Check seller" end
    return row.source .. " / " .. math.max(0, math.floor((time() - row.at) / 60)) .. "m ago"
end

function FP.InvalidateVendorDeals(itemID)
    local db = FP.market.vendorDeals
    if not db then return end
    for _, row in pairs(db.rows) do if row.itemID == itemID then row.needsRecheck = true end end
end

function FP.StartVendorDealScan() return FP.StartFullScan() end

function FP.HasVendorRecheck()
    local db = FP.market.vendorDeals
    return db and (next(watchList(db)) or next(db.missing)) ~= nil
end

function FP.DealScanAttempt(target, success, reason, purpose)
    if purpose ~= "vendorDeals" and purpose ~= "disenchantDeals" then return end
    local db = FP.market[purpose]
    if not db or not target then return end
    local identity = FP.KeyString(target.key)
    local row = db.rows[identity] or db.rows[target.identity]
    if success and purpose == "vendorDeals" and target.identity and target.identity ~= identity then
        -- Older full snapshots sometimes used a level-bearing commodity key.
        -- Retire its alias only after the canonical response was verified.
        local old = target.identity
        watchList(db)[identity] = target.key
        db.rows[old], db.keys[old], db.missing[old], db.watch[old] = nil, nil, nil, nil
        db.checked[old] = math.max(db.checked[old] or 0, db.checked[identity] or 0)
        row = db.rows[identity]
    end
    if row then row.scanFailed = not success and (reason or true) or nil end
    local group = db.groups and db.groups[FP.KeyString(target.key)]
    if group then group.scanFailed = not success and (reason or true) or nil end
end

function FP.RecheckVendorDeals(identity)
    local db, targets = FP.market.vendorDeals, {}
    if db then
        local candidates = watchList(db)
        if identity then candidates = {[identity] = db.keys[identity] or candidates[identity]}
        elseif not next(candidates) then candidates = db.keys end
        for id, key in pairs(candidates) do
            if not identity or id == identity then
                if db.rows[id] then restoreUnitValues(db.rows[id]) end
                targets[#targets + 1] = {itemID = key.itemID, key = key, identity = id,
                    link = db.rows[id] and db.rows[id].link}
            end
        end
    end
    if #targets == 0 then FP.ScannerStatus("No deals to recheck. Scan the full AH to discover opportunities."); return false end
    table.sort(targets, function(a, b)
        local left, right = db.rows[a.identity], db.rows[b.identity]
        local lp, rp = left and left.unitProfit or 0, right and right.unitProfit or 0
        if lp ~= rp then return lp > rp end
        return a.identity < b.identity
    end)
    return FP.StartTargetScan("vendor deals", nil, {targets = targets, purpose = "vendorDeals"})
end

function FP.FindVendorDeal(identity)
    local db = FP.market.vendorDeals
    local row = db and db.rows[identity]
    if not row then FP.ScannerStatus("This deal is no longer available. Scan or choose another item."); return false end
    FP.vendorDealFocus = identity
    -- Start commodities at one: an old snapshot must never prefill a larger
    -- quantity that could consume newly expensive price bands.
    if not FP.FindOnAH(row.itemID, 1, row.key) then FP.vendorDealFocus = nil; return false end
    return true
end
