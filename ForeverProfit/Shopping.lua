local _, FP = ...

function FP.AddToPlan(recipeID, crafts)
    local recipe = FP.db.recipes[recipeID]
    if not FP.CanPlan(recipe) or not FP.Positive(crafts) then return false end
    FP.WorkflowPlanAdded()
    FP.db.plan[recipeID] = math.min(1000, (FP.db.plan[recipeID] or 0) + math.floor(crafts))
    FP.Refresh()
    return true
end

function FP.ChangePlan(recipeID, delta)
    if delta > 0 then FP.WorkflowPlanAdded() end
    local value = math.max(0, math.min(1000, (FP.db.plan[recipeID] or 0) + delta))
    FP.db.plan[recipeID] = value > 0 and value or nil
    FP.Refresh()
end

function FP.FindShoppingItem(itemID)
    -- Re-read the plan and bags at click time; the displayed row may be out of date.
    for _, row in ipairs(FP.BuildShoppingList().rows) do
        if row.itemID == itemID and row.missing > 0 then
            return FP.FindOnAH(itemID, row.missing)
        end
    end
    FP.scanner.message = "This ingredient is no longer missing from your shopping list."
    FP.Refresh()
    return false
end

function FP.BuildShoppingList()
    return FP.PlanSources(FP.RequestedCrafts(), true)
end

function FP.ShoppingVendorPurchase(row)
    return row.price and row.price.source == "Vendor" and not row.price.stale
end

function FP.ShoppingGroups(list)
    local groups = {
        {key = "recipes", title = "Recipes", rows = list.recipes},
        {key = "intermediate", title = "Intermediate products", rows = {}},
        {key = "needed", title = "Needed", rows = {}},
        {key = "covered", title = "Ready / collect", rows = {}},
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
    local row = FP.ShoppingGroups(list)[3].rows[1]
    if not row then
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
            FP.shoppingMessage = "AH shopping is covered. Visit a supplies merchant for the remaining vendor materials; no known location is available."
        end
        FP.Refresh(); return marked == true
    end
    return FP.FindOnAH(row.itemID, row.missing)
end
