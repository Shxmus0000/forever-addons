local _, FP = ...

function FP.AddToPlan(recipeID, crafts)
    local recipe = FP.db.recipes[recipeID]
    if not FP.CanShop(recipe) or not FP.Positive(crafts) then return false end
    FP.ChangeAssignedPlan(nil, recipeID, math.floor(crafts))
    return true
end

function FP.ChangePlan(recipeID, delta)
    FP.ChangeAssignedPlan(nil, recipeID, delta)
end

local function findMaterial(row)
    if row.conversion then return FP.ShowEssenceChoice(row) end
    return FP.FindOnAH(row.itemID, row.missing)
end

function FP.FindShoppingItem(itemID)
    -- Re-read the plan and bags at click time; the displayed row may be out of date.
    for _, row in ipairs(FP.BuildShoppingList().rows) do
        if row.itemID == itemID and row.missing > 0 then
            return findMaterial(row)
        end
    end
    FP.scanner.message = "This ingredient is no longer missing from your shopping list."
    FP.Refresh()
    return false
end

-- A missing delta removes the whole row. Browser requests can share a recipe
-- ID with a learned craft, but only the latter belongs to a crafter's plan.
function FP.ChangeShoppingRecipe(plan, delta)
    if not plan.browserKey then
        FP.ChangeAssignedPlan(plan.owner, plan.recipe.id, delta or -plan.crafts)
        return
    end
    local route = FP.db.skillPlans[plan.profession]
    local plans = route and route.recipes or FP.db.browserRecipes
    if plans[plan.browserKey] ~= plan then return end
    local crafts = delta and math.min(1000, plan.crafts + delta) or 0
    if crafts <= 0 then
        plans[plan.browserKey] = nil
        if route and not next(plans) then FP.db.skillPlans[plan.profession] = nil end
    else
        if crafts > plan.crafts then FP.QueueShoppingScan() end
        plan.crafts = crafts
    end
    FP.Refresh()
end

function FP.ShoppingRecipeSource(plan)
    return plan.profession and ("Profession Plans · " .. plan.profession) or "Recipe Browser · Materials only"
end

-- Spend only components made earlier in this route. Allocate shared bags,
-- incoming purchases and other stock later, once, in PlanSources.
local function addRoute(route, needs, rows)
    local remaining, produced, books = {}, {}, {}
    for id, count in pairs(route.supplies) do needs[id] = (needs[id] or 0) + count end
    for index, batch in ipairs(route.batches) do
        local plan = route.recipes[batch.key]
        if plan then
            local key, recipe = batch.key, plan.recipe
            if not remaining[key] then
                rows[#rows + 1] = plan
                remaining[key] = plan.crafts
                if plan.book and not books[plan.book] then
                    needs[plan.book] = (needs[plan.book] or 0) + 1
                    books[plan.book] = true
                end
            end
            local count = index == plan.lastBatch and remaining[key] or math.min(batch.crafts, remaining[key])
            remaining[key] = remaining[key] - count
            for _, reagent in ipairs(recipe.reagents) do
                local id, total = reagent.itemID, reagent.quantity * count
                local used = math.min(total, produced[id] or 0)
                produced[id] = (produced[id] or 0) - used
                if total > used then needs[id] = (needs[id] or 0) + total - used end
            end
            if recipe.outputID then
                produced[recipe.outputID] = (produced[recipe.outputID] or 0) + count * recipe.outputCount
            end
        end
    end
end

function FP.BuildShoppingList()
    -- Recompute demand from the remaining rows so shared stock and price tiers
    -- are allocated once. Browser purchases never create craft or sale steps.
    local needs = FP.Copy(FP.db.browserMaterials)
    local browser = {}
    for _, plan in pairs(FP.db.browserRecipes) do
        browser[#browser + 1] = plan
        for _, reagent in ipairs(plan.recipe.reagents) do
            local id = reagent.itemID
            needs[id] = (needs[id] or 0) + reagent.quantity * plan.crafts
        end
    end
    table.sort(browser, function(a, b)
        if a.recipe.name ~= b.recipe.name then return a.recipe.name < b.recipe.name end
        return a.browserKey < b.browserKey
    end)
    local professions = {}
    for name in pairs(FP.db.skillPlans) do professions[#professions + 1] = name end
    table.sort(professions)
    for _, name in ipairs(professions) do addRoute(FP.db.skillPlans[name], needs, browser) end
    local list = FP.PlanSources(FP.RequestedCrafts(), true, needs)
    FP.CompareShoppingEssences(list)
    list.shoppingRecipes = {}
    for _, plan in ipairs(list.recipes) do table.insert(list.shoppingRecipes, plan) end
    for _, plan in ipairs(browser) do table.insert(list.shoppingRecipes, plan) end
    return list
end

-- Keep the real requirement outstanding until the player converts the item.
-- An uncollected / unsplit purchase must not cause a second AH search.
function FP.NextShoppingRow(rows)
    local vendor, conversion
    for _, row in ipairs(rows) do
        if row.missing > 0 then
            if row.conversion and row.conversion.stockOnly then conversion = conversion or row
            elseif FP.ShoppingVendorPurchase(row) then vendor = vendor or row
            else return row end
        end
    end
    if vendor then return vendor end
    return nil, conversion
end

function FP.ShoppingVendorPurchase(row)
    return row.price and row.price.source == "Vendor" and not row.price.stale
end

-- Set Builder owns saved outfits and their checkboxes. They share this shopping
-- surface without becoming crafting requirements or blocking the next recipe.
local function setPurchases()
    return ForeverSetBuilderShopping and ForeverSetBuilderShopping.Rows() or {}
end

function FP.ShoppingScanItems(add)
    local list = FP.BuildShoppingList()
    local direct = {}
    for _, plan in ipairs(list.shoppingRecipes) do
        local recipe = plan.recipe
        if not recipe.cannotAuction then add(recipe.outputID, recipe.outputLink) end
        for _, reagent in ipairs(recipe.reagents) do
            direct[reagent.itemID] = true
            add(reagent.itemID, reagent.link)
        end
    end
    -- Include owned stock and intermediate products. Keep a linked reagent's
    -- exact auction key instead of also looking up its unsuffixed base item.
    for _, row in ipairs(list.rows) do
        if not direct[row.itemID] or row.browserQuantity then add(row.itemID) end
    end
    if FP.db.settings.buyOrCraft ~= false then
        for id in pairs(FP.SourceScanIDs()) do if not direct[id] then add(id) end end
    end
    for _, row in ipairs(setPurchases()) do
        -- Set Builder knows the display suffix, not the server's auction key.
        -- One sell search returns the distinct keys for all rolls of that ID.
        add(row.id, nil, row.variant ~= nil)
    end
end

function FP.FindSetPurchase(key)
    for _,row in ipairs(setPurchases()) do
        if row.key==key and row.remaining>0 then
            if row.vendor then FP.Say(row.detail); return false end
            if row.variant then
                if not FP.ahOpen or not FP.AttachAuctionUI() or FP.DealBuyBusy() then return false end
                -- The catalogue records the display suffix. Let the player choose
                -- the matching native listing instead of opening a base-item key.
                AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
                if not AuctionHouseFrame:SetSearchText(row.title) then return false end
                if FP.frame then FP.frame:Hide() end
                AuctionHouseFrame.SearchBar:StartSearch()
                return true
            end
            return FP.FindOnAH(row.id,row.remaining)
        end
    end
    return false
end

ForeverProfitSetShopping={
    Open=function() return FP.Navigate("shopping",nil,not FP.ahOpen) end,
    Refresh=function(added)
        if not FP.db then return end
        -- Older Set Builder versions sent no change type.
        if added ~= false then FP.QueueShoppingScan() end
        FP.Refresh()
    end,
}

function FP.ShoppingGroups(list)
    local groups = {
        {key = "recipes", title = "Recipes", rows = list.shoppingRecipes},
        {key = "intermediate", title = "Intermediate products", rows = {}},
        {key = "needed", title = "Needed", rows = {}},
        {key = "covered", title = "Ready / collect", rows = {}},
        {key = "sets", title = "Saved set purchases", rows = setPurchases()},
    }
    for _, row in ipairs(list.rows) do
        if row.make > 0 then table.insert(groups[2].rows, row) end
        if row.missing > 0 then table.insert(groups[3].rows, row)
        elseif row.make == 0 then table.insert(groups[4].rows, row) end
    end
    -- Keep AH shopping together before the vendor visit, with a stable order.
    table.sort(groups[3].rows, function(a, b)
        local av, bv = not not FP.ShoppingVendorPurchase(a), not not FP.ShoppingVendorPurchase(b)
        if av ~= bv then return not av end
        return a.itemID < b.itemID
    end)
    return groups
end

function FP.SearchNextShoppingItem()
    -- Re-read stock and purchases on the click, never trust the displayed count.
    local list = FP.BuildShoppingList()
    local groups=FP.ShoppingGroups(list)
    local row = FP.NextShoppingRow(groups[3].rows)
    if not row then
        local first=groups[5].rows[1]
        if first and first.remaining>0 then return FP.FindSetPurchase(first.key) end
        FP.shoppingMessage = FP.ShoppingCraftState(list).message; FP.Refresh(); return false
    end
    if FP.ShoppingVendorPurchase(row) then
        local vendor = FP.FindMaterialVendor(list.rows)
        local marked, message
        if vendor then
            marked, message = FP.ShowVendorOnMap(vendor)
            FP.shoppingMessage = string.format("Vendor: %s / %s (%.1f, %.1f)", vendor.name, vendor.zone, vendor.x * 100, vendor.y * 100) ..
                (not marked and message and (". " .. message) or "")
        else
            FP.shoppingMessage = row.price.seller or "AH shopping is covered. Visit a supplies merchant for the remaining vendor materials; no known location is available."
        end
        FP.Refresh(); return marked == true
    end
    return findMaterial(row)
end
