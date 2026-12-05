local _, FP = ...

local function recipeClass() return Enum and Enum.ItemClass and Enum.ItemClass.Recipe or 9 end
local function lineType(name, fallback) return Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType[name] or fallback end
local function arg(data, name)
    if data[name] ~= nil then return data[name] end
    for _, value in ipairs(data.args or {}) do
        if value.field == name then
            for _, kind in ipairs({"intVal", "stringVal", "boolVal", "floatVal"}) do
                if value[kind] ~= nil then return value[kind] end
            end
        end
    end
end

function FP.RecipeMarketDB()
    local market = FP.AccountMarket()
    market.recipeMarket = market.recipeMarket or {items = {}, revision = 0}
    return market.recipeMarket
end

local function professionHint(facts)
    local name = FP.Call(C_Item and C_Item.GetItemSubClassInfo or GetItemSubClassInfo, recipeClass(), facts.subclassID)
    local match
    for id, profession in pairs(FP.ownedProfessions) do
        if name and name == profession.name then if match then return nil end; match = id end
    end
    return match
end

function FP.QueueRecipeItem(itemID)
    local pending = FP.recipeItemQueue and FP.recipeItemQueue[itemID]
    if pending then pending.at = math.min(pending.at, GetTime() + .1); return end
    local facts = FP.ItemFacts(itemID)
    if facts.classID ~= recipeClass() then return end
    local db = FP.RecipeMarketDB()
    db.items[itemID] = db.items[itemID] or {itemID = itemID, name = facts.name, link = facts.link}
    FP.recipeItemQueue = FP.recipeItemQueue or {}
    FP.recipeItemQueue[itemID] = {at = GetTime(), attempts = 0}
end

-- A taught spell ID is authoritative; a similar item/recipe name is not a mapping.
function FP.ReadRecipeItem(itemID)
    local db, facts = FP.RecipeMarketDB(), FP.ItemFacts(itemID)
    local entry = db.items[itemID] or {itemID = itemID}
    db.items[itemID] = entry
    if facts.classID == nil then FP.Call(C_Item and C_Item.RequestLoadItemDataByID, itemID); return entry, "loading" end
    if facts.classID ~= recipeClass() then entry.ignored = true; return entry, "other" end
    entry.name, entry.link, entry.ignored = facts.name, facts.link, nil
    entry.professionHint = professionHint(facts)
    if FP.ForeignProfessionOpen() or not FP.professionsReady or FP.Call(C_TradeSkillUI and C_TradeSkillUI.IsDataSourceChanging) then
        return entry, "loading"
    end
    local tooltip = FP.Call(C_TooltipInfo and C_TooltipInfo.GetItemByID, itemID)
    local candidates, outputs, requirements, hasLearnLine = {}, {}, {}, false
    for _, line in ipairs(tooltip and tooltip.lines or {}) do
        local kind = arg(line, "type")
        if kind == lineType("ItemSpellTriggerLearn", 38) then
            hasLearnLine = true
            local spell = arg(line, "spellID")
            if FP.Positive(spell) then candidates[spell] = true end
        elseif kind == lineType("NestedBlock", 19) and arg(line, "tooltipType") == (Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item or 0) then
            local id = arg(line, "tooltipID"); if FP.Positive(id) and id ~= itemID then outputs[id] = true end
        elseif kind == lineType("UsageRequirement", 43) or kind == lineType("ErrorLine", 41) then
            local text = arg(line, "leftText"); if type(text) == "string" then requirements[#requirements + 1] = text end
        end
    end
    if not next(candidates) then
        local _, spell = FP.Call(C_Item and C_Item.GetItemSpell or GetItemSpell, itemID)
        if FP.Positive(spell) then candidates[spell] = true end
    end
    local api, match, professionID, pending, conflict = C_TradeSkillUI or {}, nil, nil, false, false
    for spell in pairs(candidates) do
        local info = FP.Call(api.GetRecipeInfo, spell)
        if info and type(info.learned) == "boolean" and not info.isDummyRecipe and (not info.recipeID or info.recipeID == spell) then
            local id = FP.Positive(info.recipeID) and info.recipeID or spell
            local profession = FP.Call(api.GetProfessionInfoByRecipeID, id)
            local root = profession and (FP.Positive(profession.parentProfessionID) and profession.parentProfessionID or profession.professionID)
            local cached = FP.db.catalog[id] or FP.db.recipes[id]
            root = root or (cached and cached.professionID) or entry.professionHint
            local output = FP.Call(api.GetRecipeOutputItemData, id)
            -- If the tooltip identifies its crafted item, reject contradictory use spells.
            local compatible = not next(outputs) or (output and outputs[output.itemID])
            if next(outputs) and output and FP.Positive(output.itemID) and not outputs[output.itemID] then conflict = true end
            if root and compatible then
                if match and match ~= id then conflict = true else match, professionID = id, root end
            else pending = true end
        else pending = true end
    end
    entry.requirements = requirements
    if conflict then
        entry.recipeID, entry.professionID, entry.mapping = nil, nil, "Conflicting recipe data"
        return entry, "unresolved"
    end
    if match and not pending then
        entry.recipeID, entry.professionID, entry.mappedAt = match, professionID, time()
        entry.mapping = hasLearnLine and "Taught spell from item tooltip" or "Item spell verified as a profession recipe"
        db.revision = db.revision + 1
        if FP.ownedProfessions[professionID] then
            FP.ReadRecipe(match, professionID)
            local recipe = FP.db.catalog[match] or FP.db.recipes[match]
            if not recipe or recipe.loading or recipe.pendingItemData then return entry, "loading" end
        end
        return entry, "ready"
    end
    -- Keep an earlier verified mapping when client data is temporarily unavailable.
    entry.mapping = entry.recipeID and entry.mapping or "Recipe data needed; open your profession and rescan"
    return entry, pending and "loading" or "unresolved"
end

function FP.RecipeItemTick()
    if FP.FullScanActive() then return end
    local processed = 0
    for id, task in pairs(FP.recipeItemQueue or {}) do
        if GetTime() >= task.at then
            local _, state = FP.ReadRecipeItem(id)
            task.at, task.attempts = GetTime() + 2, task.attempts + 1
            if state ~= "loading" or task.attempts >= 4 then FP.recipeItemQueue[id] = nil end
            processed = processed + 1; if processed >= 4 then break end
        end
    end
end

function FP.RefreshRecipeItemData(itemID, changed)
    local db = FP.RecipeMarketDB()
    local queued = false
    for id, entry in pairs(db.items) do
        local recipe = entry.recipeID and (FP.db.catalog[entry.recipeID] or FP.db.recipes[entry.recipeID])
        if ((not itemID and not changed) or id == itemID or changed and changed[id] or
            (recipe and (recipe.outputID == itemID or changed and changed[recipe.outputID] or recipe.loading or recipe.pendingItemData))) and
            not entry.ignored then FP.QueueRecipeItem(id); queued = true end
    end
    FP.recipeInvestmentCache = nil
    return queued
end

function FP.RecipePurchaseOffer(itemID)
    local entry = FP.RecipeMarketDB().items[itemID]
    local key = entry and entry.itemKey or FP.ItemKey(itemID, entry and entry.link)
    local observation = key and FP.SharedObservation(FP.KeyString(key))
    if not observation or not observation.complete then return nil, "Scan recipe price" end
    if entry and entry.absentAt and entry.absentAt >= observation.at then return nil, "No current listing" end
    local purchase = observation.purchase
    if not purchase or not FP.Positive(purchase.cost) then
        return nil, observation.unit and "Refresh exact purchase price" or "No buyout available"
    end
    local age = time() - observation.at
    return {itemID = itemID, cost = purchase.cost, quantity = purchase.quantity, auctionID = purchase.auctionID,
        at = observation.at, age = age, stale = age < 0 or age > FP.db.settings.maxAge, source = "AH recipe purchase",
        key = observation.itemKey, commodity = purchase.commodity}
end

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

function FP.RecipeInvestment(recipe, offer, crafts, payback)
    crafts = math.max(1, math.min(100, math.floor(tonumber(crafts) or 10)))
    local settings = FP.Copy(FP.db.settings); settings.batch = crafts
    local quote = FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
    local result = {quote = quote, crafts = crafts, offer = offer}
    if not offer or offer.stale or not quote.actionable then return result end
    result.materials, result.returns = quote.cost * crafts, quote.net * crafts
    result.operatingProfit = quote.profit * crafts
    result.afterPurchase = result.operatingProfit - offer.cost
    result.complete = true
    if payback then
        FP.recipeInvestmentCache = FP.recipeInvestmentCache or {}
        local key = table.concat({recipe.id, recipe.at or 0, offer.itemID, offer.at, offer.cost, crafts,
            FP.AccountPlanning().priceRevision, FP.AccountPlanning().revision, math.floor(time() / 5),
            settings.cut, settings.duration, settings.failedListings, settings.overhead,
            tostring(settings.buyOrCraft), tostring(settings.useAltCrafting)}, ":")
        local cached = FP.recipeInvestmentCache[key]
        if cached then return cached end
        for count = 1, crafts do
            settings.batch = count
            local candidate = count == crafts and quote or FP.Calculate(recipe, FP.GetPrice, settings, nil, FP.GetSaleInfo)
            if candidate.actionable and candidate.profit * count >= offer.cost then result.paybackCrafts = count; break end
        end
        -- Reused until the next price/settings refresh; never extrapolate beyond checked supply.
        FP.recipeInvestmentCache[key] = result
    end
    return result
end

function FP.AuctionRecipeOpportunities(professionID, crafts)
    local rows = {}
    for id, item in pairs(FP.RecipeMarketDB().items) do
        local own = item.professionID and FP.ownedProfessions[item.professionID]
        local hint = item.professionID or item.professionHint
        local recipe = item.recipeID and FP.db.catalog[item.recipeID]
        local known = item.recipeID and FP.IsRecipeAvailable(FP.db.recipes[item.recipeID])
        if not item.ignored and not known and (own or (not item.professionID and hint and FP.ownedProfessions[hint])) and
            (not professionID or hint == professionID) then
            local offer, state = FP.RecipePurchaseOffer(id)
            local row = {recipe = recipe, marketItem = item, itemID = id, offer = offer, offerState = state}
            if recipe then
                row.investment = FP.RecipeInvestment(recipe, offer, crafts)
                row.quote = row.investment.quote
            end
            local recentBrowse = item.listedAt and time() >= item.listedAt and time() - item.listedAt <= FP.db.settings.maxAge
            row.availability = offer and not offer.stale and 0 or
                (not item.absentAt and recentBrowse and state == "Scan recipe price" and 1 or 2)
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b)
        if a.availability ~= b.availability then return a.availability < b.availability end
        local left = a.investment and a.investment.afterPurchase or -math.huge
        local right = b.investment and b.investment.afterPurchase or -math.huge
        return left > right or (left == right and a.itemID < b.itemID)
    end)
    return rows
end

local function addTarget(targets, seen, id, link, exactKey)
    if not FP.Positive(id) then return end
    local key = exactKey or FP.ItemKey(id, link)
    local identity = FP.KeyString(key) or tostring(id)
    if not seen[identity] then targets[#targets + 1] = {itemID = id, link = link, key = key, identity = identity}; seen[identity] = true end
end

function FP.RecipeMarketTargets(items)
    local targets, seen = {}, {}
    for _, item in ipairs(items) do
        local recipe = item.recipeID and FP.db.catalog[item.recipeID]
        local known = item.recipeID and FP.IsRecipeAvailable(FP.db.recipes[item.recipeID])
        local profession = item.professionID or item.professionHint
        if not known and not item.ignored and (not profession or FP.ownedProfessions[profession]) then
            addTarget(targets, seen, item.itemID, item.link, item.itemKey)
            if recipe then
                if not recipe.cannotAuction then addTarget(targets, seen, recipe.outputID, recipe.outputLink) end
                for _, reagent in ipairs(recipe.reagents) do addTarget(targets, seen, reagent.itemID, reagent.link) end
                if FP.db.settings.buyOrCraft ~= false then
                    for id in pairs(FP.SourceScanIDs(nil, recipe)) do addTarget(targets, seen, id) end
                end
            end
        end
    end
    table.sort(targets, function(a, b) return a.itemID < b.itemID end)
    return targets
end

function FP.ScanAuctionRecipe(item)
    if not item then return false end
    FP.ReadRecipeItem(item.itemID)
    return FP.StartTargetScan("planning", nil, {targets = FP.RecipeMarketTargets({item}), purpose = "recipeMarket"})
end

function FP.StartRecipeMarketScan()
    local S = FP.scanner
    if not FP.ahOpen then FP.ScannerStatus("Open the auction house to scan recipe items."); return false end
    if S.job then FP.ScannerStatus("A scan is already running. Cancel it before scanning recipe items."); return false end
    if not FP.RefreshProfessions() or FP.ForeignProfessionOpen() then
        FP.ScannerStatus("Open your own profession first so recipe ownership can be checked."); return false
    end
    if not C_AuctionHouse or type(C_AuctionHouse.SendBrowseQuery) ~= "function" or type(C_AuctionHouse.HasFullBrowseResults) ~= "function" then
        FP.ScannerStatus("Recipe browsing is unavailable. Use Scan AH, then refresh a recipe's prices here."); return false
    end
    FP.ResumeRecipeScan()
    FP.ReplaceLateFullScan()
    S.job = {kind = "recipeBrowse", purpose = "recipeMarket", phase = "request", started = GetTime(), at = time(),
        items = {}, seen = {}, pending = {}, pages = 0}
    FP.ScannerStatus("Discovering recipe items for sale, then pricing their outputs and materials...")
    FP.ScanTick(); return true
end

function FP.RecipeBrowseEvent(event, added)
    local job = FP.scanner.job
    if not job or job.external or job.kind ~= "recipeBrowse" or (job.phase ~= "waiting" and job.phase ~= "waitingPage") then return end
    local rows = event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and added or nil
    if type(rows) ~= "table" then rows = FP.Call(C_AuctionHouse.GetBrowseResults) end
    if type(rows) ~= "table" then return end
    for _, row in ipairs(rows) do
        local key = row.itemKey
        if key and FP.Positive(key.itemID) and not job.seen[key.itemID] then
            local db = FP.RecipeMarketDB()
            db.items[key.itemID] = db.items[key.itemID] or {itemID = key.itemID}
            db.items[key.itemID].itemKey = FP.Copy(key)
            FP.RememberAuctionKey(key)
            job.seen[key.itemID] = true; job.items[#job.items + 1] = key.itemID
        end
    end
    job.pages = job.pages + 1
    job.deadline = GetTime() + 20
    if FP.Call(C_AuctionHouse.HasFullBrowseResults) == true then
        job.phase, job.cursor, job.resolveDeadline = "resolve", 1, GetTime() + 25
        FP.ScannerStatus("Recipe listings discovered: " .. #job.items .. ". Matching taught recipes...")
    else job.phase = "more" end
end

local function finishBrowse(job)
    if FP.scanner.job ~= job then return end
    local db, items = FP.RecipeMarketDB(), {}
    for id, item in pairs(db.items) do
        if job.seen[id] then item.listedAt, item.absentAt = job.at, nil; items[#items + 1] = item
        else item.absentAt = job.at end
    end
    db.lastBrowse, db.unresolved = job.at, 0
    for _, item in ipairs(items) do if not item.recipeID then db.unresolved = db.unresolved + 1 end end
    local targets = FP.RecipeMarketTargets(items)
    job.completed = true
    FP.scanner.job = nil
    if #targets == 0 then FP.ScannerStatus("Recipe scan complete: no unlearned recipe items found for your professions.")
    else FP.StartTargetScan("planning", nil, {targets = targets, purpose = "recipeMarket"}) end
end

function FP.RecipeBrowseTick(job)
    if GetTime() - job.started > 180 or (job.deadline and GetTime() > job.deadline and job.phase ~= "resolve") then
        FP.CancelScan("Recipe browse timed out. Earlier complete prices were kept; try again."); return
    end
    if job.phase == "resolve" then
        local started = type(debugprofilestop) == "function" and debugprofilestop() or nil
        for _ = 1, 8 do
            local id = job.items[job.cursor]
            if not id then break end
            local _, state = FP.ReadRecipeItem(id)
            if state == "loading" then job.pending[id] = true end
            job.cursor = job.cursor + 1
            if started and debugprofilestop() - started >= 2 then break end
        end
        if job.cursor <= #job.items then return end
        if next(job.pending) and GetTime() < job.resolveDeadline then
            if not job.retryAt or GetTime() >= job.retryAt then
                local count = 0
                for id in pairs(job.pending) do
                    local _, state = FP.ReadRecipeItem(id); if state ~= "loading" then job.pending[id] = nil end
                    count = count + 1; if count >= 8 then break end
                    if started and debugprofilestop() - started >= 2 then break end
                end
                job.retryAt = GetTime() + .5
            end
            return
        end
        finishBrowse(job); return
    end
    if GetTime() < FP.scanner.nextRequest or FP.Call(C_AuctionHouse.IsThrottledMessageSystemReady) ~= true then return end
    if job.phase == "request" then
        job.phase, job.deadline = "waiting", GetTime() + 20
        if not FP.ScannerRequest(C_AuctionHouse.SendBrowseQuery, {searchString = "", sorts = {}, filters = {},
            itemClassFilters = {{classID = recipeClass()}}}) then FP.CancelScan("The server could not start the recipe browse.") end
    elseif job.phase == "more" then
        job.phase, job.deadline = "waitingPage", GetTime() + 20
        if not FP.ScannerRequest(C_AuctionHouse.RequestMoreBrowseResults) then FP.CancelScan("Could not load the next recipe page. Earlier prices were kept.") end
    end
end
