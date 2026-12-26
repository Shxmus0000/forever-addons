local _, FP = ...

-- The lesser/greater pairs used by this client's Classic disenchant tables.
-- Conversion conserves material: three lesser are equivalent to one greater.
local pairsByItem = {}
for _, pair in ipairs({{10938, 10939}, {10998, 11082}, {11134, 11135}, {11174, 11175}, {16202, 16203}}) do
    local entry = {lesser = pair[1], greater = pair[2]}
    pairsByItem[pair[1]], pairsByItem[pair[2]] = entry, entry
end

-- Counterpart, units of this item and equivalent units of its counterpart.
function FP.EssenceExchange(itemID)
    local pair = pairsByItem[itemID]
    if not pair then return end
    if itemID == pair.lesser then return pair.greater, 3, 1 end
    return pair.lesser, 1, 3
end

function FP.EssenceCounterpart(itemID)
    local other = FP.EssenceExchange(itemID)
    return other
end

function FP.AddEssenceScanTarget(targets, seen, itemID)
    local other = FP.EssenceCounterpart(itemID)
    if not other then return end
    local key = FP.ItemKey(other)
    local identity = FP.KeyString(key)
    if identity and not seen[identity] then
        targets[#targets + 1] = {itemID = other, key = key, identity = identity}
        seen[identity] = true
    end
end

local function salePrice(itemID)
    local key = FP.ItemKey(itemID)
    local observation = key and FP.SharedObservation(FP.KeyString(key))
    -- A history-only suggestion or a manual override is not a current comparison.
    if not observation or not observation.complete or not FP.SellingFresh(observation.at) or
        not observation.levels or not observation.levels[1] or not FP.Positive(observation.levels[1].unit) then return end
    local price = FP.SuggestListingPrice(observation, key)
    local step = FP.Call(C_AuctionHouse and C_AuctionHouse.SupportsCopperValues) == false and 100 or 1
    return price and math.max(step, math.ceil(price / step) * step)
end

function FP.EssenceSaleComparison(itemID, quantity)
    local pair = pairsByItem[itemID]
    if not pair then return end
    local result = {itemID = itemID, lesser = pair.lesser, greater = pair.greater,
        count = FP.Positive(quantity) and math.floor(quantity) or 0}
    result.lesserPrice, result.greaterPrice = salePrice(pair.lesser), salePrice(pair.greater)
    if not result.lesserPrice or not result.greaterPrice then return result end
    result.complete = true
    local afterCut = 1 - FP.db.settings.cut
    result.lesserNet, result.greaterNet = result.lesserPrice * 3 * afterCut, result.greaterPrice * afterCut
    local difference = result.greaterNet - result.lesserNet
    result.best = difference > 0 and pair.greater or difference < 0 and pair.lesser or nil
    result.perSetGain = math.abs(difference)
    result.outputID, result.inputPerSet, result.outputPerSet = FP.EssenceExchange(itemID)
    result.groups = math.floor(result.count / result.inputPerSet)
    result.leftover = result.count - result.groups * result.inputPerSet
    result.outputCount = result.groups * result.outputPerSet
    result.convert = result.best == result.outputID and result.groups > 0
    local currentNet, otherNet = result.lesserNet, result.greaterNet
    if itemID == pair.greater then currentNet, otherNet = otherNet, currentNet end
    result.currentNet = result.count * currentNet / result.inputPerSet
    result.convertedNet = result.groups * otherNet + result.leftover * currentNet / result.inputPerSet
    result.gain = result.convertedNet - result.currentNet
    return result
end

function FP.EssenceTooltipLines(result, expanded)
    local lines = {}
    if not result then return lines end
    FP.TooltipSection(lines, "Essence conversion / 3 lesser = 1 greater")
    if not result.complete then
        local missing = {}
        if not result.lesserPrice then missing[#missing + 1] = FP.ItemLabel(result.lesser) end
        if not result.greaterPrice then missing[#missing + 1] = FP.ItemLabel(result.greater) end
        FP.TooltipNote(lines, "Scan current prices for " .. table.concat(missing, " and ") .. ".", "warning")
        return lines
    end
    if expanded then
        FP.TooltipRow(lines, "3x " .. FP.ItemLabel(result.lesser), FP.MoneyText(result.lesserNet))
        FP.TooltipRow(lines, "1x " .. FP.ItemLabel(result.greater), FP.MoneyText(result.greaterNet))
        FP.TooltipNote(lines, "Suggested sale values after the AH cut.")
    end
    if result.best then
        FP.TooltipRow(lines, "Better sale form", FP.ItemLabel(result.best), "positive")
        FP.TooltipRow(lines, "Extra per set of 3 lesser / 1 greater", FP.ProfitText(result.perSetGain))
    else FP.TooltipNote(lines, "Both forms have the same estimated sale value.") end
    if result.convert then
        local note = "If selling, convert " .. (result.groups * result.inputPerSet) .. " into " .. result.outputCount .. "x " .. FP.ItemLabel(result.outputID)
        if result.leftover > 0 then note = note .. "; " .. result.leftover .. " lesser remain" end
        FP.TooltipNote(lines, note .. ".")
        FP.TooltipRow(lines, "Estimated extra for this quantity", FP.ProfitText(result.gain))
    elseif result.best == result.outputID and result.groups == 0 then
        FP.TooltipNote(lines, "You need at least 3 lesser essences to combine one greater.", "warning")
    elseif result.best == result.itemID then FP.TooltipNote(lines, "Sell in its current form.") end
    if expanded then
        FP.TooltipNote(lines, "Estimates assume a successful sale; failed deposits and cancellation costs are excluded. Convert in your bags before preparing a sale.")
    end
    return lines
end

function FP.EssenceSaleDetails(result)
    local text = {}
    for _, line in ipairs(FP.EssenceTooltipLines(result, true)) do
        text[#text + 1] = (line.section and FP.ColorText(line.label, "heading") or line.label) ..
            (line.value and (": " .. line.value) or "")
    end
    return table.concat(text, "\n")
end
