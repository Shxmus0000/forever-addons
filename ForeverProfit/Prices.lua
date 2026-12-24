local _, FP = ...

function FP.PriceCap(value)
    return FP.Positive(value) and value <= 1000000000000 and value == math.floor(value) and value or nil
end

function FP.ParseGoldCap(value)
    if type(value) ~= "string" then return false, "Enter the cap as a gold amount." end
    local text = value:match("^%s*(.-)%s*$")
    if text == "" then return true end
    local gold, fraction = text:match("^(%d*)%.(%d+)$")
    if not gold then gold, fraction = text:match("^(%d+)$"), "" end
    if gold and #fraction <= 4 then
        local cap = FP.PriceCap((tonumber(gold) or 0) * 10000 + (tonumber(fraction) or 0) * 10 ^ (4 - #fraction))
        if cap then return true, cap end
    end
    return false, "Enter a positive cap in gold (up to four decimals), or clear it."
end

function FP.GoldCapText(cap)
    return cap and (string.format("%.4f", cap / 10000):gsub("0+$", ""):gsub("%.$", "")) or ""
end

-- Actual auction observations only, without manual or merchant purchase prices.
local function auctionPrice(itemID, itemLink, exactKey, facts)
    local now = time()
    local key = FP.AuctionKey(exactKey or FP.ItemKey(itemID, itemLink))
    local observation = key and FP.SharedObservation(FP.KeyString(key))
    if observation then FP.NotePriceDeadline(observation.at + FP.db.settings.maxAge + 1) end
    local price
    if observation and FP.Positive(observation.unit) then
        local age = now - observation.at
        price = { unit = observation.unit, age = age, source = observation.source,
            quantity = observation.quantity, levels = observation.levels, itemKey = observation.itemKey,
            vendorSell = facts.sellPrice, incomplete = not observation.complete,
            stale = not observation.complete or age < 0 or age > FP.db.settings.maxAge }
    end
    return price
end

function FP.GetAuctionPrice(itemID, itemLink, exactKey)
    return auctionPrice(itemID, itemLink, exactKey, FP.ItemFacts(itemID))
end

function FP.GetPrice(itemID, itemLink, purpose, quantity, exactKey)
    local now = time()
    local override = FP.market.overrides[itemID]
    local facts = FP.ItemFacts(itemID)
    local books = purpose == "reagent" and FP.professionPlans and FP.professionPlans.vendorBooks
    if books and books[itemID] and not (override and FP.Positive(override.unit)) then
        -- Bind-on-pickup patterns have no auction listings. Prefer an observed
        -- merchant discount while fresh, otherwise show the known base cost.
        local book, vendor = books[itemID], FP.market.vendors[itemID]
        local age = vendor and now - vendor.at
        if age and age >= 0 and age <= FP.db.settings.maxAge and FP.Positive(vendor.unit) then
            FP.NotePriceDeadline(vendor.at + FP.db.settings.maxAge + 1)
            return {unit = vendor.unit, source = "Vendor", seller = book.seller, age = age, stale = false}
        end
        return {unit = book.cost, source = "Vendor", seller = book.seller, age = 0, stale = false}
    end
    if override and FP.Positive(override.unit) then
        FP.NotePriceDeadline(override.at + FP.db.settings.maxAge + 1)
        return { unit = override.unit, source = "Manual", age = now - override.at,
            stale = now < override.at or now - override.at > FP.db.settings.maxAge,
            vendorSell = facts.sellPrice }
    end
    local price = auctionPrice(itemID, itemLink, exactKey, facts)
    if purpose == "reagent" then
        local vendor = FP.market.vendors[itemID]
        if vendor and FP.Positive(vendor.unit) then
            FP.NotePriceDeadline(vendor.at + FP.db.settings.maxAge + 1)
            local age = now - vendor.at
            -- Vendor observations expire too: discounts and availability can change.
            local vendorPrice = { unit = vendor.unit, source = "Vendor", age = age,
                stale = age < 0 or age > FP.db.settings.maxAge, vendorSell = facts.sellPrice }
            local auctionCost = price and FP.QuoteCost(price, quantity or 1)
            if not price or (price.stale and not vendorPrice.stale) or
                (price.stale == vendorPrice.stale and (not auctionCost or vendor.unit * (quantity or 1) <= auctionCost)) then
                price = vendorPrice
            end
        end
    end
    return price
end

function FP.MerchantSlotInfo(index)
    local info = FP.Call(C_MerchantFrame and C_MerchantFrame.GetItemInfo, index)
    if info or type(GetMerchantItemInfo) ~= "function" then return info end
    local name, _, price, stackCount, available, usable, extended = FP.Call(GetMerchantItemInfo, index)
    return name and {price = price, stackCount = stackCount, numAvailable = available,
        isPurchasable = true, isUsable = usable, hasExtendedCost = extended}
end

function FP.ObserveMerchant()
    local count = FP.Call(GetMerchantNumItems) or 0
    local saved, stock, savedItems, complete = 0, {}, {}, count > 0
    if type(GetMerchantFilter) == "function" then
        complete = complete and LE_LOOT_FILTER_ALL ~= nil and FP.Call(GetMerchantFilter) == LE_LOOT_FILTER_ALL
    end
    for index = 1, count do
        local itemID = tonumber((FP.Call(GetMerchantItemLink, index) or ""):match("item:(%d+)"))
        local info = FP.MerchantSlotInfo(index)
        if itemID and info then
            local gold = not info.hasExtendedCost and not info.currencyID and
                FP.Positive(info.price) and FP.Positive(info.stackCount)
            stock[itemID] = {gold = gold == true, purchasable = info.isPurchasable == true,
                available = info.numAvailable, unit = gold and info.price / info.stackCount or nil}
        else complete = false end
        if itemID and info and info.isPurchasable and not info.hasExtendedCost and
            not info.currencyID and info.numAvailable == -1 and
            FP.Positive(info.price) and FP.Positive(info.stackCount) then
            FP.market.vendors[itemID] = { unit = info.price / info.stackCount, at = time() }
            savedItems[itemID] = true
            saved = saved + 1
        end
    end
    local vendorID = FP.ObserveVendorLocation(stock, complete)
    if vendorID then
        for itemID in pairs(savedItems) do FP.market.vendors[itemID].npcID = vendorID end
    end
    if saved > 0 or vendorID then FP.Refresh() end
end

function FP.SetOverride(itemID, unit)
    if not FP.Positive(itemID) or itemID ~= math.floor(itemID) then return false end
    if unit == nil then FP.market.overrides[itemID] = nil
    elseif FP.Positive(unit) and unit < 100000000000 then
        FP.market.overrides[itemID] = { unit = unit, at = time() }
    else return false end
    FP.Refresh()
    return true
end
