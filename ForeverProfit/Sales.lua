local _, FP = ...

local function amount(value)
    return type(value) == "number" and value == value and value >= 0 and value < math.huge
end

function FP.DurationName(index)
    return ({AUCTION_DURATION_ONE, AUCTION_DURATION_TWO, AUCTION_DURATION_THREE})[index] or
        ({"Short", "Medium", "Long"})[index] or "Unknown duration"
end

function FP.DepositIdentity(recipe, settings)
    if not FP.Positive(recipe.outputID) or not FP.Positive(recipe.outputCount) then return end
    local key = FP.ItemKey(recipe.outputID, recipe.outputLink)
    if not key then return end
    local quantity = recipe.outputCount * (settings.batch or 1)
    local duration = settings.duration or 2
    return FP.ScopedDepositKey(FP.KeyString(key) .. ":" .. duration .. ":" .. quantity), key, quantity, duration
end

function FP.SetDepositOverride(recipe, settings, value)
    local identity = FP.DepositIdentity(recipe, settings)
    if not identity or (value ~= nil and (not amount(value) or value >= 100000000000)) then return false end
    FP.market.depositOverrides[identity] = value ~= nil and {total = value, at = time()} or nil
    FP.Refresh()
    return true
end

function FP.InvalidateDeposits()
    FP.depositLive = {}
    FP.depositBags = nil
end

local function bagLocations()
    if FP.depositBags then return FP.depositBags end
    local locations = {}
    if not C_Container or not ItemLocation or not ItemLocation.CreateFromBagAndSlot then return locations end
    -- Only carried bags, never equipment, banks or another character's inventory.
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        for slot = 1, FP.Call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = FP.Call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then
                local location = FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
                local key = location and FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyFromItem, location)
                local identity = FP.KeyString(key)
                if identity then locations[identity] = location end
            end
        end
    end
    FP.depositBags = locations
    return locations
end

FP.DepositBagLocations = bagLocations

local function quoteDeposit(recipe, settings)
    local identity, key, quantity, duration = FP.DepositIdentity(recipe, settings)
    if not identity then return end
    local manual = FP.market.depositOverrides[identity]
    local saved = FP.market.deposits[identity]
    local unitIdentity = FP.ScopedDepositKey(FP.KeyString(key) .. ":" .. duration)
    local unitSaved = FP.market.itemDeposits[unitIdentity]
    if unitSaved and (not saved or unitSaved.at > saved.at) then
        saved = {total = unitSaved.unit * quantity, at = unitSaved.at}
    end
    local now = time()
    local quote = manual
    local source = manual and "Manual" or "Cached AH quote"
    if not manual and FP.ahOpen then
        FP.depositLive = FP.depositLive or {}
        local liveKey = FP.marketKey .. ":" .. identity
        local attempt = FP.depositLive[liveKey]
        if not attempt or GetTime() - attempt >= 10 then
            FP.depositLive[liveKey] = GetTime()
            local api = C_AuctionHouse or {}
            local info = FP.DepositItemInfo(key)
            local total, perItem
            if info and info.isCommodity then
                total = FP.Call(api.CalculateCommodityDeposit, key.itemID, duration, quantity)
            elseif info and info.isCommodity == false then
                local location = bagLocations()[FP.KeyString(key)]
                if location then
                    perItem = FP.Call(api.CalculateItemDeposit, location, duration, 1)
                end
            end
            -- Match the native sell frame's displayed deposit rounding, per listing.
            local copper = FP.Call(api.SupportsCopperValues)
            if amount(perItem) then
                if copper == false then perItem = math.ceil(perItem / 100) * 100 end
                total = perItem * quantity -- Equipment model: one item per listing.
                FP.market.itemDeposits[unitIdentity] = {unit = perItem, at = now}
            elseif amount(total) and copper == false then total = math.ceil(total / 100) * 100 end
            if amount(total) then
                saved = {total = total, at = now}
                FP.market.deposits[identity] = saved
            end
        end
        quote, source = saved, saved and saved.at == now and "AH quote" or "Cached AH quote"
    elseif not manual then quote = saved end
    local age = quote and (now - quote.at)
    if quote then FP.NotePriceDeadline(quote.at + math.min(settings.maxAge or 21600, 3600) + 1) end
    if not quote or not amount(quote.total) or age < 0 or age > math.min(settings.maxAge or 21600, 3600) then
        local estimate = FP.EstimateItemDeposit(recipe, settings, key, quantity, duration)
        if estimate then
            if estimate.age then FP.NotePriceDeadline(now - estimate.age + math.min(settings.maxAge or 21600, 3600) + 1) end
            return estimate
        end
    end
    if not quote or not amount(quote.total) then return end
    return {total = quote.total, perCraft = quote.total / (settings.batch or 1),
        age = age, stale = age < 0 or age > math.min(settings.maxAge or 21600, 3600),
        source = source, duration = duration, quantity = quantity}
end

function FP.GetSaleInfo(recipe, settings)
    local facts = recipe.outputID and FP.ItemFacts(recipe.outputLink or recipe.outputID) or {}
    local regular = not recipe.unsupported
    local vendorEligible = regular or (recipe.vendorEligible == true)
    local info = {vendorUnit = vendorEligible and amount(facts.sellPrice) and facts.sellPrice or nil,
        auctionable = regular, duration = settings.duration or 2,
        priceStep = FP.Call(C_AuctionHouse and C_AuctionHouse.SupportsCopperValues) == false and 100 or 1}
    if regular then info.deposit = quoteDeposit(recipe, settings) end
    return info
end

-- Compare proceeds independently of material costs. A tie always prefers the vendor.
function FP.CompareSales(result, sales, settings)
    result.sales = sales
    local count = result.recipe.outputCount
    local failures, overhead = settings.failedListings or 0, settings.overhead or 0
    result.failedListings, result.ahAllowance = failures, overhead
    local output = result.outputPrice
    local vendor = FP.Positive(sales.vendorUnit) and sales.vendorUnit * count or nil
    local ah = sales.auctionable and output and FP.Positive(output.unit) and
        output.unit * count * (1 - (settings.cut or 0.05)) or nil
    result.vendorNet, result.ahNet = vendor, ah
    local deposit = sales.deposit
    local depositReady = deposit and not deposit.stale
    local loss = failures == 0 and 0 or (depositReady and deposit.perCraft * failures or nil)
    result.depositLoss = loss
    if ah then
        result.ahFirstNet = ah - overhead
        if loss then result.ahRiskNet = ah - overhead - loss end
        result.breakEven = (result.cost + overhead + (loss or 0)) / ((1 - (settings.cut or 0.05)) * count)
    end
    if vendor and depositReady then result.failedThenVendorNet = vendor - deposit.perCraft - overhead end
    if vendor and loss then
        local step = sales.priceStep or 1
        result.ahToBeatVendor = (math.floor((vendor + overhead + loss) /
            ((1 - (settings.cut or 0.05)) * count) / step) + 1) * step
    end
    if vendor then
        result.route, result.net = "Vendor", vendor
        if not ah then
            result.recommendation = sales.auctionable and "Vendor available" or "Sell to vendor"
            result.saleReason = sales.auctionable and "Scan AH prices to finish the comparison." or "This output cannot be auctioned."
        elseif output.stale then
            result.recommendation, result.saleReason = "Vendor available", "AH price is old; rescan to compare."
        elseif result.ahFirstNet <= vendor then
            result.recommendation = "Sell to vendor"
            result.saleReason = "AH proceeds after fees do not beat the vendor, even on the first listing."
        elseif not loss then
            -- The first-sale estimate is known even when relisting costs are not.
            -- Show that scenario explicitly instead of substituting the vendor result.
            result.route, result.net, result.firstListingOnly = "AH", result.ahFirstNet, true
            result.recommendation = "Check AH deposit"
            result.saleReason = "AH pays more if the first listing sells. Profit after failed listings needs a current deposit quote."
        elseif result.ahRiskNet <= vendor then
            result.recommendation = "Sell to vendor"
            result.saleReason = "Vendor wins or ties after your failed-listing allowance."
        else
            result.route, result.net, result.recommendation = "AH", result.ahRiskNet, "Sell on AH"
            result.saleReason = "AH pays more after your failed-listing allowance, if it sells at this price."
        end
    elseif ah then
        result.route, result.net = "AH", loss and result.ahRiskNet or result.ahFirstNet
        result.firstListingOnly = not loss
        result.recommendation = loss and "Sell on AH" or "Check AH deposit"
        result.saleReason = loss and "No vendor sale is available; AH proceeds depend on a buyer." or
            "First-sale AH estimate only. Profit after failed listings needs a current deposit quote."
        if sales.vendorUnit == nil then
            result.recommendation, result.saleReason = "Check vendor value", "Item data has not supplied a vendor value."
        end
    else
        result.recommendation, result.saleReason = "Sale data needed", result.recipe.unsupported or "Scan AH prices and load item data."
    end
    if result.materialsComplete then
        result.vendorProfit = vendor and vendor - result.cost
        result.ahFirstProfit = result.ahFirstNet and result.ahFirstNet - result.cost
        result.ahRiskProfit = result.ahRiskNet and result.ahRiskNet - result.cost
        result.failedThenVendorProfit = result.failedThenVendorNet and result.failedThenVendorNet - result.cost
        result.profit = result.net and result.net - result.cost
    end
    if depositReady and deposit.estimated and failures > 0 and ah then
        result.depositEstimated = true
        result.saleReason = result.saleReason .. " Uses a calculated deposit estimate."
        local bestRiskNet = result.ahFirstNet - failures * deposit.minimumPerCraft
        if vendor and result.ahRiskNet <= vendor and bestRiskNet > vendor then
            result.recommendation = "Check deposit estimate"
            result.saleReason = "The calculated deposit range changes which sale route wins. The failed-listing comparison uses the higher fee."
        end
    end
end
