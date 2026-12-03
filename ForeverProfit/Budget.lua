local _, FP = ...

function FP.StartPlannerJob(kind, work)
    if FP.plannerJob then return false end
    FP.plannerJob = {kind = kind, progress = "Starting...", thread = coroutine.create(function()
        return work(function(message) coroutine.yield(message) end)
    end)}
    FP.Refresh(); return true
end

function FP.PlannerTick()
    if FP.FullScanActive() then return end
    local job = FP.plannerJob
    if not job then return end
    for _ = 1, 3 do
        local ok, result = coroutine.resume(job.thread)
        if not ok then FP.plannerMessage = "Planner stopped: " .. tostring(result); FP.plannerJob = nil; break end
        if coroutine.status(job.thread) == "dead" then
            FP.plannerResults = FP.plannerResults or {}; FP.plannerResults[job.kind] = result
            FP.plannerJob = nil; FP.plannerMessage = result.message; break
        end
        job.progress = result
    end
    if FP.RefreshPlannerUI then FP.RefreshPlannerUI() end
end

function FP.PlanningSalesIndex(progress)
    local result, processed = {sales = {}, active = {}}, 0
    local ledger = FP.AccountMarket().ledger
    for _, character in pairs(ledger and ledger.characters or {}) do
        for _, e in ipairs(character.entries) do
            if e.itemID and e.at >= time() - 14 * 86400 then
                local row = result.sales[e.itemID] or {sold = 0, failed = 0}; result.sales[e.itemID] = row
                if e.kind == "sale" and string.find(e.source or "", "AH", 1, true) then row.sold = row.sold + e.quantity end
                if e.kind == "deposit" then row.failed = row.failed + (e.quantity or 1) end
            end
            processed = processed + 1
            if progress and processed % 200 == 0 then progress("Reading recorded sales...") end
        end
        for _, auction in pairs(character.auctions) do
            if auction.itemID and auction.status == "active" then
                result.active[auction.itemID] = (result.active[auction.itemID] or 0) + (auction.remaining or auction.quantity)
            end
            processed = processed + 1
            if progress and processed % 200 == 0 then progress("Reading listed stock...") end
        end
    end
    return result
end

function FP.SalesEvidence(itemID, index)
    local result = {sold = 0, failed = 0}
    if index then
        local row = index.sales[itemID]
        result.sold, result.failed = row and row.sold or 0, row and row.failed or 0
        result.unproven = result.sold < 3 or result.sold <= result.failed
        return result
    end
    local ledger = FP.AccountMarket().ledger
    for _, character in pairs(ledger and ledger.characters or {}) do
        for _, e in ipairs(character.entries) do
            if e.itemID == itemID and e.at >= time() - 14 * 86400 then
                if e.kind == "sale" and string.find(e.source or "", "AH", 1, true) then result.sold = result.sold + e.quantity end
                if e.kind == "deposit" then result.failed = result.failed + (e.quantity or 1) end
            end
        end
    end
    result.unproven = result.sold < 3 or result.sold <= result.failed
    return result
end

function FP.CommittedOutput(itemID, index)
    local quantity = FP.InventoryAvailability(itemID).total
    if index then return quantity + (index.active[itemID] or 0) end
    local ledger = FP.AccountMarket().ledger
    for _, character in pairs(ledger and ledger.characters or {}) do
        for _, auction in pairs(character.auctions) do
            if auction.itemID == itemID and auction.status == "active" then quantity = quantity + (auction.remaining or auction.quantity) end
        end
    end
    return quantity
end

function FP.MergeRequests(base, additions)
    local rows, byKey = {}, {}
    for _, list in ipairs({base, additions}) do
        for _, request in ipairs(list) do
            local owner = request.owner or FP.CharacterKey()
            local key = owner .. ":" .. request.recipe.id
            local row = byKey[key]
            if row then row.crafts = row.crafts + request.crafts
            else
                row = {recipe = request.recipe, crafts = request.crafts, owner = owner}
                rows[#rows + 1], byKey[key] = row, row
            end
        end
    end
    return rows
end

function FP.PlanEconomics(requests)
    local sources = FP.PlanSources(requests, true)
    local result = {sources = sources, cash = sources.total, reserve = 0, returns = 0,
        complete = sources.complete and sources.fresh and sources.unknownValue == 0}
    for _, request in ipairs(requests) do
        local settings = FP.Copy(FP.db.settings); settings.batch = request.crafts
        local recipe = FP.Copy(request.recipe); recipe.ownerKey = request.owner
        local quote = FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
        if not quote.actionable or not quote.net then result.complete = false end
        result.returns = result.returns + (quote.net or 0) * request.crafts
        if quote.route == "AH" then
            local deposit = quote.sales and quote.sales.deposit
            if not deposit or deposit.stale then result.complete = false
            else result.reserve = result.reserve + deposit.total * (1 + settings.failedListings) end
        end
    end
    result.spend = result.cash + result.reserve
    result.profit = result.returns - sources.value
    return result
end

local function queuedOutput(requests, id)
    local quantity = 0
    for _, request in ipairs(requests) do if request.recipe.outputID == id then quantity = quantity + request.crafts * request.recipe.outputCount end end
    return quantity
end

function FP.GenerateBudgetPlan(options, progress)
    progress = progress or function() end
    local opts = FP.Copy(options or {})
    opts.budget = math.max(0, tonumber(opts.budget) or 0)
    opts.keep = math.max(0, tonumber(opts.keep) or 0)
    opts.maxCrafts = math.max(1, math.min(20, math.floor(tonumber(opts.maxCrafts) or 3)))
    opts.slowPercent = math.max(0, math.min(100, tonumber(opts.slowPercent) or 25))
    local money = FP.Call(GetMoney)
    local limit = math.min(opts.budget, math.max(0, (money or 0) - opts.keep))
    local base, additions, candidates = FP.RequestedCrafts(), {}, {}
    local current = FP.PlanEconomics(FP.Copy(base))
    local result = {options = opts, base = base, additions = additions, limit = limit, at = time(), excluded = 0,
        recipeRevision = FP.AccountPlanning().revision}
    if not current.complete or current.spend > limit then
        result.message = "Existing queue needs fresh prices or exceeds the budget. Review it before adding crafts."; return result
    end
    local salesIndex = FP.PlanningSalesIndex(progress)
    for _, candidate in ipairs(FP.KnownCrafters(false)) do
        local recipe = candidate.recipe
        if recipe.outputID and FP.Positive(recipe.outputCount) and not recipe.craftWarning and
            (not recipe.cooldownUntil or recipe.cooldownUntil <= time()) then
            local settings = FP.Copy(FP.db.settings); settings.batch = 1
            local quote = FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
            if quote.actionable and FP.Positive(quote.profit) then
                local evidence = FP.SalesEvidence(recipe.outputID, salesIndex)
                local cap = quote.route == "Vendor" and opts.maxCrafts or
                    (evidence.unproven and 1 or math.min(opts.maxCrafts, math.max(1, math.floor(evidence.sold / recipe.outputCount))))
                local stock = FP.CommittedOutput(recipe.outputID, salesIndex) + queuedOutput(base, recipe.outputID)
                cap = math.max(0, cap - math.ceil(stock / recipe.outputCount))
                if cap > 0 then candidates[#candidates + 1] = {recipe = recipe, cap = cap, evidence = evidence,
                    slow = quote.route == "AH" and evidence.unproven, profit = quote.profit} end
            else result.excluded = result.excluded + 1 end
        end
        progress("Checking recipes and recorded sales...")
    end
    table.sort(candidates, function(a, b) return a.profit > b.profit or (a.profit == b.profit and a.recipe.id < b.recipe.id) end)
    while #candidates > 80 do table.remove(candidates) end
    local slowSpend, prefix, priorSpend = 0, {}, 0
    for _, request in ipairs(base) do
        prefix[#prefix + 1] = request
        local estimate = FP.PlanEconomics(FP.Copy(prefix))
        local settings = FP.Copy(FP.db.settings); settings.batch = request.crafts
        local quote = FP.Calculate(request.recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
        if quote.route == "AH" and FP.SalesEvidence(request.recipe.outputID, salesIndex).unproven then
            slowSpend = slowSpend + math.max(0, estimate.spend - priorSpend)
        end
        priorSpend = estimate.spend
        progress("Checking existing queue exposure...")
    end
    for round = 1, 30 do
        local best
        for _, candidate in ipairs(candidates) do
            local selected = queuedOutput(additions, candidate.recipe.outputID) / candidate.recipe.outputCount
            if selected < candidate.cap then
                local more = FP.MergeRequests(additions, {{recipe = candidate.recipe, crafts = 1, owner = FP.CharacterKey()}})
                local combined = FP.MergeRequests(base, more)
                local estimate = FP.PlanEconomics(combined)
                local cost, profit = math.max(0, estimate.spend - current.spend), estimate.profit - current.profit
                local slow = slowSpend + (candidate.slow and cost or 0)
                if estimate.complete and estimate.spend <= limit and
                    (not candidate.slow or slow <= limit * opts.slowPercent / 100) and profit > 0 then
                    local score = profit / math.max(1, cost)
                    if not best or score > best.score then best = {additions = more, estimate = estimate,
                        score = score, slow = slow, candidate = candidate} end
                end
                progress("Allocating budget: " .. round .. " / 30 craft increments")
            end
        end
        if not best then break end
        additions, current, slowSpend = best.additions, best.estimate, best.slow
    end
    result.additions, result.economics, result.slowSpend = additions, current, slowSpend
    result.inventoryEvidence = {}
    for _, row in ipairs(additions) do
        local evidence = FP.SalesEvidence(row.recipe.outputID, salesIndex)
        result.inventoryEvidence[row.recipe.outputID] = {stock = FP.CommittedOutput(row.recipe.outputID, salesIndex), sold = evidence.sold, failed = evidence.failed}
    end
    result.message = #additions > 0 and "Suggested plan ready. Prices, deposits and stock are rechecked when adding." or
        "No additional craft fits the budget, supply and sales limits. Scan prices or review the limits."
    return result
end

function FP.AcceptBudgetPlan(result)
    if not result or result.accepted or not result.economics then return false end
    if result.recipeRevision ~= FP.AccountPlanning().revision then FP.plannerMessage = "Recipe data changed. Generate a new plan."; return false end
    local base = FP.RequestedCrafts()
    local function signature(rows)
        local values = {}; for _, row in ipairs(rows) do values[#values + 1] = row.owner .. ":" .. row.recipe.id .. ":" .. row.crafts end
        table.sort(values); return table.concat(values, ";")
    end
    if signature(base) ~= signature(result.base) then FP.plannerMessage = "The queue changed. Generate a new plan."; return false end
    local salesIndex = FP.PlanningSalesIndex()
    for _, row in ipairs(result.additions) do
        if not FP.CanPlanFor(row.recipe, row.owner) then FP.plannerMessage = "Recipe knowledge changed. Generate a new plan."; return false end
        local saved, current = result.inventoryEvidence[row.recipe.outputID], FP.SalesEvidence(row.recipe.outputID, salesIndex)
        if saved.stock ~= FP.CommittedOutput(row.recipe.outputID, salesIndex) or saved.sold ~= current.sold or saved.failed ~= current.failed then
            FP.plannerMessage = "Output stock or sales history changed. Generate a new plan."; return false
        end
    end
    if not FP.CanAddRequests(result.additions) then FP.plannerMessage = "Queue limit reached. Reduce the existing queue first."; return false end
    local fresh = FP.PlanEconomics(FP.MergeRequests(base, result.additions))
    local limit = math.min(result.options.budget, math.max(0, (FP.Call(GetMoney) or 0) - result.options.keep))
    -- A changed price or stock snapshot deserves a fresh allocation, including the slow-seller cap.
    if not fresh.complete or fresh.spend > limit or math.abs(fresh.spend - result.economics.spend) > 0.01 or
        math.abs(fresh.profit - result.economics.profit) > 0.01 then
        FP.plannerMessage = "Prices, stock or available gold changed. Generate a new plan."; return false
    end
    for _, row in ipairs(result.additions) do FP.AddAssignedPlan(row.recipe, row.owner, row.crafts) end
    result.accepted = true; FP.plannerMessage = "Crafting plan added to the shared queue."; FP.Refresh(); return true
end
