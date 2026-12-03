local _, FP = ...
local gold = FP.Palette.heading

local function points(frame)
    local out = {}; for i = 1, frame:GetNumPoints() do out[i] = {frame:GetPoint(i)} end; return out
end
local function same(left, right)
    if not left or not right or #left ~= #right then return false end
    for i, p in ipairs(left) do
        if #p ~= #right[i] then return false end
        for j, value in ipairs(p) do if value ~= right[i][j] then return false end end
    end
    return true
end
local function anchor(frame, list)
    frame:ClearAllPoints(); for _, p in ipairs(list) do frame:SetPoint(unpack(p)) end
end
local function usable(page)
    return page == FP.nativeProfessionPage and page:IsVisible() and not FP.ForeignProfessionOpen() and not FP.ProfessionDataChanging()
end

function FP.InlineProfessionText(data, info)
    if not data then return FP.ProfessionPriceDetails(nil, info) end
    local r, result, batch = data.recipe, data.result, data.settings.batch
    local estimate = FP.FirstSaleEstimate(result)
    local lines = {
        FP.ColorText(batch, "price") .. " craft(s) / " .. FP.ColorText((r.outputCount or 0) * batch, "price") .. " output item(s)",
        "Craft cost / craft: " .. FP.CostText(data.cost),
        "Total materials: " .. FP.CostText(data.cost and data.cost * batch),
        "Profit / craft: " .. FP.ProfitText(estimate.profit, data.cost),
        "Total profit: " .. FP.ProfitText(estimate.batchProfit) .. " / " .. FP.ColorText(estimate.basis, "muted"),
        "", "|cffdfb66bMaterials for this quantity|r"}
    local deHeadline = FP.RecipeDisenchantHeadline(result)
    if deHeadline then table.insert(lines, 6, deHeadline) end
    local recommendation = FP.ProfessionRecommendationDetails(info)
    if recommendation then table.insert(lines, #lines, recommendation .. "\n") end
    for _, material in ipairs(FP.ProfessionMaterialData(data)) do
        local unit = material.cost and material.needed > 0 and material.cost / material.needed
        lines[#lines + 1] = FP.ItemLabel(material.itemID, FP.ColorText(material.needed .. "x " .. FP.ItemName(material.itemID), "heading"))
        lines[#lines + 1] = "Each (avg): " .. FP.CostText(unit) .. " / total: " .. FP.CostText(material.cost)
        lines[#lines + 1] = FP.ColorText(material.chosen and material.chosen.source or "Price unknown", material.chosen and "muted" or "warning") ..
            " / bags " .. FP.ColorText(material.owned, "price") .. " / missing " .. FP.ColorText(material.missing, material.missing > 0 and "warning" or "positive")
        if (material.stock.stored or 0) > 0 or (material.stock.incoming or 0) > 0 then lines[#lines + 1] = FP.StockDescription(material.itemID) end
        lines[#lines + 1] = "AH / item: " .. FP.MoneyText(material.ah and material.ah.unit)
        lines[#lines + 1] = "Vendor buy: " .. FP.CostText(material.vendorBuy) .. " / sell: " .. FP.MoneyText(material.vendorSell)
        if material.chosen and material.chosen.stale then lines[#lines + 1] = "|cfff0bd70Old material price; scan before relying on this estimate.|r" end
        lines[#lines + 1] = ""
    end
    lines[#lines + 1] = "|cffdfb66bSelling the output|r"
    lines[#lines + 1] = "AH sale / item: " .. FP.MoneyText(data.output and data.output.unit)
    lines[#lines + 1] = "Vendor sale / item: " .. FP.MoneyText(data.vendor)
    lines[#lines + 1] = "AH profit / craft, first sale: " .. FP.ProfitText(result.ahFirstProfit)
    lines[#lines + 1] = "Vendor profit / craft: " .. FP.ProfitText(result.vendorProfit)
    lines[#lines + 1] = "AH profit after failures: " .. FP.ProfitText(result.ahRiskProfit)
    lines[#lines + 1] = "AH cut: " .. FP.ColorText(string.format("%.1f%%", data.settings.cut * 100), "cost")
    local deposit = result.sales and result.sales.deposit
    lines[#lines + 1] = "Deposit / batch: " .. FP.CostText(deposit and deposit.perCraft and deposit.perCraft * batch)
    lines[#lines + 1] = FP.ColorText(result.saleReason or result.reason or "", result.complete and "muted" or "warning")
    local disenchant = FP.RecipeDisenchantDetails(result)
    if disenchant then lines[#lines + 1] = ""; lines[#lines + 1] = disenchant end
    lines[#lines + 1] = ""
    lines[#lines + 1] = FP.ColorText("Base ingredients only. Owned materials retain their replacement value. Unit costs average the selected quantity's price bands.", "muted")
    if data.costOld or (data.output and data.output.stale) then lines[#lines + 1] = "|cfff0bd70Some prices are old. Scan this recipe to refresh them.|r" end
    if data.costLimited then lines[#lines + 1] = "|cfff0bd70Scanned material supply is incomplete; totals are estimates.|r" end
    if r.craftWarning then lines[#lines + 1] = FP.ColorText(r.craftWarning, "warning") end
    return table.concat(lines, "\n")
end

local function create(page)
    local f = CreateFrame("Frame", nil, page); page.ForeverProfitInline = f
    f.view = "costs"; f:SetFrameLevel(page.SchematicForm:GetFrameLevel() + 10)
    f.native = FP.TabButton(f, "Crafting", 0, 0, 106, function() f.view = "native"; FP.RefreshProfessionPrices() end)
    f.costs = FP.TabButton(f, "Costs & profit", 111, 0, 142, function() f.view = "costs"; FP.RefreshProfessionPrices() end)
    f.enchant = FP.Button(f, "Enchant quantity", 205, 0, 150, function()
        FP.ShowEnchantQueue(page, f.quantity:GetText())
    end)
    f.enchant:Hide()
    f.body = CreateFrame("Frame", nil, f, "BackdropTemplate"); f.body:SetPoint("TOPLEFT", 0, -30)
    f.body:EnableMouse(true); FP.Background(f.body)
    f.icon = f.body:CreateTexture(nil, "ARTWORK"); f.icon:SetSize(28, 28); f.icon:SetPoint("TOPLEFT", 10, -9); f.icon:SetTexCoord(.07, .93, .07, .93)
    f.title = FP.Label(f.body, "", 46, -12, 280, "GameFontNormal", gold)
    f.scroll = CreateFrame("ScrollFrame", nil, f.body, "UIPanelScrollFrameTemplate"); f.scroll:SetPoint("TOPLEFT", 10, -48)
    f.content = CreateFrame("Frame", nil, f.scroll); f.scroll:SetScrollChild(f.content)
    f.details = FP.Label(f.content, "", 0, 0, 300); f.details:SetSpacing(3)
    f.quantityLabel = FP.Label(f.body, "Crafts", 10, 0, 44)
    f.quantity = FP.Entry(f.body, 60, 0, 60, "1")
    local function quantity()
        if not usable(page) then return end
        local n = tonumber(f.quantity:GetText())
        if not FP.Positive(n) or n ~= math.floor(n) or n > 1000 then
            f.message:SetText(FP.ColorText("Enter 1 to 1000 whole crafts.", "warning")); return
        end
        local panel = page.ForeverProfitDetails
        if panel.crafts ~= n then
            panel.crafts = n; panel.quantity:SetText(tostring(n))
            local info = page.SchematicForm:GetRecipeInfo()
            if panel:IsVisible() then FP.RefreshProfessionPrices()
            else FP.RefreshInlineProfession(page, FP.ProfessionPriceData(info, n), info) end
        end
        f.message:SetText(""); return n
    end
    f.quantity:SetScript("OnTextChanged", function() if not f.syncingQuantity then quantity() end end)
    f.quantity:SetScript("OnEnterPressed", function(self) quantity(); self:ClearFocus() end)
    f.add = FP.Button(f.body, "Add to shopping", 128, 0, 215, function()
        local count = quantity(); if not count then return end
        local current = page.SchematicForm:GetRecipeInfo()
        if current and FP.AddToPlan(current.recipeID, count) then f.message:SetText(FP.ColorText("Added " .. count .. " crafts to shopping.", "positive")) end
    end)
    f.scan = FP.Button(f.body, "Scan recipe", 10, 0, 103, function()
        if not usable(page) then return end
        local info = page.SchematicForm:GetRecipeInfo(); if info then FP.StartTargetScan("recipes", info.recipeID) end
    end)
    f.shopping = FP.Button(f.body, "Shopping", 119, 0, 103, function() FP.ShowWindow("shopping") end)
    f.tools = FP.Button(f.body, "More tools", 228, 0, 115, function()
        f.toolsOpen = not f.toolsOpen; FP.RefreshProfessionPrices()
    end)
    f.message = FP.Label(f.body, "", 10, 0, 330, nil, {.67, .71, .75})
    return f
end

function FP.UpdateInlineProfessionLayout(page, own)
    local form, f = page.SchematicForm, page.ForeverProfitInline
    if not own or not page:IsVisible() then
        if f then f:Hide() end
        if not FP.Call(InCombatLockdown) and page.fpInlineOriginal then
            if same(points(form), page.fpInlineApplied) then anchor(form, page.fpInlineOriginal) end
            if form:GetHeight() == page.fpInlineHeight then form:SetHeight(page.fpInlineOriginalHeight) end
            page.fpInlineOriginal, page.fpInlineApplied = nil, nil
            page.fpInlineOriginalHeight, page.fpInlineHeight = nil, nil
        end
        return false
    end
    -- The native Create button supplies a reliable bottom boundary. Other
    -- profession-window implementations retain the existing movable panel.
    if not page.CreateButton or FP.Call(InCombatLockdown) then return f and f:IsVisible() or false end
    if not f then f = create(page) end
    local current = points(form)
    if not same(current, page.fpInlineApplied) then
        page.fpInlineOriginal = current
        local shifted = {}
        for i, p in ipairs(current) do
            shifted[i] = {}; for j, v in ipairs(p) do shifted[i][j] = v end
            local y = #p >= 5 and 5 or 3; shifted[i][y] = shifted[i][y] - 30
        end
        anchor(form, shifted); page.fpInlineApplied = shifted
    end
    f:ClearAllPoints(); f:SetPoint("TOPLEFT", form, "TOPLEFT", 0, 30)
    local top, bottom = FP.FrameBounds(form), FP.FrameBounds(page.CreateButton)
    local scale = form:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local height = top and bottom and ((bottom.y - top.y) / scale + 22) or 440
    height = math.max(280, height)
    local width = math.max(300, form:GetWidth())
    f:SetSize(width, height); f.body:SetSize(width, height - 30)
    local bodyHeight = height - 30
    if form:GetHeight() ~= page.fpInlineHeight then page.fpInlineOriginalHeight = form:GetHeight() end
    form:SetHeight(bodyHeight); page.fpInlineHeight = bodyHeight
    f.title:SetWidth(width - 58)
    f.scroll:SetSize(width - 38, bodyHeight - 158); f.content:SetWidth(width - 38); f.details:SetWidth(width - 43)
    for _, spec in ipairs({{f.quantityLabel,10,94},{f.quantity,60,102},{f.add,128,102},
        {f.scan,10,68},{f.shopping,119,68},{f.tools,228,68},{f.message,10,33}}) do
        spec[1]:ClearAllPoints(); spec[1]:SetPoint("TOPLEFT", spec[2], -(bodyHeight - spec[3]))
    end
    f.add:SetWidth(width - 138); f.tools:SetWidth(width - 238); f.message:SetWidth(width - 20)
    f:Show(); return true
end

function FP.RefreshInlineProfession(page, data, info)
    local f = page.ForeverProfitInline
    if not f or not f:IsVisible() then return end
    local id = info and info.recipeID
    local enchant = FP.IsRepeatEnchantRecipe(page) == true
    f.enchant:SetShown(enchant)
    f.native:SetWidth(enchant and 80 or 106);f.native.caption:SetWidth(enchant and 68 or 82)
    f.costs:ClearAllPoints();f.costs:SetPoint("TOPLEFT", enchant and 85 or 111, 0)
    f.costs:SetWidth(enchant and 115 or 142);f.costs.caption:SetWidth(enchant and 103 or 118)
    f.enchant:SetWidth(math.max(95, f:GetWidth() - 205))
    f.enchant:SetText(f:GetWidth() < 340 and "Enchant qty" or "Enchant quantity")
    if id ~= f.recipeID then
        f.recipeID, f.view = id, "costs"; f.scroll:SetVerticalScroll(0); f.message:SetText("")
        f.syncingQuantity = true
        f.quantity:SetText(tostring(page.ForeverProfitDetails.crafts))
        f.syncingQuantity = nil
    end
    f.native:SetSelected(f.view == "native"); f.costs:SetSelected(f.view == "costs"); f.body:SetShown(f.view == "costs")
    f.title:SetText(info and info.name or "Select a recipe")
    f.icon:SetTexture(FP.RecipeIcon(data and data.recipe, info))
    f.details:SetText(FP.InlineProfessionText(data, info))
    f.content:SetHeight(math.max(f.scroll:GetHeight(), f.details:GetStringHeight() + 12))
    f.add:SetEnabled(data ~= nil and FP.CanPlan(data.recipe)); f.scan:SetEnabled(data ~= nil and FP.ahOpen and not FP.scanner.job)
end
