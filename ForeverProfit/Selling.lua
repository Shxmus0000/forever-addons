local _, FP = ...

function FP.SellingFresh(at)
    return type(at) == "number" and time() >= at and time() - at <= math.min(600, FP.db.settings.maxAge)
end

function FP.PrepareSaleHistory(observation)
    if not FP.Positive(observation.unit) then return end
    local source = FP.market.saleHistory[FP.KeyString(observation.itemKey)]
    local history = {}
    for _, point in ipairs(source or {}) do history[#history + 1] = point end
    if #history == 0 or observation.at - history[#history].at >= 1800 then
        history[#history + 1] = {unit = observation.unit, at = observation.at}
    end
    while #history > 48 do table.remove(history, 1) end
    return {source = source, count = source and #source or 0, last = source and source[#source], history = history}
end

function FP.RecordSaleHistory(observation, prepared)
    if not FP.Positive(observation.unit) then return end
    local id = FP.KeyString(observation.itemKey)
    local existing = FP.market.saleHistory[id]
    if prepared and prepared.source == existing and prepared.count == (existing and #existing or 0) and
        prepared.last == (existing and existing[#existing]) then
        FP.market.saleHistory[id] = prepared.history; return
    end
    local history = FP.market.saleHistory[id] or {}
    FP.market.saleHistory[id] = history
    -- One observation per half hour prevents repeated identical events dominating a baseline.
    if #history == 0 or observation.at - history[#history].at >= 1800 then
        history[#history + 1] = {unit = observation.unit, at = observation.at}
    end
    while #history > 48 do table.remove(history, 1) end
end

function FP.SaleBaseline(key)
    local values = {}
    for _, point in ipairs(FP.market.saleHistory[FP.KeyString(key)] or {}) do
        if time() >= point.at and time() - point.at <= 7 * 86400 then values[#values + 1] = point.unit end
    end
    table.sort(values)
    if #values == 0 then return nil, 0 end
    local mid = math.floor((#values + 1) / 2)
    return (#values % 2 == 1 and values[mid] or (values[mid] + values[mid + 1]) / 2), #values
end

function FP.SuggestListingPrice(observation, key)
    if not observation or not observation.complete or not FP.SellingFresh(observation.at) then return nil, "Scan needed" end
    local levels = observation.levels or {}
    local settings = FP.db.sellSettings
    if #levels == 0 then
        local baseline = FP.SaleBaseline(key)
        if baseline then return math.floor(baseline * (1 + settings.noCompetitionMargin / 100)), "No competitors / history plus margin" end
        return nil, "No competitors / no price history"
    end
    local skipped = 0
    for i = 1, #levels - 1 do
        skipped = skipped + levels[i].quantity
        if skipped > settings.skipCheapCount then break end
        if levels[i + 1].unit > levels[i].unit * (1 + settings.skipGapPercent / 100) then
            return levels[i + 1].unit, "Skips " .. skipped .. " unusually cheap item(s)"
        end
    end
    return levels[1].unit, "Matches lowest competing price"
end

function FP.CarriedSaleItems(includeIgnored)
    local groups = {}
    if not C_Container or not ItemLocation then return {} end
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot = 1, FP.Call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = FP.Call(C_Container.GetContainerItemInfo, bag, slot)
            local location = info and FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
            local key = location and FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyFromItem, location)
            if key then FP.RememberAuctionKey(key, nil, true); key = FP.AuctionKey(key) end
            local identity = FP.KeyString(key)
            if identity and not info.isLocked and FP.Call(C_AuctionHouse and C_AuctionHouse.IsSellItemValid, location, false) == true then
                local ignored = FP.db.sellIgnored[identity] == true
                if includeIgnored or not ignored then
                    local row = groups[identity]
                    if not row then
                        row = {identity = identity, key = key, itemID = key.itemID, location = location, count = 0,
                            link = FP.Call(C_Item and C_Item.GetItemLink, location), ignored = ignored}
                        groups[identity] = row
                    end
                    row.count = row.count + (info.stackCount or 1)
                end
            elseif info and info.itemID and not key then FP.Call(C_Item and C_Item.RequestLoadItemDataByID, info.itemID) end
        end
    end
    local rows = {}; for _, row in pairs(groups) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b) return a.identity < b.identity end)
    return rows
end

function FP.ReagentKeepReasons(onlyItems)
    local reasons, uses = {}, {}
    for _, row in ipairs(FP.BuildShoppingList().rows) do
        if row.needed > 0 then reasons[row.itemID] = "Needed in your shopping plan (" .. row.needed .. ")" end
        if row.conversion and row.conversion.use > 0 then
            reasons[row.conversion.itemID] = "Reserved for an essence conversion in Shopping"
        end
    end
    local settings = {}; for k, v in pairs(FP.db.settings) do settings[k] = v end; settings.batch = 1
    for _, recipe in pairs(FP.db.recipes) do
        if FP.IsRecipeAvailable(recipe) then
            local seen, relevant = {}, onlyItems == nil
            for _, reagent in ipairs(recipe.reagents or {}) do
                if not seen[reagent.itemID] then uses[reagent.itemID] = (uses[reagent.itemID] or 0) + 1; seen[reagent.itemID] = true end
                if onlyItems and onlyItems[reagent.itemID] then relevant = true end
            end
            local result = relevant and FP.Calculate(recipe, FP.GetPrice, settings, FP.BagCount)
            if result and FP.IsPositiveEstimate(result) and result.actionable and (result.craftVsRaw or 0) > 0 then
                for _, reagent in ipairs(recipe.reagents or {}) do
                    reasons[reagent.itemID] = reasons[reagent.itemID] or ("Profitable craft: " .. recipe.name)
                end
            end
        end
    end
    reasons.frequent = {}
    for itemID, count in pairs(uses) do if count >= 5 then reasons.frequent[itemID] = "Used in " .. count .. " learned recipes." end end
    return reasons
end

function FP.AssessSaleItem(row, keep, suggested)
    row.essence, row.essenceAdvice = FP.EssenceSaleComparison(row.itemID, row.count), nil
    local observation = FP.SharedObservation(row.identity)
    local price, why = FP.SuggestListingPrice(observation, row.key)
    price = suggested or price
    local step = FP.Call(C_AuctionHouse and C_AuctionHouse.SupportsCopperValues) == false and 100 or 1
    row.price = price and math.max(step, math.ceil(price / step) * step)
    row.priceReason = why
    row.vendor = FP.ItemFacts(row.link or row.itemID).sellPrice
    row.vendorTotal = row.vendor and row.vendor * row.count
    row.baseline, row.samples = FP.SaleBaseline(row.key)
    row.disenchant, row.disenchantReason = FP.DisenchantEstimate(row.key, row.link)
    row.advice, row.reason = "Scan needed", why
    local info = FP.DepositItemInfo(row.key)
    row.commodity = info and info.isCommodity
    if row.price then
        local api, duration = C_AuctionHouse or {}, FP.db.settings.duration
        if FP.ahOpen then
            if row.commodity then row.deposit = FP.Call(api.CalculateCommodityDeposit, row.itemID, duration, row.count)
            else
                local unit = FP.Call(api.CalculateItemDeposit, row.location, duration, 1)
                row.deposit = type(unit) == "number" and math.ceil(unit / step) * step * row.count or nil
            end
            if type(row.deposit) == "number" then row.deposit = math.ceil(row.deposit / step) * step end
        end
        row.firstNet = row.price * row.count * (1 - FP.db.settings.cut)
        local losses = FP.db.settings.failedListings
        if losses == 0 or row.deposit ~= nil then row.net = row.firstNet - (row.deposit or 0) * losses end
        row.value = row.net and math.max(row.net, row.vendorTotal or 0) or row.vendorTotal
        if keep and keep[row.itemID] then row.advice, row.reason = "Keep", keep[row.itemID]
        elseif row.disenchant and row.disenchant.net and row.disenchant.canDisenchant and
            row.disenchant.source == "Built-in" and row.firstNet and row.vendorTotal and
            row.disenchant.net * row.count > math.max(row.firstNet, row.vendorTotal) then
            row.advice, row.reason = "Disenchant", row.disenchantReason
            row.value = row.disenchant.net * row.count
        elseif row.net and row.vendorTotal and row.vendorTotal >= row.net then
            if keep and keep.frequent and keep.frequent[row.itemID] then row.advice, row.reason = "Keep", keep.frequent[row.itemID]
            else row.advice, row.reason = "Vendor", "Vendor pays at least as much after the failed-listing allowance." end
        elseif row.baseline and row.samples >= 2 and row.price < row.baseline * FP.db.sellSettings.holdPercent / 100 then
            row.advice, row.reason = "Hold", "Current price is below " .. FP.db.sellSettings.holdPercent .. "% of your recent price history."
        elseif row.net and row.vendor ~= nil then row.advice, row.reason = "Auction", why
        else row.advice, row.reason = "Check fees", "A deposit or vendor value is still needed." end
    elseif keep and keep[row.itemID] then row.advice, row.reason = "Keep", keep[row.itemID] end
    if row.ignored then row.advice, row.reason, row.value = "Ignored", "Excluded from sale advice and total value.", nil end
    if row.advice == "Auction" and row.essence and row.essence.complete and row.essence.best then
        if row.essence.convert or row.essence.best == row.itemID then
            row.essenceAdvice = row.essence.best == row.essence.greater and "Sell as greater" or "Sell as lesser"
        end
    end
    return row
end

function FP.SellingInventory(includeIgnored)
    local rows, items = FP.CarriedSaleItems(includeIgnored == true or FP.db.sellSettings.showIgnored), {}
    if #rows == 0 then return rows end
    for _, row in ipairs(rows) do if not row.ignored then items[row.itemID] = true end end
    local keep = FP.ReagentKeepReasons(items)
    local ranks = {Auction = 1, Disenchant = 2, Vendor = 3, Hold = 4, Keep = 5, ["Check fees"] = 6, ["Scan needed"] = 7, Ignored = 8}
    for _, row in ipairs(rows) do
        if row.ignored then row.advice, row.reason = "Ignored", "Excluded from sale advice and total value."
        else FP.AssessSaleItem(row, keep) end
    end
    table.sort(rows, function(a, b)
        local ra, rb = ranks[a.advice] or 9, ranks[b.advice] or 9
        if ra ~= rb then return ra < rb end
        if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
        return a.identity < b.identity
    end)
    return rows
end

function FP.StartSellingScan()
    local targets, seen = {}, {}
    for _, row in ipairs(FP.CarriedSaleItems(false)) do
        if not seen[row.identity] then
            targets[#targets + 1] = {itemID = row.itemID, key = row.key, link = row.link, identity = row.identity}
            seen[row.identity] = true
        end
        for _, id in ipairs(FP.DisenchantMaterials(row.key, row.link)) do
            local key = FP.ItemKey(id); local identity = FP.KeyString(key)
            if identity and not seen[identity] then
                targets[#targets + 1] = {itemID = id, key = key, identity = identity}; seen[identity] = true
            end
        end
        FP.AddEssenceScanTarget(targets, seen, row.itemID)
    end
    return FP.StartTargetScan("selling", nil, {targets = targets, purpose = "selling"})
end

function FP.OpenSaleItem(identity)
    if not FP.ahOpen or not AuctionHouseFrame or not AuctionHouseFrame.SetPostItem then return false end
    for _, row in ipairs(FP.CarriedSaleItems(true)) do
        if row.identity == identity then
            FP.YieldScanToSearch("SendSellSearchQuery", row.key)
            if FP.frame then FP.frame:Hide() end
            AuctionHouseFrame:SetPostItem(row.location)
            return true
        end
    end
    FP.scanner.message = "That item is no longer available in your bags."; FP.Refresh(); return false
end

function FP.ApplySaleSuggestion(frame, explicit)
    if not frame or frame.fpApplying or not FP.ahOpen or not frame.GetItem or not frame.PriceInput then return false end
    if not explicit and not FP.db.sellSettings.autoPrice then return false end
    if not explicit and frame.fpPriceEdited then return false end
    local location = frame:GetItem()
    local key = location and FP.Call(C_AuctionHouse.GetItemKeyFromItem, location)
    if not key then return false end
    local identity = FP.KeyString(key)
    local current = frame.PriceInput:GetAmount()
    local default = FP.Call(frame.GetDefaultPrice, frame)
    local native = FP.Call(frame.GetSearchResultPrice, frame)
    -- Native price refresh hooks run only after a new search. Never overwrite typed prices.
    if not explicit and current ~= default and current ~= native then return false end
    if not explicit and frame.SecondaryPriceInput and frame.SecondaryPriceInput:IsShown() and frame.SecondaryPriceInput:GetAmount() > 0 then return false end
    for _, row in ipairs(FP.CarriedSaleItems(false)) do
        if row.identity == identity then
            FP.AssessSaleItem(row, FP.ReagentKeepReasons({[row.itemID] = true}))
            if row.advice ~= "Auction" or not row.price then return false end
            frame.fpApplying = true
            frame.PriceInput:SetAmount(row.price)
            if frame.UpdatePostState then frame:UpdatePostState() end
            frame.fpApplying = nil
            return true
        end
    end
    return false
end
