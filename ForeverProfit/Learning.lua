local _, FP = ...

function FP.ObserveTrainer()
    for index = 1, FP.Call(GetNumTrainerServices) or 0 do
        local name, kind, _, level = FP.Call(GetTrainerServiceInfo, index)
        if name and kind ~= "used" then
            local profession = FP.Call(GetTrainerServiceSkillLine, index)
            local link = FP.Call(GetTrainerServiceItemLink, index)
            local spellID = tonumber((link or ""):match("spell:(%d+)"))
            local matches = {}
            for id, recipe in pairs(FP.db.catalog) do
                if FP.ownedProfessions[recipe.professionID] and
                    ((spellID and spellID == id) or (not spellID and name == recipe.name and profession == recipe.professionName)) then
                    matches[#matches + 1] = id
                end
            end
            local cost = FP.Call(GetTrainerServiceCost, index)
            if #matches == 1 and type(cost) == "number" and cost >= 0 then
                local skill, rank = FP.Call(GetTrainerServiceSkillReq, index)
                FP.db.learningCosts[matches[1]] = {cost = cost, at = time(), source = "Trainer: " ..
                    (FP.Call(UnitName, "npc") or "visited trainer"), requiredSkill = skill, requiredRank = rank, requiredLevel = level}
            end
        end
    end
end

function FP.SetLearningCost(id, cost)
    if not FP.db.catalog[id] or not FP.Finite(cost) or cost < 0 or cost >= 100000000000 then return false end
    FP.db.learningCosts[id] = {cost = cost, source = "Entered learning cost", at = time()}; FP.Refresh(); return true
end

function FP.RecipeOpportunity(recipe)
    local settings = FP.Copy(FP.db.settings); settings.batch = 1
    local quote = FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
    local learnedCost = FP.db.learningCosts[recipe.id]
    local auction = FP.BestRecipePurchase and FP.BestRecipePurchase(recipe.id)
    if auction and (not learnedCost or (learnedCost.source ~= "Entered learning cost" and
        (time() - learnedCost.at > settings.maxAge or auction.cost < learnedCost.cost))) then learnedCost = auction end
    local row = {recipe = recipe, quote = quote, learning = learnedCost, auction = auction}
    if auction and learnedCost == auction then
        local investment = FP.RecipeInvestment(recipe, auction, settings.recipeAssessmentCrafts or 10, true)
        row.recoveryCrafts, row.recoveryHorizon = investment.paybackCrafts, investment.crafts
        row.recoveryItems = row.recoveryCrafts and row.recoveryCrafts * recipe.outputCount
    elseif learnedCost and learnedCost.at <= time() and time() - learnedCost.at <= settings.maxAge and quote.actionable and FP.Positive(quote.profit) then
        row.recoveryCrafts = math.ceil(learnedCost.cost / quote.profit)
        row.recoveryItems = row.recoveryCrafts * recipe.outputCount
    end
    return row
end

function FP.RecipeOpportunities(professionID)
    local rows = {}
    for _, recipe in pairs(FP.db.catalog) do
        if not FP.db.recipes[recipe.id] and FP.ownedProfessions[recipe.professionID] and
            (not professionID or recipe.professionID == professionID) then rows[#rows + 1] = FP.RecipeOpportunity(recipe) end
    end
    table.sort(rows, function(a, b)
        local left, right = a.quote.actionable and a.quote.profit or -math.huge, b.quote.actionable and b.quote.profit or -math.huge
        return left > right or (left == right and a.recipe.id < b.recipe.id)
    end)
    return rows
end

function FP.SkillChance(recipe, start, level, medium, easy)
    if recipe.skillUp == false or recipe.difficulty == 3 then return nil end
    local initial = ({[0] = 1, [1] = medium or .75, [2] = easy or .25})[recipe.difficulty]
    if not initial or initial <= 0 then return nil end
    local cap = recipe.maxTrivialLevel
    if not FP.Positive(cap) or cap <= start then
        -- Without a grey limit only plan from the currently observed skill level.
        return level == start and initial or nil, false
    end
    if level >= cap then return nil end
    -- This is an explicit projection, not a claimed server probability. Replan after skill changes.
    return math.max(.01, initial * (cap - level) / (cap - start)), true
end

function FP.GenerateLevelPlan(options, progress)
    progress = progress or function() end
    local profession = FP.ownedProfessions[options.professionID]
    local result = {options = FP.Copy(options), steps = {}, additions = {}, at = time(), recipeRevision = FP.AccountPlanning().revision}
    if not profession then result.message = "Open your profession to load its skill and recipes."; return result end
    local start = profession.skill
    local target = math.floor(tonumber(options.target) or start)
    if target <= start or target > profession.maxSkill then
        result.message = "Choose a target above your current skill and within your current trained maximum."; return result
    end
    result.start, result.target, result.reached = start, target, start
    local candidates = {}
    for _, candidate in ipairs(FP.KnownCrafters(false)) do
        local recipe = candidate.recipe
        if recipe.professionID == profession.id and not recipe.craftWarning and
            (not recipe.cooldownUntil or recipe.cooldownUntil <= time()) and FP.SkillChance(recipe, start, start, options.medium, options.easy) then
            candidates[#candidates + 1] = recipe
        end
    end
    local requests, returns, previousCost = {}, 0, 0
    for level = start, target - 1 do
        if level >= result.reached then
            local best, alternatives = nil, {}
            for _, recipe in ipairs(candidates) do
                local chance, projected = FP.SkillChance(recipe, start, level, options.medium, options.easy)
                if chance then
                    local ups = math.max(1, tonumber(recipe.numSkillUps) or 1)
                    local gain = math.min(ups, target - level)
                    if FP.Positive(recipe.maxTrivialLevel) then gain = math.min(gain, recipe.maxTrivialLevel - level) end
                    local crafts = math.ceil(gain / (chance * ups))
                    local combined = FP.MergeRequests(requests, {{recipe = recipe, crafts = crafts, owner = FP.CharacterKey()}})
                    local source = FP.PlanSources(combined, true)
                    local settings = FP.Copy(FP.db.settings); settings.batch = crafts
                    local quote = FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
                    local net = options.useAH and quote.actionable and quote.net or quote.vendorNet or 0
                    local expectedReturns = returns + net * crafts
                    local withinLimit = true
                    for _, request in ipairs(combined) do if request.crafts > 1000 then withinLimit = false end end
                    if withinLimit and source.complete and source.fresh and source.unknownValue == 0 then
                        local totalCost = source.value - expectedReturns
                        local incremental = totalCost - previousCost
                        local choice = {recipe = recipe, crafts = crafts, from = level, to = level + gain, chance = chance,
                            projected = projected, netCost = incremental, costPerPoint = math.max(0, incremental) / gain,
                            totalCost = totalCost, requests = combined, returns = expectedReturns, source = source,
                            route = options.useAH and quote.actionable and quote.route or "Vendor", resaleUnknown = net == 0}
                        alternatives[#alternatives + 1] = {name = recipe.name, recipe = recipe, crafts = crafts, netCost = incremental, chance = chance}
                        if not best or choice.costPerPoint < best.costPerPoint or
                            (choice.costPerPoint == best.costPerPoint and choice.crafts < best.crafts) then best = choice end
                    end
                end
                progress("Comparing routes at skill " .. level .. " / " .. target)
            end
            if not best then result.message = "Route stops at " .. level .. ". More recipe, price or difficulty data is needed."; break end
            table.sort(alternatives, function(a, b) return a.netCost < b.netCost end)
            while #alternatives > 4 do table.remove(alternatives) end
            best.alternatives = alternatives
            result.steps[#result.steps + 1] = best
            requests, returns, previousCost = best.requests, best.returns, best.totalCost
            result.reached, result.netCost, result.sources = best.to, best.totalCost, best.source
            if #result.steps >= 300 then result.message = "Projection limited to 300 skill steps. Queue a section and replan."; break end
        end
    end
    result.additions = requests
    result.message = result.message or "Projected route ready. Skill-up chances are assumptions; replan after crafting."
    return result
end

function FP.AcceptLevelPlan(result, all)
    if not result or result.accepted or #result.steps == 0 then return false end
    if result.recipeRevision ~= FP.AccountPlanning().revision then FP.plannerMessage = "Recipe data changed. Generate a new route."; return false end
    local profession = FP.ownedProfessions[result.options.professionID]
    if not profession or profession.skill ~= result.start then FP.plannerMessage = "Skill changed. Generate a new route."; return false end
    local additions = all and result.additions or {{recipe = result.steps[1].recipe, crafts = result.steps[1].crafts, owner = FP.CharacterKey()}}
    if not FP.CanAddRequests(additions) then FP.plannerMessage = "Recipe knowledge or the 1,000-craft queue limit needs review."; return false end
    local source = FP.PlanSources(FP.MergeRequests(FP.RequestedCrafts(), additions), true)
    if not source.complete or not source.fresh then FP.plannerMessage = "Scan current material prices before adding this route."; return false end
    for _, request in ipairs(additions) do FP.AddToPlan(request.recipe.id, request.crafts) end
    result.accepted = true; FP.plannerMessage = "Projected crafts added. Use the profession window to craft, then replan."; FP.Refresh(); return true
end

function FP.ScanPlanningItems(recipes, ids)
    local targets, seen = {}, {}
    local function add(id, link)
        if not id then return end
        local key = FP.ItemKey(id, link)
        local identity = FP.KeyString(key) or tostring(id)
        if not seen[identity] then targets[#targets + 1] = {itemID = id, link = link, key = key, identity = identity}; seen[identity] = true end
    end
    for _, recipe in ipairs(recipes or {}) do
        add(recipe.outputID, recipe.outputLink)
        for _, reagent in ipairs(recipe.reagents or {}) do add(reagent.itemID, reagent.link) end
    end
    for id in pairs(ids or {}) do add(id) end
    return FP.StartTargetScan("planning", nil, {targets = targets})
end
