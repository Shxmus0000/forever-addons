local _, FP = ...

function FP.Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}; for key, v in pairs(value) do copy[key] = FP.Copy(v) end
    return copy
end

function FP.AccountPlanning()
    local market = FP.AccountMarket()
    market.planning = market.planning or {characters = {}, plans = {}, quotes = {}, revision = 0, priceRevision = 0}
    return market.planning
end

-- Keep the age of the last usable price when a later scan cannot verify it.
-- The invalidation still has to win over older character/account caches.
function FP.ObservationTime(observation)
    return observation and math.max(observation.at or 0, observation.invalidatedAt or 0) or 0
end

function FP.InitAccountPlanning()
    local db, key = FP.AccountPlanning(), FP.CharacterKey()
    if FP.db.accountPlanLinked and FP.db.accountPlanLinked ~= FP.marketKey then FP.db.plan = {} end
    if not db.plans[key] then db.plans[key] = FP.db.plan
    elseif FP.db.accountPlanLinked ~= FP.marketKey then
        for id, quantity in pairs(FP.db.plan) do db.plans[key][id] = math.max(db.plans[key][id] or 0, quantity) end
    end
    FP.db.plan, FP.db.accountPlanLinked = db.plans[key], FP.marketKey
    for identity, quote in pairs(FP.market.quotes) do
        if quote.complete and FP.ObservationTime(db.quotes[identity]) < FP.ObservationTime(quote) then db.quotes[identity] = quote end
    end
end

function FP.SharedObservation(identity)
    if not identity then return end
    local own, shared = FP.market.quotes[identity], FP.AccountPlanning().quotes[identity]
    if shared and (shared.complete or shared.invalidatedAt) and
        (not own or FP.ObservationTime(shared) > FP.ObservationTime(own) or
            (shared.invalidatedAt and FP.ObservationTime(shared) == FP.ObservationTime(own))) then return shared end
    return own
end

function FP.PreparePriceObservation(observation)
    return {observation = observation, market = FP.market, planning = FP.AccountPlanning(),
        auction = FP.PrepareAuctionKey(observation.itemKey, observation.commodity, not observation.nativeKey),
        history = FP.PrepareSaleHistory and FP.PrepareSaleHistory(observation)}
end

local function observationExtras(observation)
    if FP.RecordChartPrice then FP.RecordChartPrice(observation) end
    if FP.QueueRecipeItem then FP.QueueRecipeItem(observation.itemKey.itemID) end
end

local function queueObservationExtras(observation, identity)
    local job = FP.priceMaintenance
    if not job or job.market ~= FP.market or job.planning ~= FP.AccountPlanning() then
        job = {market = FP.market, planning = FP.AccountPlanning(), items = {}, order = {}, index = 1}
        FP.priceMaintenance = job
    end
    if not job.items[identity] then job.order[#job.order + 1] = identity end
    job.items[identity] = observation
end

function FP.PriceMaintenanceTick(finishing)
    local job = FP.priceMaintenance
    if not job or (not finishing and FP.FullScanActive and FP.FullScanActive()) then return end
    if job.market ~= FP.market or job.planning ~= FP.AccountPlanning() then FP.priceMaintenance = nil; return end
    local started = type(debugprofilestop) == "function" and debugprofilestop()
    for _ = 1, 40 do
        local identity = job.order[job.index]
        if not identity then FP.priceMaintenance = nil; FP.refreshPending = true; return end
        local observation = job.items[identity]
        job.index, job.items[identity] = job.index + 1, nil
        if FP.SharedObservation(identity) == observation then observationExtras(observation) end
        if started and debugprofilestop() - started >= 2 then return end
    end
end

function FP.ShareObservation(observation, prepared, deferred)
    if not observation.complete then return end
    local db, identity = FP.AccountPlanning(), FP.KeyString(observation.itemKey)
    if not identity then return end
    if FP.ObservationTime(db.quotes[identity]) <= observation.at then
        db.quotes[identity] = observation
        if not deferred and FP.scanner then
            -- Server timestamps have whole-second precision. Remember searches
            -- received during replication even when their timestamps tie it.
            local function mark(job)
                if job and job.kind == "full" then
                    job.concurrentPrices = job.concurrentPrices or {}
                    job.concurrentPrices[identity] = observation
                end
            end
            mark(FP.scanner.job); mark(FP.scanner.lateFull)
        end
        if prepared and (prepared.observation ~= observation or prepared.market ~= FP.market or prepared.planning ~= db) then prepared = nil end
        FP.RememberAuctionKey(observation.itemKey, observation.commodity, not observation.nativeKey, prepared and prepared.auction)
        db.priceRevision = db.priceRevision + 1
        if deferred then queueObservationExtras(observation, identity) else observationExtras(observation) end
        if FP.NotifyDisenchantPrice then FP.NotifyDisenchantPrice(observation) end
        FP.recipeHistoryDue = GetTime() + 1
    end
end

function FP.ArchiveProfessions()
    if not FP.professionsReady or FP.ForeignProfessionOpen() then return end
    local db, key = FP.AccountPlanning(), FP.CharacterKey()
    local character = db.characters[key] or {recipes = {}, professions = {}}
    db.characters[key] = character
    character.name, character.at = FP.Call(UnitName, "player") or key, time()
    character.professions = FP.Copy(FP.ownedProfessions)
    db.plans[key] = FP.db.plan
    db.revision = db.revision + 1
end

function FP.ArchiveRecipe(recipe, learned)
    if FP.ForeignProfessionOpen() then return end
    local db, key = FP.AccountPlanning(), FP.CharacterKey()
    if not db.characters[key] then FP.ArchiveProfessions() end
    local character = db.characters[key]
    if not character then return end
    character.recipes[recipe.id] = learned and FP.Copy(recipe) or nil
    db.revision = db.revision + 1
end

function FP.CrafterName(owner)
    owner = owner or FP.CharacterKey()
    local character = FP.AccountPlanning().characters[owner]
    return character and character.name or (owner == FP.CharacterKey() and (FP.Call(UnitName, "player") or "This character") or owner)
end

function FP.CanPlanFor(recipe, owner)
    owner = owner or FP.CharacterKey()
    if owner == FP.CharacterKey() then return FP.CanPlan(recipe) end
    local character = FP.AccountPlanning().characters[owner]
    return FP.db.settings.useAltCrafting ~= false and character and recipe and recipe.learned == true and
        character.professions[recipe.professionID] and character.professions[recipe.professionID].active ~= false and
        not recipe.costUnsupported and recipe.reagents and #recipe.reagents > 0
end

function FP.KnownCrafters(includeAlts)
    local rows, current = {}, FP.CharacterKey()
    for _, recipe in pairs(FP.db.recipes) do
        if FP.CanPlan(recipe) then rows[#rows + 1] = {recipe = recipe, owner = current, at = recipe.at, current = true} end
    end
    if includeAlts ~= false and FP.db.settings.useAltCrafting ~= false then
        for owner, character in pairs(FP.AccountPlanning().characters) do
            if owner ~= current then
                for _, recipe in pairs(character.recipes) do
                    if FP.CanPlanFor(recipe, owner) then rows[#rows + 1] = {recipe = recipe, owner = owner, at = recipe.at or character.at, cached = true} end
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.recipe.id ~= b.recipe.id then return a.recipe.id < b.recipe.id end
        if a.current ~= b.current then return a.current == true end
        return a.owner < b.owner
    end)
    return rows
end

function FP.PlanTable(owner)
    owner = owner or FP.CharacterKey()
    local db = FP.AccountPlanning()
    if owner == FP.CharacterKey() then db.plans[owner] = FP.db.plan end
    db.plans[owner] = db.plans[owner] or {}
    return db.plans[owner]
end

function FP.RequestedCrafts()
    local requests, current = {}, FP.CharacterKey()
    FP.PlanTable(current)
    for owner, plan in pairs(FP.AccountPlanning().plans) do
        if owner == current or FP.db.settings.useAltCrafting ~= false then
            local character = FP.AccountPlanning().characters[owner]
            local recipes = owner == current and FP.db.recipes or (character and character.recipes or {})
            for id, crafts in pairs(plan) do
                local recipe = recipes[id]
                if FP.CanPlanFor(recipe, owner) and FP.Positive(crafts) then
                    requests[#requests + 1] = {recipe = recipe, crafts = crafts, owner = owner}
                end
            end
        end
    end
    return requests
end

function FP.ChangeAssignedPlan(owner, recipeID, delta)
    if delta > 0 then FP.WorkflowPlanAdded() end
    local plan = FP.PlanTable(owner)
    local quantity = math.max(0, math.min(1000, (plan[recipeID] or 0) + delta))
    plan[recipeID] = quantity > 0 and quantity or nil
    FP.Refresh()
end

function FP.AddAssignedPlan(recipe, owner, quantity)
    if not FP.CanPlanFor(recipe, owner) or not FP.Positive(quantity) then return false end
    FP.ChangeAssignedPlan(owner, recipe.id, math.floor(quantity))
    return true
end

function FP.CanAddRequests(requests)
    local totals = {}
    for _, request in ipairs(requests) do
        if not FP.CanPlanFor(request.recipe, request.owner) or not FP.Positive(request.crafts) or
            request.crafts ~= math.floor(request.crafts) then return false end
        local key = (request.owner or FP.CharacterKey()) .. ":" .. request.recipe.id
        local quantity = (totals[key] or FP.PlanTable(request.owner)[request.recipe.id] or 0) + request.crafts
        if quantity > 1000 then return false end
        totals[key] = quantity
    end
    return true
end

function FP.TransferableOutput(recipe)
    local bind = FP.ItemFacts(recipe.outputLink or recipe.outputID).bindType
    return bind == 0 or bind == 2 or bind == 3
end

-- One pool per character/location; the planner reserves each unit only once.
function FP.StockPools(id, useStock)
    if not useStock then return {} end
    local pools, current = {}, FP.CharacterKey()
    local inventory, character = FP.InventoryDB()
    local bags = FP.BagCount(id)
    local snapshot = character.sources.bags
    local bind = FP.ItemFacts(id).bindType
    pools[#pools + 1] = {owner = current, location = "bags", quantity = bags,
        transferable = bind == 0 and bags or math.min(bags, snapshot and snapshot.transferable[id] or 0), at = time()}
    local function incoming(owner, character)
        local quantity, at = 0, nil
        if FP.IncomingPurchase then quantity, at = FP.IncomingPurchase(id, character) end
        if quantity > 0 then pools[#pools + 1] = {owner = owner, location = "AH purchase / collect mail", quantity = quantity,
            transferable = (bind == 0 or bind == 2 or bind == 3) and quantity or 0, at = at} end
    end
    incoming(current, character)
    if FP.db.settings.useStoredInventory ~= false then
        local function add(owner, location, source)
            local quantity, transferable = source.items[id] or 0, source.transferable[id] or 0
            for _, expiry in ipairs(source.expirations or {}) do
                if expiry.itemID == id and expiry.at and expiry.at <= time() then
                    quantity = math.max(0, quantity - expiry.quantity)
                    if expiry.transferable then transferable = math.max(0, transferable - expiry.quantity) end
                end
            end
            if quantity > 0 then pools[#pools + 1] = {owner = owner, location = location, quantity = quantity,
                transferable = transferable, at = source.at, partial = not source.complete} end
        end
        for owner, alt in pairs(inventory.characters) do
            for location, source in pairs(alt.sources) do
                if owner ~= current or location ~= "bags" then add(owner, location, source) end
            end
            if owner ~= current then incoming(owner, alt) end
        end
        if inventory.shared then add("shared", "bank", inventory.shared) end
    end
    return pools
end
