local _, B = ...
local UI = B.SuiteUI
local PAGE = 13
local icon = UI.logo
local panel, tab, selected, book, results, first
local filters = {}

local function label(parent, x, y, width, font)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    text:SetPoint("TOPLEFT", x, y)
    text:SetWidth(width)
    text:SetJustifyH("LEFT")
    return text
end

local function button(parent, text, w, h, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function art(parent, layer, atlas)
    local t = parent:CreateTexture(nil, layer)
    t:SetAtlas(atlas)
    t:SetAllPoints()
    return t
end

local function itemRow(parent, size, font)
    local r = CreateFrame("Button", nil, parent)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(size, size)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon:SetTexCoord(.06, .94, .06, .94)
    r.rim = r:CreateTexture(nil, "OVERLAY")
    r.rim:SetAtlas("Profession-square-frame")
    r.rim:SetPoint("CENTER", r.icon, "CENTER")
    r.rim:SetSize(size + 3, size + 3)
    r.text = r:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 7, 0)
    r.text:SetJustifyH("LEFT")
    art(r, "HIGHLIGHT", "Professions_Recipe_Hover"):SetAlpha(.5)
    return r
end

local function hover(owner)
    if not owner.link then return end
    local tip = UI.beginTooltip(owner)
    if not tip then return end
    local outputLink = owner.itemID and owner.recipe and B.OutputLink(owner.recipe)
    tip:SetHyperlink(outputLink or owner.link)
    -- Profit supplies its own illustrated item heading. Add the row artwork to
    -- the native title when the browser is displaying the standalone tooltip.
    local title = GameTooltipTextLeft1
    if not tip.fpBagAdded and title then
        local text = title:GetText()
        if (not canaccessallvalues or canaccessallvalues(text)) and type(text) == "string" and text ~= "" and not text:find("|T",1,true) then
            title:SetText(UI.iconText(owner.icon:GetTexture(),text,18))
        end
    end
    tip:Show()
end

local function ownsTooltip(row)
    local tip = GameTooltip
    return tip and tip.GetOwner and not (tip.IsForbidden and tip:IsForbidden()) and tip:IsShown() and tip:GetOwner() == row
end

-- Profit asks the native tooltip owner for a craft cost only when its own
-- recipe book has no quote. Its callback prices the full quantity from AH listings.
local function tooltipCost(owner, id, price)
    if owner.itemID ~= id then return end
    local choices = owner.recipe and panel and panel.detailRecipe == owner.recipe and panel.choices
    return B.TooltipCraftCost(id, owner.recipe, choices, price)
end

function B.BindTooltipTarget(r, itemID, recipe, bookIcon)
    if not r.foreverOrderAuctionCost then
        r.foreverOrderAuctionCost = tooltipCost
        r:SetScript("OnEnter", hover)
        r:SetScript("OnLeave", UI.hideTooltip)
        r:HookScript("OnHide", UI.hideTooltip)
    end
    local changed = r.itemID ~= itemID or r.recipe ~= recipe
    r.itemID, r.recipe = itemID, recipe
    r.spellName = not itemID and recipe and recipe.name or nil
    r.link = itemID and ("item:" .. itemID) or (recipe and ("spell:" .. recipe.id))
    local texture = itemID and C_Item.GetItemIconByID(itemID)
    if not texture or texture == 0 then
        texture = recipe and C_Spell.GetSpellTexture(recipe.id)
        if itemID and r.loadingIcon ~= itemID then
            r.loadingIcon = itemID
            Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
                if r.loadingIcon == itemID then r.loadingIcon = nil end
                if r.itemID == itemID then
                    local loaded = C_Item.GetItemIconByID(itemID)
                    if loaded and loaded ~= 0 then
                        r.icon:SetTexture(loaded)
                        if ownsTooltip(r) then hover(r) end
                    end
                end
            end)
            local loaded = C_Item.GetItemIconByID(itemID)
            if loaded and loaded ~= 0 then texture = loaded end
        end
    end
    r.icon:SetTexture(texture and texture ~= 0 and texture or bookIcon or 134400)
    r.icon:SetShown(r.link ~= nil)
    r.rim:SetShown(r.link ~= nil)
    if changed and ownsTooltip(r) then
        if r.link then hover(r) else UI.hideTooltip(r) end
    end
end

local function nativeRecipe()
    if not selected or InCombatLockdown() then return end
    local recipeID = selected.id
    local api = C_TradeSkillUI
    local current = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    if not (current and current.professionID == book.id) and not api.OpenTradeSkill(book.id) then
        panel.status:SetText("The game could not open this profession for crafting. You can browse its materials here.")
        return
    end
    if ProfessionsUtil and ProfessionsUtil.OpenProfessionFrameToRecipe then
        if ProfessionsUtil.OpenProfessionFrameToRecipe(recipeID) then
            -- The native event only switches pages when its overview is shown.
            ProfessionsFrame.CraftingPage:Show()
            ProfessionsFrame:RefreshRightTabs()
        else
            panel.status:SetText("The crafting page is unavailable for this recipe.")
        end
    end
end

local function addMaterials()
    if not selected then return end
    local count = tonumber(panel.crafts:GetText())
    local added, message = B.AddToShopping(selected, panel.slots, panel.choices, count)
    panel.status:SetText(message or (added and ("Added %d × %s to shopping."):format(count, selected.name)
        or "Forever Profit could not add this recipe."))
end

local function refreshMaterialQuote()
    if selected and ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost and #panel.slots > 0 then
        local total = B.MaterialQuote(panel.slots, panel.choices)
        panel.status:SetText(total and ("Materials per craft: " .. GetMoneyString(total))
            or "Forever Profit: price unavailable")
    end
end

local function refreshDetails()
    local api = ForeverProfitPlansAPI
    local available = api and (api.AddShoppingRecipe ~= nil or api.AddShoppingMaterials ~= nil)
    local orders=ForeverCraftOrdersAPI
    local requestable=selected and selected.output>0 and orders and orders.CanRequest(selected.output)
    panel.request:SetShown(not not requestable)
    local extra=requestable and 30 or 0
    panel.scroll:SetPoint("BOTTOMRIGHT",-28,112+extra)
    panel.status:SetPoint("BOTTOMLEFT",13,75+extra); panel.status:SetPoint("BOTTOMRIGHT",-13,75+extra)
    panel.craftLabel:SetPoint("BOTTOMLEFT",13,47+extra)
    panel.add:SetShown(available and selected ~= nil)
    panel.crafts:SetShown(available and selected ~= nil)
    panel.craftLabel:SetShown(available and selected ~= nil)
    panel.shopping:SetShown(available)
    panel.empty:SetShown(not selected)
    panel.output:SetShown(selected ~= nil)
    panel.category:SetShown(selected ~= nil)
    panel.materialHeading:SetShown(selected ~= nil)
    panel.scroll:SetShown(selected ~= nil)
    panel.native:SetShown(selected ~= nil)
    panel.status:SetText("")
    panel.scroll:SetVerticalScroll(0)
    if panel.detailRecipe ~= selected then
        panel.choices = {}
        panel.crafts:SetText("1")
        panel.detailRecipe = selected
    end
    if not selected then
        for _, r in ipairs(panel.materialRows) do r:Hide() end
        return
    end

    local outputID = selected.output > 0 and selected.output or nil
    B.BindTooltipTarget(panel.output, outputID, selected, book.icon)
    panel.output.text:SetText(selected.name)
    local category = B.categories[selected.category] or book.name
    local name = outputID and B.ItemName(outputID)
    panel.category:SetText(name and name ~= selected.name and (category .. "  ·  Creates " .. name) or category)
    local info = B.OutputInfo(selected.output, true)
    if filters.gear then
        local checked = panel.enchantContext.validated
        local source = checked and checked[selected.id] and "Game-checked target" or "Catalogue match"
        local ctx = panel.enchantContext
        local wearer = ctx.low == ctx.high and tostring(ctx.high) or (ctx.low .. "–" .. ctx.high)
        panel.category:SetText(category .. "\n" .. source .. " · Gear " .. ctx.gear.level .. " · Wearer " .. wearer)
    elseif info and info.itemLevel then
        local level = info.requiredLevel > 0 and ("Required level " .. info.requiredLevel .. "  ·  ") or ""
        panel.category:SetText(panel.category:GetText() .. "\n" .. level .. "Item level " .. info.itemLevel)
    end
    if info and info.bagSlots then panel.category:SetText(panel.category:GetText().." · "..info.bagSlots.." slots") end
    local slots = B.Materials(selected)
    panel.slots = slots
    local used, height = 0, 0
    local width = math.max(70, panel.scroll:GetWidth())
    local function material(text, id, slotIndex, isAlternative)
        used = used + 1
        local r = panel.materialRows[used]
        if not r then
            r = itemRow(panel.materials, 28)
            r.choice = r:CreateTexture(nil, "OVERLAY")
            r.choice:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            r.choice:SetSize(16, 16)
            r.choice:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 4, -3)
            r:SetScript("OnClick", function(self)
                if B.ShiftSearch(self.itemID) then return end
                if self.slotIndex then
                    panel.choices[self.slotIndex] = self.itemID
                    refreshDetails()
                end
            end)
            panel.materialRows[used] = r
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -height)
        r.slotIndex = isAlternative and slotIndex or nil
        r.choice:SetShown(isAlternative and panel.choices[slotIndex] == id)
        B.BindTooltipTarget(r, id)
        r.text:SetWidth(width - 44)
        r.text:SetText(text)
        r:SetSize(width, math.max(36, r.text:GetStringHeight() + 8))
        height = height + r:GetHeight()
        r:Show()
    end
    for i, slot in ipairs(slots) do
        local previous = panel.choices[i]
        panel.choices[i] = slot.choices[1]
        for _, id in ipairs(slot.choices) do
            if id == previous then panel.choices[i] = id end
        end
        local count = slot.count and (slot.count .. " × ") or ""
        local suffix = slot.optional and " (optional)" or ""
        if #slot.choices == 0 then material(count .. (slot.label or "Special reagent") .. suffix) end
        for k, id in ipairs(slot.choices) do
            local owned = C_Item.GetItemCount(id)
            local bags = owned and ("  |cffaaaaaa(" .. owned .. " in bags)|r") or ""
            material((k > 1 and "or " or "") .. count .. B.ItemName(id) .. suffix .. bags, id, i, not slot.optional and #slot.choices > 1)
        end
    end
    if used == 0 then material("No item reagents listed.") end
    for i = used + 1, #panel.materialRows do panel.materialRows[i]:Hide() end
    panel.materials:SetSize(width, math.max(1, height))
    refreshMaterialQuote()
    panel.add:SetEnabled(B.ShoppingMaterials(slots, panel.choices, 1) ~= nil)
end

local function drawList()
    for i, r in ipairs(panel.rows) do
        local recipe = results[first + i - 1]
        B.BindTooltipTarget(r, recipe and recipe.output > 0 and recipe.output or nil, recipe, book.icon)
        r.text:SetText(recipe and recipe.name or "")
        r:SetShown(recipe ~= nil)
        r.selection:SetShown(selected ~= nil and recipe == selected)
    end
    panel.prev:SetEnabled(first > 1)
    panel.next:SetEnabled(first + PAGE <= #results)
    panel.counter:SetText(#results == 0 and "0 recipes" or
        string.format("%d–%d / %d", first, math.min(first + PAGE - 1, #results), #results))
end

local function search(keepSelection)
    if not book or panel.resetting then return end
    results, panel.enchantContext = B.Search(book, panel.search:GetText(), filters)
    local index = 1
    if keepSelection == true then
        for i, recipe in ipairs(results) do
            if recipe == selected then index = i; break end
        end
    end
    first, selected = index - ((index - 1) % PAGE), results[index]
    local invalid = (filters.minRequired and filters.maxRequired and filters.minRequired > filters.maxRequired)
        or (filters.minItem and filters.maxItem and filters.minItem > filters.maxItem)
    panel.empty:SetText(panel.enchantContext.message or (invalid and "Minimum level exceeds maximum.")
        or (filters.gear and "No matching enchants for this item.") or "No matching recipes")
    local targeting = filters.gear or filters.target
    panel.levelLabel:SetText(targeting and "Wearer level" or "Required level")
    panel.itemLevelLabel:SetText(targeting and "Gear ilvl" or "Item level")
    panel.gear:SetText(filters.gear and filters.gear.label or "Choose an item to enchant")
    panel.gear:ValidateResetState()
    local count = 0
    for _ in pairs(filters) do count = count + 1 end
    panel.filter:SetText(count == 0 and "Filters" or ("Filters (" .. count .. ")"))
    panel.filter:ValidateResetState()
    drawList()
    refreshDetails()
end

local function resetFilters()
    filters = {}
    panel.resetting = true
    for _, box in pairs(panel.bounds) do
        box:SetText("")
        box.hint:Show()
    end
    panel.resetting = false
end

local function selectBook(nextBook)
    if book ~= nextBook then resetFilters() end
    book = nextBook
    B.db.profession = book.id
    local hasOutputs
    panel.options, hasOutputs = B.FilterOptions(book)
    local hasEnchants = #panel.options.target > 0
    panel.levels:SetShown(hasOutputs or hasEnchants)
    panel.gear:SetShown(hasEnchants)
    panel.detailContent:ClearAllPoints()
    panel.detailContent:SetPoint("TOPLEFT", 0, hasEnchants and -32 or 0)
    panel.detailContent:SetPoint("BOTTOMRIGHT")
    if panel.search:GetText() ~= "" then panel.search:SetText("") end
    panel.profession:GenerateMenu()
    panel.filter:GenerateMenu()
    panel.formArt:SetAtlas(Professions.GetProfessionBackgroundAtlas({professionName=book.name}))
    search()
end

local function chooseGearMenu(_, menu)
    menu:CreateRadio("Any item", function() return not filters.gear end, function() filters.gear = nil end)
    local worn, bags = B.GearChoices()
    local function addGroup(title, choices)
        if #choices == 0 then return end
        local group = menu:CreateButton(title)
        if #choices > 16 then group:SetScrollMode(320) end
        for _, choice in ipairs(choices) do
            group:CreateRadio(choice.label, function(v) return filters.gear and filters.gear.guid == v.guid end,
                function(v) filters.gear = v end, choice)
        end
    end
    addGroup("Equipped", worn)
    addGroup("Bags", bags)
end

local function page(delta)
    local start = first + delta * PAGE
    if start < 1 or start > #results then return end
    first, selected = start, results[start]
    drawList()
    refreshDetails()
end

local facets = {{"category", "Recipe category"}, {"target", "Enchant target"}, {"kind", "Crafted item type"},
    {"slot", "Equipment slot"}, {"stat", "Stat bonus"}, {"quality", "Item quality"}}

local function buildFilterMenu(_, menu)
    if not panel.options then return end
    for _, facet in ipairs(facets) do
        local key, label = facet[1], facet[2]
        local values = panel.options[key]
        if #values > 0 then
            local group = menu:CreateButton(label)
            if #values > 16 then group:SetScrollMode(320) end
            for _, value in ipairs(values) do
                group:CreateCheckbox(value, function(v) return filters[key] and filters[key][v] end, function(v)
                    local chosen = filters[key] or {}
                    chosen[v] = not chosen[v] or nil
                    filters[key] = next(chosen) and chosen or nil
                end, value)
            end
        end
    end
    if #panel.options.bagSlots>0 then
        local bags=menu:CreateButton("Bag capacity")
        bags:CreateRadio("Any capacity",function() return filters.minBag==nil end,function() filters.minBag=nil end)
        for _,n in ipairs(panel.options.bagSlots) do
            bags:CreateRadio("At least "..n.." slots",function() return filters.minBag==n end,function() filters.minBag=n end)
        end
    end
    local knowledge = menu:CreateButton("Recipe knowledge")
    if ForeverCraftOrdersAPI then
        menu:CreateCheckbox("Can request by mail",function() return filters.requestable end,
            function() filters.requestable=not filters.requestable or nil end)
    end
    for _, name in ipairs({"All recipes", "Learned", "Unlearned"}) do
        local value
        if name ~= "All recipes" then value = name == "Learned" end
        knowledge:CreateRadio(name, function() return filters.learned == value end, function() filters.learned = value end)
    end
    menu:CreateCheckbox("Can craft now", function() return filters.craftable end,
        function() filters.craftable = not filters.craftable or nil end)
    menu:CreateCheckbox("Can give a skill point", function() return filters.skillUp end,
        function() filters.skillUp = not filters.skillUp or nil end)
    menu:CreateButton("Clear all filters", resetFilters)
end

local function levelBound(key, x, hint)
    local box = CreateFrame("EditBox", nil, panel.levels, "InputBoxTemplate")
    box:SetSize(34, 21)
    box:SetPoint("LEFT", x, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(4)
    box.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.hint:SetPoint("CENTER")
    box.hint:SetText(hint)
    box:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        self.hint:SetShown(text == "")
        filters[key] = tonumber(text)
        search()
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.bounds[key] = box
end

local function createPage(frame)
    panel = CreateFrame("Frame", "ForeverProfessionBrowserPage", frame)
    panel:Hide()
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -43)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    panel:EnableMouse(true)
    panel.rows, panel.materialRows, panel.choices = {}, {}, {}
    art(panel, "BACKGROUND", "Profession-Background-Template2")

    panel.profession = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    panel.profession:SetPoint("TOPLEFT", 7, -2)
    panel.profession:SetSize(185, 26)
    panel.profession:SetupMenu(function(_, menu)
        for _, profession in ipairs(B.books) do
            menu:CreateRadio(UI.iconText(profession.icon, profession.name, 16),
                function(candidate) return candidate == book end, selectBook, profession)
        end
    end)

    panel.filter = CreateFrame("DropdownButton", nil, panel, "WowStyle1FilterDropdownTemplate")
    panel.filter:SetPoint("LEFT", panel.profession, "RIGHT", 5, 0)
    panel.filter.resizeToText = false
    panel.filter:SetSize(79, 23)
    panel.filter:SetDefaultCallback(function() resetFilters(); search() end)
    panel.filter:SetIsDefaultCallback(function() return next(filters) == nil end)
    panel.filter:SetUpdateCallback(function() search() end)
    panel.filter:SetupMenu(buildFilterMenu)

    panel.levels = CreateFrame("Frame", nil, panel)
    panel.levels:SetPoint("TOPLEFT", 289, -2)
    panel.levels:SetSize(352, 26)
    panel.bounds = {}
    panel.levelLabel = label(panel.levels, 1, -7, 85, "GameFontHighlightSmall")
    levelBound("minRequired", 86, "Min")
    levelBound("maxRequired", 130, "Max")
    panel.itemLevelLabel = label(panel.levels, 184, -7, 60, "GameFontHighlightSmall")
    levelBound("minItem", 248, "Min")
    levelBound("maxItem", 292, "Max")

    local recipes = CreateFrame("Frame", nil, panel)
    recipes:SetPoint("TOPLEFT", 3, -34)
    recipes:SetPoint("BOTTOMLEFT", 3, 4)
    recipes:SetWidth(280)
    art(recipes, "BACKGROUND", "Professions-background-summarylist")
    panel.search = CreateFrame("EditBox", nil, recipes, "SearchBoxTemplate")
    panel.search:SetSize(250, 22)
    panel.search:SetPoint("TOPLEFT", 16, -10)
    panel.search:SetAutoFocus(false)
    panel.search:HookScript("OnTextChanged", search)
    for i = 1, PAGE do
        local r = itemRow(recipes, 23)
        r:SetPoint("TOPLEFT", 5, -40 - (i - 1) * 31)
        r:SetSize(269, 30)
        r.text:SetSize(232, 28)
        r.selection = art(r, "BACKGROUND", "Professions_Recipe_Active")
        r:SetScript("OnClick", function(self)
            if B.ShiftSearch(self.itemID, self.spellName) then return end
            selected = self.recipe
            drawList()
            refreshDetails()
        end)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", function(_, n) page(n > 0 and -1 or 1) end)
        panel.rows[i] = r
    end
    panel.prev = button(recipes, "<", 34, 23, function() page(-1) end)
    panel.prev:SetPoint("BOTTOMLEFT", 8, 8)
    panel.next = button(recipes, ">", 34, 23, function() page(1) end)
    panel.next:SetPoint("BOTTOMRIGHT", -8, 8)
    panel.counter = recipes:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.counter:SetPoint("BOTTOM", 0, 13)

    local detailFrame = CreateFrame("Frame", nil, panel)
    detailFrame:SetPoint("TOPLEFT", recipes, "TOPRIGHT", 2, 0)
    detailFrame:SetPoint("BOTTOMRIGHT", -3, 4)
    panel.formArt = art(detailFrame, "BACKGROUND", "Professions-Recipe-Background")
    panel.gear = CreateFrame("DropdownButton", nil, detailFrame, "WowStyle1FilterDropdownTemplate")
    panel.gear.resizeToText = false
    panel.gear:SetPoint("TOPLEFT", 13, -6)
    panel.gear:SetPoint("TOPRIGHT", -13, -6)
    panel.gear:SetHeight(23)
    panel.gear:SetDefaultCallback(function() filters.gear = nil; search() end)
    panel.gear:SetIsDefaultCallback(function() return filters.gear == nil end)
    panel.gear:SetUpdateCallback(function() search() end)
    panel.gear:SetupMenu(chooseGearMenu)
    local details = CreateFrame("Frame", nil, detailFrame)
    panel.detailContent = details
    panel.empty = label(details, 19, -24, 230, "GameFontNormal")
    panel.empty:SetText("No matching recipes")
    panel.output = itemRow(details, 48, "GameFontNormalLarge")
    panel.output:SetPoint("TOPLEFT", 13, -12)
    panel.output:SetPoint("TOPRIGHT", -12, -12)
    panel.output:SetHeight(80)
    panel.output.icon:ClearAllPoints()
    panel.output.icon:SetPoint("TOPLEFT", 3, -8)
    panel.output.text:ClearAllPoints()
    panel.output.text:SetPoint("TOPLEFT", 62, -8)
    panel.output.text:SetPoint("TOPRIGHT", -2, -8)
    panel.output:SetScript("OnClick", function(self) B.ShiftSearch(self.itemID, self.spellName) end)
    panel.category = panel.output:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.category:SetPoint("TOPLEFT", panel.output.text, "BOTTOMLEFT", 0, -4)
    panel.category:SetPoint("TOPRIGHT", panel.output.text, "BOTTOMRIGHT", 0, -4)
    panel.category:SetJustifyH("LEFT")
    panel.materialHeading = label(details, 17, -98, 240, "GameFontNormal")
    panel.materialHeading:SetText("Materials per craft")
    local rule = details:CreateTexture(nil, "ARTWORK")
    rule:SetAtlas("Options_HorizontalDivider")
    rule:SetPoint("TOPLEFT", 16, -116)
    rule:SetPoint("TOPRIGHT", -16, -116)
    rule:SetHeight(2)
    panel.scroll = CreateFrame("ScrollFrame", nil, details, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", 14, -124)
    panel.scroll:SetPoint("BOTTOMRIGHT", -28, 112)
    panel.materials = CreateFrame("Frame", nil, panel.scroll)
    panel.materials:SetSize(1, 1)
    panel.scroll:SetScrollChild(panel.materials)

    panel.status = details:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.status:SetPoint("BOTTOMLEFT", 13, 75)
    panel.status:SetPoint("BOTTOMRIGHT", -13, 75)
    panel.status:SetJustifyH("LEFT")
    panel.craftLabel = details:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.craftLabel:SetPoint("BOTTOMLEFT", 13, 47)
    panel.craftLabel:SetText("Crafts")
    panel.crafts = CreateFrame("EditBox", nil, details, "InputBoxTemplate")
    panel.crafts:SetPoint("LEFT", panel.craftLabel, "RIGHT", 10, 0)
    panel.crafts:SetSize(42, 21)
    panel.crafts:SetNumeric(true)
    panel.crafts:SetMaxLetters(4)
    panel.crafts:SetAutoFocus(false)
    panel.crafts:SetText("1")
    panel.crafts:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    panel.crafts:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.add = button(details, "Add to shopping", 136, 24, addMaterials)
    panel.add:SetPoint("LEFT", panel.crafts, "RIGHT", 8, 0)
    panel.native = button(details, "Open in crafting page", 163, 25, nativeRecipe)
    panel.native:SetPoint("BOTTOMLEFT", 9, 9)
    panel.shopping = button(details, "Shopping list", 115, 25, function()
        ForeverProfitPlansAPI.OpenShopping()
    end)
    panel.shopping:SetPoint("LEFT", panel.native, "RIGHT", 6, 0)
    panel.request=button(details,"Request this item",158,24,function()
        if selected and ForeverCraftOrdersAPI and ForeverCraftOrdersAPI.CanRequest(selected.output) then
            ForeverCraftOrdersAPI.Request(selected.output,selected.id,book.name)
        end
    end)
    panel.request:SetPoint("BOTTOMLEFT",9,39)
    if ForeverProfitPlansAPI and ForeverProfitPlansAPI.RegisterPriceListener then
        ForeverProfitPlansAPI.RegisterPriceListener(function()
            if panel:IsVisible() then refreshMaterialQuote() end
        end)
    end
    panel:SetScript("OnHide", function(self)
        self.search:ClearFocus()
        self.crafts:ClearFocus()
        for _, box in pairs(self.bounds) do box:ClearFocus() end
        tab:SetChecked(false)
    end)
end

local function showBrowserHeader(frame)
    frame:SetTitleFormatted("%s", "Recipe Browser")
    frame:SetPortraitToAsset(icon)
end

local function checkBrowserTab(frame)
    frame.ProfessionsOverviewTab:SetChecked(false)
    for _, nativeTab in ipairs(frame.rightProfessionTabs) do nativeTab:SetChecked(false) end
    tab:SetChecked(true)
end

local function attach(frame)
    if tab or not frame.ProfessionsOverviewTab or not frame.rightProfessionTabs then return end
    tab = CreateFrame("Frame", "ForeverProfessionBrowserTab", frame, "LargeSideTabButtonTemplate")
    tab.Icon:SetTexture(icon)
    tab:SetFillToInterior(true)
    tab:SetChecked(false)
    tab.tooltipText = "Recipe Browser"
    tab:SetCustomOnMouseUpHandler(function(_, mouse, inside)
        if mouse == "LeftButton" and inside and not panel:IsShown() then B.Open() end
    end)
    createPage(frame)
    local function refreshTabs()
        local last = frame.ProfessionsOverviewTab
        for _, nativeTab in ipairs(frame.rightProfessionTabs) do
            if nativeTab:IsShown() then last = nativeTab end
        end
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2)
        if panel:IsShown() then checkBrowserTab(frame) end
    end
    refreshTabs()
    hooksecurefunc(frame, "RefreshRightTabs", refreshTabs)
    hooksecurefunc(frame, "Refresh", function()
        if panel:IsShown() then showBrowserHeader(frame) end
    end)
    frame.BookPage:HookScript("OnShow", function() panel:Hide() end)
    frame.CraftingPage:HookScript("OnShow", function()
        if not panel:IsShown() then return end
        panel:Hide()
        local info = frame:GetProfessionInfo()
        if info and info.professionID ~= 0 then
            frame:SetTitle(info.professionName or info.parentProfessionName)
            frame:SetPortraitToAsset(C_TradeSkillUI.GetTradeSkillTexture(info.professionID))
        end
    end)
    frame:HookScript("OnHide", function()
        if panel:IsShown() then
            panel:Hide()
            frame:SelectBookPage()
        end
    end)
end

function B.Open(profession)
    if InCombatLockdown() then print("Forever Profession Browser: open the profession window after combat."); return end
    if not ProfessionsFrame and ProfessionsFrame_LoadUI then ProfessionsFrame_LoadUI() end
    local frame = ProfessionsFrame
    if frame then attach(frame) end
    if not tab then
        print("Forever Profession Browser: the WoW Forever Professions window is unavailable."); return
    end
    if not frame:IsShown() then
        frame:SelectBookPage()
        ShowUIPanel(frame)
        if not frame:IsShown() then return end
    end
    frame.BookPage:Hide()
    frame.CraftingPage:Hide()
    panel:Show()
    checkBrowserTab(frame)
    showBrowserHeader(frame)
    local requested = B.FindBook(profession)
    if requested or not book then
        selectBook(requested or B.FindBook(B.db.profession) or B.FindBook("Enchanting"))
    else
        search(true)
    end
    return true
end

ForeverProfessionBrowserOrdersAPI = {
    Browse = function(profession,need,text)
        if not B.Open(profession) then return end
        resetFilters()
        filters.requestable=ForeverCraftOrdersAPI and true or nil
        for _,key in ipairs({"kind","slot","category"}) do
            if need[key] then filters[key]={[need[key]]=true} end
        end
        filters.minBag=need.minBag
        if need.maxLevel then
            panel.bounds.maxRequired:SetText(tostring(need.maxLevel))
            filters.maxRequired=need.maxLevel
        end
        panel.search:SetText(text or ""); search()
        return true
    end,
}

local function launcher()
    if not B.minimap then
        B.minimap = UI.launcher({title="Forever Profession Browser", icon=icon, x=1, y=0,
            settings=function() return B.db end, target="Browse recipes", rightTarget="Enchanting",
            click=function() if panel and panel:IsVisible() then HideUIPanel(ProfessionsFrame) else B.Open() end end,
            rightClick=function() B.Open("Enchanting") end})
    end
end

local events = CreateFrame("Frame")
local hookedAuctionHouse
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
for _, event in ipairs({"GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
        "TRADE_SKILL_LIST_UPDATE", "SPELLS_CHANGED", "SKILL_LINES_CHANGED"}) do
    events:RegisterEvent(event)
end
local refreshQueued
events:SetScript("OnEvent", function(_, event, name, success)
    if event ~= "ADDON_LOADED" and event ~= "PLAYER_LOGIN" then
        local relevant
        if event == "GET_ITEM_INFO_RECEIVED" then
            relevant = B.FilterItemLoaded(name, success) or (success and filters.gear and filters.gear.id == name)
        elseif event == "BAG_UPDATE_DELAYED" then
            relevant = filters.craftable or filters.gear
        elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" then
            relevant = filters.gear
        else
            relevant = filters.learned ~= nil or filters.craftable or filters.skillUp or filters.gear
        end
        if relevant and panel and panel:IsVisible() and not refreshQueued then
            refreshQueued = true
            C_Timer.After(0, function()
                refreshQueued = false
                if panel:IsVisible() then search(true) end
            end)
        end
        return
    end
    if event == "PLAYER_LOGIN" or name == "ForeverProfessionBrowser" then
        ForeverProfessionBrowserDB = ForeverProfessionBrowserDB or {}
        B.db = ForeverProfessionBrowserDB
        launcher()
    end
    if B.db and ProfessionsFrame then attach(ProfessionsFrame) end
    if AuctionHouseFrame and AuctionHouseFrame ~= hookedAuctionHouse then
        hookedAuctionHouse = AuctionHouseFrame
        -- Let the native search box finish its OnShow reset first.
        hookedAuctionHouse:HookScript("OnShow", function() C_Timer.After(0, B.FillAuctionSearch) end)
        if hookedAuctionHouse:IsVisible() then C_Timer.After(0, B.FillAuctionSearch) end
    end
end)
SLASH_FOREVERPROFESSIONBROWSER1 = "/fpb"
SlashCmdList.FOREVERPROFESSIONBROWSER = function(input) B.Open((input or ""):match("^%s*(.-)%s*$")) end
