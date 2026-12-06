local _, FP = ...

function FP.KeyString(key)
    if type(key) ~= "table" or not FP.Positive(key.itemID) then return nil end
    return string.format("%d:%d:%d:%d", key.itemID, key.itemLevel or 0,
        key.itemSuffix or 0, key.battlePetSpeciesID or 0)
end

-- Non-stackable item results can group several separate auctions at one price.
-- Their quantity is availability, not the number bought by one auction ID.
-- Stackable individual auctions retain their whole-stack buyout semantics.
function FP.ItemAuctionAmounts(row, key, facts)
    if not row or not FP.Positive(row.quantity) or row.quantity ~= math.floor(row.quantity) or
        not FP.Positive(row.buyoutAmount) or row.buyoutAmount ~= math.floor(row.buyoutAmount) then return end
    local purchaseQuantity = row.quantity
    if row.quantity > 1 then
        facts = facts or FP.ItemFacts(row.itemLink or key.itemID)
        if not FP.Positive(facts.stackSize) then return end
        if facts.stackSize == 1 then purchaseQuantity = 1
        elseif row.quantity > facts.stackSize or (row.totalNumberOfOwners or 1) > 1 then return end
    end
    return row.buyoutAmount / purchaseQuantity, purchaseQuantity
end

-- Owned/sell keys can carry the item's level even when the search response is
-- a commodity keyed only by item ID (for example Astral Essence: 25 vs 0).
-- Normalize only confirmed commodities; equipment/suffix/pet keys stay exact.
local function confirmedCommodity(key, known)
    if (key.itemSuffix or 0) ~= 0 or (key.battlePetSpeciesID or 0) ~= 0 then return false end
    if known and not known.inferred and known.commodity == true then return true end
    -- Older bag reads could erase the classification without erasing the quote.
    -- A saved native commodity response recovers that evidence without a rescan.
    if not known or known.inferred or known.commodity == nil then
        local quote = FP.SharedObservation(FP.KeyString({itemID = key.itemID}))
        return quote and quote.nativeKey == true and quote.commodity == true or false
    end
    return false
end

function FP.AuctionKey(key, commodity)
    if not FP.KeyString(key) then return end
    if (key.itemSuffix or 0) ~= 0 or (key.battlePetSpeciesID or 0) ~= 0 then return key end
    if commodity == nil then
        local keys = FP.AccountPlanning().auctionKeys
        local known = keys and keys[key.itemID]
        if confirmedCommodity(key, known) then commodity = true end
        if commodity == nil then
            local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
            commodity = info and info.isCommodity
            if commodity == nil then commodity = known and known.commodity end
        end
    end
    if commodity == true then
        return {itemID = key.itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0}
    end
    return key
end

-- Exact server keys are useful for containers, recipe scrolls and other items
-- whose AH level need not match the level guessed from the item class.
-- Equipment still resolves each link's level/suffix independently.
function FP.PrepareAuctionKey(key, commodity, inferred)
    if not FP.KeyString(key) then return end
    local db = FP.AccountPlanning()
    db.auctionKeys = db.auctionKeys or {}
    local previous = db.auctionKeys[key.itemID]
    if inferred and previous and not previous.inferred then return {previous = previous, skipped = true} end
    if commodity == nil then
        if confirmedCommodity(key, previous) then commodity = true
        elseif previous then commodity = previous.commodity end
    end
    key = FP.AuctionKey(key, commodity)
    return {previous = previous, record = {key = FP.Copy(key), commodity = commodity, at = time(), inferred = inferred},
        localKey = FP.Copy(key)}
end

function FP.RememberAuctionKey(key, commodity, inferred, prepared)
    if not FP.KeyString(key) then return end
    local db = FP.AccountPlanning(); db.auctionKeys = db.auctionKeys or {}
    local previous = db.auctionKeys[key.itemID]
    local reusable = prepared and (previous == prepared.previous or
        (inferred and previous and previous.inferred and prepared.record and previous.commodity == prepared.record.commodity))
    local update = reusable and prepared or FP.PrepareAuctionKey(key, commodity, inferred)
    if not update or update.skipped then return end
    db.auctionKeys[key.itemID], FP.market.itemKeys[key.itemID] = update.record, update.localKey
end

function FP.ObserveAuctionBrowse()
    for _, row in ipairs(FP.Call(C_AuctionHouse and C_AuctionHouse.GetBrowseResults) or {}) do
        if FP.KeyString(row.itemKey) then
            local info = FP.Call(C_AuctionHouse.GetItemKeyInfo, row.itemKey)
            FP.RememberAuctionKey(row.itemKey, info and info.isCommodity)
        end
    end
end

local function itemLinkSuffix(link)
    return type(link) == "string" and tonumber(link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")) or nil
end

function FP.ItemLinkMatchesAuctionKey(link, key)
    if link == nil then return true end
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    local suffix = itemLinkSuffix(link)
    return id == key.itemID and (suffix == nil or suffix == (key.itemSuffix or 0))
end

function FP.ItemKey(itemID, link, facts)
    facts = facts or FP.ItemFacts(itemID)
    local key = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
    local remembered = FP.AccountPlanning().auctionKeys
    local exact = remembered and remembered[itemID]
    local suffix = itemLinkSuffix(link or facts.link) or 0
    if suffix == 0 and confirmedCommodity(key, exact) then return key end
    if facts.classID and facts.classID ~= 2 and facts.classID ~= 4 and exact and not exact.inferred and suffix == 0 and
        (exact.key.itemSuffix or 0) == 0 and (exact.key.battlePetSpeciesID or 0) == 0 then return FP.Copy(exact.key) end
    -- Armour and weapons are priced by item level and random suffix, never by ID alone.
    if facts.classID == 2 or facts.classID == 4 then
        local level = FP.Call(C_Item and C_Item.GetDetailedItemLevelInfo, link or facts.link or itemID) or facts.level
        if not FP.Positive(level) then return nil end
        key.itemLevel = level
        key.itemSuffix = suffix
    elseif facts.classID == 9 then
        -- Recipe scrolls can have nonzero levels in the server's auction key.
        -- Keep that exact identity from browse/search instead of guessing level zero.
        local known = FP.market and FP.market.itemKeys[itemID]
        if known and known.itemID == itemID then key = FP.Copy(known) end
    elseif facts.classID == nil then
        return nil -- Loading item data is preferable to mixing equipment variants.
    end
    local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
    if info and info.isCommodity then key.itemLevel = 0; key.itemSuffix = 0
    elseif info and info.isCommodity == false and key.itemLevel == 0 then
        local level = FP.Call(C_Item and C_Item.GetDetailedItemLevelInfo, link or facts.link or itemID) or facts.level
        if not FP.Finite(level) or level < 0 then return nil end
        key.itemLevel, key.itemSuffix = level, suffix
    elseif not info and facts.classID ~= 2 and facts.classID ~= 4 and exact and suffix == 0 and
        (exact.key.itemSuffix or 0) == 0 and (exact.key.battlePetSpeciesID or 0) == 0 then
        key = FP.Copy(exact.key)
    elseif not info and facts.level == nil and key.itemLevel == 0 then
        return nil -- An instant class alone does not identify a container/recipe's AH level.
    end
    return key
end

function FP.NewObservation(key, at, source)
    return { itemKey = key, at = at or time(), source = source or "AH search", quantity = 0, tiers = {} }
end

function FP.AddListing(observation, unitPrice, quantity)
    if not FP.Positive(unitPrice) or not FP.Positive(quantity) then return end
    observation.quantity = observation.quantity + quantity
    observation.unit = math.min(observation.unit or unitPrice, unitPrice)
    observation.tiers[unitPrice] = (observation.tiers[unitPrice] or 0) + quantity
end

function FP.AddPurchaseOption(observation, cost, quantity, auctionID, commodity)
    if not FP.Positive(cost) or not FP.Positive(quantity) then return end
    local previous = observation.purchase
    if not previous or cost < previous.cost or (cost == previous.cost and quantity < previous.quantity) then
        observation.purchase = {cost = cost, quantity = quantity, auctionID = auctionID, commodity = commodity}
    end
end

function FP.FinishObservation(observation)
    observation.levels = {}
    for unit, quantity in pairs(observation.tiers) do
        observation.levels[#observation.levels + 1] = { unit = unit, quantity = quantity }
    end
    table.sort(observation.levels, function(a, b) return a.unit < b.unit end)
    -- Retain the cheapest 100 price bands, disclosing incomplete depth when quoting more.
    while #observation.levels > 100 do table.remove(observation.levels) end
    observation.tiers = nil
    observation.complete = true
    return observation
end

function FP.SaveObservation(observation, prepared, deferred)
    if prepared and prepared.observation ~= observation then prepared = nil end
    if observation.commodity then observation.itemKey = FP.AuctionKey(observation.itemKey, true) end
    local key = FP.KeyString(observation.itemKey)
    if not key then return end
    local previous = FP.market.quotes[key]
    if FP.ObservationTime(previous) > observation.at then return end
    FP.market.quotes[key] = observation
    FP.market.itemKeys[observation.itemKey.itemID] = observation.itemKey
    FP.ShareObservation(observation, prepared, deferred)
    if FP.RecordSaleHistory then FP.RecordSaleHistory(observation, prepared and prepared.history) end
end

function FP.QuoteCost(price, quantity)
    if quantity <= 0 then return 0, true end
    if not price or (not FP.Positive(price.unit) and not (price.source == "Craft" and price.unit == 0)) then return nil, false end
    if price.source == "Vendor" or price.source == "Manual" then return price.unit * quantity, true end
    local remaining, cost = quantity, 0
    for _, level in ipairs(price.levels or {}) do
        local take = math.min(remaining, level.quantity)
        cost = cost + take * level.unit
        remaining = remaining - take
        if remaining <= 0 then return cost, true end
    end
    return nil, false
end
