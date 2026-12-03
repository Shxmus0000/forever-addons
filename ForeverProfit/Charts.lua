local _, FP = ...

function FP.ChartDB()
    local market = FP.AccountMarket()
    market.charts = market.charts or {prices = {}, recipes = {}, watched = {}}
    return market.charts
end

local function append(points, point)
    local last = points[#points]
    if last and last.at > point.at then return end
    if last and math.floor(last.at / 1800) == math.floor(point.at / 1800) then points[#points] = point
    else points[#points + 1] = point end
    while #points > 192 do table.remove(points, 1) end
end

local function series(collection, key)
    if not collection[key] then
        local count, oldest, oldestAt = 0, nil, math.huge
        for identity, points in pairs(collection) do
            count = count + 1
            local at = points[#points] and points[#points].at or 0
            if at < oldestAt then oldest, oldestAt = identity, at end
        end
        if count >= 1000 then collection[oldest] = nil end
        collection[key] = {}
    end
    return collection[key]
end

local function trackedItems()
    local revision, now = FP.AccountPlanning().revision, GetTime()
    if FP.chartTracked and FP.chartTrackedRevision == revision and now - FP.chartTrackedAt < 10 then return FP.chartTracked end
    local ids = {}
    for _, candidate in ipairs(FP.KnownCrafters()) do
        local recipe = candidate.recipe
        if recipe.outputID then ids[recipe.outputID] = true end
        for _, reagent in ipairs(recipe.reagents) do ids[reagent.itemID] = true end
    end
    for _, session in ipairs(FP.GatheringSessions()) do for id in pairs(session.items) do ids[id] = true end end
    FP.chartTracked, FP.chartTrackedRevision, FP.chartTrackedAt = ids, revision, now
    return ids
end

function FP.RecordChartPrice(observation)
    local db, id = FP.ChartDB(), observation.itemKey.itemID
    if not observation.complete or not (db.watched[id] or trackedItems()[id]) then return end
    local key = FP.KeyString(observation.itemKey)
    append(series(db.prices, key), {at = observation.at, unit = observation.unit, quantity = observation.quantity})
end

function FP.WatchChartItem(id)
    if not id then return end
    local db = FP.ChartDB(); db.watched[id] = time()
    local count, oldest, oldestAt = 0, nil, math.huge
    for item, at in pairs(db.watched) do count = count + 1; if at < oldestAt then oldest, oldestAt = item, at end end
    if count > 100 then db.watched[oldest] = nil end
    local key = FP.ItemKey(id)
    local observation = key and FP.SharedObservation(FP.KeyString(key))
    if observation then FP.RecordChartPrice(observation) end
end

function FP.RecordRecipeChart(recipe)
    if not FP.IsRecipeAvailable(recipe) then return end
    local settings = FP.Copy(FP.db.settings); settings.batch = 1
    local result = FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
    local db, key = FP.ChartDB(), FP.CharacterKey() .. ":" .. recipe.id
    local basis = table.concat({settings.cut, settings.duration, settings.failedListings, settings.overhead,
        tostring(settings.buyOrCraft), tostring(settings.useAltCrafting), result.route or "?"}, ":")
    append(series(db.recipes, key), {at = time(), gross = result.outputPrice and not result.outputPrice.stale and
        result.outputPrice.unit * recipe.outputCount or nil,
        cost = result.materialsComplete and not result.stale and not result.thin and result.cost or nil,
        profit = result.actionable and result.profit or nil, basis = basis, route = result.route,
        manual = result.manual, depositEstimated = result.depositEstimated})
end

function FP.ChartTick()
    if FP.FullScanActive() then return end
    if FP.recipeHistoryDue and GetTime() >= FP.recipeHistoryDue then
        FP.recipeHistoryDue = nil
        FP.chartRecipeQueue = {}
        for id, recipe in pairs(FP.db.recipes) do
            if FP.IsRecipeAvailable(recipe) then FP.chartRecipeQueue[#FP.chartRecipeQueue + 1] = id end
        end
        table.sort(FP.chartRecipeQueue)
        while #FP.chartRecipeQueue > 500 do table.remove(FP.chartRecipeQueue) end
    end
    for _ = 1, 4 do
        local id = FP.chartRecipeQueue and table.remove(FP.chartRecipeQueue)
        if not id then break end
        FP.RecordRecipeChart(FP.db.recipes[id])
    end
end

function FP.ChartPoints(recipe, itemID, days)
    local db, points = FP.ChartDB(), {}
    local key = itemID and FP.ItemKey(itemID)
    local source = recipe and db.recipes[FP.CharacterKey() .. ":" .. recipe.id] or
        (key and db.prices[FP.KeyString(key)]) or {}
    for _, point in ipairs(source or {}) do if point.at >= time() - (days or 7) * 86400 then points[#points + 1] = point end end
    return points
end
