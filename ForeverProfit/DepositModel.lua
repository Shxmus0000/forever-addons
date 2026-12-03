local _, FP = ...
local probes = {3371, 2320, 2589} -- Empty Vial, Coarse Thread, Linen Cloth; values come from the client.
local maxAge, epsilon = 3600, 0.0000001

local function whole(n)
    return type(n) == "number" and n == n and n >= 0 and n < math.huge and n == math.floor(n)
end

function FP.DepositScope()
    return FP.depositVenue or (FP.market and FP.market.lastDepositVenue)
end

function FP.ScopedDepositKey(identity)
    local venue = FP.DepositScope()
    return venue and (venue .. ":" .. identity) or identity
end

function FP.DepositItemInfo(key)
    local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, key)
    local identity = FP.KeyString(key)
    FP.market.depositItemKinds = FP.market.depositItemKinds or {}
    if info and type(info.isCommodity) == "boolean" then
        FP.market.depositItemKinds[identity] = {isCommodity = info.isCommodity, isPet = info.isPet}
        return info
    end
    return FP.market.depositItemKinds[identity]
end

-- Fit only the vendor-value model supported by the actual samples:
-- deposit = max(minimum, floor(rate * total vendor value)). No rates or fee floors
-- are assumed. Bounds preserve copper-rounding uncertainty rather than fitting a
-- single convenient percentage. A second item checks that the rule generalises.
function FP.FitDepositModel(samples)
    local minimum, distinct, count = math.huge, {}, 0
    for _, sample in ipairs(samples) do
        if not FP.Positive(sample.value) or not whole(sample.deposit) or not sample.itemID then return end
        minimum = math.min(minimum, sample.deposit)
        if not distinct[sample.itemID] then distinct[sample.itemID] = true; count = count + 1 end
    end
    if count < 2 or #samples < 3 then return end
    local low, high = 0, math.huge
    for _, sample in ipairs(samples) do
        if sample.deposit > minimum then low = math.max(low, sample.deposit / sample.value) end
        high = math.min(high, (sample.deposit + 1) / sample.value)
    end
    -- All quotes stuck at the minimum cannot establish the rate for valuable gear.
    if low <= 0 or low >= high or high == math.huge then return end
    local minimumLow = 0
    for _, sample in ipairs(samples) do
        local largestBase = math.ceil(high * sample.value - epsilon) - 1
        if largestBase < sample.deposit then minimumLow = math.max(minimumLow, sample.deposit) end
    end
    if minimumLow > minimum then return end
    return {low = low, high = high, minimumLow = minimumLow, minimumHigh = minimum, sampleCount = #samples}
end

function FP.DepositBounds(model, value, step)
    if not model or not whole(value) then return end
    local low = math.max(model.minimumLow, math.floor(model.low * value + epsilon))
    local high = math.max(model.minimumHigh, math.ceil(model.high * value - epsilon) - 1)
    if high < low then return end
    step = step or 1
    return math.ceil(low / step) * step, math.ceil(high / step) * step
end

function FP.EstimateItemDeposit(recipe, settings, key, quantity, duration)
    local model = FP.market.depositModel
    if not model or model.context ~= FP.DepositScope() or not model.durations[duration] then return end
    local age = time() - model.at
    if age < 0 or age > math.min(maxAge, settings.maxAge or maxAge) then return end
    local info = FP.DepositItemInfo(key)
    if not info or info.isCommodity ~= false or info.isPet or (key.battlePetSpeciesID or 0) ~= 0 then return end
    local facts = FP.ItemFacts(recipe.outputLink or recipe.outputID)
    -- No generalisation for zero-vendor items or unknown/bound outputs.
    if not FP.Positive(facts.sellPrice) or facts.bindType == 1 or facts.bindType == 4 then return end
    local low, high = FP.DepositBounds(model.durations[duration], facts.sellPrice, model.step)
    if low == nil then return end
    -- Refuse a weak extrapolation; request more evidence instead of manufacturing certainty.
    if high - low > math.max(model.step, math.ceil(high * 0.01)) then return end
    local batch = settings.batch or 1
    return {total = high * quantity, perCraft = high * quantity / batch,
        minimumTotal = low * quantity, minimumPerCraft = low * quantity / batch,
        estimated = true, source = "Calculated estimate", age = age, stale = false,
        duration = duration, quantity = quantity, sampleCount = model.durations[duration].sampleCount,
        context = model.context}
end

function FP.BeginDepositVisit()
    local npc = FP.Call(UnitGUID, "npc")
    -- Per-auctioneer where possible. An unidentified visit
    -- gets its own scope so cached faction/neutral fees are never silently shared.
    local venue = npc or ("visit:" .. time() .. ":" .. GetTime())
    FP.depositVenue, FP.market.lastDepositVenue = venue, venue
    FP.market.depositModel = nil -- Every visit must establish the current rules again.
    FP.depositCalibration = {nextRun = 0, context = venue}
    FP.InvalidateDeposits()
end

local function startCalibration(state)
    local items, seen = {}, {}
    local function add(id)
        if FP.Positive(id) and not seen[id] and #items < 10 then seen[id] = true; items[#items + 1] = id end
    end
    for _, id in ipairs(probes) do add(id) end
    for _, target in ipairs(FP.ScanTargets("recipes")) do add(target.itemID) end
    local tasks = {}
    local function append(itemID, value, quantity, location)
        for duration = 1, 3 do
            tasks[#tasks + 1] = {itemID = itemID, value = value * quantity,
                quantity = quantity, location = location, duration = duration}
        end
    end
    for _, id in ipairs(items) do
        local facts = FP.ItemFacts(id)
        local key = FP.ItemKey(id)
        local info = key and FP.DepositItemInfo(key)
        if not facts.name or facts.sellPrice == nil then FP.Call(C_Item and C_Item.RequestLoadItemDataByID, id) end
        if FP.Positive(facts.sellPrice) and info and info.isCommodity then
            -- No ownership is needed for the documented commodity quote API.
            -- Larger quantities distinguish a percentage from the minimum fee.
            for _, quantity in ipairs({1, 100, 1000}) do append(id, facts.sellPrice, quantity) end
        end
    end
    local bagCount = 0
    for _, location in pairs(FP.DepositBagLocations()) do
        if bagCount >= 10 then break end
        local api = C_AuctionHouse or {}
        local key = FP.Call(api.GetItemKeyFromItem, location)
        local info = key and FP.Call(api.GetItemKeyInfo, key)
        local link = FP.Call(C_Item and C_Item.GetItemLink, location)
        local facts = link and FP.ItemFacts(link)
        if info and info.isCommodity == false and not info.isPet and facts and FP.Positive(facts.sellPrice) and
            FP.Call(api.IsSellItemValid, location, false) == true then
            append(key.itemID, facts.sellPrice, 1, location); bagCount = bagCount + 1
        end
    end
    state.tasks, state.index, state.samples = tasks, 1, {{}, {}, {}}
    state.step = FP.Call(C_AuctionHouse and C_AuctionHouse.SupportsCopperValues) == false and 100 or 1
end

function FP.DepositCalibrationTick()
    local state = FP.depositCalibration
    if not state or not FP.ahOpen or not FP.db or state.context ~= FP.DepositScope() then return end
    if not state.tasks then
        if GetTime() < state.nextRun then return end
        startCalibration(state)
    end
    -- Deposit calculation is read-only; it does not search, buy, post, or alter the Sell tab.
    for _ = 1, 2 do
        local task = state.tasks[state.index]
        if not task then
            local durations = {}
            for duration = 1, 3 do durations[duration] = FP.FitDepositModel(state.samples[duration]) end
            FP.market.depositModel = {context = state.context, at = time(), step = state.step, durations = durations}
            state.tasks = nil; state.nextRun = GetTime() + (next(durations) and 60 or 5)
            FP.Refresh()
            return
        end
        local api = C_AuctionHouse or {}
        local deposit
        if task.location then deposit = FP.Call(api.CalculateItemDeposit, task.location, task.duration, 1)
        else deposit = FP.Call(api.CalculateCommodityDeposit, task.itemID, task.duration, task.quantity) end
        if whole(deposit) then
            local samples = state.samples[task.duration]
            samples[#samples + 1] = {itemID = task.itemID, value = task.value, deposit = deposit}
        end
        state.index = state.index + 1
    end
end
