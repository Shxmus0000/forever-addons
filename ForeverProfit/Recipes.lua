local _, FP = ...

function FP.NormalizeRecipe(id, info, schematic, output, itemFacts)
    local recipe = { id = id, name = info.name or schematic.name or ("Recipe " .. id), icon = info.icon,
        outputID = output and output.itemID or schematic.outputItemID,
        outputLink = output and output.hyperlink,
        outputCount = schematic.quantityMin, reagents = {}, scanItems = {}, skillUp = info.canSkillUp,
        difficulty = info.relativeDifficulty, maxTrivialLevel = info.maxTrivialLevel, numSkillUps = info.numSkillUps,
        itemLevel = info.itemLevel,
        craftWarning = info.disabled and (info.disabledReason or "Currently unavailable") or nil }
    if not FP.Positive(recipe.outputID) then recipe.outputID = nil end
    if info.supportsQualities or info.isRecraft or info.isGatheringRecipe or
        info.isSalvageRecipe or info.isDummyRecipe then
        recipe.unsupported = "Special / unavailable recipe"
        recipe.costUnsupported = "Special crafting inputs need review"
    elseif schematic.quantityMin ~= schematic.quantityMax then
        recipe.unsupported = "Variable output needs review"
    end
    local amounts = {}
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        if slot.required or (basic ~= nil and slot.reagentType == basic) then
            local choices = slot.reagents or {}
            -- Even unsupported alternatives can have their item prices collected.
            for _, choice in ipairs(choices) do
                if FP.Positive(choice.itemID) then recipe.scanItems[#recipe.scanItems + 1] = choice.itemID end
            end
            local reagent = choices[1]
            if #choices ~= 1 or not reagent or not FP.Positive(reagent.itemID) or reagent.currencyID or
                not FP.Positive(slot.quantityRequired) or #(slot.variableQuantities or {}) > 0 then
                recipe.unsupported = "Complex ingredients need review"
                recipe.costUnsupported = recipe.unsupported
            else
                amounts[reagent.itemID] = (amounts[reagent.itemID] or 0) + slot.quantityRequired
            end
        end
    end
    for itemID, quantity in pairs(amounts) do
        recipe.reagents[#recipe.reagents + 1] = { itemID = itemID, quantity = quantity }
    end
    table.sort(recipe.reagents, function(a, b) return a.itemID < b.itemID end)
    if not recipe.outputID then
        recipe.unsupported = info.isEnchantingRecipe and "Enchant service: no AH item output" or "No auctionable item output"
    else
        local facts = itemFacts(recipe.outputID)
        if facts.bindType == 1 or facts.bindType == 4 then
            recipe.cannotAuction = true
            recipe.unsupported = "Bound / quest item output"
            recipe.vendorEligible = facts.bindType == 1 and not recipe.costUnsupported and
                schematic.quantityMin == schematic.quantityMax and FP.Positive(schematic.quantityMin)
        elseif facts.bindType == nil then
            recipe.unsupported = "Waiting for item data"
            recipe.pendingItemData = true
            FP.Call(C_Item and C_Item.RequestLoadItemDataByID, recipe.outputID)
        end
        recipe.outputLink = recipe.outputLink or facts.link
    end
    return recipe
end

function FP.ReadRecipe(id, hint, fromOpenBook)
    if FP.ProfessionDataChanging() then return false, "loading" end
    if FP.ForeignProfessionOpen() then return false end
    local api = C_TradeSkillUI or {}
    local info = FP.Call(api.GetRecipeInfo, id)
    if not info or (info.recipeID and info.recipeID ~= id) then return false, "loading" end
    if type(info.learned) ~= "boolean" or info.isDummyRecipe then return false end
    local professionID, skillLineID = FP.RecipeProfession(id, hint)
    if not professionID then return false, "loading" end
    if fromOpenBook and professionID ~= hint then return false end
    local old = FP.db.recipes[id]
    -- GetRecipeInfo can report learned=false for every recipe outside the current book.
    -- Only the character's matching, open book can revoke a previously learned recipe.
    if old and not info.learned and (not fromOpenBook or old.professionID ~= professionID) then return false end
    if old and not fromOpenBook and old.professionID ~= professionID then return false end
    local schematic = FP.Call(api.GetRecipeSchematic, id, false)
    local recipe
    if schematic then
        local output = FP.Call(api.GetRecipeOutputItemData, id)
        recipe = FP.NormalizeRecipe(id, info, schematic, output, FP.ItemFacts)
    else
        recipe = {id = id, name = info.name or ("Recipe " .. id), reagents = {}, loading = true,
            unsupported = "Recipe data is loading", costUnsupported = "Recipe data is loading"}
    end
    if info.learned and old and not old.loading then
        -- An unloaded book can also return a placeholder schematic. Keep the last usable costs and targets.
        if recipe.loading or (recipe.pendingItemData and not old.pendingItemData) then return false, "loading" end
        local hadInputs = #(old.reagents or {}) > 0 or #(old.scanItems or {}) > 0
        if not fromOpenBook and ((old.outputID and not recipe.outputID) or (hadInputs and #recipe.scanItems == 0)) then
            return false, "loading"
        end
    end
    recipe.professionID, recipe.skillLineID = professionID, skillLineID
    recipe.professionName = FP.ownedProfessions[professionID].name
    recipe.learned, recipe.at = info.learned, time()
    recipe.sourceText = FP.Call(api.GetRecipeSourceText, id)
    recipe.requirements = FP.Call(api.GetRecipeRequirements, id)
    recipe.sourceType = info.sourceType
    local cooldown, _, charges = FP.Call(api.GetRecipeCooldown, id)
    if FP.Positive(cooldown) and not FP.Positive(charges) then recipe.cooldownUntil = time() + cooldown end
    FP.ArchiveRecipe(recipe, recipe.learned)
    if not recipe.learned then
        if old then FP.db.recipes[id], FP.db.plan[id], FP.recipeSession[id] = nil, nil, nil end
        FP.db.catalog[id] = recipe
        return false, recipe.loading and "loading" or nil
    end
    FP.db.catalog[id] = nil
    FP.db.recipes[id], FP.recipeSession[id] = recipe, true
    FP.ownedProfessions[professionID].canOpen = true
    if recipe.loading or recipe.pendingItemData then return false, "loading" end
    return true
end

function FP.HasPendingRecipeData(itemID)
    if not itemID and next(FP.newRecipeIDs or {}) then return true end
    for _, recipe in pairs(FP.db.recipes) do
        if (not itemID or recipe.outputID == itemID) and FP.ownedProfessions[recipe.professionID] and
            (recipe.loading or recipe.pendingItemData) then return true end
    end
    return false
end

-- Item-data notifications often arrive for hundreds of unrelated items. Check
-- the recipe book once per event batch, including intermediate ingredients.
function FP.RecipeDataImpact(changed)
    local relevant, pending = false, false
    for _, collection in ipairs({FP.db.recipes, FP.db.catalog}) do
        for _, recipe in pairs(collection) do
            if FP.ownedProfessions[recipe.professionID] then
                local touched = changed[recipe.outputID]
                for _, reagent in ipairs(recipe.reagents or {}) do
                    if changed[reagent.itemID] then touched = true end
                end
                if touched then
                    relevant = true
                    if collection == FP.db.recipes and (recipe.loading or recipe.pendingItemData) then pending = true end
                end
            end
        end
    end
    return relevant, pending
end

function FP.ScanRecipes()
    if FP.FullScanActive() then FP.recipeRefreshDeferred = true; return end
    FP.visibleRecipeBookReady = nil
    local api = C_TradeSkillUI
    if not api or not api.GetRecipeSchematic or not api.GetRecipeInfo then
        FP.scanMessage = "This client did not expose the expected profession API."; return
    end
    if not FP.RefreshProfessions() then return end
    if FP.ProfessionDataChanging() then FP.scanMessage = "Profession data is loading."; return end
    if FP.ForeignProfessionOpen() then
        FP.scanMessage = "Another character's profession is open. Only your own learned recipes are recorded."; return
    end
    local profession = FP.Call(api.GetBaseProfessionInfo)
    local rootID = profession and (FP.Positive(profession.parentProfessionID) and profession.parentProfessionID or profession.professionID)
    if not rootID or not FP.ownedProfessions[rootID] then
        FP.ScheduleDiscovery()
        FP.scanMessage = "Refreshing your known recipes. Use Professions to open any missing crafting data."; return
    end
    local owned = FP.ownedProfessions[rootID]
    owned.canOpen = true
    local ids = FP.Call(api.GetAllRecipeIDs)
    local filtered = type(ids) ~= "table" or #ids == 0
    if filtered then ids = FP.Call(api.GetFilteredRecipeIDs) end
    if type(ids) ~= "table" then
        FP.ScheduleDiscovery(); FP.scanMessage = "Recipe list is loading. Automatic discovery will retry."; return
    end
    local entries = {}
    for _, id in ipairs(ids) do entries[#entries + 1] = {id = id} end
    FP.visibleRecipeScan = {entries = FP.SortRecipeEntries(entries, true), index = 1, count = 0,
        rootID = rootID, filtered = filtered, started = GetTime()}
    FP.VisibleRecipeScanTick()
    if FP.visibleRecipeScan then FP.Refresh() end
end

function FP.VisibleRecipeScanTick()
    local job = FP.visibleRecipeScan
    if not job then return end
    if FP.FullScanActive() then job.pausedAt = job.pausedAt or GetTime(); return end
    if job.pausedAt then job.started, job.pausedAt = job.started + GetTime() - job.pausedAt, nil end
    local profession = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo)
    local rootID = profession and (FP.Positive(profession.parentProfessionID) and profession.parentProfessionID or profession.professionID)
    if FP.ForeignProfessionOpen() or rootID ~= job.rootID or GetTime() - job.started > 20 or not FP.ownedProfessions[job.rootID] then
        FP.visibleRecipeScan = nil; FP.ScheduleDiscovery(); return
    end
    if FP.ProfessionDataChanging() then return end
    local stop = math.min(job.index + 19, #job.entries)
    for index = job.index, stop do
        if FP.ReadRecipe(job.entries[index].id, rootID, FP.professionOpen) then job.count = job.count + 1 end
    end
    job.index = stop + 1
    local owned = FP.ownedProfessions[rootID]
    if job.index <= #job.entries then
        FP.scanMessage = owned.name .. ": reading recipes " .. stop .. " / " .. #job.entries .. "..."
        return
    end
    FP.visibleRecipeScan = nil
    FP.visibleRecipeBookReady = #job.entries > 0
    -- Neither a filtered view nor a temporarily empty list can erase unseen recipes.
    owned.lastRead, owned.filtered = time(), job.filtered
    owned.discoverySource = job.filtered and "visible recipe list" or "all recipe IDs"
    FP.scanMessage = string.format("%s: %d learned recipes read%s.", owned.name, job.count,
        job.filtered and " from the visible list; background discovery also checks known spells" or "")
    FP.ScheduleDiscovery()
    FP.RefreshRecipeItemData()
    FP.QueueRecipeScan()
    FP.Refresh()
end
