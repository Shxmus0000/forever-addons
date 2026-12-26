local _, FP = ...

-- The guide follows the shared market plan. Only confirmed final crafts create
-- outputs; opening a buy/craft/sell screen never advances these quantities.
function FP.WorkflowDB()
    local planning = FP.AccountPlanning()
    planning.workflow = planning.workflow or {outputs = {}, startedAt = time()}
    return planning.workflow
end

local function rawPlans()
    FP.PlanTable()
    local count, unavailable = 0, 0
    for owner, plan in pairs(FP.AccountPlanning().plans) do
        if owner == FP.CharacterKey() or FP.db.settings.useAltCrafting ~= false then
            local character = FP.AccountPlanning().characters[owner]
            local recipes = owner == FP.CharacterKey() and FP.db.recipes or (character and character.recipes or {})
            for id, quantity in pairs(plan) do
                if FP.Positive(quantity) then
                    count = count + quantity
                    if not FP.CanShopFor(recipes[id], owner) then unavailable = unavailable + quantity end
                end
            end
        end
    end
    return count, unavailable
end

function FP.WorkflowOutputs()
    local rows, totals = {}, {pending = 0, made = 0, listed = 0, vendor = 0, kept = 0}
    for _, row in pairs(FP.WorkflowDB().outputs) do
        for name in pairs(totals) do totals[name] = totals[name] + (row[name] or 0) end
        if row.pending > 0 then rows[#rows + 1] = row end
    end
    table.sort(rows, function(a, b)
        if (a.owner == FP.CharacterKey()) ~= (b.owner == FP.CharacterKey()) then return a.owner == FP.CharacterKey() end
        if a.owner ~= b.owner then return a.owner < b.owner end
        return a.recipeID < b.recipeID
    end)
    return rows, totals
end

function FP.WorkflowPlanAdded()
    local _, totals = FP.WorkflowOutputs()
    if rawPlans() == 0 and totals.pending == 0 then
        FP.AccountPlanning().workflow = {outputs = {}, startedAt = time()}
    end
end

function FP.WorkflowCraftConfirmed(recipe, crafts, quantity, prerequisite)
    if prerequisite or not FP.Positive(quantity) then return end
    local planned = FP.PlanTable()[recipe.id] or 0
    local credited = math.min(planned, crafts)
    if credited <= 0 then return end
    local owner, db = FP.CharacterKey(), FP.WorkflowDB()
    local id = owner .. ":" .. recipe.id
    local row = db.outputs[id]
    if not row then
        row = {id = id, owner = owner, recipeID = recipe.id, itemID = recipe.outputID,
            link = recipe.outputLink, name = recipe.name, cannotAuction = recipe.cannotAuction,
            identity = FP.KeyString(FP.ItemKey(recipe.outputID, recipe.outputLink)),
            pending = 0, made = 0, listed = 0, vendor = 0, kept = 0}
        db.outputs[id] = row
    end
    local amount = math.min(quantity, credited * recipe.outputCount)
    row.pending, row.made, row.at = row.pending + amount, row.made + amount, time()
end

function FP.WorkflowOutputConfirmed(itemID, quantity, route, itemKey)
    if not FP.Positive(quantity) or (route ~= "listed" and route ~= "vendor") then return end
    local identity = itemKey and FP.KeyString(itemKey)
    for _, row in ipairs(FP.WorkflowOutputs()) do
        if row.owner == FP.CharacterKey() and row.itemID == itemID and
            (not identity or not row.identity or row.identity == identity) then
            local amount = math.min(row.pending, quantity)
            row.pending, row[route], quantity = row.pending - amount, row[route] + amount, quantity - amount
            if quantity == 0 then break end
        end
    end
end

function FP.WorkflowTargets(list, outputs)
    local targets, seen = {}, {}
    local function add(id, link, purpose)
        if not FP.Positive(id) then return end
        local key = FP.ItemKey(id, link)
        local identity = FP.KeyString(key) or tostring(id)
        if seen[identity] then return end
        seen[identity] = true
        local price = FP.GetPrice(id, link, purpose)
        -- Respect explicit prices and fresh vendor ingredient prices. A completed
        -- empty AH search also counts as checked, so no-buyout items cannot loop.
        if price and not price.stale and (price.source == "Manual" or price.source == "Vendor") then return end
        local target = {itemID = id, key = key, link = link, identity = identity}
        local status = FP.ScanTargetState(target)
        if status == "missing" or status == "loading" then targets[#targets + 1] = target end
    end
    for _, request in ipairs(list.recipes) do
        local r, facts = request.recipe, FP.ItemFacts(request.recipe.outputLink or request.recipe.outputID)
        if not r.cannotAuction and facts.bindType ~= 1 and facts.bindType ~= 4 then add(r.outputID, r.outputLink, "output") end
        for _, reagent in ipairs(r.reagents or {}) do add(reagent.itemID, reagent.link, "reagent") end
    end
    for _, row in ipairs(list.rows) do
        if (row.browserMissing or 0) > 0 then add(row.itemID, nil, "reagent") end
        if row.missing > 0 and not (row.conversion and row.conversion.stockOnly) and
            not (row.price and (row.price.source == "Manual" or row.price.source == "Vendor")) then
            add(FP.EssenceCounterpart(row.itemID), nil, "reagent")
        end
    end
    if FP.db.settings.buyOrCraft ~= false then
        for id in pairs(FP.SourceScanIDs()) do add(id, nil, "reagent") end
    end
    for _, row in ipairs(outputs or {}) do
        local facts = FP.ItemFacts(row.link or row.itemID)
        if not row.cannotAuction and facts.bindType ~= 1 and facts.bindType ~= 4 then add(row.itemID, row.link, "output") end
    end
    table.sort(targets, function(a, b) return a.identity < b.identity end)
    return targets
end

local function setStep(state, stage, title, message, action, label, enabled)
    state.stage, state.title, state.message = stage, title, message
    state.action, state.label, state.enabled = action, label, enabled ~= false
    return state
end

local function sellingStep(state, row)
    state.output, state.itemID, state.owner, state.quantity = row, row.itemID, row.owner, row.pending
    local name = FP.ItemName(row.itemID)
    if row.owner ~= FP.CharacterKey() then
        return setStep(state, "Sell", "Sell on " .. FP.CrafterName(row.owner),
            row.pending .. "x " .. name .. " awaits sale on that character. Log in there to continue.", "queue", "View craft queue")
    end
    state.canKeep = true
    if FP.BagCount(row.itemID) < row.pending then
        return setStep(state, "Sell", "Locate your crafted outputs", row.pending .. "x " .. name ..
            " still awaits sale. " .. FP.BagCount(row.itemID) .. " in bags. Collect stored items, or keep the remainder if you used it.", "stock", "View stored items")
    end
    local facts = FP.ItemFacts(row.link or row.itemID)
    if row.cannotAuction or facts.bindType == 1 or facts.bindType == 4 then
        if facts.sellPrice == 0 then
            return setStep(state, "Sell", "Keep or use this output", row.pending .. "x " .. name ..
                " cannot be auctioned and has no vendor value. Keep it to finish this part of the plan.", "stock", "Review item stock")
        end
        return setStep(state, "Sell", "Sell to a vendor", row.pending .. "x " .. name .. ": " ..
            FP.MoneyText(facts.sellPrice and facts.sellPrice * row.pending) .. " vendor proceeds. Visit a merchant and sell using the bag controls.",
            "vendor", FP.merchantSession and "Sell using your bags" or "Visit a merchant", false)
    end
    if not FP.ahOpen then
        return setStep(state, "Sell", "Compare the selling routes", row.pending .. "x " .. name ..
            " is ready. Visit the auction house for current selling advice, including its deposit quote.", "selling", "Visit the auction house", false)
    end
    for _, item in ipairs(FP.SellingInventory()) do
        if item.itemID == row.itemID and (not row.identity or item.identity == row.identity) then
            state.identity, state.sale = item.identity, item
            if item.advice == "Vendor" then
                return setStep(state, "Sell", "Sell to a vendor", row.pending .. "x " .. name .. ": vendor proceeds " ..
                    FP.MoneyText(item.vendor and item.vendor * row.pending) .. ". " .. item.reason,
                    "selling", "Review selling comparison")
            end
            if item.advice == "Auction" then
                return setStep(state, "Sell", "List your crafted items", row.pending .. "x " .. name .. " / suggested " ..
                    FP.MoneyText(item.price) .. " each. Review quantity and price in Sell, then confirm the listing.", "prepare", "Prepare AH listing")
            end
            return setStep(state, "Sell", item.advice .. ": review the selling route",
                row.pending .. "x " .. name .. ". " .. item.reason, "selling", "Review selling comparison")
        end
    end
    return setStep(state, "Sell", "Review this output", row.pending .. "x " .. name ..
        " is not currently available to post. Check its binding and bag state, or keep it instead.", "stock", "View item stock")
end

function FP.WorkflowState()
    local checkout = FP.PlanCheckoutStep()
    if checkout then return checkout end
    local list, outputs, totals = FP.BuildShoppingList(), FP.WorkflowOutputs()
    FP.CleanupVendorWaypoint(list)
    local planned, unavailable = rawPlans()
    local state = {list = list, totals = totals, planned = planned,
        progress = planned .. " crafts remaining / " .. totals.pending .. " outputs to sell"}
    if FP.queueCraftRun then
        return setStep(state, "Craft", "Crafting in progress", "The guide will update after the client confirms the batch. Unfinished crafts stay in the plan.", "queue", "View craft queue")
    end
    for _, pending in ipairs(FP.pendingCrafts or {}) do
        if not pending.recorded then
            return setStep(state, "Craft", "Confirming your last craft", "Waiting for the client's craft result before choosing the next step.", "queue", "View craft queue")
        end
    end
    if unavailable > 0 then
        return setStep(state, "Craft", "Verify planned recipes", unavailable ..
            " planned crafts need profession data. Open the relevant profession to refresh learned recipes, or remove unavailable recipes from the plan.",
            "professions", "Open professions")
    end
    if planned == 0 and #outputs == 0 and not list.hasBrowserMaterials then
        if totals.made > 0 then
            state.progress = "AH earnings are recorded when sale mail arrives."
            return setStep(state, "Done", "Plan finished", totals.listed .. " listed at the AH / " .. totals.vendor ..
                " sold to vendors / " .. totals.kept .. " kept. Review completed sales and costs in Profit history.", "history", "View actual profit history")
        end
        return setStep(state, "Plan", "Choose something to craft", "Add recipes to your shopping list. This guide follows the plan through prices, purchases, collection, crafting and selling.", "recipes", "Choose recipes")
    end
    state.targets = FP.WorkflowTargets(list, outputs)
    if #state.targets > 0 then
        if planned == 0 and outputs[1] and outputs[1].owner == FP.CharacterKey() then
            local row = outputs[1]
            state.output, state.itemID, state.owner, state.quantity, state.canKeep = row, row.itemID, row.owner, row.pending, true
        end
        return setStep(state, "Scan", "Refresh prices for this plan", FP.scanner.job and FP.scanner.message or
            (#state.targets .. " ingredient or output prices need checking. " .. (FP.ahOpen and "Scan to update buying and selling comparisons." or "Visit an auctioneer to scan.")),
            "scan", FP.scanner.job and "Scan in progress..." or "Scan plan prices", FP.ahOpen and not FP.scanner.job)
    end
    -- Finish the AH visit before directing the player to a supplies merchant.
    local row, conversion = FP.NextShoppingRow(list.rows)
    if conversion then
        state.itemID = conversion.itemID
        return setStep(state, "Collect", "Convert essences in your bags", FP.EssenceShoppingText(conversion),
            "shopping", "View shopping list")
    end
    if row then
        state.itemID, state.quantity = row.itemID, row.missing
        if row.conversion then
            return setStep(state, "Buy", "Compare essence costs", FP.EssenceShoppingText(row),
                "find", "Compare essences", FP.ahOpen)
        end
        local vendor = row.price and row.price.source == "Vendor" and not row.price.stale
        if vendor then
            state.vendor = FP.FindMaterialVendor(list.rows)
            if state.vendor then
                local supply = state.vendor.items[1]
                state.itemID, state.quantity = supply.itemID, supply.quantity
                return setStep(state, "Buy", state.vendor.distance and "Visit nearest known vendor" or "Visit a known supplier",
                    "AH shopping is covered.\n" .. FP.VendorDirections(state.vendor), "vendorMap", "Show vendor on map", FP.CanShowVendorMap(state.vendor))
            end
            if row.price.seller then
                return setStep(state, "Buy", "Buy a vendor pattern", FP.ItemName(row.itemID) .. "\n" .. row.price.seller,
                    "vendor", "Visit the merchant", false)
            end
            return setStep(state, "Buy", "Buy vendor materials", row.missing .. "x " .. FP.ItemName(row.itemID) ..
                ". AH shopping is covered. No available seller with a known location was found. Open a supplies merchant to record its stock and location.",
                "vendor", "Vendor location unknown", false)
        end
        return setStep(state, "Buy", "Buy remaining materials", row.missing .. "x " .. FP.ItemName(row.itemID) ..
            ". Find opens the buy screen with the missing quantity. Confirm the purchase there.",
            "find", "Find " .. row.missing .. " on AH", FP.ahOpen)
    end
    local step = list.steps[1]
    if step then
        state.owner, state.recipeID, state.quantity = step.owner, step.recipe.id, step.crafts
        if step.owner ~= FP.CharacterKey() then
            for _, transfer in ipairs(list.transfers) do
                if transfer.to == step.owner and not transfer.generated then
                    return setStep(state, "Collect", "Prepare materials for " .. FP.CrafterName(step.owner),
                        transfer.quantity .. "x " .. FP.ItemName(transfer.itemID) .. " from " .. FP.CrafterName(transfer.from) ..
                        " / " .. transfer.location .. ". Review transfers and cached timestamps in the queue.", "queue", "View required transfers")
                end
            end
            return setStep(state, "Craft", "Continue on " .. FP.CrafterName(step.owner),
                step.crafts .. "x " .. step.recipe.name .. ". Log in on this crafter; the shared plan will resume there.", "queue", "View assigned crafts")
        end
        for _, reagent in ipairs(step.recipe.reagents) do
            local missing = reagent.quantity * step.crafts - FP.BagCount(reagent.itemID)
            if missing > 0 then
                local stock = FP.InventoryAvailability(reagent.itemID)
                state.itemID = reagent.itemID
                return setStep(state, "Collect", "Collect materials into your bags", missing .. "x " .. FP.ItemName(reagent.itemID) ..
                    " needed for " .. step.recipe.name .. ". " .. ((stock.incoming or 0) > 0 and
                    "An AH purchase is recorded. Visit your mailbox; old reminders are checked automatically after it refreshes." or
                    "Check bank, mailbox and alt transfers; cached stock can be out of date."), "stock", "Show material locations")
            end
        end
        if not FP.IsRecipeAvailable(step.recipe) then
            return setStep(state, "Craft", "Verify the next recipe",
                "Open " .. (step.recipe.professionName or "your profession") .. " to confirm " .. step.recipe.name .. " before crafting.",
                "professions", "Open professions")
        end
        state.craft = FP.ShoppingCraftState(list)
        return setStep(state, "Craft", step.prerequisite and "Craft the next ingredient" or "Craft the planned item", state.craft.message,
            state.craft.enabled and "craft" or "queue", state.craft.enabled and state.craft.label or "Review craft requirements")
    end
    if #outputs > 0 then return sellingStep(state, outputs[1]) end
    if list.hasBrowserMaterials then
        return setStep(state, "Done", "Requested materials covered", "Your shopping list shows where each ingredient is held.",
            "shopping", "View shopping list")
    end
    return setStep(state, "Craft", "Review the remaining plan", "Some planned crafts could not be queued. Review recipe availability and remove any recipes you no longer want.", "queue", "View craft queue")
end

local function signature(state)
    local parts = {state.stage, state.action, state.itemID or "", state.owner or "", state.recipeID or "", state.quantity or "",
        state.identity or "", state.output and state.output.id or "", state.vendor and state.vendor.key or "",
        state.cost or "", state.auctionID or ""}
    for _, target in ipairs(state.targets or {}) do parts[#parts + 1] = target.identity end
    return table.concat(parts, ":")
end

function FP.WorkflowAction(expected, keep, checkoutControl)
    local state = FP.WorkflowState()
    if not expected or state.checkout ~= expected.checkout or state.checkoutJob ~= expected.checkoutJob or
        signature(state) ~= signature(expected) then
        FP.workflowNotice = "The next step changed. Review it and click again."
        FP.RefreshWorkflowUI(); return false
    end
    if FP.Call(InCombatLockdown) then FP.workflowNotice = "Continue after combat."; FP.RefreshWorkflowUI(); return false end
    FP.workflowNotice = nil
    if state.checkout and checkoutControl then return FP.PlanCheckoutAction(state, checkoutControl) end
    if keep and state.canKeep then
        local row = state.output
        row.kept, row.pending = row.kept + row.pending, 0
        FP.Refresh(); return true
    end
    if not state.enabled then return false end
    if state.checkout then return FP.PlanCheckoutAction(state) end
    if state.action == "scan" then
        FP.ShowWindow("shopping")
        return FP.StartTargetScan("workflow", nil, {targets = state.targets, purpose = "workflow"})
    elseif state.action == "find" then
        local ok = FP.FindShoppingItem(state.itemID)
        if not ok then FP.workflowNotice = FP.scanner.message; FP.RefreshWorkflowUI() end
        return ok
    elseif state.action == "vendorMap" then
        local ok, message = FP.ShowVendorOnMap(state.vendor)
        FP.workflowNotice = message; FP.RefreshWorkflowUI()
        return ok
    elseif state.action == "craft" then
        FP.queueCraftOpen = {recipeID = state.recipeID, untilTime = GetTime() + 5}
        local ok = FP.CraftShoppingNext(state.craft)
        if not ok then FP.workflowNotice = FP.shoppingMessage; FP.RefreshWorkflowUI() end
        return ok
    elseif state.action == "prepare" then
        local ok = FP.OpenSaleItem(state.identity)
        if not ok then FP.workflowNotice = FP.scanner.message; FP.RefreshWorkflowUI() end
        return ok
    elseif state.action == "selling" then
        if FP.ShowSellingTools("inventory") and state.identity then
            AuctionHouseFrame.ForeverProfitSelling.selected = state.identity; FP.Refresh()
        end
    elseif state.action == "stock" then
        FP.ShowTools("stock")
        if state.itemID then
            FP.toolsFrame.search:SetText(FP.ItemName(state.itemID))
            FP.toolsFrame.selected, FP.toolsFrame.page = 1, 1; FP.RefreshToolsUI()
        end
    elseif state.action == "queue" then FP.ShowTools("queue")
    elseif state.action == "shopping" then FP.ShowWindow("shopping")
    elseif state.action == "history" then FP.ShowTools("profit")
    elseif state.action == "professions" then FP.ShowProfessions()
    elseif state.action == "recipes" then FP.ShowWindow("recipes") end
    return true
end
