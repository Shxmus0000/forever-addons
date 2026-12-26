local _, FP = ...

function FP.ShoppingRowStatus(row)
    if row.conversion and row.conversion.stockOnly then return "Convert before crafting", false end
    if row.missing > 0 then
        return "Buy " .. row.missing .. ((row.incoming or 0) > 0 and (" / " .. row.incoming .. " bought, in mail") or ""), false
    end
    if row.make > 0 then return "Craft " .. row.make .. " / prerequisite in queue", false end
    if (row.incoming or 0) > 0 then return "Bought / collect from mail", true end
    if row.assignedStock then return "Covered on assigned crafter / transfer if needed", true end
    if row.bags >= row.needed then return "Ready in bags", true end
    return "Covered / collect stored materials", true
end

function FP.ShoppingComplete(list, craftsOnly)
    if #list.recipes == 0 and (craftsOnly or not list.hasBrowserMaterials) then return false end
    for _, row in ipairs(list.rows) do
        if row.missing > (craftsOnly and row.browserMissing or 0) then return false end
    end
    return true
end

local function sameProfession(recipe)
    local info = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo)
    local root = info and (FP.Positive(info.parentProfessionID) and info.parentProfessionID or info.professionID)
    return FP.professionOpen and root == recipe.professionID and not FP.ForeignProfessionOpen() and not FP.ProfessionDataChanging()
end

local function showShoppingProfession()
    local request = FP.queueCraftOpen
    if not request then return end
    if GetTime() > request.untilTime then FP.queueCraftOpen = nil; return end
    local recipe = FP.db.recipes[request.recipeID]
    if not recipe or not sameProfession(recipe) then return end
    FP.AttachProfessionUI()
    local page = FP.nativeProfessionPage
    if page and page.ForeverProfitDetails then
        page.ForeverProfitDetails.mode = "shopping"
        local info = FP.Call(C_TradeSkillUI.GetRecipeInfo, recipe.id)
        if info and info.learned and page.SelectRecipe then page:SelectRecipe(info) end
        FP.queueCraftOpen = nil; FP.RefreshProfessionPrices()
    end
end

function FP.ShoppingCraftState(list)
    list = list or FP.BuildShoppingList()
    local step = list.steps[1]
    local state = {step = step, enabled = false, label = "Craft next", complete = FP.ShoppingComplete(list)}
    local _, conversion = FP.NextShoppingRow(list.rows)
    if not step then
        state.message = conversion and "Convert the essences in your bags to finish shopping." or
            list.hasBrowserMaterials and (state.complete and "Requested materials are covered."
            or "Buy the missing shopping list materials.") or "Add a recipe to the shopping list."
        return state
    end
    local recipe = step.recipe
    state.recipeID, state.crafts, state.owner = recipe.id, step.crafts, step.owner
    state.label = "Craft " .. step.crafts .. (step.prerequisite and " (ingredient)" or "")
    if FP.queueCraftRun then state.label, state.message = "Crafting...", "Wait for the current batch to finish."; return state end
    for _, pending in ipairs(FP.pendingCrafts or {}) do
        if not pending.recorded then state.message = "Updating the craft that just finished. Please wait."; return state end
    end
    if FP.Call(UnitCastingInfo, "player") or FP.Call(UnitChannelInfo, "player") then state.message = "Finish the current cast first."; return state end
    if FP.Call(InCombatLockdown) then state.message = "Craft after combat."; return state end
    if not FP.ShoppingComplete(list, true) then
        state.message = conversion and "Convert the essences in your bags before crafting." or "Buy the remaining materials for the planned crafts."
        return state
    end
    if step.owner ~= FP.CharacterKey() then state.message = "Next craft: log in on " .. FP.CrafterName(step.owner) .. "."; return state end
    if not FP.CanPlan(recipe) or recipe.costUnsupported or (recipe.unsupported and not recipe.vendorEligible) or not recipe.outputID then
        state.message = "Open this recipe in your profession to craft it manually."; return state
    end
    for _, reagent in ipairs(recipe.reagents) do
        if FP.BagCount(reagent.itemID) < reagent.quantity * step.crafts then
            state.message = "Shopping complete. Collect mail, bank items or transfers into your bags first."; return state
        end
    end
    if not sameProfession(recipe) then
        state.enabled, state.open = true, true
        state.message = "Ready: " .. recipe.name .. ". Click Craft to open its profession."
        return state
    end
    local api = C_TradeSkillUI or {}
    if FP.Call(api.IsDataSourceChanging) then state.message = "Profession data is loading."; return state end
    local info = FP.Call(api.GetRecipeInfo, recipe.id)
    if not info or info.learned ~= true then state.message = "Refresh this character's learned recipes first."; return state end
    if info.disabled or info.craftable ~= true then
        state.message = info.disabledReason or "Check the recipe's skill, tools and crafting location."; return state
    end
    local cooldown, _, charges = FP.Call(api.GetRecipeCooldown, recipe.id)
    if FP.Positive(cooldown) and not FP.Positive(charges) then state.message = "This recipe is on cooldown."; return state end
    local requirements = FP.Call(api.GetRecipeRequirements, recipe.id)
    if type(requirements) ~= "table" then state.message = "Recipe requirements are loading. Open the native recipe."; return state end
    for _, requirement in ipairs(requirements) do
        if not requirement.met then state.message = "A recipe requirement is missing. Check the native recipe."; return state end
    end
    if type(api.CraftRecipe) ~= "function" then state.message = "Use the native profession's Create button on this client."; return state end
    state.enabled, state.message = true, "Ready: " .. recipe.name .. " / " .. step.crafts .. " crafts."
    return state
end

function FP.CraftShoppingNext(expected)
    local state = FP.ShoppingCraftState()
    if expected and (state.recipeID ~= expected.recipeID or state.crafts ~= expected.crafts or state.owner ~= expected.owner) then
        FP.shoppingMessage = "The queue changed. Review the next craft and click again."; FP.Refresh(); return false
    end
    if not state.enabled then FP.shoppingMessage = state.message; FP.Refresh(); return false end
    local recipe = state.step.recipe
    if state.open then
        FP.queueCraftOpen = {recipeID = recipe.id, untilTime = GetTime() + 5}
        if not FP.OpenProfession(recipe.professionID) then FP.queueCraftOpen = nil; return false end
        FP.Call(C_TradeSkillUI.OpenRecipe, recipe.id)
        showShoppingProfession()
        state = FP.ShoppingCraftState()
        if state.open or not state.enabled then
            FP.shoppingMessage = "Profession opened. Use Craft again when its recipe data is ready."
            FP.Refresh(); return false
        end
    end
    -- Re-read the schematic on the hardware click, then recheck quantities and the chosen step.
    if not FP.ReadRecipe(recipe.id, recipe.professionID) then
        FP.shoppingMessage = "Could not verify the current recipe. Open its profession and try again."
        FP.Refresh(); return false
    end
    local checked = FP.ShoppingCraftState()
    if not checked.enabled or checked.open or checked.recipeID ~= state.recipeID or checked.crafts ~= state.crafts then
        FP.shoppingMessage = checked.message; FP.Refresh(); return false
    end
    local run = {recipeID = checked.recipeID, remaining = checked.crafts, prerequisite = checked.step.prerequisite,
        at = GetTime(), started = false}
    FP.queueCraftRun = run
    -- Exactly one client batch, issued only by this button. Event/timer handlers never craft.
    local ok, err = pcall(C_TradeSkillUI.CraftRecipe, checked.recipeID, checked.crafts)
    if not ok then FP.queueCraftRun = nil; FP.lastError = tostring(err); FP.shoppingMessage = "Craft did not start. Check the native recipe."
    else FP.shoppingMessage = "Crafting " .. checked.crafts .. "x " .. checked.step.recipe.name .. "." end
    FP.Refresh(); return ok
end

function FP.QueueCraftConfirmed(recipeID, crafts)
    local run = FP.queueCraftRun
    if run and run.recipeID == recipeID then
        run.remaining, run.at, run.started = math.max(0, run.remaining - crafts), GetTime(), true
        if run.remaining == 0 then run.finishedAt = GetTime() + 1 end
    end
end

function FP.CraftQueueEvent(event, unit, guid, spellID)
    local run = FP.queueCraftRun
    if not run then return end
    if event == "UNIT_SPELLCAST_START" and unit == "player" and spellID == run.recipeID then
        run.started, run.at = true, GetTime()
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and unit == "player" and spellID == run.recipeID then
        FP.queueCraftRun = nil; FP.shoppingMessage = "Crafting stopped. Unfinished crafts remain in your queue."; FP.Refresh()
    end
end

function FP.CraftQueueTick()
    showShoppingProfession()
    local run = FP.queueCraftRun
    if not run then return end
    if run.finishedAt and GetTime() >= run.finishedAt then
        FP.queueCraftRun = nil; FP.shoppingMessage = "Batch complete. Shopping list updated."; FP.Refresh()
    elseif GetTime() - run.at > (run.started and 120 or 8) then
        FP.queueCraftRun = nil; FP.shoppingMessage = "No further craft confirmation. Unfinished crafts remain queued."; FP.Refresh()
    end
end
