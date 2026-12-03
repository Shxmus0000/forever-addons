local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted
FP.panels = {}
local function label(parent, text, x, y, width, font, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y); fs:SetWidth(width); fs:SetJustifyH("LEFT"); fs:SetText(text)
    fs:SetTextColor(unpack(color or FP.Palette.body))
    return fs
end
FP.Label = label
function FP.CreateItemIcon(parent, size, x, y)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size); icon:SetPoint("TOPLEFT", x, y); icon:SetTexCoord(.07, .93, .07, .93)
    return icon
end
local function button(parent, text, x, y, width, callback, template)
    local b = CreateFrame("Button", nil, parent, template or "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", x, y); b:SetSize(width, 24); b:SetText(text)
    if callback then b:SetScript("OnClick", callback) end
    return b
end
FP.Button = button
-- Use the client's red/gold button artwork for addon navigation too.
function FP.TabButton(parent, text, x, y, width, callback)
    local b = button(parent, text, x, y, width, callback)
    b:SetHeight(26)
    b.caption = b:GetFontString(); b.caption:SetWidth(width - 24)
    b.caption:SetJustifyH("CENTER"); b.caption:SetWordWrap(false)
    b.SetSelected = function(self, selected)
        self.selected = selected == true
        -- The native template owns its three-piece button art and text.
        -- Adding a whole-button normal texture draws a second button over it.
        if self.selected then self:LockHighlight() else self:UnlockHighlight() end
        self.caption:SetTextColor(unpack(selected and gold or muted))
    end
    b:SetSelected(false)
    FP.DecorateTab(b, text)
    return b
end
local function entry(parent, x, y, width, text)
    local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    edit:SetPoint("TOPLEFT", x, y); edit:SetSize(width, 24); edit:SetAutoFocus(false)
    edit:SetMaxLetters(20); edit:SetText(text or "")
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return edit
end
local function solidBacking(frame, inset)
    -- Native dialog/quest backgrounds contain alpha. A solid layer underneath
    -- keeps world scenery and nameplates from showing through addon windows.
    if not frame.fpOpaqueBackground then
        frame.fpOpaqueBackground = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        frame.fpOpaqueBackground:SetColorTexture(unpack(FP.Theme.window))
    end
    local fill = frame.fpOpaqueBackground
    fill:ClearAllPoints(); fill:SetPoint("TOPLEFT", inset, -inset); fill:SetPoint("BOTTOMRIGHT", -inset, inset)
end
local function background(frame)
    solidBacking(frame, 3)
    frame:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
        insets = {left = 3, right = 3, top = 3, bottom = 3}})
    frame:SetBackdropColor(unpack(FP.Theme.panel)); frame:SetBackdropBorderColor(unpack(FP.Theme.border))
end

function FP.WindowBackground(frame)
    frame.fpWoWWindow = true
    solidBacking(frame, 6)
    frame:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
        insets = {left = 6, right = 6, top = 6, bottom = 6}})
    frame:SetBackdropColor(unpack(FP.Theme.window)); frame:SetBackdropBorderColor(.75, .66, .49, 1)
end

function FP.NextStepButton(parent, x, y, width)
    local b = button(parent, "Next step: guide me", x, y, width)
    b.fpGuided = true
    b:SetScript("OnClick", function() FP.ShowWorkflow() end)
    b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
    b:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, "Turn your crafting plan into gold",
            "Next step guides you through Scan > Buy > Collect > Craft > Sell.\nIt guides AH purchases before sending you to a vendor, then helps you collect and craft.\nStart by adding a recipe to shopping. You stay in control of each purchase and craft.")
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return b
end
local function money(value, cost)
    return FP.ProfitText(value, cost)
end
local function age(price)
    if not price then return FP.ColorText("No buyout price", "warning") end
    local hours = price.age and string.format("%.1fh old", math.max(0, price.age) / 3600) or "age unknown"
    return FP.ColorText(price.source .. " / " .. hours .. (price.stale and " / STALE" or ""), price.stale and "warning" or "muted")
end
local function tooltipItem(frame, itemID)
    if not GameTooltip then return end
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(itemID); GameTooltip:Show()
end
local function dialog(title, width, height, secureDialog)
    local f = CreateFrame("Frame", nil, secureDialog and UIParent or FP.navigationHost or UIParent, "BackdropTemplate")
    f.fpSecureDialog = secureDialog
    f:SetSize(width, height); f:SetPoint("CENTER"); f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true); f:EnableMouse(true); FP.WindowBackground(f)
    f:SetScale(math.min(1, UIParent:GetHeight() / (height + 50)))
    f.title = FP.DialogHeading(f, title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() f:Hide() end)
    f.close = close
    if secureDialog or not FP.navigationHost then FP.RegisterLayoutDialog(f) end
    return f
end
FP.Entry, FP.Background, FP.Dialog = entry, background, dialog

function FP.OpenProfessionsView()
    FP.RefreshProfessions(); FP.ScheduleDiscovery()
    local f = FP.professionsFrame
    if f then f:Show(); FP.PopulateProfessions(f); return end
    f = dialog("This character's professions", 610, 490); FP.professionsFrame = f
    f.rosterSignature = FP.rosterSignature
    label(f, "Recipes are discovered automatically. Open a profession if its data still needs loading.", 18, -51, 566, nil, muted)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -87); scroll:SetSize(562, 326)
    local content = CreateFrame("Frame", nil, scroll); scroll:SetScrollChild(content)
    f.rows, f.content = {}, content
    f.empty = label(content, "No professions are currently available from the client.", 0, 0, 530)
    button(f, "All professions", 18, -435, 150, function()
        FP.professionFilter, FP.selectedID = nil, nil; f:Hide(); FP.ShowWindow("recipes")
    end)
    button(f, "Refresh discovery", 419, -435, 160, function() FP.ScheduleDiscovery() end)
    FP.PopulateProfessions(f)
end

function FP.PopulateProfessions(f)
    local professions = FP.ProfessionList()
    f.rosterSignature = FP.rosterSignature
    f.content:SetSize(562, math.max(326, #professions * 74)); f.empty:SetShown(#professions == 0)
    for index, profession in ipairs(professions) do
        local row = f.rows[index]
        if not row then
            row = CreateFrame("Frame", nil, f.content); row:SetSize(550, 72)
            row:SetPoint("TOPLEFT", 0, -(index - 1) * 74)
            FP.Surface(row, 0, 0, 550, 67, index % 2 == 0 and "stripe" or "inset")
            row.icon = FP.CreateItemIcon(row, 28, 7, -8)
            row.title = label(row, "", 44, -6, 301, "GameFontNormal", gold)
            row.status = label(row, "", 44, -29, 301, nil, muted)
            button(row, "Open", 355, 0, 80, function() if FP.OpenProfession(row.id) then f:Hide() end end)
            button(row, "Show recipes", 443, 0, 106, function()
                FP.professionFilter, FP.selectedID = row.id, nil; FP.ShowWindow("recipes")
            end)
            f.rows[index] = row
        end
        row.id = profession.id; row:Show()
        row.icon:SetTexture(profession.icon and profession.icon ~= 0 and profession.icon or FP.Icons.professions)
        row.title:SetText(profession.name .. "  " .. profession.skill .. " / " .. profession.maxSkill)
    end
    for index = #professions + 1, #f.rows do f.rows[index].id = nil; f.rows[index]:Hide() end
    FP.RenderProfessions()
end

function FP.RenderProfessions()
    local f = FP.professionsFrame
    if not f or not f:IsVisible() then return end
    if f.rosterSignature ~= FP.rosterSignature then FP.PopulateProfessions(f); return end
    for _, row in ipairs(f.rows) do
        local count, pending = 0, 0
        for _, recipe in pairs(FP.db.recipes) do
            if recipe.professionID == row.id and FP.IsRecipeAvailable(recipe) then
                count = count + 1
                if recipe.loading or recipe.pendingItemData then pending = pending + 1 end
            end
        end
        local profession = FP.ownedProfessions[row.id]
        if profession then row.title:SetText(profession.name .. "  " .. profession.skill .. " / " .. profession.maxSkill) end
        local text = not profession and "No longer learned on this character" or
            (count .. " learned recipes verified" .. (pending > 0 and (" / " .. pending .. " still loading") or ""))
        if profession and count == 0 then
            text = profession.canOpen == false and "No crafting window detected for this skill" or "Open to load recipes if discovery remains empty"
        end
        row.status:SetText(text)
    end
end

function FP.OpenSettingsView()
    if FP.settingsFrame then FP.settingsFrame.reset(); FP.settingsFrame:Show(); return end
    local f = dialog("Forever Profit settings", 490, 542); FP.settingsFrame = f
    FP.CreateSectionTabs(f, "settings", 18, -48, "general")
    local fields = { {"Auction cut (%)", "cut", 100}, {"Maximum price age (hours)", "maxAge", 1/3600},
        {"Other AH loss / craft (gold)", "overhead", 1/10000},
        {"Failed listings to allow for", "failedListings", 1} }
    local inputs = {}
    for i, spec in ipairs(fields) do
        label(f, spec[1], 18, -90 - (i - 1) * 44, 300)
        inputs[i] = entry(f, 335, -84 - (i - 1) * 44, 95, tostring(FP.db.settings[spec[2]] * spec[3]))
    end
    local duration = FP.db.settings.duration
    label(f, "Listing duration", 18, -268, 210)
    local durationButton
    durationButton = button(f, FP.DurationName(duration), 278, -260, 178, function()
        duration = duration % 3 + 1; durationButton:SetText(FP.DurationName(duration))
    end)
    local help = "Recommendation allows for failed listings, then a sale. Default: one failure. Deposit is refunded on a successful listing. Other AH loss is extra; do not include the same deposits twice. Verify the auction cut for your market."
    local status = label(f, help, 18, -306, 438, nil, muted)
    f.bagTooltips = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.bagTooltips:SetPoint("TOPLEFT", 16, -388); f.bagTooltips:SetSize(26, 26)
    f.bagTooltips:SetChecked(FP.db.settings.bagTooltips ~= false)
    label(f, "Show prices, profit and disenchanting in item tooltips", 46, -395, 410)
    f.automaticLayout = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.automaticLayout:SetPoint("TOPLEFT", 16, -422); f.automaticLayout:SetSize(26, 26)
    f.automaticLayout:SetChecked(FP.db.settings.automaticLayout ~= false)
    label(f, "Automatically arrange windows and fold crowded panels", 46, -429, 410)
    button(f, "Reset positions", 18, -494, 150, FP.ResetLayout)
    f.reset = function()
        for i, spec in ipairs(fields) do inputs[i]:SetText(tostring(FP.db.settings[spec[2]] * spec[3])) end
        duration = FP.db.settings.duration; durationButton:SetText(FP.DurationName(duration)); status:SetText(help)
        f.bagTooltips:SetChecked(FP.db.settings.bagTooltips ~= false)
        f.automaticLayout:SetChecked(FP.db.settings.automaticLayout ~= false)
    end
    button(f, "Apply settings", 306, -494, 150, function()
        local values = {}
        for i, spec in ipairs(fields) do
            local v = tonumber(inputs[i]:GetText())
            if not v or v ~= v or v < 0 or v == math.huge or
                (spec[2] == "cut" and v >= 100) or (spec[2] == "maxAge" and (v <= 0 or v > 168)) or
                (spec[2] == "failedListings" and (v > 20 or v ~= math.floor(v))) then
                status:SetText("Enter a cut below 100%, an age up to 168 hours, a nonnegative loss, and 0 to 20 whole failed listings."); return
            end
            values[spec[2]] = v / spec[3]
        end
        for key, v in pairs(values) do FP.db.settings[key] = v end
        FP.db.settings.duration = duration
        FP.db.settings.bagTooltips = f.bagTooltips:GetChecked() == true
        FP.db.settings.automaticLayout = f.automaticLayout:GetChecked() == true
        FP.InvalidateDeposits()
        f:Hide(); FP.Refresh()
    end)
end

function FP.ShowPriceEditor(items)
    local f = FP.priceFrame
    if not f then
        f = dialog("Review item prices", 600, 470); FP.priceFrame = f
        label(f, "Enter gold per item. Save overrides a scan; Clear returns to scanned prices.", 18, -50, 560, nil, muted)
        f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        f.scroll:SetPoint("TOPLEFT", 18, -84); f.scroll:SetSize(548, 346)
        f.content = CreateFrame("Frame", nil, f.scroll); f.scroll:SetScrollChild(f.content); f.rows = {}
        label(f, "Example: 0.0150 gold = 1 silver 50 copper. Manual prices also expire.", 18, -447, 560, nil, muted)
    end
    local seen, index = {}, 0
    for _, itemID in ipairs(items) do
        if not seen[itemID] then
            seen[itemID], index = true, index + 1
            local row = f.rows[index]
            if not row then
                local y = -(index - 1) * 72
                row = {}; f.rows[index] = row
                row.icon = FP.CreateItemIcon(f.content, 24, 0, y)
                row.title = label(f.content, "", 30, y, 210, "GameFontNormal")
                row.status = label(f.content, "", 0, y - 29, 535, nil, muted)
                row.edit = entry(f.content, 262, y, 95)
                row.save = button(f.content, "Save", 374, y, 72, function()
                    local value = tonumber(row.edit:GetText())
                    if value and FP.SetOverride(row.itemID, value * 10000) then row.status:SetText("Saved: " .. FP.MoneyText(value * 10000) .. " per item")
                    else row.status:SetText("Enter a positive per-item amount in gold.") end
                end)
                row.clear = button(f.content, "Clear", 454, y, 72, function()
                    FP.SetOverride(row.itemID, nil); row.edit:SetText(""); row.status:SetText("Manual override cleared. Scanned prices apply.")
                end)
            end
            row.itemID = itemID; row.title:SetText(FP.ItemName(itemID))
            row.icon:SetTexture(FP.ItemIcon(itemID))
            local price, current = FP.GetPrice(itemID, nil, "output"), FP.market.overrides[itemID]
            row.status:SetText(FP.MoneyText(price and price.unit) .. "  " .. age(price))
            row.edit:SetText(current and string.format("%.4f", current.unit / 10000) or "")
        end
    end
    for i, row in ipairs(f.rows) do
        for _, key in ipairs({"icon", "title", "status", "edit", "save", "clear"}) do row[key]:SetShown(i <= index) end
        if i > index then row.itemID = nil end
    end
    f.content:SetSize(548, math.max(346, index * 72)); f.scroll:SetVerticalScroll(0); f:Show()
end

local function saleLines(result)
    local lines = {}
    if not result.sales then return lines end
    lines[#lines + 1] = "|cffdfb66b" .. result.recommendation .. "|r"
    lines[#lines + 1] = FP.ColorText(result.saleReason, "muted")
    lines[#lines + 1] = "Materials / craft: " .. (result.materialsComplete and FP.CostText(result.cost) or FP.ColorText("Unknown", "warning"))
    lines[#lines + 1] = "Vendor sale / craft: " .. FP.MoneyText(result.vendorNet) .. " / profit " .. money(result.vendorProfit)
    local deposit = result.sales.deposit
    if result.sales.auctionable then
        lines[#lines + 1] = "AH profit, first listing sells: " .. money(result.ahFirstProfit)
        lines[#lines + 1] = "AH profit after " .. result.failedListings ..
            (result.failedListings == 1 and " failed listing: " or " failed listings: ") .. money(result.ahRiskProfit)
        lines[#lines + 1] = "Deposit / batch: " .. FP.CostText(deposit and deposit.total) ..
            (deposit and (" / " .. deposit.source .. (deposit.stale and " / OLD" or "")) or " / quote needed")
        if deposit and deposit.estimated then
            lines[#lines + 1] = "Calculated from live AH quotes and vendor value; an item's own quote takes priority."
            if deposit.minimumTotal < deposit.total then
                lines[#lines + 1] = "Deposit range / batch: " .. FP.CostText(deposit.minimumTotal) .. " to " .. FP.CostText(deposit.total) .. "; failed listings use the higher fee."
            end
        end
    end
    if result.failedThenVendorProfit then
        lines[#lines + 1] = "One failure, then vendor: " .. money(result.failedThenVendorProfit) .. " profit / craft"
    end
    if result.ahToBeatVendor then lines[#lines + 1] = "AH must reach " .. FP.MoneyText(result.ahToBeatVendor) .. " / item to beat vendor with this allowance." end
    if result.ahAllowance > 0 then lines[#lines + 1] = "Other AH loss / craft: " .. FP.CostText(result.ahAllowance) end
    return lines
end

function FP.ShowSelling(recipeID)
    local recipe = FP.db.recipes[recipeID]
    if not recipe or not FP.IsRecipeAvailable(recipe) then return end
    local f = FP.sellingFrame
    if f then
        f.recipeID = recipeID; f.recipeName:SetText(FP.RecipeLabel(recipe))
        f.identity = FP.DepositIdentity(recipe, FP.db.settings)
        local manual = f.identity and FP.market.depositOverrides[f.identity]
        f.deposit:SetText(manual and string.format("%.4f", manual.total / 10000) or "")
        f.status:SetText("Deposits update automatically while the AH is open. A manual override is optional and expires after one hour.")
        f:Show(); FP.Refresh(); return
    end
    f = dialog("Where to sell", 630, 550); FP.sellingFrame = f
    f.recipeID = recipeID
    f.recipeName = label(f, recipe.name, 18, -52, 580, "GameFontNormal", gold)
    f.context = label(f, "", 18, -76, 580, nil, muted)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -104); scroll:SetSize(558, 240)
    f.detailContent = CreateFrame("Frame", nil, scroll); f.detailContent:SetSize(558, 240); scroll:SetScrollChild(f.detailContent)
    f.details = label(f.detailContent, "", 0, 0, 554); f.details:SetSpacing(3)
    label(f, "Commodity batch: one listing. Gear: one listing per item.\nDeposit is at risk only when a listing fails; no sale probability is assumed.", 18, -355, 580, nil, muted)
    label(f, "Manual deposit for this batch (gold)", 18, -414, 310)
    local identity = FP.DepositIdentity(recipe, FP.db.settings)
    f.identity = identity
    local manual = identity and FP.market.depositOverrides[identity]
    f.deposit = entry(f, 334, -406, 112, manual and string.format("%.4f", manual.total / 10000) or "")
    f.status = label(f, "Deposits update automatically while the AH is open. A manual override is optional and expires after one hour.", 18, -453, 425, nil, muted)
    f.save = button(f, "Save", 464, -406, 130, function()
        local recipe = FP.db.recipes[f.recipeID]
        if not FP.IsRecipeAvailable(recipe) then return end
        local value = tonumber(f.deposit:GetText())
        if not value or not FP.SetDepositOverride(recipe, FP.db.settings, value * 10000) then
            f.status:SetText("Enter a nonnegative deposit in gold for the whole batch.")
        else f.status:SetText("Manual batch deposit saved. Clear restores the client quote.") end
    end)
    f.clear = button(f, "Clear override", 464, -449, 130, function()
        local recipe = FP.db.recipes[f.recipeID]
        if not FP.IsRecipeAvailable(recipe) then return end
        FP.SetDepositOverride(recipe, FP.db.settings, nil); f.deposit:SetText("")
        f.status:SetText("Using the client quote when available.")
    end)
    button(f, "Selling settings", 18, -506, 160, function() f:Hide(); FP.ShowSettings() end)
    FP.Refresh()
end

function FP.RenderSelling()
    local f = FP.sellingFrame
    if not f or not f:IsVisible() then return end
    local recipe = FP.db.recipes[f.recipeID]
    if not FP.IsRecipeAvailable(recipe) then f:Hide(); return end
    local identity = FP.DepositIdentity(recipe, FP.db.settings)
    if identity ~= f.identity then FP.ShowSelling(f.recipeID); return end
    local result = FP.CalculateRecipe(recipe, FP.GetPrice, FP.db.settings, FP.BagCount)
    f.context:SetText("Crafts: " .. FP.db.settings.batch .. " / Items: " .. tostring((recipe.outputCount or 0) * FP.db.settings.batch) ..
        " / " .. FP.DurationName(FP.db.settings.duration))
    local text = result.sales and table.concat(saleLines(result), "\n") or (result.reason or "Output cannot be valued.")
    local disenchant = FP.RecipeDisenchantDetails(result)
    f.details:SetText(text .. (disenchant and "\n\n" .. disenchant or ""))
    f.detailContent:SetHeight(math.max(240, f.details:GetStringHeight() + 12))
    local editable = result.sales and result.sales.auctionable and identity ~= nil
    f.save:SetEnabled(editable); f.clear:SetEnabled(editable)
end

local function recipeDetails(result)
    if not result then return "Your professions and learned recipes are discovered automatically.\n\nUse Professions to check discovery or open a profession whose data is not loaded yet.\n\nAt the AH, automatic scans price products and materials across all known professions. Scan all recipes forces a refresh.\n\nGathering skills without recipes do not have a crafting profit to rank." end
    local r, estimate = result.recipe, FP.FirstSaleEstimate(result)
    local lines = { "|cffdfb66b" .. FP.RecipeLabel(r) .. "|r", FP.ColorText(r.professionName or "", "muted"),
        FP.ColorText(FP.Status(result), result.complete and "muted" or "warning"),
        "Output / craft: " .. FP.ColorText(r.outputCount or "?", "price"),
        "Skill-up possible: " .. FP.ColorText(r.skillUp and "Yes (not guaranteed)" or "No / unknown", r.skillUp and "positive" or "muted") }
    if r.craftWarning then lines[#lines + 1] = FP.ColorText(r.craftWarning, "warning") end
    local deHeadline = FP.RecipeDisenchantHeadline(result)
    if deHeadline then lines[#lines + 1] = deHeadline end
    if result.materialsComplete and not result.sales then
        lines[#lines + 1] = "Materials / craft: " .. FP.CostText(result.cost)
        lines[#lines + 1] = "No auction profit is calculated for this output."
    end
    if result.sales then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "Shown estimate: " .. estimate.basis .. " / profit " .. money(estimate.profit, result.materialsComplete and result.cost or nil)
        lines[#lines + 1] = (estimate.route == "AH" and "Batch profit, first sale: " or "Batch profit: ") .. money(estimate.batchProfit)
        if estimate.depositPending then lines[#lines + 1] = "* First-sale estimate; failed-listing costs are not yet priced."
        elseif estimate.route == "AH" then lines[#lines + 1] = "First sale includes AH fees; the deposit is returned. Failures are compared separately." end
        for _, line in ipairs(saleLines(result)) do lines[#lines + 1] = line end
    end
    local disenchant = FP.RecipeDisenchantDetails(result)
    if disenchant then lines[#lines + 1] = ""; lines[#lines + 1] = disenchant end
    if result.complete then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffdfb66bCraft or sell gathered materials?|r"
        lines[#lines + 1] = (estimate.route == "AH" and "Crafting adds, first sale: " or "Crafting adds: ") .. money(estimate.craftVsRaw)
        lines[#lines + 1] = FP.ColorText("Non-vendor ingredients valued at net sale proceeds; vendor supplies bought.", "muted")
        lines[#lines + 1] = ""
        lines[#lines + 1] = "AH output: " .. age(result.outputPrice)
        lines[#lines + 1] = "Output listed: " .. tostring(result.outputPrice and result.outputPrice.quantity or "unknown")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffdfb66bIngredients for this batch|r"
    for _, line in ipairs(result.lines) do
        lines[#lines + 1] = FP.ItemLabel(line.itemID, FP.ColorText(line.needed .. "x " .. FP.ItemName(line.itemID), "heading")) .. " / bags " .. line.owned
        lines[#lines + 1] = FP.CostText(line.price and line.price.unit) .. " each / " .. age(line.price)
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = FP.ColorText("AH estimates assume every output eventually sells at the listed price. Failed listings are a scenario, not a forecast. Vendor proceeds have no AH cut or deposit.", "muted")
    return table.concat(lines, "\n")
end

local function header(f, title)
    f.title = FP.PageTitle(f, title, f.kind)
    label(f, "Scan > Buy > Collect > Craft > Sell", 510, -12, 258, nil, gold):SetJustifyH("RIGHT")
    f.full = button(f, "Scan AH", 12, -38, 88, FP.StartFullScan)
    f.scan = button(f, f.kind == "recipes" and "Scan all recipes" or "Scan shopping", 108, -38, 121,
        function() FP.StartTargetScan(f.kind == "recipes" and "recipes" or "shopping") end)
    f.cancel = button(f, "Cancel", 237, -38, 74, function() FP.CancelScan() end)
    button(f, f.kind == "recipes" and "Refresh recipes" or "Craft queue", 319, -38, 125, function()
        if f.kind == "recipes" then FP.ScanRecipes(); FP.ScheduleDiscovery(); FP.Refresh()
        else FP.ShowTools("queue") end
    end)
    f.auto = button(f, "Auto scan: on", 452, -38, 142, FP.ToggleRecipeScan)
    if not f.embedded then f.guide = FP.NextStepButton(f, 602, -38, 166) end
    f.status = label(f, "", 12, -70, 756, nil, muted)
    FP.Emphasize(f.scan, "price")
end

FP.PanelHeader = header

function FP.CreateRecipePanel(parent, embedded)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f.kind, f.page, f.embedded = "recipes", 1, embedded; f:SetSize(784, 472); background(f); header(f, "Recipes")
    FP.Surface(f, 12, -133, 445, 22, "header")
    FP.Surface(f, 468, -97, 300, 349)
    FP.Surface(f, 8, -449, 768, 20, "header")
    label(f, "Find", 12, -107, 30)
    local search = entry(f, 53, -99, 140)
    search:SetScript("OnTextChanged", function(self) FP.search = string.lower(self:GetText()); f.page = 1; FP.Refresh() end)
    local filter = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    filter:SetPoint("TOPLEFT", 203, -97); filter:SetSize(26, 26)
    label(f, "Profitable", 233, -106, 80)
    filter:SetScript("OnClick", function(self) FP.onlyProfitable = self:GetChecked(); FP.Refresh() end)
    filter:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, "Show fresh positive estimates",
            "Positive first-sale AH, vendor or estimated craft-to-disenchant profit after AH fees.\nRecipes rank by their best estimate. Disenchant yields vary; an enchanter is needed.\nLost deposits are compared separately. A * means failed-listing costs need a deposit quote.")
    end)
    filter:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.filter = filter
    f.professionFilter = button(f, "All professions", 321, -99, 136, function()
        local list, index = FP.ProfessionList(), 0
        for i, profession in ipairs(list) do if profession.id == FP.professionFilter then index = i end end
        FP.professionFilter = list[index + 1] and list[index + 1].id or nil
        FP.selectedID, f.page = nil, 1; FP.Refresh()
    end)
    label(f, "RECIPE", 18, -139, 192, nil, gold)
    label(f, "MATS / CRAFT", 211, -139, 112, nil, gold)
    label(f, "PROFIT / CRAFT", 333, -139, 124, nil, gold)
    f.rows = {}
    for i = 1, 7 do
        local row = CreateFrame("Button", nil, f)
        row:SetPoint("TOPLEFT", 12, -159 - (i - 1) * 37); row:SetSize(445, 36)
        row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
        FP.StyleRow(row, i)
        row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(26, 26); row.icon:SetPoint("TOPLEFT", 5, -5)
        row.icon:SetTexCoord(.07, .93, .07, .93)
        row.name = label(row, "", 37, -4, 155)
        row.state = label(row, "", 37, -21, 155, "GameFontDisableSmall", muted)
        row.name:SetWordWrap(false); row.state:SetWordWrap(false)
        row.cost = label(row, "", 199, -11, 118); row.profit = label(row, "", 321, -4, 120)
        row.profitBasis = label(row, "", 321, -21, 120, "GameFontDisableSmall", muted)
        row.profit:SetWordWrap(false); row.profitBasis:SetWordWrap(false)
        row:SetScript("OnClick", function(self) FP.selectedID = self.result.recipe.id; FP.Refresh() end)
        row:SetScript("OnEnter", function(self) if self.result.recipe.outputID then tooltipItem(self, self.result.recipe.outputID) end end)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.rows[i] = row
    end
    f.empty = label(f, "", 24, -230, 420, "GameFontHighlight")
    f.pages = label(f, "", 12, -430, 240, nil, muted)
    f.prev = button(f, "Previous", 276, -421, 87, function() f.page = f.page - 1; FP.Refresh() end)
    f.next = button(f, "Next", 371, -421, 80, function() f.page = f.page + 1; FP.Refresh() end)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 477, -105); scroll:SetSize(276, 263)
    f.content = CreateFrame("Frame", nil, scroll); f.content:SetSize(276, 270); scroll:SetScrollChild(f.content)
    f.details = label(f.content, "", 0, 0, 270); f.details:SetSpacing(3)
    label(f, "Crafts", 478, -386, 46)
    f.quantity = entry(f, 532, -378, 58, tostring(FP.db.settings.batch))
    f.appliedBatch = FP.db.settings.batch
    local function applyBatch()
        local v = tonumber(f.quantity:GetText())
        if v and v >= 1 and v <= 1000 and v == math.floor(v) then FP.db.settings.batch = v end
        f.quantity:SetText(tostring(FP.db.settings.batch)); f.quantity:ClearFocus(); FP.Refresh()
    end
    f.quantity:SetScript("OnEnterPressed", applyBatch)
    f.add = button(f, "Add to shopping", 606, -378, 150, function()
        applyBatch()
        if FP.selectedID and FP.AddToPlan(FP.selectedID, FP.db.settings.batch) then
            FP.scanner.message = "Added " .. FP.db.settings.batch .. " crafts to the shopping list."; FP.Refresh()
        end
    end)
    FP.Emphasize(f.add)
    f.scanOne = button(f, "Scan recipe", 478, -416, 96,
        function() if FP.selectedID then FP.StartTargetScan("recipes", FP.selectedID) end end)
    f.edit = button(f, "Prices", 582, -416, 84, function()
        local r = FP.db.recipes[FP.selectedID]; if not r then return end
        local items = {}; if r.outputID then items[#items + 1] = r.outputID end
        for _, reagent in ipairs(r.reagents) do items[#items + 1] = reagent.itemID end
        FP.ShowPriceEditor(items)
    end)
    f.selling = button(f, "Selling", 674, -416, 82, function() if FP.selectedID then FP.ShowSelling(FP.selectedID) end end)
    f.coverage = label(f, "", 12, -454, 756, nil, muted)
    f:SetScript("OnShow", function() FP.RenderRecipePanel(f) end)
    FP.panels[#FP.panels + 1] = f
    return f
end

function FP.RenderRecipePanel(f)
    if f.appliedBatch ~= FP.db.settings.batch then
        f.quantity:SetText(tostring(FP.db.settings.batch)); f.appliedBatch = FP.db.settings.batch
    end
    local chosen = FP.professionFilter and FP.ownedProfessions[FP.professionFilter]
    f.professionFilter:SetText(chosen and chosen.name or "All professions")
    local results = FP.DisplayRecipeResults()
    local pages = math.max(1, math.ceil(#results / 7)); f.page = math.max(1, math.min(f.page, pages))
    f.pages:SetText(#results .. " recipes / page " .. f.page .. " of " .. pages)
    f.prev:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages); f.filter:SetChecked(FP.onlyProfitable or false)
    local selected
    for _, r in ipairs(results) do if r.recipe.id == FP.selectedID then selected = r end end
    if not selected then selected = results[(f.page - 1) * 7 + 1]; FP.selectedID = selected and selected.recipe.id end
    for i, row in ipairs(f.rows) do
        local r = results[(f.page - 1) * 7 + i]; row.result = r; row:SetShown(r ~= nil)
        if r then
            local estimate = FP.FirstSaleEstimate(r)
            local route = r.route and r.route ~= estimate.route and (r.route .. " advised") or estimate.route
            row.name:SetText(r.recipe.name)
            row.state:SetText((r.disenchant and (estimate.basis .. (route ~= estimate.route and " / " .. route or "")) or
                route or r.recipe.professionName or "") .. " / " .. FP.Status(r))
            row.icon:SetTexture(FP.RecipeIcon(r.recipe))
            row.cost:SetText(r.materialsComplete and FP.CostText(r.cost) or "--")
            row.profit:SetText(money(estimate.profit) .. (estimate.depositPending and estimate.profit ~= nil and " *" or ""))
            local de = r.disenchant
            row.profitBasis:SetText(de and (FP.ColorText("DE ~ ", "estimate") .. (de.profit ~= nil and money(de.profit) or
                FP.ColorText(de.costStale and "Old costs" or de.estimate and "Scan prices" or "Check data", "warning"))) or estimate.basis)
            FP.PaintRow(row, r == selected, i)
        end
    end
    f.empty:SetShown(#results == 0)
    f.empty:SetText(FP.onlyProfitable and "No fresh positive sale or disenchant estimates with sufficient material supply.\nUntick Profitable to see missing data." or
        "No verified learned recipes in this view.\nUse Professions to check discovery. Gathering-only skills have no crafting recipes.")
    f.details:SetText(recipeDetails(selected)); f.content:SetHeight(math.max(270, f.details:GetStringHeight() + 12))
    f.add:SetEnabled(selected ~= nil and FP.CanPlan(selected.recipe))
    f.edit:SetEnabled(selected ~= nil); f.selling:SetEnabled(selected ~= nil)
    f.scanOne:SetEnabled(selected ~= nil and FP.ahOpen and not FP.scanner.job)
end

function FP.Render()
    if not FP.db then return end
    FP.RenderProfessions()
    FP.RenderSelling()
    local coverage
    for _, f in ipairs(FP.panels) do
        if f:IsVisible() and (f.embedded or not (FP.frame and FP.frame:IsVisible())) then
            local running = FP.scanner.job ~= nil or FP.FullScanActive()
            f.auto:SetText(not FP.db.settings.autoRecipeScan and "Auto scan: off" or
                (FP.autoScan.paused and "Resume auto scan" or "Auto scan: on"))
            if f.coverage then coverage = coverage or FP.CoverageText(); f.coverage:SetText(coverage) end
            f.full:SetEnabled(FP.ahOpen and not running and FP.FullScanWait() == 0)
            f.scan:SetEnabled(FP.ahOpen and not running); f.cancel:SetEnabled(running or FP.FullScanPending())
            f.full:SetText(FP.FullScanWait() > 0 and ("AH " .. math.ceil(FP.FullScanWait() / 60) .. "m") or "Scan AH")
            f.status:SetText(f.kind == "shopping" and not running and FP.shoppingMessage or FP.scanner.message)
            if f.kind == "recipes" then FP.RenderRecipePanel(f) else FP.RenderShoppingPanel(f) end
        end
    end
end

function FP.Toggle()
    if FP.frame and FP.frame:IsVisible() then FP.frame:Hide() else FP.Navigate("recipes", nil, true) end
end

function FP.PositionLauncher()
    local b, settings = FP.launcher, FP.db and FP.db.settings
    if not b or not settings or not Minimap then return end
    local x, y = settings.minimapX, settings.minimapY
    if not FP.Finite(x) or not FP.Finite(y) or math.abs(x) > 1 or math.abs(y) > 1 then x, y = -1, 1 end
    local length = math.sqrt(x * x + y * y)
    if length < .001 then x, y, length = -1, 1, math.sqrt(2) end
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", x / length * (Minimap:GetWidth() / 2 + 6),
        y / length * (Minimap:GetHeight() / 2 + 6))
end

function FP.CreateLauncher()
    if FP.launcher or not Minimap then return end
    local b = CreateFrame("Button", "ForeverProfitMinimapButton", Minimap)
    FP.launcher = b; b:SetSize(31, 31)
    b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    -- Standard minimap artwork has transparent padding; these offsets align
    -- the coin inside the circular ring used by other addon launchers.
    b.background = b:CreateTexture(nil, "BACKGROUND")
    b.background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    b.background:SetSize(20, 20); b.background:SetPoint("TOPLEFT", 7, -5)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(FP.Icons.logo)
    b.icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    b.icon:SetSize(17, 17); b.icon:SetPoint("TOPLEFT", 7, -6)
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b.border:SetSize(53, 53); b.border:SetPoint("TOPLEFT", 0, 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(self, mouse)
        if self.dragging or GetTime() < (self.ignoreClickUntil or 0) then return end
        if mouse == "LeftButton" and FP.Call(IsShiftKeyDown) then FP.ShowDisenchantQueue();return end
        FP.Navigate(mouse == "RightButton" and "shopping" or "recipes", nil, true)
    end)
    local function drag()
        local cx, cy = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        local x, y = GetCursorPosition()
        if not cx or not cy or not FP.Positive(scale) or not FP.Finite(x) or not FP.Finite(y) then return end
        x, y = x / scale - cx, y / scale - cy
        local length = math.sqrt(x * x + y * y)
        if length < 1 then return end
        FP.db.settings.minimapX, FP.db.settings.minimapY = x / length, y / length
        FP.PositionLauncher()
    end
    b:SetScript("OnDragStart", function(self)
        self.dragging = true; GameTooltip:Hide(); drag(); self:SetScript("OnUpdate", drag)
    end)
    b:SetScript("OnDragStop", function(self)
        drag(); self:SetScript("OnUpdate", nil); self.dragging = nil; self.ignoreClickUntil = GetTime() + .15
    end)
    b:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil); self.dragging = nil end)
    b:SetScript("OnEnter", function(self)
        if self.dragging then return end
        local lines = {}; FP.TooltipSection(lines, "Forever Profit")
        FP.TooltipRow(lines, "Left click", "Main addon menu", "price")
        FP.TooltipRow(lines, "Right click", "Shopping list", "price")
        FP.TooltipRow(lines, "Shift + left click", "Disenchant bag items", "price")
        FP.TooltipNote(lines, "Drag to move around the minimap. Position is saved.")
        lines[#lines].gap = true; FP.ShowTooltip(self, lines, "ANCHOR_LEFT")
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Minimap:HookScript("OnSizeChanged", FP.PositionLauncher)
    FP.PositionLauncher()
end
