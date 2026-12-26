local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted
local LIST_WIDTH, LIST_HEIGHT, POOL_SIZE = 416, 294, 16

local function busy()
    return FP.DealBuyBusy() or FP.CancelBatchBusy()
end

local function amount(id, count)
    return FP.ItemLabel(id, count .. "x " .. FP.ItemName(id))
end

local function conversionSummary(c)
    local action = c.split and "Split " or "Combine "
    local summary = action .. c.quantity .. (c.split and " Greater" or " Lesser")
    if c.savings then summary = summary .. "   " .. FP.ColorText("Save " .. FP.Money(c.savings), "positive") end
    return summary
end

function FP.EssenceShoppingText(row)
    local c = row.conversion
    local items, lines = {}, {}
    if c.buy > 0 then items[#items + 1] = amount(c.itemID, c.buy) end
    if c.remaining > 0 then items[#items + 1] = amount(row.itemID, c.remaining) end
    if #items > 0 then lines[1] = "Buy " .. table.concat(items, " + ") end
    if c.use > 0 then
        lines[#lines + 1] = "Use " .. amount(c.itemID, c.use) .. " from stock" ..
            (c.collect > 0 and (" (collect " .. c.collect .. " first)") or "")
    end
    lines[#lines + 1] = (c.split and "Split " or "Combine ") .. c.quantity .. (c.split and " Greater" or " Lesser") ..
        " into " .. c.produced .. (c.split and " Lesser" or " Greater") .. " in your bags."
    if c.surplus > 0 then lines[#lines + 1] = c.surplus .. " extra Lesser left over." end
    if c.savings then
        lines[#lines + 1] = "Estimated cost " .. FP.CostText(c.cost) .. "   " .. FP.ColorText("Save " .. FP.Money(c.savings), "positive")
    end
    return table.concat(lines, "\n")
end

function FP.ShowEssenceChoice(row)
    if not FP.ahOpen or busy() or FP.Call(InCombatLockdown) then return false end
    local f = FP.essenceChoice
    if not f then
        f = FP.Dialog("Compare essences", 464, 235)
        FP.essenceChoice = f
        f.detail = FP.Label(f, "", 18, -54, 428, "GameFontHighlight")
        f.detail:SetSpacing(4)
        local function choose(direct)
            local expected = f.row
            f:Hide()
            FP.FindEssenceOption(expected, direct)
        end
        f.suggested = FP.Button(f, "", 18, 0, 208, function() choose(false) end)
        f.direct = FP.Button(f, "", 238, 0, 208, function() choose(true) end)
        FP.Emphasize(f.suggested, "price")
        f:HookScript("OnHide", function() f.row = nil end)
    end
    f.row = row
    local c = row.conversion
    local needed, other = c.split and "Lesser" or "Greater", c.split and "Greater" or "Lesser"
    f.fpTitleIcon:SetTexture(FP.ItemIcon(c.itemID))
    f.detail:SetText("Direct purchase   " .. amount(row.itemID, row.missing) .. "   " .. FP.CostText(row.cost) ..
        "\n\n" .. FP.EssenceShoppingText(row) .. "\n\n" .. FP.ColorText("Check the live total before confirming each purchase.", "muted"))
    local y = 72 + f.detail:GetStringHeight()
    f:SetHeight(y + 42)
    f.suggested:ClearAllPoints(); f.suggested:SetPoint("TOPLEFT", 18, -y)
    f.direct:ClearAllPoints(); f.direct:SetPoint("TOPLEFT", 238, -y)
    f.suggested:SetText(c.stockOnly and "Use stock" or c.buy > 0 and ("Find " .. c.buy .. " " .. other)
        or ("Find " .. c.remaining .. " " .. needed))
    f.direct:SetText("Find " .. row.missing .. " " .. needed)
    f:Show()
    return true
end

local function keyFor(kind, data)
    if kind == "sets" then return "set:" .. data.key end
    if data.browserKey then return "browser:" .. data.browserKey end
    if kind == "recipes" then return "recipe:" .. data.owner .. ":" .. data.recipe.id end
    return (kind == "intermediate" and "intermediate:" or "material:") .. data.itemID
end

local function prices(entry)
    if entry.priceText then return entry.priceText end
    local id = entry.data.itemID
    local price = entry.data.price
    if price and price.seller then
        entry.priceText = "Vendor " .. FP.CostText(price.unit)
        entry.priceDetails = entry.priceText .. " / item\n" .. price.seller
        return entry.priceText
    end
    local ah, vendor = FP.GetPrice(id, nil, "output"), FP.market.vendors[id]
    local age = vendor and time() - vendor.at
    local oldVendor = age and (age < 0 or age > FP.db.settings.maxAge)
    local vendorText = vendor and (FP.CostText(vendor.unit) .. (oldVendor and "*" or "")) or FP.ColorText("--", "muted")
    local ahText = FP.CostText(ah and ah.unit) .. (ah and ah.stale and "*" or "")
    entry.ah, entry.vendor = ah, vendor
    entry.priceText = (vendor and ("Vendor " .. vendorText .. "   ") or "") ..
        (ah and ah.source == "Manual" and "Manual " or "Auction ") .. ahText
    entry.priceDetails = "Vendor buy / item: " .. vendorText .. "\n" ..
        (ah and ah.source == "Manual" and "Manual / item: " or "AH buy / item: ") .. ahText
    if oldVendor or (ah and ah.stale) then entry.priceDetails = entry.priceDetails .. "\n" .. FP.ColorText("* Old or incomplete price; refresh before buying.", "warning") end
    return entry.priceText
end

local function selectedItems(entry)
    local ids = {}
    if entry then
        if entry.kind == "recipes" then
            if entry.data.recipe.outputID then ids[#ids + 1] = entry.data.recipe.outputID end
            for _, reagent in ipairs(entry.data.recipe.reagents or {}) do ids[#ids + 1] = reagent.itemID end
        else ids[1] = entry.data.itemID or entry.data.id end
    end
    return ids
end

function FP.ShoppingRecipeMaterials(plan)
    local lines = {}
    if plan.book then lines[1] = FP.ItemLabel(plan.book, "1x " .. FP.ItemName(plan.book)) end
    for _, reagent in ipairs(plan.recipe.reagents or {}) do
        local quantity = reagent.quantity * plan.crafts
        lines[#lines + 1] = FP.ItemLabel(reagent.itemID, quantity .. "x " .. FP.ItemName(reagent.itemID))
    end
    return table.concat(lines, "\n")
end

function FP.RenderShoppingSelection(f)
    local entry = f.byKey[f.selected]
    f.selection = entry
    f.detailIcon:SetShown(entry ~= nil)
    f.detailTitle:ClearAllPoints(); f.detailTitle:SetPoint("TOPLEFT", entry and 500 or 466, -109)
    f.detailTitle:SetWidth(entry and 268 or 302)
    local lines = {}
    if not entry then
        f.detailTitle:SetText("Shopping list")
        lines[1] = "Add recipes from the Recipes tab or your profession. Shared ingredients and owned stock are counted once."
    elseif entry.kind == "sets" then
        local row=entry.data
        f.detailIcon:SetTexture(row.icon or FP.ItemIcon(row.id))
        f.detailTitle:SetText(row.title)
        lines={"Saved sets: "..table.concat(row.sets,", "),("Still to buy: %d of %d"):format(row.remaining,row.quantity),
            "",row.detail}
    elseif entry.kind == "recipes" then
        local plan, recipe = entry.data, entry.data.recipe
        f.detailIcon:SetTexture(FP.RecipeIcon(recipe)); f.detailTitle:SetText(recipe.name)
        lines = {plan.browserKey and FP.ShoppingRecipeSource(plan) or "Crafter: " .. FP.CrafterName(plan.owner),
            "Crafts: " .. FP.ColorText(plan.crafts, "price")}
        if not plan.browserKey then
            lines[#lines + 1] = "Output: " .. FP.ColorText(plan.crafts * (recipe.outputCount or 1), "price")
        end
        lines[#lines + 1] = "\n" .. FP.ColorText("Materials for these crafts", "heading")
        lines[#lines + 1] = FP.ShoppingRecipeMaterials(plan)
    else
        local row = entry.data
        f.detailIcon:SetTexture(FP.ItemIcon(row.itemID)); f.detailTitle:SetText(FP.ItemName(row.itemID))
        local status, covered = FP.ShoppingRowStatus(row)
        prices(entry)
        lines = {FP.ColorText(status, covered and "positive" or "warning"),
            "Needed: " .. FP.ColorText(row.needed, "price") .. " / have: " .. FP.ColorText(math.min(row.needed, row.reserved or 0), "price")}
        if row.conversion then
            lines[1] = FP.ColorText("Essence conversion", "heading")
            lines[3] = "Direct purchase   " .. row.missing .. "x   " .. FP.CostText(row.cost)
            lines[4] = "\n" .. FP.EssenceShoppingText(row)
        else
            lines[3] = "To buy: " .. FP.ColorText(row.missing, row.missing > 0 and "warning" or "positive")
            lines[4] = "Buy cost: " .. FP.CostText(row.cost)
        end
        lines[5], lines[6] = "", entry.priceDetails
        if row.make > 0 then
            lines[#lines + 1] = "\n" .. FP.ColorText("Queued ingredients: +" .. row.make, "heading")
            for _, step in ipairs(f.list.steps) do
                if step.prerequisite and step.recipe.outputID == row.itemID then
                    lines[#lines + 1] = step.crafts .. "x " .. FP.RecipeLabel(step.recipe) .. " / " .. FP.CrafterName(step.owner)
                    lines[#lines + 1] = "Material purchases: " .. FP.CostText(step.cashCost)
                end
            end
        end
        if row.missing > 0 and row.covered == false then lines[#lines + 1] = FP.ColorText("Available price depth does not cover the full quantity.", "warning") end
        if row.stored > 0 or (row.incoming or 0) > 0 then lines[#lines + 1] = "\n" .. FP.StockDescription(row.itemID) end
    end
    local browserQuantity = entry and not entry.header and entry.data.browserQuantity
    local loose = browserQuantity and FP.db.browserMaterials[entry.data.itemID]
    f.supplyPlan = nil
    if browserQuantity and not loose then
        for name, route in pairs(FP.db.skillPlans) do
            if route.supplies[entry.data.itemID] then f.supplyPlan = name; break end
        end
    end
    f.clearBrowser:SetShown(loose ~= nil or f.supplyPlan ~= nil)
    f.clearBrowser:SetText(f.supplyPlan and ("Clear " .. f.supplyPlan .. " supply") or "Clear ungrouped request")
    f.detailScroll:SetHeight((loose or f.supplyPlan) and 208 or 240)
    if browserQuantity then lines[#lines + 1] = "Shopping requests: " .. browserQuantity end
    if loose then lines[#lines + 1] = "Ungrouped materials: " .. loose end
    local setRow=entry and entry.kind=="sets"
    if not setRow then lines[#lines + 1] = "\n" .. FP.ColorText(f.craftState.message, "muted") end
    f.detailText:SetText(table.concat(lines, "\n"))
    f.detailContent:SetHeight(math.max(244, f.detailText:GetStringHeight() + 8))
    local recipe = entry and entry.kind == "recipes"
    if setRow then
        f.find:SetText(entry.data.vendor and "Vendor details" or "Find on AH")
        f.find:SetEnabled(entry.data.remaining>0 and (entry.data.vendor or FP.ahOpen and not busy()))
        f.prices:SetText(entry.data.remaining>0 and "Mark bought" or "Undo bought")
        f.prices:SetEnabled(true)
        return
    end
    f.prices:SetText("Edit prices")
    f.prices:SetEnabled(#selectedItems(entry) > 0)
    if recipe and entry.data.browserKey then
        f.find:SetText("Remove recipe")
        f.find:SetEnabled(true)
        return
    end
    local seller = entry and entry.data.price and entry.data.price.seller
    f.find:SetText(recipe and "Open recipe" or seller and "Vendor only" or
        entry and entry.data.conversion and "Compare essences" or "Find on AH")
    f.find:SetEnabled(entry ~= nil and (recipe and entry.data.owner == FP.CharacterKey() and
        FP.CanShop(entry.data.recipe) and not FP.Call(InCombatLockdown) or
        not recipe and not seller and FP.ahOpen and not busy() and entry.data.missing > 0))
end

local function rowFrame(f)
    local row = CreateFrame("Button", nil, f.content)
    row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
    FP.StyleRow(row)
    row.icon = FP.CreateItemIcon(row, 26, 4, -3)
    row.name = FP.Label(row, "", 36, -1, 254); row.name:SetWordWrap(false)
    row.state = FP.Label(row, "", 36, -17, 374, nil, muted); row.state:SetWordWrap(false)
    row.quantities = FP.Label(row, "", 316, -7, 94); row.quantities:SetJustifyH("RIGHT"); row.quantities:SetWordWrap(false)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetPoint("TOPLEFT", 294, -1); row.check:SetSize(18, 18); row.check:EnableMouse(false)
    row.minus = FP.Button(row, "-", 294, -5, 20, function()
        FP.ChangeShoppingRecipe(row.entry.data, -1)
    end)
    row.plus = FP.Button(row, "+", 358, -5, 20, function()
        FP.ChangeShoppingRecipe(row.entry.data, 1)
    end)
    row.remove = FP.Button(row, "x", 388, -5, 20, function()
        FP.ChangeShoppingRecipe(row.entry.data)
    end)
    for _, button in ipairs({row.minus, row.plus, row.remove}) do button:SetHeight(20) end
    row:SetScript("OnClick", function(_, button)
        local entry = row.entry
        if entry.header then
            f.collapsed[entry.kind] = not f.collapsed[entry.kind]; FP.LayoutShoppingList(f)
        else
            local recipe = entry.kind == "recipes" and entry.data.recipe
            local search = FP.professionPlans and FP.professionPlans.shiftSearch
            if search and search(button, recipe and recipe.outputID or entry.data.itemID, recipe and recipe.name) then return end
            f.selected = entry.key; f.detailScroll:SetVerticalScroll(0)
            FP.RenderShoppingRows(f); FP.RenderShoppingSelection(f)
        end
    end)
    row:SetScript("OnEnter", function(self)
        local entry = self.entry
        if not entry or entry.header or not GameTooltip then return end
        local id = entry.kind == "recipes" and entry.data.recipe.outputID or entry.data.itemID or entry.data.id
        if id then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(id); GameTooltip:Show() end
    end)
    row:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    return row
end

function FP.RenderShoppingRows(f, offset)
    if not f.entries then return end
    offset = offset or f.scroll:GetVerticalScroll()
    f.rows, f.planRows = {}, {}
    local used = 0
    for _, entry in ipairs(f.entries) do
        if entry.top >= offset + LIST_HEIGHT then break end
        if entry.top + entry.height > offset then
            used = used + 1
            local row = f.rowPool[used]
            row.entry, row.data = entry, entry.data
            row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -entry.top); row:SetSize(LIST_WIDTH, entry.height); row:Show()
            local recipe = entry.kind == "recipes" and not entry.header
            local browser = recipe and entry.data.browserKey ~= nil
            row.icon:SetShown(not entry.header)
            row.state:SetShown(not entry.header and (not recipe or browser))
            row.quantities:SetShown(not entry.header)
            row.check:SetShown(entry.kind == "covered" and not entry.header); row.check:SetChecked(entry.kind == "covered")
            for _, button in ipairs({row.minus, row.plus, row.remove}) do button:SetShown(recipe) end
            local nameY = entry.header and -4 or recipe and not browser and -8 or -1
            row.name:ClearAllPoints(); row.name:SetPoint("TOPLEFT", entry.header and 7 or 36, nameY)
            row.name:SetWidth(entry.header and 400 or 254)
            row.quantities:ClearAllPoints(); row.quantities:SetPoint("TOPLEFT", 316, -8)
            row.quantities:SetWidth(recipe and 34 or 94); row.quantities:SetJustifyH(recipe and "CENTER" or "RIGHT")
            row.name:SetTextColor(unpack(entry.header and gold or FP.Palette.body))
            if entry.header then
                row.name:SetText((f.collapsed[entry.kind] and "+ " or "- ") .. entry.title .. " (" .. entry.count .. ")")
                row.bg:SetColorTexture(unpack(FP.Theme.header)); row.fpRowState = nil; row.fpSelection:Hide()
            else
                local data = entry.data
                FP.PaintRow(row, f.selected == entry.key, used)
                if recipe then
                    row.recipeID, row.owner = data.recipe.id, data.owner
                    row.name:SetText(data.recipe.name); row.icon:SetTexture(FP.RecipeIcon(data.recipe))
                    if browser then row.state:SetText(FP.ShoppingRecipeSource(entry.data)) end
                    row.plus:SetEnabled(data.crafts < 1000)
                    row.quantities:SetText(FP.ColorText(data.crafts, "heading")); f.planRows[#f.planRows + 1] = row
                elseif entry.kind=="sets" then
                    row.name:SetText(data.title); row.icon:SetTexture(data.icon or FP.ItemIcon(data.id))
                    row.quantities:SetText(data.remaining.." / "..data.quantity)
                    row.state:SetText(data.remaining==0 and "Bought" or data.vendor and data.detail or table.concat(data.sets,", "))
                else
                    row.name:SetText(FP.ItemName(data.itemID)); row.icon:SetTexture(FP.ItemIcon(data.itemID))
                    local intermediate = entry.kind == "intermediate"
                    row.quantities:SetText(intermediate and FP.ColorText("+" .. data.make, "positive") or
                        FP.ColorText(math.min(data.reserved or 0, data.needed) .. " / " .. data.needed, entry.kind == "covered" and "positive" or "body"))
                    row.state:SetText(intermediate and "Queued ingredient" or entry.kind == "covered" and FP.ShoppingRowStatus(data)
                        or data.conversion and conversionSummary(data.conversion) or prices(entry))
                    if not intermediate then f.rows[#f.rows + 1] = row end
                end
            end
        end
    end
    for i = used + 1, #f.rowPool do f.rowPool[i]:Hide(); f.rowPool[i].entry, f.rowPool[i].data = nil, nil end
end

function FP.LayoutShoppingList(f)
    local y = 0
    f.entries, f.byKey = {}, {}
    for _, group in ipairs(f.groups) do
        if #group.rows > 0 then
            f.entries[#f.entries + 1] = {header = true, kind = group.key, title = group.title, count = #group.rows, top = y, height = 22}
            y = y + 22
            for _, data in ipairs(group.rows) do
                local entry = {kind = group.key, key = keyFor(group.key, data), data = data, top = y, height = 34}
                f.byKey[entry.key] = entry
                if not f.collapsed[group.key] then f.entries[#f.entries + 1] = entry; y = y + entry.height end
            end
        end
    end
    if not f.byKey[f.selected] then
        local data = f.groups[3].rows[1] or f.groups[4].rows[1]
        f.selected = data and keyFor("needed", data) or (f.groups[5].rows[1] and keyFor("sets",f.groups[5].rows[1])) or (f.groups[1].rows[1] and keyFor("recipes", f.groups[1].rows[1]))
    end
    f.content:SetHeight(math.max(LIST_HEIGHT, y))
    f.scroll:SetVerticalScroll(math.min(f.scroll:GetVerticalScroll(), math.max(0, y - LIST_HEIGHT)))
    f.empty:SetShown(#f.entries == 0)
    FP.RenderShoppingRows(f); FP.RenderShoppingSelection(f)
end

function FP.CreateShoppingPanel(parent, embedded)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f.kind, f.embedded = "shopping", embedded
    f:SetSize(784, 472); FP.Background(f); FP.PanelHeader(f, "Shopping List")
    FP.Surface(f, 10, -100, 422, 26, "header")
    FP.Surface(f, 458, -100, 314, 326)
    FP.Surface(f, 10, -432, 762, 34, "header")
    FP.Label(f, "All characters", 12, -108, 205, "GameFontNormal", gold)
    local caption = FP.Label(f, "Unit prices / have vs need", 220, -108, 212, nil, muted); caption:SetJustifyH("RIGHT")
    f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", 12, -132); f.scroll:SetSize(LIST_WIDTH, LIST_HEIGHT)
    f.content = CreateFrame("Frame", nil, f.scroll); f.content:SetSize(LIST_WIDTH, LIST_HEIGHT); f.scroll:SetScrollChild(f.content)
    f.rowPool, f.collapsed, f.byKey = {}, {}, {}
    for i = 1, POOL_SIZE do f.rowPool[i] = rowFrame(f); f.rowPool[i]:Hide() end
    f.scroll:HookScript("OnVerticalScroll", function(_, offset) FP.RenderShoppingRows(f, offset) end)
    f.empty = FP.Label(f, "Your shopping list is empty.\n\nAdd a recipe from your profession or the Recipes tab.", 24, -171, 390, nil, muted)
    f.detailIcon = FP.CreateItemIcon(f, 26, 466, -106)
    f.detailTitle = FP.Label(f, "", 500, -109, 268, "GameFontNormal", gold); f.detailTitle:SetWordWrap(false)
    f.detailScroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    f.detailScroll:SetPoint("TOPLEFT", 466, -143); f.detailScroll:SetSize(280, 240)
    f.detailContent = CreateFrame("Frame", nil, f.detailScroll); f.detailContent:SetSize(280, 240); f.detailScroll:SetScrollChild(f.detailContent)
    f.detailText = FP.Label(f.detailContent, "", 0, 0, 277); f.detailText:SetSpacing(3)
    f.clearBrowser = FP.Button(f, "Clear ungrouped request", 466, -362, 200, function()
        local row = f.selection and f.selection.data
        if row and row.browserQuantity then
            if f.supplyPlan then
                local route = FP.db.skillPlans[f.supplyPlan]
                if not route then return end
                route.supplies[row.itemID] = nil
                if not next(route.supplies) and not next(route.recipes) then FP.db.skillPlans[f.supplyPlan] = nil end
            else
                FP.db.browserMaterials[row.itemID] = nil
            end
            FP.Refresh()
        end
    end)
    f.find = FP.Button(f, "Find on AH", 466, -396, 145, function()
        local entry = f.selection
        if not entry then return end
        if entry.kind=="sets" then FP.FindSetPurchase(entry.data.key); return end
        if entry.data.browserKey then FP.ChangeShoppingRecipe(entry.data); return end
        if entry.kind == "recipes" then FP.SelectQueuedRecipe(entry.data.recipe) else FP.FindShoppingItem(entry.data.itemID) end
    end)
    f.prices = FP.Button(f, "Edit prices", 623, -396, 145, function()
        local entry=f.selection
        if entry and entry.kind=="sets" then
            if ForeverSetBuilderShopping then ForeverSetBuilderShopping.Mark(entry.data.key,entry.data.remaining>0) end
        else FP.ShowPriceEditor(selectedItems(entry)) end
    end)
    f.total = FP.Label(f, "", 12, -444, 249, "GameFontNormal", gold); f.total:SetWordWrap(false)
    f.searchNext = FP.Button(f, "Search next", 274, -437, 154, FP.SearchNextShoppingItem)
    f.craft = FP.Button(f, "Craft next", 466, -437, 302, function() FP.CraftShoppingNext(f.craftState) end)
    FP.Emphasize(f.find, "price"); FP.Emphasize(f.craft); FP.Emphasize(f.searchNext, "price")
    f:SetScript("OnShow", function() FP.RenderShoppingPanel(f) end)
    FP.panels[#FP.panels + 1] = f
    return f
end

function FP.RenderShoppingPanel(f, list)
    f.list = list or FP.BuildShoppingList()
    f.groups = FP.ShoppingGroups(f.list)
    f.craftState = FP.ShoppingCraftState(f.list)
    f.craft:SetText(f.craftState.label); f.craft:SetEnabled(f.craftState.enabled)
    f.total:SetText((f.list.complete and "To buy: " or "Known subtotal: ") .. FP.CostText(f.list.total) .. (not f.list.fresh and "*" or ""))
    local firstSet=f.groups[5].rows[1]
    if firstSet then f.total:SetText("Recipe purchases: "..FP.CostText(f.list.total)..(f.list.complete and f.list.fresh and "" or "*")) end
    if f.list.conversionSavings and f.list.complete and f.list.fresh then
        f.total:SetText("With conversions: " .. FP.CostText(f.list.total - f.list.conversionSavings))
    end
    local nextRow, conversion = FP.NextShoppingRow(f.groups[3].rows)
    local vendor = nextRow and FP.ShoppingVendorPurchase(nextRow)
    f.searchNext:SetText(conversion and "Convert in bags" or not nextRow and "Shopping complete" or
        vendor and "Find vendor" or nextRow.conversion and "Compare essences" or "Search next")
    f.searchNext:SetEnabled(nextRow ~= nil and (vendor or FP.ahOpen and not busy()))
    if not nextRow and firstSet and firstSet.remaining>0 then
        f.searchNext:SetText(firstSet.vendor and "Vendor details" or "Find next set item")
        f.searchNext:SetEnabled(firstSet.vendor or FP.ahOpen and not busy())
    end
    FP.LayoutShoppingList(f)
end
