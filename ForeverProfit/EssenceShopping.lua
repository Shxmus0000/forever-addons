local _, FP = ...

-- The next search replaces the observation. Until then a confirmed purchase
-- has already used the cheapest units of that particular price ladder.
local purchased = setmetatable({}, {__mode = "k"})
function FP.NoteEssencePurchase(id, quantity)
    if not FP.EssenceCounterpart(id) then return end
    local quote = FP.SharedObservation(FP.KeyString(FP.ItemKey(id)))
    if quote then purchased[quote] = (purchased[quote] or 0) + quantity end
end

-- PlanSources has already reserved the actual reagents for every recipe.
-- Only spare, accessible stock may be split or combined for a different row.
local function spareStock(list, id)
    local total, bags = 0, 0
    local player = FP.CharacterKey()
    for _, pool in ipairs(list.pools[id] or FP.StockPools(id, true)) do
        if not pool.generated then
            local here = pool.owner == player
            total = total + ((here or pool.owner == "shared") and pool.quantity or pool.transferable)
            if here and pool.location == "bags" then bags = bags + pool.quantity end
        end
    end
    return total, bags
end

local function auctionPrice(price)
    if not price or price.stale or price.incomplete or price.source == "Manual" or price.source == "Vendor" then return end
    local quote = FP.SharedObservation(FP.KeyString(price.itemKey))
    -- Individual auctions can require buying a whole stack. Price bands alone
    -- don't tell us which partial-stack quantities are actually purchasable.
    if quote and quote.commodity ~= false and not quote.invalidatedAt then return price, purchased[quote] or 0 end
end

local function compare(list, row, other, output, input)
    local spare, bags = spareStock(list, other)
    local otherRow = list.byID[other]
    local reserved = otherRow and otherRow.missing or 0
    local direct = auctionPrice(row.price)
    local original = FP.QuoteCost(direct, row.missing)
    local maxGroups = math.ceil(row.missing / output)
    local groups = math.min(maxGroups, math.floor(spare / input))
    local alternative, before, spent
    if original and groups < maxGroups and not FP.market.overrides[other] then
        alternative, spent = auctionPrice(FP.GetAuctionPrice(other))
        if reserved > 0 and not auctionPrice(otherRow.price) then alternative = nil end
        reserved = reserved + (spent or 0)
        before = FP.QuoteCost(alternative, reserved)
    end

    -- A mixed basket can beat buying everything in either form. Price the
    -- extra units AFTER any already needed in the other form. The last split
    -- can leave surplus lesser essences, which have no assumed resale value.
    local function cost(n)
        local extra = math.max(0, n * input - spare)
        local remaining = math.max(0, row.missing - n * output)
        local base = FP.QuoteCost(direct, remaining)
        if extra == 0 then return base end
        local combined = FP.QuoteCost(alternative, reserved + extra)
        if base and before and combined then return base + combined - before end
    end
    if alternative and before then
        -- Sorted AH bands make each additional conversion cost at least as
        -- much and save at most as much. Stop at a tie or exhausted depth.
        local high = maxGroups
        while groups < high do
            local mid = math.floor((groups + high) / 2)
            if mid >= high or mid + 1 == mid then break end
            local nextCost = cost(mid + 1)
            if nextCost and nextCost < cost(mid) then groups = mid + 1 else high = mid end
        end
    end
    if groups == 0 then return end
    local used = math.min(groups * input, spare)
    local buy = groups * input - used
    local total = cost(groups)
    local savings = original and total and math.ceil(original) - math.ceil(total)
    if buy > 0 and (not savings or savings <= 0) then return end
    local left = math.max(0, row.missing - groups * output)
    return {
        itemID = other, split = output == 3, quantity = groups * input, produced = groups * output,
        buy = buy, use = used, collect = math.max(0, used - bags), remaining = left,
        surplus = math.max(0, groups * output - row.missing), cost = total, savings = savings,
        stockOnly = buy == 0 and left == 0,
    }
end

function FP.CompareShoppingEssences(list)
    for _, row in ipairs(list.rows) do
        local other, output, input = FP.EssenceExchange(row.itemID)
        if other and row.missing > 0 then
            local suggestion = compare(list, row, other, output, input)
            if suggestion then
                row.conversion = suggestion
                if suggestion.savings then
                    list.conversionSavings = (list.conversionSavings or 0) + suggestion.savings
                end
            end
        end
    end
end

-- The prompt is a snapshot. A bag event, a new quote or another recipe may
-- change either choice while it is open. Never silently switch searches.
function FP.FindEssenceOption(expected, direct)
    if not expected or not FP.ahOpen or FP.DealBuyBusy() or FP.CancelBatchBusy() or FP.Call(InCombatLockdown) then return false end
    local row = FP.BuildShoppingList().byID[expected.itemID]
    local current, previous = row and row.conversion, expected.conversion
    if not current or row.missing ~= expected.missing or row.cost ~= expected.cost or
        current.buy ~= previous.buy or current.quantity ~= previous.quantity or current.cost ~= previous.cost then
        FP.shoppingMessage = "Essence prices or quantities changed. Review Shopping again."
        FP.Refresh()
        return false
    end
    if direct then return FP.FindOnAH(row.itemID, row.missing) end
    if current.buy > 0 then return FP.FindOnAH(current.itemID, current.buy) end
    if current.remaining > 0 then return FP.FindOnAH(row.itemID, current.remaining) end
    return true -- The player already owns the inputs. Conversion is manual.
end
