local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted

function FP.CreateRecipeMarketPanel(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetSize(784, 472); FP.Background(f)
    f.page, f.rows, f.headers, f.actions = 1, {}, {}, {}
    f.mode, f.recipeMarketOnly, f.professionID = "learn", true, parent.professionID
    f.title = FP.PageTitle(f, "Buy recipes", "learning", 320)
    FP.Surface(f, 10, -132, 760, 23, "header")
    FP.Surface(f, 10, -333, 760, 109)
    FP.Label(f, "Compare recipe cost with the profit from crafting", 380, -12, 388, nil, muted):SetJustifyH("RIGHT")
    f.controls = {learn = {}}; local u = f.controls.learn
    u.scan = FP.Button(f, "Scan AH recipes", 12, -38, 152, function()
        if FP.scanner.job then FP.CancelScan() else FP.StartRecipeMarketScan() end
        FP.RefreshRecipeMarketUI()
    end)
    u.profession = FP.Button(f, "Profession", 174, -38, 184, function()
        local professions, index = FP.ProfessionList(), 0
        for i, profession in ipairs(professions) do if profession.id == f.professionID then index = i end end
        f.professionID = professions[index + 1] and professions[index + 1].id or (professions[1] and professions[1].id)
        f.page, f.selected, f.selectedMarketItem = 1, nil, nil; FP.RefreshRecipeMarketUI()
    end)
    FP.Label(f, "Assess crafts", 372, -44, 91)
    u.crafts = FP.Entry(f, 468, -38, 54, tostring(FP.db.settings.recipeAssessmentCrafts or 10))
    local function crafts(self)
        local n = tonumber(self:GetText())
        FP.db.settings.recipeAssessmentCrafts = FP.Finite(n) and math.max(1, math.min(100, math.floor(n))) or 10
        self:SetText(tostring(FP.db.settings.recipeAssessmentCrafts)); self:ClearFocus(); FP.RefreshRecipeMarketUI()
    end
    u.crafts:SetScript("OnEnterPressed", crafts)
    u.crafts:SetScript("OnEditFocusLost", function(self)
        local n = tonumber(self:GetText())
        if n ~= FP.db.settings.recipeAssessmentCrafts then crafts(self) end
    end)
    u.available = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    u.available:SetPoint("TOPLEFT", 540, -37); u.available:SetSize(26, 26)
    u.available:SetHitRectInsets(0, -174, 0, 0)
    FP.Label(f, "Available on AH", 570, -44, 194)
    u.available:SetScript("OnClick", function(self)
        FP.db.settings.recipeMarketAvailableOnly = self:GetChecked() == true
        f.page, f.selected, f.selectedMarketItem = 1, nil, nil
        f.scroll:SetVerticalScroll(0); FP.RefreshRecipeMarketUI()
    end)
    f.status = FP.Label(f, "", 12, -73, 756, nil, muted); f.status:SetWordWrap(false)
    f.summary = FP.Label(f, "", 12, -94, 756); f.summary:SetHeight(34)
    local xs, widths = {0, 284, 428, 600}, {274, 134, 162, 156}
    for i = 1, 4 do f.headers[i] = FP.Label(f, "", 12 + xs[i], -137, widths[i], "GameFontNormalSmall", gold) end
    for i = 1, 5 do
        local row = CreateFrame("Button", nil, f)
        row:SetPoint("TOPLEFT", 12, -159 - (i - 1) * 27); row:SetSize(756, 25); row.labels = {}
        row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
        FP.StyleRow(row, i)
        row.icon = FP.CreateItemIcon(row, 21, 1, -1)
        for col = 1, 4 do
            row.labels[col] = FP.Label(row, "", xs[col] + (col == 1 and 27 or 0), 0, widths[col] - (col == 1 and 27 or 0))
            row.labels[col]:SetWordWrap(false)
        end
        row:SetScript("OnClick", function()
            f.selected, f.selectedMarketItem = row.index, row.data.itemID
            f.scroll:SetVerticalScroll(0); FP.RefreshRecipeMarketUI()
        end)
        row:SetScript("OnEnter", function(self)
            if self.data and GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(self.data.itemID); GameTooltip:Show() end
        end)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.rows[i] = row
    end
    local function page(delta)
        f.page, f.selected, f.selectedMarketItem = f.page + delta, nil, nil
        f.scroll:SetVerticalScroll(0); FP.RefreshRecipeMarketUI()
    end
    f.previous = FP.Button(f, "<", 12, -300, 35, function() page(-1) end)
    f.pages = FP.Label(f, "", 57, -307, 67)
    f.next = FP.Button(f, ">", 134, -300, 35, function() page(1) end)
    f.actions[1] = FP.Button(f, "Scan selected recipe", 192, -300, 182, function()
        if f.current then FP.ScanAuctionRecipe(f.current.marketItem) end
    end)
    f.actions[2] = FP.Button(f, "Find recipe on AH", 386, -300, 182, function()
        local row = f.current
        if row then FP.FindOnAH(row.itemID, 1, row.marketItem.itemKey or (row.offer and row.offer.key)) end
    end)
    f.actions[3] = FP.Button(f, "Open native recipe", 580, -300, 182, function()
        if f.current and f.current.recipe then FP.Call(C_TradeSkillUI and C_TradeSkillUI.OpenRecipe, f.current.recipe.id) end
    end)
    f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", 12, -338); f.scroll:SetSize(734, 100)
    f.content = CreateFrame("Frame", nil, f.scroll); f.content:SetSize(734, 100); f.scroll:SetScrollChild(f.content)
    f.details = FP.Label(f.content, "", 0, 0, 730); f.details:SetSpacing(3)
    f.footer = FP.Label(f, "Estimates include the recipe, materials and AH fees. Sales are not guaranteed.", 12, -451, 756, nil, muted)
    return f
end

function FP.RefreshRecipeMarketUI()
    local host = AuctionHouseFrame and AuctionHouseFrame.ForeverProfitRecipeMarket
    local f = host and host.panel
    if not f or not f:IsVisible() or not FP.db or (FP.frame and FP.frame:IsVisible()) then return end
    local profession = FP.ownedProfessions[f.professionID] or FP.ProfessionList()[1]
    f.professionID = profession and profession.id
    local u, crafts = f.controls.learn, FP.db.settings.recipeAssessmentCrafts or 10
    u.profession:SetText(profession and profession.name or "Open a profession first"); u.profession:SetEnabled(profession ~= nil)
    u.scan:SetText(FP.scanner.job and "Cancel scan" or "Scan AH recipes")
    u.scan:SetEnabled(FP.ahOpen and not FP.DealBuyBusy())
    u.available:SetChecked(FP.db.settings.recipeMarketAvailableOnly == true)
    local opportunities, rows, available = FP.AuctionRecipeOpportunities(f.professionID, crafts), {}, 0
    local availableOnly = FP.db.settings.recipeMarketAvailableOnly == true
    for _, row in ipairs(opportunities) do
        if row.availability == 0 then available = available + 1 end
        if not availableOnly or row.availability == 0 then rows[#rows + 1] = row end
    end
    f.data, f.selected = rows, nil
    for index, row in ipairs(rows) do if row.itemID == f.selectedMarketItem then f.selected = index end end
    if not f.selected then f.selectedMarketItem = nil end
    local pages = math.max(1, math.ceil(#rows / 5)); f.page = math.max(1, math.min(f.page, pages))
    f.previous:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages); f.pages:SetText(f.page .. " / " .. pages)
    local headers = {"RECIPE ITEM", "BUY RECIPE", "PROFIT / CRAFT", "AFTER " .. crafts .. " CRAFTS"}
    for i, label in ipairs(f.headers) do label:SetText(headers[i]) end
    for i, button in ipairs(f.rows) do
        local index = (f.page - 1) * 5 + i; local row = rows[index]
        button.index, button.data = index, row; button:SetShown(row ~= nil)
        if row then
            button.icon:SetTexture(FP.ItemIcon(row.itemID))
            FP.PaintRow(button, f.selected == index, i)
            button.labels[1]:SetText(row.marketItem.name or FP.ItemName(row.itemID))
            button.labels[2]:SetText(row.offer and (FP.CostText(row.offer.cost) .. (row.offer.stale and " (old)" or "")) or row.offerState or "Scan price")
            button.labels[3]:SetText(row.quote and row.quote.actionable and FP.ProfitText(row.quote.profit) or "Data needed")
            button.labels[4]:SetText(row.investment and FP.ProfitText(row.investment.afterPurchase) or "--")
        end
    end
    local market = FP.RecipeMarketDB()
    f.summary:SetText((availableOnly and "Showing " or "") .. available .. " available / " .. #opportunities ..
        " unlearned recipes. Available first, then profit after recipe cost.\n" ..
        (market.lastBrowse and ("Listings checked " .. FP.StockTimestamp(market.lastBrowse)) or "Scan AH recipes to discover listings and refresh prices."))
    f.current = rows[f.selected or 0]
    f.details:SetText(f.current and FP.AuctionRecipeDetails(f.current, crafts) or
        (availableOnly and #rows == 0 and "No fresh recipe buyouts found. Scan AH recipes to refresh, or untick Available on AH." or "Select a recipe to compare materials, sale values, requirements and the cost of learning it."))
    f.content:SetHeight(math.max(100, f.details:GetStringHeight() + 12))
    local ready = f.current ~= nil and FP.ahOpen and not FP.DealBuyBusy()
    f.actions[1]:SetEnabled(ready and not FP.scanner.job)
    f.actions[2]:SetEnabled(ready and not FP.Call(InCombatLockdown))
    f.actions[3]:SetEnabled(ready and f.current.recipe ~= nil and not FP.Call(InCombatLockdown))
    f.status:SetText(FP.scanner.message or "")
end
