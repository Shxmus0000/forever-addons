local _, FP = ...
local gold = FP.Palette.heading

local function stockRows(search)
    local db, ids, rows = FP.InventoryDB(), {}, {}
    for _, character in pairs(db.characters) do
        for _, source in pairs(character.sources) do for id in pairs(source.items) do ids[id] = true end end
        for id in pairs(character.purchases or {}) do ids[id] = true end
    end
    for id in pairs(db.shared and db.shared.items or {}) do ids[id] = true end
    for _, recipe in pairs(FP.db.recipes) do for _, reagent in ipairs(recipe.reagents or {}) do ids[reagent.itemID] = true end end
    for id in pairs(ids) do
        local name, availability = FP.ItemName(id), FP.InventoryAvailability(id)
        if (availability.bags + availability.stored + (availability.incoming or 0) > 0) and
            (search == "" or string.find(string.lower(name), search, 1, true)) then
            rows[#rows + 1] = {itemID = id, name = name, stock = availability}
        end
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
end

local function stockSummary()
    local _, character = FP.InventoryDB()
    local lines = {}
    for _, location in ipairs({"bags", "bank", "mail"}) do
        local source = character.sources[location]
        lines[#lines + 1] = location .. ": " .. FP.StockTimestamp(source and source.at) ..
            (source and not source.complete and " / partial" or "")
    end
    return table.concat(lines, "\n")
end

local function reportDetails(row)
    local lines = {"|cffdfb66b" .. row.name .. "|r",
        "Known realised profit: " .. FP.ProfitText(row.profit) .. " / unresolved sales or fees: " .. row.unknown,
        "Purchases: " .. FP.CostText(row.spend) .. " / sales after cut: " .. FP.MoneyText(row.sales),
        "AH cuts: " .. FP.CostText(row.cuts) .. " / deposits lost: " .. FP.CostText(row.deposits),
        "Cancellation fees: " .. FP.CostText(row.fees),
        "Crafted output: " .. row.crafts .. " / newest records first", ""}
    for i = #row.entries, math.max(1, #row.entries - 99), -1 do
        local item = row.entries[i]; local e = item.record
        local name = e.itemID and FP.ItemName(e.itemID) or e.itemName or "Unknown item"
        lines[#lines + 1] = FP.StockTimestamp(e.at) .. " / " .. item.character .. " / " .. e.kind
        lines[#lines + 1] = FP.ItemLabel(e.itemID, name) .. " x" .. (e.quantity or 0) .. " / " .. (e.source or "")
        if e.kind == "sale" then
            lines[#lines + 1] = "Gross " .. FP.MoneyText(e.gross) .. "; cut " .. FP.CostText(e.cut) ..
                "; material cost " .. FP.CostText(e.cost) .. "; profit " .. FP.ProfitText(e.profit)
            if e.depositReturned then lines[#lines + 1] = "Deposit returned " .. FP.MoneyText(e.depositReturned) .. " (not sale income)" end
        elseif e.kind == "purchase" then lines[#lines + 1] = "Paid " .. FP.CostText(e.spend)
        elseif e.kind == "craft" then lines[#lines + 1] = "Material cost transferred to output: " .. FP.CostText(e.cost)
        elseif e.kind == "deposit" then lines[#lines + 1] = "Lost deposit: " .. FP.CostText(e.lostDeposit)
        elseif e.kind == "cancel_fee" then lines[#lines + 1] = "Cancellation fee: " .. FP.CostText(e.cancelFee)
        elseif e.kind == "listing" then lines[#lines + 1] = "Deposit held: " .. FP.CostText(e.heldDeposit) end
        lines[#lines + 1] = ""
    end
    if #row.entries > 100 then lines[#lines + 1] = "Showing the latest 100 records here; totals include all records." end
    return table.concat(lines, "\n")
end

local function queueDetails(step)
    local recipe = step.recipe
    local lines = {"|cffdfb66b" .. FP.RecipeLabel(recipe) .. "|r", (step.prerequisite and "Prerequisite" or "Requested recipe") ..
        ": " .. step.crafts .. " craft(s), " .. (step.crafts * (recipe.outputCount or 1)) .. " output item(s)."}
    lines[#lines + 1] = "Crafter: " .. FP.CrafterName(step.owner) .. (step.cached and (" / last seen " .. FP.StockTimestamp(step.at)) or "")
    if step.prerequisite then
        lines[#lines + 1] = "Buy required quantity: " .. FP.CostText(step.buyCost) .. "; make this batch: " .. FP.CostText(step.cost)
        lines[#lines + 1] = "Owned ingredients keep their value. Additional purchases: " .. FP.CostText(step.cashCost)
        lines[#lines + 1] = "Batch includes whole crafts; spare outputs remain available to later steps."
    end
    for _, reagent in ipairs(recipe.reagents) do
        lines[#lines + 1] = ""
        lines[#lines + 1] = FP.ItemLabel(reagent.itemID, reagent.quantity * step.crafts .. "x " .. FP.ItemName(reagent.itemID))
        lines[#lines + 1] = FP.StockDescription(reagent.itemID)
    end
    return table.concat(lines, "\n")
end

function FP.SelectQueuedRecipe(recipe)
    -- A saved shopping row can open its profession for verification. Selection
    -- still depends on the live book, and opening a recipe never crafts it.
    if not FP.CanShop(recipe) or FP.Call(InCombatLockdown) then return false end
    if not FP.OpenProfession(recipe.professionID) then return false end
    FP.recipeSelectionRequest = (FP.recipeSelectionRequest or 0) + 1
    local id, request = recipe.id, FP.recipeSelectionRequest
    C_Timer.After(0.3, function()
        local page = FP.nativeProfessionPage
        if request ~= FP.recipeSelectionRequest or not page or not page:IsVisible() or FP.Call(InCombatLockdown) or
            FP.ProfessionDataChanging() or FP.ForeignProfessionOpen() or not FP.CanShop(FP.db.recipes[id]) then return end
        local profession = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo)
        local root = profession and (FP.Positive(profession.parentProfessionID) and profession.parentProfessionID or profession.professionID)
        if root ~= recipe.professionID then return end
        local info = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo, id)
        if page.SelectRecipe and info and info.learned == true and (not info.recipeID or info.recipeID == id) then page:SelectRecipe(info) end
    end)
    if FP.toolsFrame then FP.toolsFrame:Hide() end
    return true
end

function FP.RefreshToolsUI()
    local f = FP.toolsFrame
    if not f or not f:IsVisible() or not FP.db then return end
    local stock, profit = f.mode == "stock", f.mode == "profit"
    local craftState
    f.search:SetShown(stock); f.searchLabel:SetShown(stock); f.stored:SetShown(stock); f.storedLabel:SetShown(stock)
    f.stored:SetChecked(FP.db.settings.useStoredInventory ~= false)
    f.all:SetShown(profit); f.allLabel:SetShown(profit)
    for _, button in ipairs(f.groups) do button:SetShown(profit) end
    f.source:SetShown(not stock and not profit)
    f.altCrafting:SetShown(not stock and not profit)
    f.altCrafting:SetText("Alt crafting: " .. (FP.db.settings.useAltCrafting == false and "off" or "on"))
    f.source:SetText("Buy or craft: " .. (FP.db.settings.buyOrCraft == false and "off" or "on"))
    local rows
    if stock then
        rows = stockRows(string.lower(f.search:GetText() or ""))
        f.summary:SetText("Stored stock is last seen, not live. Collect it before crafting. Only transferable alt items count.")
        f.columns:SetText("ITEM"); f.columnA:SetText("BAGS"); f.columnB:SetText("STORED / INCOMING"); f.columnC:SetText("TOTAL")
        f.footer:SetText("Visit the bank and mailbox, and log in on alts to refresh. COD attachments are excluded.\nTurn off Use stored stock to shop from bags alone; saved timestamps are kept.")
    elseif profit then
        local totals; rows, totals = FP.ProfitReport(f.group, f.all:GetChecked())
        f.summary:SetText("Known realised profit: " .. FP.ProfitText(totals.profit) .. "  |  Unresolved sales / fees: " .. totals.unknown ..
            "\nPurchase spending: " .. FP.CostText(totals.spend) .. "  |  Net sales: " .. FP.MoneyText(totals.sales))
        f.columns:SetText("GROUP"); f.columnA:SetText("NET SALES"); f.columnB:SetText("KNOWN PROFIT"); f.columnC:SetText("UNRESOLVED")
        f.footer:SetText("Oldest recorded costs pass through crafts; purchases are not expensed twice. Unknown costs stay unknown.\nDay means date recorded. Check auction mail for completed sales; returned deposits are not income.")
    else
        local plan = FP.BuildShoppingList(); rows = plan.steps
        craftState = FP.ShoppingCraftState(plan)
        f.summary:SetText(#rows .. " craft steps in order  |  " .. (plan.complete and "Shopping: " or "Known shopping subtotal: ") ..
            FP.CostText(plan.total) .. (plan.fresh and "" or " / old prices"))
        f.columns:SetText("RECIPE"); f.columnA:SetText("CRAFTS"); f.columnB:SetText("CRAFTER"); f.columnC:SetText("READY IN BAGS")
        f.footer:SetText(craftState.message .. "\nCraft starts one batch in queue order. Completed crafts update the remaining plan.")
    end
    f.data = rows
    local pages = math.max(1, math.ceil(#rows / 6))
    f.page = math.max(1, math.min(f.page, pages))
    f.previous:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages); f.pages:SetText(f.page .. " / " .. pages)
    local selected = rows[f.selected or 0]
    for i, row in ipairs(f.rows) do
        local index = (f.page - 1) * 6 + i; local data = rows[index]
        row.index, row.data = index, data; row:SetShown(data ~= nil)
        if data then
            FP.PaintRow(row, f.selected == index, i)
            local itemRow = not profit or f.group == "item"
            row.icon:SetShown(itemRow)
            row.name:ClearAllPoints(); row.name:SetPoint("TOPLEFT", itemRow and 26 or 0, -3)
            row.name:SetWidth(itemRow and 239 or 265)
            if itemRow then
                row.icon:SetTexture(data.recipe and FP.RecipeIcon(data.recipe) or
                    FP.ItemIcon(stock and data.itemID or (type(data.key) == "number" and data.key or nil)))
            end
            if stock then
                row.name:SetText(data.name); row.a:SetText(data.stock.bags); row.b:SetText(data.stock.stored + (data.stock.incoming or 0))
                row.c:SetText(data.stock.bags + data.stock.stored + (data.stock.incoming or 0))
            elseif profit then
                row.name:SetText(data.name); row.a:SetText(FP.MoneyText(data.sales)); row.b:SetText(FP.ProfitText(data.profit)); row.c:SetText(data.unknown)
            else
                local ready = math.huge
                for _, reagent in ipairs(data.recipe.reagents) do ready = math.min(ready, math.floor(FP.BagCount(reagent.itemID) / reagent.quantity)) end
                row.name:SetText(data.recipe.name); row.a:SetText(data.crafts)
                row.b:SetText(FP.CrafterName(data.owner)); row.c:SetText(data.owner == FP.CharacterKey() and math.min(data.crafts, ready) or "Log in on alt")
            end
        end
    end
    local details = "Select a row for details."
    if stock then details = selected and (FP.ItemLabel(selected.itemID, selected.name) .. "\n" .. FP.StockDescription(selected.itemID)) or stockSummary()
    elseif selected then details = profit and reportDetails(selected) or queueDetails(selected) end
    if #rows == 0 then details = stock and ("No cached materials yet.\n\n" .. stockSummary()) or
        profit and "No transactions recorded yet. Purchases and sales are recorded from auction invoices when you check mail, and verified vendor transactions. Craft costs require recorded ingredient purchases." or
        "Add recipes to the shopping list from the AH or profession window." end
    local incoming, incomingAt = 0, nil
    if stock and selected then incoming, incomingAt = FP.IncomingPurchase(selected.itemID) end
    f.clearIncoming:SetShown(incoming > 0); f.clearIncomingHint:SetShown(incoming > 0)
    f.clearIncomingData = incoming > 0 and {itemID = selected.itemID, quantity = incoming, at = incomingAt} or nil
    f.clearIncomingHint:SetText("Clear " .. incoming .. " incoming items only if already collected or incorrect. History is kept.")
    f.details:SetText(details); f.content:SetHeight(math.max(158, f.details:GetStringHeight() + 10))
    f.open:SetShown(not stock and not profit); f.open:SetEnabled(selected ~= nil)
    if not stock and not profit then f.open:SetEnabled(selected ~= nil and selected.owner == FP.CharacterKey()) end
    f.craft:SetShown(craftState ~= nil)
    if craftState then
        f.craftState = craftState; f.craft:SetText(craftState.label); f.craft:SetEnabled(craftState.enabled)
    end
end

function FP.OpenToolsView(mode)
    local f = FP.toolsFrame
    if not f then
        f = FP.Dialog("Forever Profit / Stock, history and crafting", 760, 650); FP.toolsFrame = f
        FP.Surface(f, 15, -119, 730, 42)
        FP.Surface(f, 15, -163, 730, 24, "header")
        FP.Surface(f, 15, -395, 730, 166)
        f.group, f.page, f.rows, f.groups = "item", 1, {}, {}
        f.queueTabs = FP.CreateSectionTabs(f, "shopping", 18, -50, "queue")
        f.intro = FP.Label(f, "", 20, -54, 720, nil, {.67, .71, .75})
        f.searchLabel = FP.Label(f, "Find", 20, -96, 40)
        f.search = FP.Entry(f, 65, -88, 230)
        f.search:SetScript("OnTextChanged", function() f.page, f.selected = 1, nil; FP.RefreshToolsUI() end)
        f.stored = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate"); f.stored:SetPoint("TOPLEFT", 318, -87); f.stored:SetSize(26, 26)
        f.storedLabel = FP.Label(f, "Use stored stock in shopping", 348, -96, 330)
        f.stored:SetScript("OnClick", function(self) FP.db.settings.useStoredInventory = self:GetChecked() == true; FP.Refresh() end)
        for i, spec in ipairs({{"By item", "item"}, {"By profession", "profession"}, {"By day", "day"}}) do
            local group = spec[2]
            f.groups[i] = FP.Button(f, spec[1], 20 + (i - 1) * 125, -88, 115, function()
                f.group, f.selected, f.page = group, nil, 1; f.scroll:SetVerticalScroll(0); FP.RefreshToolsUI()
            end)
        end
        f.all = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate"); f.all:SetPoint("TOPLEFT", 418, -87); f.all:SetSize(26, 26)
        f.allLabel = FP.Label(f, "All recorded characters", 448, -96, 260)
        f.all:SetScript("OnClick", function() f.selected = nil; FP.RefreshToolsUI() end)
        f.source = FP.Button(f, "Buy or craft: on", 20, -88, 215, function()
            FP.db.settings.buyOrCraft = FP.db.settings.buyOrCraft == false; FP.Refresh()
        end)
        f.altCrafting = FP.Button(f, "Alt crafting", 245, -88, 200, function()
            FP.db.settings.useAltCrafting = FP.db.settings.useAltCrafting == false
            FP.Refresh()
        end)
        f.summary = FP.Label(f, "", 20, -125, 720); f.summary:SetHeight(35)
        f.columns = FP.Label(f, "", 20, -169, 265, "GameFontNormalSmall", gold)
        f.columnA = FP.Label(f, "", 300, -169, 125, "GameFontNormalSmall", gold)
        f.columnB = FP.Label(f, "", 440, -169, 135, "GameFontNormalSmall", gold)
        f.columnC = FP.Label(f, "", 605, -169, 130, "GameFontNormalSmall", gold)
        for i = 1, 6 do
            local row = CreateFrame("Button", nil, f); row:SetPoint("TOPLEFT", 20, -193 - (i - 1) * 28); row:SetSize(720, 26)
            FP.StyleRow(row, i)
            row.icon = FP.CreateItemIcon(row, 20, 0, 0)
            row.name = FP.Label(row, "", 26, -3, 239); row.name:SetWordWrap(false)
            row.a = FP.Label(row, "", 280, -3, 125); row.b = FP.Label(row, "", 420, -3, 135); row.c = FP.Label(row, "", 585, -3, 130)
            row:SetScript("OnClick", function() f.selected = row.index; f.scroll:SetVerticalScroll(0); FP.RefreshToolsUI() end)
            f.rows[i] = row
        end
        f.previous = FP.Button(f, "<", 20, -365, 35, function() f.page = f.page - 1; FP.RefreshToolsUI() end)
        f.pages = FP.Label(f, "", 70, -372, 90)
        f.next = FP.Button(f, ">", 160, -365, 35, function() f.page = f.page + 1; FP.RefreshToolsUI() end)
        f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate"); f.scroll:SetPoint("TOPLEFT", 20, -402); f.scroll:SetSize(690, 158)
        f.content = CreateFrame("Frame", nil, f.scroll); f.content:SetSize(690, 158); f.scroll:SetScrollChild(f.content)
        f.details = FP.Label(f.content, "", 0, 0, 680); f.details:SetSpacing(3)
        f.open = FP.Button(f, "Open selected recipe", 20, -570, 210, function()
            local step = f.data[f.selected or 0]; if step then FP.SelectQueuedRecipe(step.recipe) end
        end)
        f.craft = FP.Button(f, "Craft next", 245, -570, 220, function() FP.CraftShoppingNext(f.craftState) end)
        f.clearIncoming = FP.Button(f, "Clear mail reminder", 20, -570, 210, function()
            local row = f.clearIncomingData
            if row and FP.ClearIncomingPurchase(row.itemID, row.quantity, row.at) then f.selected = nil end
            FP.Refresh()
        end)
        f.clearIncomingHint = FP.Label(f, "", 245, -570, 490)
        f.footer = FP.Label(f, "", 20, -605, 720); f.footer:SetHeight(40)
    end
    f.mode, f.page, f.selected = mode or "stock", 1, nil
    f.fpTitleIcon:SetTexture(FP.ThemeIcon(f.mode == "profit" and "history" or f.mode == "stock" and "stock" or "queue"))
    f.title:SetText(f.mode == "stock" and "Stored inventory" or f.mode == "profit" and "Actual profit history" or "Craft queue")
    for _, tab in pairs(f.queueTabs) do tab:SetShown(f.mode == "queue") end
    f.intro:SetShown(f.mode ~= "queue")
    f.intro:SetText(f.mode == "stock" and "Bags, bank, mailbox and alts. Stored locations update when you visit them." or
        "Completed transactions and recorded costs. Estimated auction prices are kept separate.")
    f.scroll:SetVerticalScroll(0); f:Show(); FP.RefreshToolsUI()
end
