local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted

local function ownProfessionReady()
    return not FP.ProfessionDataChanging() and not FP.ForeignProfessionOpen()
end

local function professionSource()
    if FP.ProfessionDataChanging() then return end
    local info = FP.Call(Professions and Professions.GetProfessionInfo)
    if not info or not FP.Positive(info.professionID) then return end
    local foreign = FP.ForeignProfessionOpen()
    local _, linkedName = FP.Call(C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillLinked)
    return info, table.concat({info.professionID, tostring(info.sourceCounter), tostring(foreign), linkedName or ""}, ":")
end

-- Source changes can arrive while the crafting page is hidden. The native Init
-- checks the profession ID, so the same profession belonging to another player
-- can retain the old schematic/selection unless its cached context is reset.
function FP.SyncProfessionSource(page)
    local info, source = professionSource()
    if not info then return end
    local previous = page.fpProfessionSource
    local oldInfo = page.professionInfo
    local stale = oldInfo and info.sourceCounter ~= nil and oldInfo.sourceCounter ~= nil and
        info.sourceCounter ~= oldInfo.sourceCounter
    if (previous and previous ~= source) or stale then
        if FP.Call(InCombatLockdown) then return false end
        -- Keep an explicit selection already present in the new source's list,
        -- but never carry forward a linked recipe absent from that list.
        local scroll = page.RecipeList.ScrollBox
        local provider = scroll.GetDataProvider and scroll:GetDataProvider()
        local selected = page.SchematicForm:GetRecipeInfo()
        if info.sourceCounter ~= nil and oldInfo and oldInfo.sourceCounter == info.sourceCounter and
            selected and provider and provider.FindElementDataByPredicate then
            local node = provider:FindElementDataByPredicate(function(entry)
                local recipe = entry:GetData().recipeInfo
                return recipe and recipe.recipeID == selected.recipeID
            end, false)
            if node then info = FP.Copy(info); info.openRecipeID = selected.recipeID end
        end
        page.fpSourceRefreshing = true
        local ok, err = pcall(function()
            if page.RecipeList.ClearSelectedRecipe then page.RecipeList:ClearSelectedRecipe() end
            if page.SchematicForm.ClearTransaction then page.SchematicForm:ClearTransaction() end
            page.SchematicForm:Init(nil)
            if page.GuildFrame and page.GuildFrame.Clear then page.GuildFrame:Clear() end
            if page.Reset then page:Reset() else page.professionInfo = nil end
            page.fpProfitSignature, page.fpProfitableRecipes = nil, nil
            local frame = ProfessionsFrame
            if frame and frame.CraftingPage == page and frame.SetProfessionInfo then
                frame:SetProfessionInfo(info, false)
            elseif page.Init then page:Init(info) end
        end)
        page.fpSourceRefreshing = nil
        if not ok then FP.lastError = tostring(err); return false end
    end
    page.fpProfessionSource = source
    return true
end

function FP.QueueProfessionRefresh()
    local page = FP.nativeProfessionPage
    if not page or page.fpRefreshQueued or page.fpSourceRefreshing or page.fpProfitRebuilding then return end
    if FP.FullScanActive() then FP.professionRefreshDeferred = true; FP.RefreshProfessionPrices(); return end
    page.fpRefreshQueued = true
    C_Timer.After(0, function()
        page.fpRefreshQueued = nil
        if page ~= FP.nativeProfessionPage or not page:IsVisible() or FP.ProfessionDataChanging() then return end
        if FP.FullScanActive() then FP.professionRefreshDeferred = true; FP.RefreshProfessionPrices(); return end
        if FP.SyncProfessionSource(page) == false then
            FP.LayoutSetShown(page.ForeverProfitDetails, false)
            if FP.UpdateInlineProfessionLayout then FP.UpdateInlineProfessionLayout(page, false) end
            return
        end
        FP.RefreshProfessionPrices()
    end)
end

local function recipeInfo(node)
    local data = node and node.GetData and node:GetData()
    local info = data and data.recipeInfo
    return info and (FP.Call(Professions and Professions.GetHighestLearnedRecipe, info) or info)
end

local function singleCraftSettings()
    local settings = {}
    for k, v in pairs(FP.db.settings) do settings[k] = v end
    settings.batch = 1
    return settings
end

-- Native windows always price one base craft, independent of the AH batch/filter.
function FP.ProfessionPriceData(info, crafts)
    if not ownProfessionReady() then return nil end
    local recipe = info and FP.db.recipes[info.recipeID]
    if not info or info.learned ~= true or not FP.IsRecipeAvailable(recipe) then return nil end
    local settings = singleCraftSettings()
    settings.batch = crafts or 1
    local result = FP.CalculateRecipe(recipe, FP.GetPrice, settings, FP.BagCount)
    local output = result.outputPrice
    if not output and recipe.outputID and not recipe.cannotAuction then
        output = FP.GetPrice(recipe.outputID, recipe.outputLink, "output")
    end
    local vendor = recipe.outputID and FP.ItemFacts(recipe.outputLink or recipe.outputID).sellPrice
    local costOld, costManual = false, false
    for _, line in ipairs(result.lines) do
        costOld = costOld or (line.price and line.price.stale) or false
        costManual = costManual or (line.price and (line.price.source == "Manual" or line.price.manual)) or false
    end
    return { recipe = recipe, result = result, settings = settings,
        cost = result.materialsComplete and result.cost or nil,
        costOld = costOld, costManual = costManual, costLimited = result.thin or result.unknownDepth,
        output = output, vendor = vendor }
end

function FP.ProfessionMaterialData(data)
    local rows = {}
    if not data then return rows end
    for _, line in ipairs(data.result.lines) do
        local ah = FP.GetPrice(line.itemID, nil, "output")
        local vendorBuy = FP.market.vendors[line.itemID]
        local age = vendorBuy and time() - vendorBuy.at
        local stock = FP.InventoryAvailability(line.itemID)
        rows[#rows + 1] = {itemID = line.itemID, needed = line.needed, owned = line.owned,
            stock = stock, missing = math.max(0, line.needed - stock.total), ah = ah, vendorSell = FP.ItemFacts(line.itemID).sellPrice,
            vendorBuy = vendorBuy and vendorBuy.unit, vendorOld = age and (age < 0 or age > FP.db.settings.maxAge),
            chosen = line.price, cost = line.cost and line.cost * data.settings.batch}
    end
    return rows
end

local function priceText(amount, old, manual, short, role)
    if amount == nil then return FP.ColorText("--", "warning") end
    local text = FP.Money(amount)
    if short then
        text = text:gsub(" 0c$", ""):gsub(" 0s$", "")
    end
    return FP.ColorText(text .. (old and "*" or manual and "~" or ""), old and "warning" or role or "price")
end

local function quoteAge(price)
    if not price then return FP.ColorText("No buyout price. Scan this recipe at the AH.", "warning") end
    return FP.ColorText(price.source .. " / " .. (price.age and string.format("%.1fh old", price.age / 3600) or "age unknown") ..
        (price.stale and " / STALE" or ""), price.stale and "warning" or "muted")
end

function FP.ProfessionPriceDetails(data, info, compact)
    if not data then
        if not info then return FP.ColorText("Select a recipe to compare crafting cost, auction and vendor proceeds.", "muted") end
        return FP.ColorText(info.name or "Recipe", "heading") .. "\n\n" .. FP.ColorText(info.learned == false and "This recipe is not learned." or
            "Recipe data is loading or has not been verified for this character.", "warning")
    end
    local r, result, settings = data.recipe, data.result, data.settings
    local lines = { "|cffdfb66b" .. FP.RecipeLabel(r) .. "|r", FP.ColorText(r.professionName or "", "muted"),
        "One craft produces " .. tostring(r.outputCount or "?") .. " item(s).",
        FP.ColorText("Base ingredients; optional reagents excluded.", "muted"), "",
        "Craft cost: " .. priceText(data.cost, data.costOld, data.costManual, false, "cost") ..
            (data.costLimited and " (supply incomplete)" or ""),
        "AH sale / item: " .. priceText(data.output and data.output.unit, data.output and data.output.stale,
            data.output and data.output.source == "Manual"),
        "Vendor sale / item: " .. priceText(data.vendor),
        FP.ColorText("AH price is before fees; vendor has no fees.", "muted") }
    if data.cost and FP.Positive(r.outputCount) and r.outputCount > 1 then
        lines[#lines + 1] = "Craft cost / output item: " .. FP.CostText(data.cost / r.outputCount)
    end
    local deHeadline = FP.RecipeDisenchantHeadline(result)
    if deHeadline then lines[#lines + 1] = deHeadline end
    lines[#lines + 1] = ""
    lines[#lines + 1] = FP.Status(result)
    if compact then
        lines[#lines + 1] = result.recommendation or result.reason or "More data needed"
        lines[#lines + 1] = "Vendor profit / craft: " .. FP.ProfitText(result.vendorProfit)
        lines[#lines + 1] = "AH profit, first sale: " .. FP.ProfitText(result.ahFirstProfit)
        lines[#lines + 1] = "AH profit after fees / failures: " .. FP.ProfitText(result.ahRiskProfit)
        local disenchant = FP.RecipeDisenchantDetails(result, true)
        if disenchant then lines[#lines + 1] = ""; lines[#lines + 1] = disenchant end
        lines[#lines + 1] = "See the recipe price panel for fees and materials."
        return table.concat(lines, "\n")
    end
    local recommendation = FP.ProfessionRecommendationDetails(info)
    if recommendation then lines[#lines + 1] = recommendation; lines[#lines + 1] = "" end
    local estimate = FP.FirstSaleEstimate(result)
    lines[#lines + 1] = "Profit / craft (" .. estimate.basis .. "): " .. FP.ProfitText(estimate.profit, data.cost)
    lines[#lines + 1] = "Batch of " .. settings.batch .. " crafts (" .. estimate.basis .. "): " .. FP.ProfitText(estimate.batchProfit)
    lines[#lines + 1] = "Crafting adds over selling materials (" .. estimate.basis .. "): " .. FP.ProfitText(estimate.craftVsRaw)
    lines[#lines + 1] = "Crafts possible from bags: " .. tostring(result.ownedCrafts or 0)
    if r.craftWarning then lines[#lines + 1] = FP.ColorText(r.craftWarning, "warning") end
    if result.sales then
        lines[#lines + 1] = "|cffdfb66b" .. result.recommendation .. "|r"
        lines[#lines + 1] = FP.ColorText(result.saleReason, "muted")
        lines[#lines + 1] = "Vendor profit / craft: " .. FP.ProfitText(result.vendorProfit)
        if result.sales.auctionable then
            lines[#lines + 1] = "AH net / craft, first sale: " .. FP.MoneyText(result.ahFirstNet)
            lines[#lines + 1] = "AH profit, first sale: " .. FP.ProfitText(result.ahFirstProfit)
            lines[#lines + 1] = "AH profit after " .. settings.failedListings .. " failed listing(s): " .. FP.ProfitText(result.ahRiskProfit)
            lines[#lines + 1] = "AH cut: " .. FP.ColorText(string.format("%.1f%%", settings.cut * 100), "cost") ..
                " / " .. FP.DurationName(settings.duration)
            local deposit = result.sales.deposit
            lines[#lines + 1] = "Deposit / craft: " .. FP.CostText(deposit and deposit.perCraft) ..
                (deposit and (" / " .. deposit.source .. (deposit.stale and " / OLD" or "")) or " / quote needed")
            if deposit and deposit.estimated then
                lines[#lines + 1] = "Calculated from live AH quotes and vendor value."
                if deposit.minimumPerCraft < deposit.perCraft then
                    lines[#lines + 1] = "Deposit range / craft: " .. FP.CostText(deposit.minimumPerCraft) .. " to " .. FP.CostText(deposit.perCraft) .. "; failed listings use the higher fee."
                end
            end
            if result.ahAllowance > 0 then
                lines[#lines + 1] = "Other AH loss / craft: " .. FP.CostText(result.ahAllowance)
            end
        end
    end
    local disenchant = FP.RecipeDisenchantDetails(result)
    if disenchant then lines[#lines + 1] = ""; lines[#lines + 1] = disenchant end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "AH output: " .. (r.cannotAuction and "Cannot auction" or quoteAge(data.output))
    lines[#lines + 1] = "|cffdfb66bMaterials / selected batch|r"
    for _, line in ipairs(FP.ProfessionMaterialData(data)) do
        lines[#lines + 1] = FP.ItemLabel(line.itemID, FP.ColorText(line.needed .. "x " .. FP.ItemName(line.itemID), "heading")) .. " / bags " .. line.owned ..
            " / buy " .. FP.ColorText(line.missing, line.missing > 0 and "warning" or "positive")
        lines[#lines + 1] = "AH / item: " .. priceText(line.ah and line.ah.unit, line.ah and line.ah.stale, line.ah and line.ah.source == "Manual")
        lines[#lines + 1] = "Vendor sells to you / item: " .. priceText(line.vendorBuy, line.vendorOld, false, false, "cost")
        lines[#lines + 1] = "Vendor pays you / item: " .. priceText(line.vendorSell)
        lines[#lines + 1] = FP.CostText(line.cost) .. " batch cost / " .. quoteAge(line.chosen)
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "* Old price. ~ Manual price. ! Supply incomplete. -- Unknown. Gathered materials keep their value. AH estimates require a buyer; failed listings are an allowance, not a forecast."
    return table.concat(lines, "\n")
end

local function rememberAnchors(region)
    local anchors = {}
    for i = 1, region:GetNumPoints() do anchors[i] = {region:GetPoint(i)} end
    return anchors
end

local function restoreRow(row)
    if row.ForeverProfitIcon then row.ForeverProfitIcon:Hide() end
    if row.ForeverProfitCost then row.ForeverProfitCost:Hide() end
    if row.foreverProfitAnchors then
        row.Label:ClearAllPoints()
        for _, point in ipairs(row.foreverProfitAnchors) do row.Label:SetPoint(unpack(point)) end
        row.Label:SetWidth(row.fpNativeLabelWidth)
        if row.Count and row.fpNativeCountAlpha then row.Count:SetAlpha(row.fpNativeCountAlpha) end
        row.foreverProfitAnchors, row.fpNativeLabelWidth, row.fpNativeCountAlpha = nil, nil, nil
    end
end

function FP.UpdateProfessionPriceRow(row, node)
    if FP.FullScanActive() then restoreRow(row); return end
    local info = recipeInfo(node)
    if not info or not ownProfessionReady() then restoreRow(row); return end
    if not row.Label then return end
    if not row.foreverProfitAnchors then
        row.foreverProfitAnchors = rememberAnchors(row.Label)
        row.fpNativeLabelWidth = row.Label:GetWidth()
        row.fpNativeCountAlpha = row.Count and row.Count:GetAlpha()
    end
    if not row.ForeverProfitIcon then
        row.ForeverProfitIcon = row:CreateTexture(nil, "ARTWORK")
        row.ForeverProfitIcon:SetSize(16, 16); row.ForeverProfitIcon:SetPoint("TOPLEFT", 19, -2)
        row.ForeverProfitIcon:SetTexCoord(.07, .93, .07, .93)
        row.ForeverProfitCost = FP.Label(row, "", 0, -4, 108, "GameFontHighlightSmall")
        row.ForeverProfitCost:SetWordWrap(false); row.ForeverProfitCost:SetJustifyH("RIGHT")
    end
    local recipe = FP.db.recipes[info.recipeID] or FP.db.catalog[info.recipeID]
    row.ForeverProfitIcon:SetTexture(FP.RecipeIcon(recipe, info)); row.ForeverProfitIcon:Show()
    local cost = row.ForeverProfitCost
    cost:SetText(FP.ProfessionRowCostText(FP.ProfessionRowCost(info)))
    cost:SetWidth(120)
    local width = math.min(120, math.max(28, cost:GetStringWidth() + 2))
    local right = row.LockedIcon and row.LockedIcon:IsShown() and row.LockedIcon:GetWidth() + 5 or 4
    cost:ClearAllPoints(); cost:SetPoint("TOPRIGHT", -right, -4); cost:SetWidth(width); cost:Show()
    row.Label:ClearAllPoints(); row.Label:SetPoint("TOPLEFT", 40, -4)
    row.Label:SetWidth(math.max(40, row:GetWidth() - 40 - right - width - 6)); row.Label:SetWordWrap(false)
    if row.Count then row.Count:SetAlpha(0) end
end

local function createDetails(page)
    local panel = CreateFrame("Frame", nil, page, "BackdropTemplate")
    panel:SetSize(390, 570); panel:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", 10, -28)
    panel:SetClampedToScreen(true); panel:EnableMouse(true); panel:SetMovable(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function(self) self:StartMoving() end)
    panel:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    FP.WindowBackground(panel)
    FP.PageTitle(panel, "Forever Profit", "logo", 145)
    panel.detailSurface = FP.Surface(panel, 8, -88, 372, 345)
    FP.Button(panel, "Stock", 194, -8, 52, function() FP.ShowTools("stock") end)
    FP.Button(panel, "History", 250, -8, 60, function() FP.ShowTools("profit") end)
    panel.skillPlan = FP.Button(panel, "Skill plan", 314, -8, 63, function()
        local profession = professionSource()
        FP.OpenProfessionPlans(profession and profession.professionID)
    end)
    panel.skillPlan:SetShown(FP.professionPlans ~= nil)
    FP.Label(panel, "Profit & shopping / guided help", 12, -37, 220, nil, muted)
    panel.guide = FP.NextStepButton(panel, 237, -31, 140)
    panel.mode, panel.crafts = "profit", 1
    panel.tabs = {}
    for i, spec in ipairs({{"Profit", "profit"}, {"Materials", "materials"}, {"Shopping", "shopping"}, {"Checks", "checks"}}) do
        local mode = spec[2]
        panel.tabs[i] = FP.Button(panel, spec[1], 12 + (i - 1) * 93, -59, 88, function()
            panel.mode = mode; panel.scroll:SetVerticalScroll(0); FP.RefreshProfessionPrices()
        end)
    end
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    panel.scroll = scroll
    scroll:SetPoint("TOPLEFT", 12, -94); scroll:SetSize(344, 334)
    panel.content = CreateFrame("Frame", nil, scroll); panel.content:SetSize(344, 334); scroll:SetScrollChild(panel.content)
    panel.details = FP.Label(panel.content, "", 0, 0, 340); panel.details:SetSpacing(3)
    panel.dynamic, panel.textPool, panel.buttonPool = {}, {}, {}
    panel.craftLabel = FP.Label(panel, "Crafts", 12, -447, 45)
    panel.quantity = FP.Entry(panel, 63, -439, 55, "1")
    local function applyCrafts()
        local n = tonumber(panel.quantity:GetText())
        if not FP.Positive(n) then panel.quantity:SetText(tostring(panel.crafts)); return end
        panel.crafts = math.max(1, math.min(1000, math.floor(n)))
        panel.quantity:SetText(tostring(panel.crafts)); FP.RefreshProfessionPrices()
    end
    panel.quantity:SetScript("OnEnterPressed", function(self) applyCrafts(); self:ClearFocus() end)
    panel.quantity:SetScript("OnEditFocusLost", applyCrafts)
    panel.add = FP.Button(panel, "Add to shopping", 131, -439, 246, function()
        applyCrafts()
        local info = page.SchematicForm:GetRecipeInfo()
        if info and FP.AddToPlan(info.recipeID, panel.crafts) then panel.mode = "shopping"; FP.RefreshProfessionPrices() end
    end)
    panel.scan = FP.Button(panel, "Scan recipe", 12, -475, 117, function()
        local info = page.SchematicForm:GetRecipeInfo()
        if info then FP.StartTargetScan("recipes", info.recipeID) end
        FP.RefreshProfessionPrices()
    end)
    panel.prices = FP.Button(panel, "Item prices", 135, -475, 117, function()
        local info = page.SchematicForm:GetRecipeInfo()
        local data = FP.ProfessionPriceData(info)
        if not data then return end
        local items = {}
        if data.recipe.outputID then items[#items + 1] = data.recipe.outputID end
        for _, reagent in ipairs(data.recipe.reagents or {}) do items[#items + 1] = reagent.itemID end
        FP.ShowPriceEditor(items)
    end)
    panel.settings = FP.Button(panel, "Settings", 258, -475, 119, FP.ShowSettings)
    panel.status = FP.Label(panel, "", 12, -513, 365, nil, muted)
    local function resize(height)
        panel:SetHeight(height); panel.scroll:SetHeight(height - 236)
        panel.detailSurface:SetHeight(height - 225)
        for _, spec in ipairs({{panel.craftLabel, 12, 123}, {panel.quantity, 63, 131}, {panel.add, 131, 131},
            {panel.scan, 12, 95}, {panel.prices, 135, 95}, {panel.settings, 258, 95}, {panel.status, 12, 57}}) do
            spec[1]:ClearAllPoints(); spec[1]:SetPoint("TOPLEFT", spec[2], -(height - spec[3]))
        end
    end
    FP.RegisterLayoutPanel(panel, "profession", "Profession details", ProfessionsFrame, resize, 400)
    return panel
end

local function professionList(panel, data)
    local y, textIndex, buttonIndex = 0, 0, 0
    local function text(value)
        textIndex = textIndex + 1
        local f = panel.textPool[textIndex]
        if not f then
            f = FP.Label(panel.content, "", 0, 0, 337)
            panel.textPool[textIndex] = f; panel.dynamic[#panel.dynamic + 1] = f
        end
        f:ClearAllPoints(); f:SetPoint("TOPLEFT", 0, -y); f:SetText(value); f:Show()
        y = y + f:GetStringHeight() + 8
    end
    local function button(title, x, width, fn, enabled)
        buttonIndex = buttonIndex + 1
        local b = panel.buttonPool[buttonIndex]
        if not b then
            b = FP.Button(panel.content, "", 0, 0, width)
            panel.buttonPool[buttonIndex] = b; panel.dynamic[#panel.dynamic + 1] = b
        end
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, -y); b:SetWidth(width); b:SetText(title)
        b:SetScript("OnClick", fn); b:SetEnabled(enabled ~= false); b:Show()
    end
    if panel.mode == "materials" then
        text("|cffdfb66b" .. (data and FP.RecipeLabel(data.recipe) or "Select a learned recipe") .. "|r")
        text("Quantities for " .. panel.crafts .. " craft(s). Prices below are per item.")
        for _, line in ipairs(FP.ProfessionMaterialData(data)) do
            local id = line.itemID
            text(FP.ItemLabel(id, line.needed .. "x " .. FP.ItemName(id)) .. " / bags " .. line.owned .. " / missing " .. line.missing)
            if line.stock.stored > 0 then text(FP.StockDescription(id)) end
            text("AH: " .. priceText(line.ah and line.ah.unit, line.ah and line.ah.stale, line.ah and line.ah.source == "Manual") ..
                "\nVendor sells to you: " .. priceText(line.vendorBuy, line.vendorOld, false, false, "cost") ..
                "\nVendor pays you: " .. priceText(line.vendorSell) ..
                "\nCrafting cost: " .. FP.CostText(line.cost) .. " / " .. (line.chosen and line.chosen.source or "Unknown"))
            button("Find missing", 0, 160, function()
                local current = FP.ProfessionPriceData(FP.nativeProfessionPage.SchematicForm:GetRecipeInfo(), panel.crafts)
                for _, row in ipairs(FP.ProfessionMaterialData(current)) do
                    if row.itemID == id and row.missing > 0 then FP.FindOnAH(id, row.missing); break end
                end
            end, FP.ahOpen and line.missing > 0)
            button("Edit price", 174, 160, function() FP.ShowPriceEditor({id}) end)
            y = y + 38
        end
    elseif panel.mode == "checks" then
        text("|cffdfb66bProfit checks for this profession|r\nSale and estimated disenchant profit, using your craft quantity and AH fees. Ranked by the best estimate. Failures are compared in recipe details.")
        button(panel.profitableOnly and "Profitable only: on" or "Profitable only: off", 0, 334, function()
            panel.profitableOnly = not panel.profitableOnly; FP.RefreshProfessionPrices()
        end)
        y = y + 38
        if not data then text("Select a learned recipe to choose its profession.") end
        local rows = {}
        for _, recipe in pairs(FP.db.recipes) do
            if data and recipe.professionID == data.recipe.professionID and FP.IsRecipeAvailable(recipe) then
                local info = {recipeID = recipe.id, learned = true}
                local result = FP.ProfessionPriceData(info, panel.crafts).result
                if not panel.profitableOnly or FP.IsPositiveRecipeEstimate(result) then rows[#rows + 1] = result end
            end
        end
        table.sort(rows, function(a, b)
            local aProfit, bProfit = FP.RecipeRankingProfit(a) or -math.huge, FP.RecipeRankingProfit(b) or -math.huge
            if aProfit ~= bProfit then return aProfit > bProfit end
            return a.recipe.name < b.recipe.name
        end)
        if data and #rows == 0 then text("No recipes match this profit check. Scan prices or turn the filter off to see missing data.") end
        for _, result in ipairs(rows) do
            local id = result.recipe.id
            local estimate = FP.FirstSaleEstimate(result)
            text(FP.RecipeLabel(result.recipe) .. "\nProfit / craft: " .. FP.ProfitText(estimate.profit) .. " / batch: " .. FP.ProfitText(estimate.batchProfit) ..
                "\n" .. estimate.basis .. " / " .. FP.Status(result))
            if result.disenchant then text(FP.RecipeDisenchantDetails(result, true)) end
            button("Select recipe", 0, 160, function()
                local info = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo, id)
                local page = FP.nativeProfessionPage
                if info and page.SelectRecipe then panel.mode = "profit"; page:SelectRecipe(info); FP.RefreshProfessionPrices() end
            end, FP.nativeProfessionPage.SelectRecipe ~= nil)
            button("Add to shopping", 174, 160, function() FP.AddToPlan(id, panel.crafts) end, FP.CanPlan(result.recipe))
            y = y + 38
        end
    else
        local list = FP.BuildShoppingList()
        text("|cffdfb66bShared shopping list|r\nAll planned recipes; shared materials and stored stock counted once.")
        local craft = FP.ShoppingCraftState(list)
        button(craft.label, 0, 160, function() FP.CraftShoppingNext(craft) end, craft.enabled)
        button("Craft queue", 174, 160, function() FP.ShowTools("queue") end)
        y = y + 38
        text(craft.message)
        if #list.recipes == 0 and not list.hasBrowserMaterials then text("Select a recipe, choose crafts and click Add to shopping.") end
        for _, plan in ipairs(list.shoppingRecipes) do
            local source = plan.browserKey and FP.ShoppingRecipeSource(plan) or FP.CrafterName(plan.owner)
            text(FP.RecipeLabel(plan.recipe) .. " / " .. plan.crafts .. " crafts / " .. source)
            if plan.browserKey then text(FP.ShoppingRecipeMaterials(plan)) end
            button("-", 0, 40, function() FP.ChangeShoppingRecipe(plan, -1) end)
            button("+", 48, 40, function() FP.ChangeShoppingRecipe(plan, 1) end, plan.crafts < 1000)
            button("Remove", 100, 112, function() FP.ChangeShoppingRecipe(plan) end)
            y = y + 34
        end
        if list.conversionSavings and list.complete and list.fresh then
            text("With conversions: " .. FP.CostText(list.total - list.conversionSavings))
        else
            text("Missing materials: " .. (list.complete and FP.CostText(list.total) or "Incomplete prices") .. (list.fresh and "" or " / old prices"))
        end
        for _, row in ipairs(list.rows) do
            local id = row.itemID
            local status, done = FP.ShoppingRowStatus(row)
            local name = FP.ItemLabel(id, (done and "|cff71d99b[Done]|r " or "") .. FP.ItemName(id))
            if row.conversion then
                text(name .. "\nDirect purchase   " .. row.missing .. "x   " .. FP.CostText(row.cost) .. "\n" .. FP.EssenceShoppingText(row))
            else
                text(name .. "\nNeed " .. row.needed .. " / have " .. row.owned .. " / buy " .. row.missing ..
                    "\n" .. status .. " / cost " .. FP.CostText(row.cost))
            end
            if row.stored > 0 or (row.incoming or 0) > 0 then text(FP.StockDescription(id)) end
            button(row.conversion and "Compare essences" or "Find missing", 0, 160, function() FP.FindShoppingItem(id) end, FP.ahOpen and row.missing > 0)
            button("Edit price", 174, 160, function() FP.ShowPriceEditor({id}) end)
            y = y + 38
        end
    end
    panel.content:SetHeight(math.max(334, y))
end

local function profitableRecipes()
    local matches, ids, settings = {}, {}, singleCraftSettings()
    local page = FP.nativeProfessionPage
    local profession = page and page.professionInfo
    local rootID = profession and (FP.Positive(profession.parentProfessionID) and profession.parentProfessionID or profession.professionID)
    for id, recipe in pairs(FP.db.recipes) do
        if (not rootID or recipe.professionID == rootID) and FP.IsRecipeAvailable(recipe) and
            FP.IsPositiveRecipeEstimate(FP.CalculateRecipe(recipe, FP.GetPrice, settings, FP.BagCount)) then
            matches[id] = true; ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return matches, "on:" .. table.concat(ids, ",")
end

local function professionFilterActive(page)
    return page and page:IsVisible() and FP.db.settings.professionProfitableOnly and ownProfessionReady()
end

-- Cull only the newly built display tree. Blizzard's recipe/search filters and our
-- learned-recipe database remain intact, including recipes needed by AH scans.
function FP.FilterProfessionRecipeTree(provider, matches)
    local function prune(parent)
        local count, children = 0, parent:GetNodes()
        for i = #children, 1, -1 do
            local node = children[i]
            local data, kept = node:GetData(), 0
            if data.recipeInfo then
                local info = recipeInfo(node)
                if info and info.learned == true and matches[info.recipeID] then kept = 1 end
            elseif data.categoryInfo then kept = prune(node)
            elseif not data.isDivider then kept = nil end -- Retain padding within nonempty categories.
            if kept == 0 then parent:Remove(node, true)
            elseif kept then count = count + kept end
        end
        return count
    end
    if prune(provider:GetRootNode()) == 0 then provider:Flush() else provider:Invalidate() end
    return provider
end

local function updateProfitSelection(page)
    if not professionFilterActive(page) then return end
    local current, first, found = page.SchematicForm:GetRecipeInfo()
    local provider = page.RecipeList.ScrollBox:GetDataProvider()
    if provider then
        for _, node in provider:EnumerateEntireRange() do
            local info = recipeInfo(node)
            if info then
                first = first or info
                if current and current.recipeID == info.recipeID then found = true end
            end
        end
    end
    if not found then
        if first then page:SelectRecipe(first)
        else
            page.RecipeList:ClearSelectedRecipe()
            page.SchematicForm:Init(nil)
            if page.ValidateControls then page:ValidateControls() end
        end
    end
end

function FP.SetProfessionProfitable(enabled)
    FP.db.settings.professionProfitableOnly = enabled == true
    FP.RefreshProfessionPrices()
end

function FP.AttachProfessionProfitFilter(page)
    if not Professions or type(Professions.GenerateCraftingDataProvider) ~= "function" or
        not page.Init or not page.RecipeList.ScrollBox.GetDataProvider then return end
    if not FP.professionProfitHooked then
        FP.professionProfitHooked = true
        local generate = Professions.GenerateCraftingDataProvider
        Professions.GenerateCraftingDataProvider = function(...)
            local provider = generate(...)
            local current = FP.nativeProfessionPage
            if current and current.professionInfo and current.professionInfo.professionID == select(1, ...) then
                if FP.FullScanActive() then
                    -- Blizzard can rebuild its tree independently of our refresh
                    -- timer. Reuse the last filter without repricing the book.
                    if professionFilterActive(current) and current.fpProfitableRecipes then
                        FP.FilterProfessionRecipeTree(provider, current.fpProfitableRecipes)
                    end
                    current.fpProfitSignature, current.fpSkillSignature = nil, nil
                    FP.professionRefreshDeferred = true
                    return provider
                end
                FP.ResetProfessionRowCosts()
                if professionFilterActive(current) then
                    current.fpProfitableRecipes, current.fpProfitSignature = profitableRecipes()
                    FP.FilterProfessionRecipeTree(provider, current.fpProfitableRecipes)
                else current.fpProfitSignature = "off" end
                FP.AddProfessionRecommendations(current, provider, select(1, ...), select(4, ...))
            end
            return provider
        end
    end
    local list, scroll = page.RecipeList, page.RecipeList.ScrollBox
    local check = CreateFrame("CheckButton", nil, list, "UICheckButtonTemplate")
    list.ForeverProfitFilter = check
    check:SetPoint("TOPLEFT", 8, -30); check:SetSize(26, 26)
    check:SetHitRectInsets(0, -125, 0, 0)
    check.label = FP.Label(check, "Profitable", 28, -7, 125)
    list.ForeverProfitCostHeader = FP.Label(list, "Craft cost", 0, 0, 86, "GameFontNormalSmall", gold)
    list.ForeverProfitCostHeader:ClearAllPoints(); list.ForeverProfitCostHeader:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -4, 24)
    list.ForeverProfitCostHeader:SetJustifyH("RIGHT")
    check:SetScript("OnClick", function(self) FP.SetProfessionProfitable(self:GetChecked()) end)
    check:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, "Show profitable recipes",
            "Positive first-sale AH, vendor or estimated craft-to-disenchant profit for one craft, after AH fees.\nDisenchant yields vary; an enchanter is needed. Lost deposits are compared separately.\nMissing, old or insufficient material prices are excluded. Combines with the other recipe filters.")
    end)
    check:SetScript("OnLeave", FP.SuiteUI.hideTooltip)
    page.fpRecipeAnchors = rememberAnchors(scroll)
    page.fpNoResultsText = list.NoResultsText and list.NoResultsText:GetText()
    if not FP.db.settings.professionProfitableOnly then page.fpProfitSignature = "off" end
    hooksecurefunc(page, "Init", function()
        if page.fpSourceRefreshing then return end
        page.fpProfitSelecting = true
        updateProfitSelection(page)
        page.fpProfitSelecting = nil
        FP.QueueProfessionRefresh()
    end)
    local dropdown = list.FilterDropdown
    if dropdown and Menu and Menu.ModifyMenu then
        Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", function(owner, root)
            if owner == dropdown and ownProfessionReady() then
                root:CreateCheckbox("Profitable", function() return FP.db.settings.professionProfitableOnly end,
                    function() FP.SetProfessionProfitable(not FP.db.settings.professionProfitableOnly) end)
            end
        end)
    end
    if dropdown and dropdown.SetDefaultCallback and dropdown.SetIsDefaultCallback then
        dropdown:SetDefaultCallback(function()
            if ownProfessionReady() then FP.db.settings.professionProfitableOnly = false end
            Professions.SetDefaultFilters()
            FP.RefreshProfessionPrices()
        end)
        dropdown:SetIsDefaultCallback(function()
            return (not ownProfessionReady() or not FP.db.settings.professionProfitableOnly) and Professions.IsUsingDefaultFilters()
        end)
    end
end

local function refreshProfessionFilter(page, own)
    local list, check = page.RecipeList, page.RecipeList.ForeverProfitFilter
    if not check then return end
    check:SetShown(own); check:SetChecked(FP.db.settings.professionProfitableOnly)
    list.ForeverProfitCostHeader:SetShown(own)
    if page.fpFilterOwn ~= own then
        page.fpFilterOwn = own
        local scroll = list.ScrollBox
        scroll:ClearAllPoints()
        for _, anchor in ipairs(page.fpRecipeAnchors) do
            local point = {}; for i, v in ipairs(anchor) do point[i] = v end
            if own and point[1]:find("TOP", 1, true) then
                local y = #point >= 5 and 5 or 3
                point[y] = point[y] - 26
            end
            scroll:SetPoint(unpack(point))
        end
    end
    if list.NoResultsText then
        list.NoResultsText:SetText(professionFilterActive(page) and
            "No profitable recipes match. Scan prices or turn off Profitable." or page.fpNoResultsText)
    end
    local signature = "off"
    if professionFilterActive(page) then local matches; matches, signature = profitableRecipes() end
    if signature ~= page.fpProfitSignature and page.professionInfo then
        page.fpProfitSignature = signature
        page.fpProfitRebuilding = true
        page:Init(page.professionInfo)
        page.fpProfitRebuilding = nil
    end
end

function FP.RefreshProfessionPrices()
    local page = FP.nativeProfessionPage
    if not page or not page:IsVisible() or not FP.db or page.fpProfitRebuilding or page.fpProfitSelecting or page.fpSourceRefreshing then return end
    local own = ownProfessionReady()
    if FP.FullScanActive() then
        FP.professionRefreshDeferred = true
        if not own then
            FP.LayoutSetShown(page.ForeverProfitDetails, false)
            if FP.UpdateInlineProfessionLayout then FP.UpdateInlineProfessionLayout(page, false) end
            return
        end
        local message = FP.ColorText("Profession updates paused during the full AH scan.", "warning") ..
            "\n" .. FP.ColorText("Recipe reading and prices resume automatically when it finishes or is cancelled.", "muted")
        local panel, inline = page.ForeverProfitDetails, page.ForeverProfitInline
        if panel then
            if not page.fpFullScanPaused then panel.scroll:SetVerticalScroll(0) end
            for _, widget in ipairs(panel.dynamic) do widget:Hide() end
            panel.details:SetText(message); panel.details:Show(); panel.status:SetText(FP.scanner.message)
            panel.add:SetEnabled(false); panel.scan:SetEnabled(false); panel.prices:SetEnabled(false)
        end
        if inline then
            if not page.fpFullScanPaused then inline.scroll:SetVerticalScroll(0) end
            inline.recipeID = nil; inline.title:SetText("Full AH scan in progress")
            inline.icon:SetTexture(134400); inline.details:SetText(message)
            inline.add:SetEnabled(false); inline.scan:SetEnabled(false)
        end
        page.fpFullScanPaused = true
        return
    end
    page.fpFullScanPaused = nil
    FP.ResetProfessionRowCosts()
    -- Do not rebuild a native list against the previous player's context while
    -- Blizzard is changing sources; restore only our own overlays and anchors.
    if FP.ProfessionDataChanging() then
        FP.LayoutSetShown(page.ForeverProfitDetails, false)
        if FP.UpdateInlineProfessionLayout then FP.UpdateInlineProfessionLayout(page, false) end
        if page.RecipeList.ForeverProfitFilter then page.RecipeList.ForeverProfitFilter:Hide() end
        if page.RecipeList.ForeverProfitCostHeader then page.RecipeList.ForeverProfitCostHeader:Hide() end
        page.RecipeList.ScrollBox:ForEachFrame(function(row) restoreRow(row) end)
        return
    end
    local _, source = professionSource()
    if source and page.fpProfessionSource and source ~= page.fpProfessionSource then
        FP.LayoutSetShown(page.ForeverProfitDetails, false)
        if FP.UpdateInlineProfessionLayout then FP.UpdateInlineProfessionLayout(page, false) end
        FP.QueueProfessionRefresh()
        return
    end
    refreshProfessionFilter(page, own)
    FP.RefreshProfessionRecommendations(page)
    local inline = FP.UpdateInlineProfessionLayout and FP.UpdateInlineProfessionLayout(page, own)
    FP.LayoutSetShown(page.ForeverProfitDetails, own and (not inline or page.ForeverProfitInline.toolsOpen))
    local scroll = page.RecipeList.ScrollBox
    if own ~= page.foreverProfitOwn then
        page.foreverProfitOwn = own
        scroll:GetView():ClearElementExtentData(); scroll:FullUpdate()
    end
    scroll:ForEachFrame(FP.UpdateProfessionPriceRow)
    if not own then return end
    local info = page.SchematicForm:GetRecipeInfo()
    local data = FP.ProfessionPriceData(info, page.ForeverProfitDetails.crafts)
    local panel = page.ForeverProfitDetails
    if panel:IsVisible() then
        for _, widget in ipairs(panel.dynamic) do widget:Hide() end
        panel.details:SetText(FP.ProfessionPriceDetails(data, info))
        panel.details:SetShown(panel.mode == "profit")
        panel.content:SetHeight(math.max(334, panel.details:GetStringHeight() + 12))
        if panel.mode ~= "profit" then professionList(panel, data) end
        panel.prices:SetEnabled(data ~= nil)
        panel.add:SetEnabled(data ~= nil and FP.CanPlan(data.recipe))
        panel.scan:SetEnabled(data ~= nil and FP.ahOpen and not FP.scanner.job)
        panel.status:SetText(FP.ahOpen and FP.scanner.message or "Cached prices. Visit the AH to scan or find items.\n* Old  ~ Manual  -- Unknown")
    end
    if FP.RefreshInlineProfession then FP.RefreshInlineProfession(page, data, info) end
end

function FP.AttachProfessionUI()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if not FP.db or not page then return false end
    if FP.nativeProfessionPage == page then return true end
    if FP.Call(InCombatLockdown) then return false end
    local scroll = page.RecipeList and page.RecipeList.ScrollBox
    local view = scroll and scroll.GetView and scroll:GetView()
    if not view or not view.GetElementExtentCalculator or not view.SetElementExtentCalculator or
        not ScrollUtil or not ScrollUtil.AddInitializedFrameCallback or not page.SchematicForm or
        not page.SchematicForm.GetRecipeInfo or not page.SchematicForm.Init then return false end
    local originalExtent = view:GetElementExtentCalculator()
    if type(originalExtent) ~= "function" then return false end

    FP.nativeProfessionPage = page
    page.ForeverProfitDetails = createDetails(page)
    FP.AttachProfessionProfitFilter(page)
    -- Use the public post-initialization hook: rows are recycled when scrolling/filtering.
    ScrollUtil.AddInitializedFrameCallback(scroll, function(_, row, node)
        FP.UpdateProfessionPriceRow(row, node)
    end, page)
    hooksecurefunc(page.SchematicForm, "Init", FP.QueueProfessionRefresh)
    if ProfessionsFrame.SetProfessionInfo then hooksecurefunc(ProfessionsFrame, "SetProfessionInfo", FP.QueueProfessionRefresh) end
    page:HookScript("OnShow", FP.QueueProfessionRefresh)
    page:HookScript("OnHide", function()
        FP.LayoutSetShown(page.ForeverProfitDetails, false)
        if FP.UpdateInlineProfessionLayout then FP.UpdateInlineProfessionLayout(page, false) end
    end)
    scroll:FullUpdate()
    FP.QueueProfessionRefresh()
    return true
end
