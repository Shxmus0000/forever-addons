local _, FP = ...

-- Pure calculation: prices are per item; every result is for one craft unless named batch.
-- Unknown inputs never become zero. Owned materials keep their replacement cost.
function FP.CalculateMaterials(recipe, getPrice, settings, getOwned)
    local result = { recipe = recipe, lines = {}, missing = {}, stale = false,
        thin = false, unknownDepth = false, manual = false, cost = 0, alternativeCost = 0 }
    if recipe.costUnsupported then result.reason = recipe.costUnsupported; return result end
    if not recipe.reagents or #recipe.reagents == 0 then
        result.reason = "Incomplete recipe data"; return result
    end
    local batch = settings.batch or 1
    result.batch = batch
    if getPrice == FP.GetPrice and settings.buyOrCraft ~= false and FP.db.settings.buyOrCraft ~= false then
        getPrice, result.sourcing = FP.RecipeSourcePrices(recipe, batch)
    end
    local cut = settings.cut or 0.05
    local ownedCrafts = math.huge
    local shoppingCost = 0
    local function inspect(price, needed, buying)
        if price then
            if price.stale then result.stale = true end
            if price.source == "Manual" or price.manual then result.manual = true end
            if buying and price.source ~= "Vendor" then
                if price.quantity == nil then result.unknownDepth = true
                elseif price.quantity < needed then result.thin = true end
            end
        end
    end
    for _, reagent in ipairs(recipe.reagents) do
        local price = getPrice(reagent.itemID, reagent.link, "reagent", reagent.quantity * batch)
        local owned = getOwned and getOwned(reagent.itemID) or 0
        local needed = reagent.quantity * batch
        local shortage = math.max(0, needed - owned)
        local line = { itemID = reagent.itemID, quantity = reagent.quantity,
            needed = needed, owned = owned, shortage = shortage, price = price }
        result.lines[#result.lines + 1] = line
        ownedCrafts = math.min(ownedCrafts, math.floor(owned / reagent.quantity))
        if not price or (not FP.Positive(price.unit) and not (price.source == "Craft" and price.unit == 0)) then
            result.missing[#result.missing + 1] = reagent.itemID
        else
            inspect(price, needed, true)
            local depthCost, covered = FP.QuoteCost(price, needed)
            line.cost = (depthCost or needed * price.unit) / batch
            if price.levels and not covered then result.thin = true end
            result.cost = result.cost + line.cost
            local missingCost = FP.QuoteCost(price, shortage)
            shoppingCost = shoppingCost + (missingCost or shortage * price.unit)
            -- Buy vendor supplies; value other ingredients at their net sale proceeds.
            local direct = price
            if price.source == "Craft" or price.direct then direct = price.direct end
            local alternative = direct and (direct.source == "Vendor" and direct.unit or
                math.max(direct.unit * (1 - cut), direct.vendorSell or 0))
            if alternative and result.alternativeCost then
                result.alternativeCost = result.alternativeCost + reagent.quantity * alternative
            else result.alternativeCost = nil end
        end
    end
    result.ownedCrafts = ownedCrafts == math.huge and 0 or ownedCrafts
    result.materialsComplete = #result.missing == 0
    result.shoppingCost = shoppingCost
    return result, getPrice, inspect
end

function FP.Calculate(recipe, getPrice, settings, getOwned, getSaleInfo)
    local result, prices, inspect = FP.CalculateMaterials(recipe, getPrice, settings, getOwned)
    if result.materialsComplete == nil then return result end
    getPrice = prices
    local batch = settings.batch or 1
    if (recipe.unsupported and not recipe.vendorEligible) or not FP.Positive(recipe.outputCount) or not recipe.outputID then
        result.reason = recipe.unsupported or "No auctionable item output"
        return result
    end
    local sales = (getSaleInfo or FP.GetSaleInfo)(recipe, settings)
    if sales.auctionable then result.outputPrice = getPrice(recipe.outputID, recipe.outputLink, "output") end
    local output = result.outputPrice
    FP.CompareSales(result, sales, settings)
    if result.route == "AH" and output then inspect(output, recipe.outputCount, false) end
    if result.route == "AH" and sales.deposit and sales.deposit.source == "Manual" then result.manual = true end
    if result.profit == nil then
        result.reason = not result.materialsComplete and "Missing material prices" or
            (not output and "Missing sale prices" or result.recommendation)
        return result
    end
    result.gross = output and output.unit * recipe.outputCount
    result.margin = result.cost > 0 and result.profit / result.cost or 0
    result.craftVsRaw = result.alternativeCost and result.net - result.alternativeCost
    result.batchProfit = result.profit * batch
    result.complete = true
    result.actionable = not result.firstListingOnly and not result.stale and not result.thin and
        not (result.route == "AH" and sales.vendorUnit == nil)
    return result
end

function FP.Status(result)
    if not result.complete then return result.reason or "Incomplete" end
    if result.stale then return "Old / undated prices" end
    if result.thin then return "Low material supply" end
    if result.firstListingOnly then return "Deposit pending" end
    if result.depositEstimated then return "Calculated deposit" end
    if result.recommendation == "Check AH deposit" then return "Check AH deposit" end
    if result.recommendation == "Vendor available" then return "AH comparison needed" end
    if result.recommendation == "Check vendor value" then return "Check vendor value" end
    if result.manual then return "Manual estimate" end
    if result.unknownDepth then return "Supply unknown" end
    return "Price estimate"
end

-- Only recipe views need the extra yield comparison. Keep bag sale, sourcing
-- and planning calculations on their existing AH/vendor routes.
function FP.CalculateRecipe(recipe, getPrice, settings, getOwned, getSaleInfo)
    local result = FP.Calculate(recipe, getPrice, settings, getOwned, getSaleInfo)
    result.disenchant = FP.RecipeDisenchantComparison(result, settings)
    return result
end

-- Headline estimates describe a successful first sale. Keep CompareSales' route
-- and profit intact for advice/plans that include the failed-listing allowance.
function FP.FirstSaleEstimate(result)
    local route, net, profit = "Vendor", result.vendorNet, result.vendorProfit
    if result.ahFirstNet ~= nil and (net == nil or
        (not (result.outputPrice and result.outputPrice.stale) and result.ahFirstNet > net)) then
        route, net, profit = "AH", result.ahFirstNet, result.ahFirstProfit
    end
    if net == nil then route = nil end
    return {route = route, net = net, profit = profit,
        basis = route == "AH" and "AH first sale" or route == "Vendor" and "Vendor sale" or "Not priced",
        batchProfit = profit and profit * (result.batch or 1),
        craftVsRaw = net and result.alternativeCost and net - result.alternativeCost,
        stale = result.stale or (route == "AH" and result.outputPrice and result.outputPrice.stale) or false,
        depositPending = route == "AH" and result.ahRiskNet == nil}
end

function FP.ProfitBasis(result)
    return FP.FirstSaleEstimate(result).basis
end

function FP.RecipeSortMode()
    local mode = FP.db.settings.recipeSort
    return (mode == "craft" or mode == "disenchant") and mode or "best"
end

function FP.IsPositiveRecipeEstimate(result, mode)
    local estimate = FP.FirstSaleEstimate(result)
    local salePositive = result.complete == true and not estimate.stale and not result.thin and
        estimate.profit ~= nil and estimate.profit > 0 and
        (estimate.route == "Vendor" or (result.sales and result.sales.vendorUnit ~= nil))
    local de = result.disenchant
    local dePositive = de ~= nil and de.usable == true and de.profit > 0
    if mode == "craft" then return salePositive end
    if mode == "disenchant" then return dePositive end
    return salePositive or dePositive
end

function FP.RecipeRankingProfit(result, mode)
    local sale, de = FP.FirstSaleEstimate(result), result.disenchant
    if mode == "disenchant" then return de and de.usable and de.profit or nil end
    if mode == "craft" then return sale.profit end
    local profit = sale.profit
    if de and de.usable and (profit == nil or sale.stale or de.profit > profit) then profit = de.profit end
    return profit
end

function FP.IsPositiveEstimate(result)
    -- Selling/planning decisions retain the configured failed-listing allowance.
    return result.complete == true and not result.stale and not result.thin and result.profit > 0 and
        (result.actionable or (result.firstListingOnly == true and result.sales.vendorUnit ~= nil))
end

function FP.RankedRecipes()
    local results, mode = {}, FP.RecipeSortMode()
    for _, recipe in pairs(FP.db.recipes) do
        if FP.IsRecipeAvailable(recipe) and FP.MatchesProfession(recipe) and
            (not FP.search or FP.search == "" or string.find(string.lower(recipe.name), FP.search, 1, true)) then
            local result = FP.CalculateRecipe(recipe, FP.GetPrice, FP.db.settings, FP.BagCount)
            if not FP.onlyProfitable or FP.IsPositiveRecipeEstimate(result, mode) then
                results[#results + 1] = result
            end
        end
    end
    table.sort(results, function(a, b)
        local aPositive, bPositive = FP.IsPositiveRecipeEstimate(a, mode), FP.IsPositiveRecipeEstimate(b, mode)
        if aPositive ~= bPositive then return aPositive end
        local aProfit, bProfit = FP.RecipeRankingProfit(a, mode), FP.RecipeRankingProfit(b, mode)
        if (aProfit ~= nil) ~= (bProfit ~= nil) then return aProfit ~= nil end
        if aProfit ~= nil and bProfit ~= nil and aProfit ~= bProfit then return aProfit > bProfit end
        if a.recipe.name ~= b.recipe.name then return a.recipe.name < b.recipe.name end
        return a.recipe.id < b.recipe.id
    end)
    return results
end

function FP.DisplayRecipeResults()
    local cached, now = FP.recipeDisplayCache, time()
    local mode = FP.RecipeSortMode()
    if FP.passiveRefresh and cached and cached.mode == mode and cached.search == FP.search and
        cached.profession == FP.professionFilter and cached.profitable == FP.onlyProfitable and
        now >= cached.at and now < cached.expires then return cached.rows end
    local previous = FP.priceDeadline
    FP.priceDeadline = now + 30
    local ok, rows = pcall(FP.RankedRecipes)
    local expires = FP.priceDeadline; FP.priceDeadline = previous
    if not ok then error(rows, 0) end
    FP.recipeDisplayCache = {rows = rows, at = now, expires = expires, mode = mode,
        search = FP.search, profession = FP.professionFilter, profitable = FP.onlyProfitable}
    return rows
end
