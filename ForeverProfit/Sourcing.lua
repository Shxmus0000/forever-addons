local _, FP = ...

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}; for key, v in pairs(value) do result[key] = copy(v) end
    return result
end

local function craftable(candidate, consumer)
    local recipe, owner = candidate.recipe, candidate.owner
    if recipe.cooldownUntil then FP.NotePriceDeadline(recipe.cooldownUntil) end
    if not FP.CanPlanFor(recipe, owner) or not recipe.outputID or not FP.Positive(recipe.outputCount) or
        (recipe.unsupported and not recipe.vendorEligible) or recipe.craftWarning then return false end
    if owner ~= consumer and not FP.TransferableOutput(recipe) then return false end
    if owner ~= FP.CharacterKey() then return not recipe.cooldownUntil or recipe.cooldownUntil <= time() end
    local cooldown, _, charges = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown, recipe.id)
    if FP.Positive(cooldown) then FP.NotePriceDeadline(time() + cooldown) end
    return not FP.Positive(cooldown) or FP.Positive(charges)
end

local function recipesByOutput()
    -- Rebuild only when recipe knowledge changes, not on every animation frame;
    -- validate knowledge and cooldown only for recipes that produce the needed item.
    local revision = FP.AccountPlanning().revision
    if FP.sourceIndex and FP.sourceIndexDB == FP.db.recipes and
        FP.sourceIndexRevision == revision and FP.sourceIndexAlts == FP.db.settings.useAltCrafting then return FP.sourceIndex end
    local byID = {}
    for _, candidate in ipairs(FP.KnownCrafters()) do
        local recipe = candidate.recipe
        if recipe.outputID then
            byID[recipe.outputID] = byID[recipe.outputID] or {}
            table.insert(byID[recipe.outputID], candidate)
        end
    end
    FP.sourceIndex, FP.sourceIndexDB = byID, FP.db.recipes
    FP.sourceIndexRevision, FP.sourceIndexAlts = revision, FP.db.settings.useAltCrafting
    return byID
end

local function state(stock)
    return {pools = {}, transfers = {}, used = {}, rows = {}, steps = {}, total = 0, value = 0, unknownValue = 0,
        complete = true, fresh = true, useStock = stock}
end

local function rowFor(s, id)
    if not s.rows[id] then
        local availability = s.useStock and FP.InventoryAvailability(id) or {total = 0, bags = 0, stored = 0, incoming = 0}
        s.rows[id] = {itemID = id, needed = 0, owned = s.useStock and availability.total or 0,
            bags = availability.bags, stored = availability.stored, incoming = availability.incoming,
            missing = 0, make = 0, cost = 0, covered = true}
        s.pools[id] = FP.StockPools(id, s.useStock)
    end
    return s.rows[id]
end

local function transfer(s, id, count, source, consumer)
    if not s.useStock or (source.owner == consumer and
        (source.location == "bags" or source.location == "craft queue" or source.location == "purchases")) then return end
    local key = id .. ":" .. source.owner .. ":" .. source.location .. ":" .. consumer
    local row = s.transfers[key] or {itemID = id, quantity = 0, from = source.owner, location = source.location,
        to = consumer, at = source.at, generated = source.generated, partial = source.partial}
    row.quantity = row.quantity + count; s.transfers[key] = row
end

local function consume(s, id, count, consumer)
    local pools = s.pools[id]
    local function priority(pool)
        return (pool.generated and -100 or 0) + (pool.owner == consumer and (pool.location == "bags" and 0 or 1) or
            (pool.owner == "shared" and 2 or 3))
    end
    table.sort(pools, function(a, b)
        local left, right = priority(a), priority(b)
        if left ~= right then return left < right end
        return a.owner .. a.location < b.owner .. b.location
    end)
    for _, pool in ipairs(pools) do
        local localStock = pool.owner == consumer or pool.owner == "shared"
        local take = math.min(count, localStock and pool.quantity or pool.transferable)
        if take > 0 then
            local bound = pool.quantity - pool.transferable
            pool.quantity = pool.quantity - take
            pool.transferable = math.max(0, pool.transferable - (localStock and math.max(0, take - bound) or take))
            count = count - take
            transfer(s, id, take, pool, consumer)
            if not pool.generated then
                local row = s.rows[id]
                row.reserved = (row.reserved or 0) + take
                row.owned = math.max(row.owned, row.reserved)
                if pool.owner ~= FP.CharacterKey() and pool.owner == consumer then
                    row.assignedStock = (row.assignedStock or 0) + take
                end
                local price = FP.GetPrice(id, nil, "reagent", take)
                local value = FP.QuoteCost(price, take)
                if value and not price.stale then s.value = s.value + value else s.unknownValue = s.unknownValue + 1 end
            end
            if count == 0 then break end
        end
    end
    return count
end

local function buy(s, id, count, consumer)
    local row = rowFor(s, id)
    local previous = s.used[id] or 0
    local price = FP.GetPrice(id, nil, "reagent", previous + count)
    if consumer ~= FP.CharacterKey() then
        local bind = FP.ItemFacts(id).bindType
        if bind ~= 0 and bind ~= 2 and bind ~= 3 then price = nil end
    end
    local all, covered = FP.QuoteCost(price, previous + count)
    local before = FP.QuoteCost(price, previous)
    local cost = all and before and all - before
    row.price, row.missing, row.covered = price, row.missing + count, row.covered and covered
    row.cost = row.cost and cost and row.cost + cost or nil
    s.used[id] = previous + count
    s.total = s.total + (cost or 0)
    s.value = s.value + (cost or 0)
    if not cost or (price and price.stale) then s.unknownValue = s.unknownValue + 1 end
    s.complete = s.complete and cost ~= nil
    s.fresh = s.fresh and not (price and price.stale)
    s.manual = s.manual or (price and price.source == "Manual")
    if consumer ~= FP.CharacterKey() then transfer(s, id, count,
        {owner = FP.CharacterKey(), location = "purchases", generated = true, at = time()}, consumer) end
    return s
end

local function acquire(id, count, s, index, path, budget, depth, consumer)
    local row = rowFor(s, id); row.needed = row.needed + count
    count = consume(s, id, count, consumer)
    if count <= 0 then return s end
    budget.left = budget.left - 1
    if path[id] then local best = buy(s, id, count, consumer); best.cyclic = true; return best end
    local candidates = index[id]
    if FP.db.settings.buyOrCraft == false or depth >= 12 or budget.left <= 0 or not candidates or #candidates == 0 then
        return buy(s, id, count, consumer)
    end
    local best = buy(copy(s), id, count, consumer)
    path[id] = true
    for _, crafter in ipairs(candidates) do
        if budget.left <= 0 then break end
        local recipe = crafter.recipe
        if craftable(crafter, consumer) then
            local candidate = copy(s)
            local crafts = math.ceil(count / recipe.outputCount)
            for _, reagent in ipairs(recipe.reagents) do
                candidate = acquire(reagent.itemID, reagent.quantity * crafts, candidate, index, path, budget, depth + 1, crafter.owner)
            end
            local added = candidate.value - s.value
            -- Never prefer an unpriced or stale craft over a priced purchase.
            if not candidate.cyclic and candidate.complete and candidate.fresh and candidate.unknownValue == s.unknownValue and
                (not best.complete or not best.fresh or best.unknownValue > s.unknownValue or candidate.value < best.value) then
                local selected = rowFor(candidate, id)
                selected.make = selected.make + crafts * recipe.outputCount
                selected.recipeID = recipe.id
                local extra = crafts * recipe.outputCount - count
                candidate.pools[id][#candidate.pools[id] + 1] = {owner = crafter.owner, location = "craft queue", quantity = extra,
                    transferable = FP.TransferableOutput(recipe) and extra or 0, generated = true, at = crafter.at}
                if crafter.owner ~= consumer then transfer(candidate, id, count,
                    {owner = crafter.owner, location = "craft queue", generated = true, at = crafter.at}, consumer) end
                candidate.steps[#candidate.steps + 1] = {recipe = recipe, crafts = crafts, prerequisite = true,
                    owner = crafter.owner, at = crafter.at, cached = crafter.cached,
                    cost = added, cashCost = candidate.total - s.total,
                    buyCost = FP.QuoteCost(FP.GetPrice(id, nil, "reagent", count), count)}
                best = candidate
            end
        end
    end
    path[id] = nil
    return best
end

function FP.PlanSources(requests, useStock, browserMaterials)
    local s, index, budget = state(useStock), recipesByOutput(), {left = 2000}
    -- Stable order makes shared stock, surplus outputs and price-depth allocation reproducible.
    table.sort(requests, function(a, b)
        if a.recipe.id ~= b.recipe.id then return a.recipe.id < b.recipe.id end
        return (a.owner or FP.CharacterKey()) < (b.owner or FP.CharacterKey())
    end)
    for _, request in ipairs(requests) do
        local recipe, crafts = request.recipe, request.crafts
        local path = {}; if recipe.outputID then path[recipe.outputID] = true end
        for _, reagent in ipairs(recipe.reagents) do
            s = acquire(reagent.itemID, reagent.quantity * crafts, s, index, path, budget, 0, request.owner or FP.CharacterKey())
        end
        s.steps[#s.steps + 1] = {recipe = recipe, crafts = crafts, prerequisite = false, owner = request.owner or FP.CharacterKey(),
            at = recipe.at, cached = request.owner and request.owner ~= FP.CharacterKey()}
    end
    -- Reserve remaining inventory and price depth after the planned crafts.
    -- A catalogue purchase never adds a craft step for an unlearned profession.
    local current = FP.CharacterKey()
    for id, quantity in pairs(browserMaterials or {}) do
        local row = rowFor(s, id)
        row.needed = row.needed + quantity
        row.browserQuantity = quantity
        row.browserMissing = consume(s, id, quantity, current)
        if row.browserMissing > 0 then buy(s, id, row.browserMissing, current) end
        s.hasBrowserMaterials = true
    end
    s.recipes, s.byID, s.rows = requests, s.rows, {}
    for _, row in pairs(s.byID) do s.rows[#s.rows + 1] = row end
    table.sort(s.rows, function(a, b)
        if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
        return a.itemID < b.itemID
    end)
    return s
end

function FP.RecipeSourcePrices(recipe, batch)
    local s, index, budget = state(false), recipesByOutput(), {left = 2000}
    local quotes, path = {}, {}; if recipe.outputID then path[recipe.outputID] = true end
    for _, reagent in ipairs(recipe.reagents) do
        local before, count, oldSteps = s.total, reagent.quantity * batch, #s.steps
        local complete, fresh = s.complete, s.fresh
        s.complete, s.fresh = true, true
        s = acquire(reagent.itemID, count, s, index, path, budget, 0, recipe.ownerKey or FP.CharacterKey())
        if s.complete and s.fresh then
            local cost = s.total - before
            local direct = FP.GetPrice(reagent.itemID, reagent.link, "reagent", count)
            -- Preserve the source/age but charge shared lower tiers only once.
            local selected = s.rows[reagent.itemID].price
            quotes[reagent.itemID] = {source = (#s.steps > oldSteps or cost == 0) and "Craft" or (selected and selected.source) or "Craft",
                unit = cost / count, quantity = count, age = direct and direct.age or 0,
                levels = {{unit = cost / count, quantity = count}}, vendorSell = direct and direct.vendorSell,
                direct = direct, manual = s.manual}
        end
        s.complete, s.fresh = s.complete and complete, s.fresh and fresh
    end
    return function(id, link, purpose, count)
        if purpose == "reagent" and quotes[id] then return quotes[id] end
        return FP.GetPrice(id, link, purpose, count)
    end, s
end

function FP.PlanCraftCompleted(recipeID, crafts, prerequisite)
    if prerequisite then return end
    if FP.db.plan[recipeID] then
        local remaining = math.max(0, FP.db.plan[recipeID] - crafts)
        FP.db.plan[recipeID] = remaining > 0 and remaining or nil
    end
end

function FP.SourceScanIDs(recipeID, targetRecipe)
    local index, seen, visited = recipesByOutput(), {}, {}
    local function add(id, depth, consumer)
        consumer = consumer or FP.CharacterKey()
        local visit = id .. ":" .. consumer
        if visited[visit] or depth > 12 then return end
        visited[visit] = true
        seen[id] = true
        for _, candidate in ipairs(index[id] or {}) do
            local recipe = candidate.recipe
            if craftable(candidate, consumer) then
                for _, reagent in ipairs(recipe.reagents) do add(reagent.itemID, depth + 1, candidate.owner) end
            end
        end
    end
    if targetRecipe then
        for _, reagent in ipairs(targetRecipe.reagents or {}) do add(reagent.itemID, 0) end
        return seen
    end
    for id, recipe in pairs(FP.db.recipes) do
        if FP.CanPlan(recipe) and ((recipeID and id == recipeID) or (not recipeID and FP.db.plan[id])) then
            for _, reagent in ipairs(recipe.reagents) do add(reagent.itemID, 0) end
        end
    end
    if not recipeID then
        for _, request in ipairs(FP.RequestedCrafts()) do
            for _, reagent in ipairs(request.recipe.reagents) do add(reagent.itemID, 0, request.owner) end
        end
    end
    return seen
end
