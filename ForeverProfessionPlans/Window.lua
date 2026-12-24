local _, P = ...
local window, db, pane, page, scroll, fromBox, toBox, total, status, bagButton, title
local icon = P.SuiteUI.logo
local profession, tab = "Leatherworking", "Craft order"
local choices, tabs, labels = {}, {}, {}
local dirty, lastRevision, nextCheck, nextAge = false, nil, 0, 0
local api, startLabel, addButton, openButton
local pinButton, budgetBox, budgetLabel, budgetButton, previous, following, bandLabel
local openView, compareMaterials
local bandIndex = 1
local cream, muted, green, amber = "|cffdfb66b", "|cffabb5bf", "|cff8cdaa0", "|cfff0bd70"

local function label(parent, font, value, x, y)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPLEFT", x, y)
    text:SetJustifyH("LEFT")
    text:SetText(value)
    return text
end

local function button(parent, value, x, y, width, click)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", x, y)
    b:SetSize(width, 24)
    b:SetText(value)
    b:SetScript("OnClick", click)
    return b
end

local function edit(parent, x)
    local b = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    b:SetSize(43, 24)
    b:SetPoint("TOPLEFT", x, -42)
    b:SetAutoFocus(false)
    b:SetNumeric(true)
    b:SetMaxLetters(3)
    b:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return b
end

local function selected(b, on)
    if b.SetSelected then b:SetSelected(on)
    else P.SuiteUI.selectButton(b, on) end
end

local function currentSkill(name)
    return math.min(300, math.max(1, P.Skill(name) or 1))
end

local function buildOptions(name, stock)
    local _, cap = P.Skill(name)
    return {cap = cap, useBags = stock, choices = db.choices[name],
        countItem = stock and api and api.CountStock or nil}
end

local function build(name, range, stock)
    local skill, cap = P.Skill(name)
    local first = range.manual and range.first or math.min(300, math.max(1, skill or 1))
    return P.Build(name, math.min(first, range.target), range.target, buildOptions(name, stock)), first, cap
end

function P.ShiftSearch(button, itemID, recipeName)
    if button ~= "LeftButton" or not IsShiftKeyDown or not IsShiftKeyDown() then return false end
    local ah = AuctionHouseFrame
    if not (ah and ah:IsVisible() and ah.SetSearchText) then return false end
    local getName = C_Item and (C_Item.GetItemNameByID or C_Item.GetItemInfo) or GetItemInfo
    local name = (itemID and ((getName and getName(itemID)) or P.items[itemID])) or recipeName
    if not name then return false end
    if not ah:SetSearchText(name) and ah.SetDisplayMode and AuctionHouseFrameDisplayMode then
        ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
        ah:SetSearchText(name)
    end
    return true
end

local function craftTitle(step)
    if not (step.output or step.spell) then return step.title end
    local itemIcon = C_Item and C_Item.GetItemIconByID or GetItemIcon
    local texture = step.output and itemIcon and itemIcon(step.output)
    if (not texture or texture == 0) and step.spell then
        local spellTexture = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
        texture = spellTexture and spellTexture(step.spell)
    end
    if not texture or texture == 0 then texture = 134400 end
    return "|T" .. texture .. ":18:18|t " .. step.title
end

local function showItemTip(owner)
    if not owner.itemID then return end
    local tip = P.SuiteUI.beginTooltip(owner)
    if tip then tip:SetItemByID(owner.itemID) end
end

local function rowLabel(index, line, id, recipeName, pick, x, y, width)
    local text = labels[index]
    if not text then
        text = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetJustifyH("LEFT")
        text:SetJustifyV("TOP")
        local hover = CreateFrame("Button", nil, page)
        hover:SetAllPoints(text)
        hover:EnableMouse(true)
        hover:SetScript("OnEnter", showItemTip)
        hover:SetScript("OnClick", function(self, button)
            if P.ShiftSearch(button, self.itemID, self.recipeName) then return end
            if self.pick then self.pick() end
        end)
        hover:SetScript("OnLeave", P.SuiteUI.hideTooltip)
        hover:SetScript("OnHide", P.SuiteUI.hideTooltip)
        text.hover = hover
        labels[index] = text
    end
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", x, -y)
    text:SetWidth(width)
    text:SetText(line)
    text:Show()
    local hover = text.hover
    local changed = hover.itemID ~= id
    hover.itemID, hover.recipeName, hover.pick = id, recipeName, pick
    hover:SetShown(id ~= nil or recipeName ~= nil or pick ~= nil)
    if changed and GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == hover then
        if id then showItemTip(hover) else P.SuiteUI.hideTooltip(hover) end
    end
    return text
end

local function showRows(rows, itemIDs, reset, actions, recipes, materials)
    local y, index, width = 2, 0, page:GetWidth() - 8
    for i, line in ipairs(rows) do
        index = index + 1
        local text = rowLabel(index, line, itemIDs[i], recipes[i], actions[i], 0, y, width)
        y = y + math.ceil(text:GetStringHeight())
        if materials[i] then
            -- Give each ingredient its own tooltip and click area, including
            -- when the list wraps to a second line.
            local ids, x, height = {}, 0, 0
            for id in pairs(materials[i]) do ids[#ids + 1] = id end
            table.sort(ids, function(a, b) return P.items[a] < P.items[b] end)
            for _, id in ipairs(ids) do
                index = index + 1
                local label = cream .. P.items[id] .. " x" .. materials[i][id] .. "|r"
                local part = rowLabel(index, label, id, nil, nil, x, y, 0)
                local w = math.min(width, math.ceil(part:GetStringWidth()) + 2)
                if x + w > width then
                    x, y, height = 0, y + height, 0
                    part:ClearAllPoints()
                    part:SetPoint("TOPLEFT", x, -y)
                end
                part:SetWidth(w)
                height = math.max(height, math.ceil(part:GetStringHeight()))
                x = x + w + 20
            end
            y = y + height
        end
        y = y + 9
    end
    for i = index + 1, #labels do labels[i]:Hide(); labels[i].hover:Hide() end
    page:SetHeight(math.max(scroll:GetHeight(), y + 4))
    if reset then scroll:SetVerticalScroll(0)
    elseif scroll:GetVerticalScroll() > math.max(0, y - scroll:GetHeight()) then
        scroll:SetVerticalScroll(math.max(0, y - scroll:GetHeight()))
    end
end

local function render(reset)
    if not (window and window:IsShown()) then return end
    local range = db.ranges[profession]
    local market = P.Market()
    local plan, first, cap = build(profession, range, db.bags)
    if first ~= range.first then
        if tonumber(fromBox:GetText()) == range.first then fromBox:SetText(first) end
        range.first = first
    end
    local cost = P.CostPlan(plan, market)
    title:SetText(profession .. "   " .. first .. " to " .. range.target)
    startLabel:SetText(range.manual and "Manual start" or P.Skill(profession) and "Current skill" or "Untrained")
    if cost.missing > 0 and cost.missing == #cost.lines then
        total:SetText(amber .. "Waiting for prices  /  " .. cost.missing .. " unpriced|r")
    elseif cost.missing > 0 then
        total:SetText(amber .. "Priced subtotal  " .. P.Money(cost.total) .. "|r   /   " .. cost.missing .. " unpriced")
    else total:SetText(green .. "Shopping total  " .. P.Money(cost.total) .. "|r") end
    local state = "Forever Profit AH  /  Trainer fees extra"
    if not market.shared and not market.own then state = "Enable Forever Profit and scan the AH for market prices."
    elseif cost.missing > 0 then state = "Check unpriced items in Shopping list. Refresh Forever Profit at the AH." end
    status:SetText(state)
    local shopping = (tab == "Craft order" or tab == "Shopping list") and api ~= nil
    addButton:SetShown(shopping)
    openButton:SetShown(shopping and api.OpenShopping ~= nil)
    local compare, budget = tab == "Compare recipes", tab == "Budget"
    previous:SetShown(compare and first < range.target); following:SetShown(compare and first < range.target)
    bandLabel:SetShown(compare and first < range.target)
    budgetBox:SetShown(budget); budgetLabel:SetShown(budget); budgetButton:SetShown(budget)
    pinButton:SetText(db.pin and db.pin.profession == profession and db.pin.target == range.target and "Unpin craft" or "Pin next craft")
    local rows, itemIDs, actions, recipes, materials = {}, {}, {}, {}, {}
    compareMaterials = nil
    if first >= range.target then
        rows[1] = green .. "Target reached.|r Choose a higher target to see the next steps."
        if first == cap then
            local training, directions = P.Training(profession, first)
            if training then rows[2] = training .. "\n" .. muted .. directions .. "|r" end
        end
    elseif tab == "Craft order" then
        if P.guidance[profession] then rows[#rows + 1] = muted .. P.guidance[profession] .. "|r" end
        for i, step in ipairs(plan.steps) do
            local body = craftTitle(step)
            if next(step.buy) then
                body = body .. "   " .. (cost.costs[i] and green .. P.Money(cost.costs[i]) or amber .. "Price pending") .. "|r"
            end
            if step.detail then body = body .. "\n" .. muted .. step.detail .. "|r" end
            if step.keep and step.keep > 0 then
                body = body .. "\n" .. green .. "Keep " .. step.keep .. " x " .. P.items[step.output] .. " for later steps.|r"
            end
            rows[#rows + 1] = body
            itemIDs[#rows] = step.output or step.itemID
            recipes[#rows] = step.recipe and step.recipe.name
            materials[#rows] = step.materials
        end
    elseif compare then
        local bands = {}
        for _, step in ipairs(plan.steps) do if step.recipe then bands[#bands + 1] = step end end
        bandIndex = math.min(math.max(1, bandIndex), math.max(1, #bands))
        local band = bands[bandIndex]
        previous:SetEnabled(bandIndex > 1)
        following:SetEnabled(bandIndex < #bands)
        bandLabel:SetText(band and ("Skill " .. band.first .. " to " .. band.last .. "   (" .. bandIndex .. "/" .. #bands .. ")") or "")
        if band then
            compareMaterials = {}
            for _, option in ipairs(P.Compare(profession, band, market)) do
                local recipe = option.recipe
                for id in pairs(recipe.mats) do compareMaterials[id] = true end
                local active = recipe.spell == band.spell
                local source = recipe.spell == band.suggested.spell and " · Suggested" or ""
                local price = option.perPoint and P.Money(option.perPoint) .. " per skill point" or "Price uncertain"
                rows[#rows + 1] = craftTitle({title = recipe.name, output = recipe.output, spell = recipe.spell})
                    .. source .. (active and green .. " · Selected|r" or cream .. " · Click to use|r")
                    .. "\n" .. muted .. price .. "   /   Bags cover " .. option.ready .. " crafts   /   " .. option.learning .. "|r"
                itemIDs[#rows], recipes[#rows] = recipe.output, recipe.name
                if not active then
                    actions[#rows] = function()
                        local replacement = recipe.spell ~= band.suggested.spell and recipe.spell or nil
                        db.choices[profession] = P.WithChoice(db.choices[profession], band.first, band.last, replacement)
                        P.UpdatePin(db, openView)
                        render(true)
                    end
                end
            end
            if #rows == 1 then rows[2] = "No other learned recipe covers this stretch. Open your own profession book to refresh learned recipes." end
        else rows[1] = "This range uses gathering activities and has no recipes to compare." end
    elseif budget then
        local highest, quote, nextQuote = P.Budget(profession, first, range.target, db.budget, market, buildOptions(profession, db.bags))
        rows[1] = green .. "Estimated skill " .. highest .. "   /   " .. P.Money(quote.total) .. " of " .. P.Money(db.budget) .. "|r"
        local breakdown = highest == first and nextQuote or quote
        local biggest
        for _, line in ipairs(breakdown.lines) do
            if line.cost and (not biggest or line.cost > biggest.cost) then biggest = line end
        end
        if biggest then
            rows[2] = (highest == first and "Largest priced purchase for the first point" or "Largest purchase through " .. highest)
                .. " · " .. biggest.amount .. " x " .. P.items[biggest.id] .. "   /   " .. P.Money(biggest.cost)
            itemIDs[2] = biggest.id
        end
        if nextQuote and nextQuote.missing > 0 then
            rows[#rows + 1] = amber .. "Skill " .. (highest + 1) .. " has an uncertain cost. Refresh these prices at the auction house.|r"
            for _, line in ipairs(nextQuote.lines) do
                if not line.cost then
                    rows[#rows + 1] = P.items[line.id] .. " · " .. line.source
                    itemIDs[#rows] = line.id
                end
            end
        elseif nextQuote then rows[#rows + 1] = "Reaching " .. (highest + 1) .. " costs an estimated " .. P.Money(nextQuote.total) .. " in total."
        else rows[#rows + 1] = "Your budget covers the selected target." end
        rows[#rows + 1] = muted .. "Includes planned shopping. Skill-up rolls can vary. Trainer fees are extra.|r"
    else
        for _, item in ipairs(cost.lines) do
            local price = item.cost and green .. P.Money(item.cost) .. "|r" or amber .. item.source .. "|r"
            local getIcon = C_Item and C_Item.GetItemIconByID or GetItemIcon
            local body = P.SuiteUI.iconText(getIcon and getIcon(item.id), string.format("%d x %s    %s", item.amount, P.items[item.id], price))
            if item.cost then
                body = body .. "\n" .. muted .. P.Money(math.floor(item.cost / item.amount + 0.5)) .. " each (avg)  /  " .. item.source .. "|r"
            end
            rows[#rows + 1] = body
            itemIDs[#rows] = item.id
        end
        if #rows == 0 then rows[1] = "This range needs no purchases." end
    end
    showRows(rows, itemIDs, reset, actions, recipes, materials)
    lastRevision = market.shared and market.shared.priceRevision
    nextAge = GetTime() + 30
    dirty = false
    return plan
end

local function setRange(first, target, manual, generate)
    if not first or not target or first ~= math.floor(first) or target ~= math.floor(target)
        or first < 1 or first > 300 or target < 1 or target > 300 or (manual and first > target) then
        status:SetText(amber .. "Enter skills from 1 to 300, with the target at or above the start.|r")
        return false
    end
    db.ranges[profession] = {first = first, target = target, manual = manual or false}
    fromBox:SetText(first)
    toBox:SetText(target)
    fromBox:ClearFocus()
    toBox:ClearFocus()
    local plan = render(true)
    if generate and plan and api and api.RefreshPrices then
        local message = api.RefreshPrices(P.PlanItems(plan), true)
        if message then status:SetText(message) end
    end
    return true
end

local function choose(name)
    if profession ~= name then bandIndex = 1 end
    profession, db.selected = name, name
    local saved = db.ranges[name]
    if type(saved) ~= "table" or type(saved.target) ~= "number" or saved.target < 1 or saved.target > 300 then
        local skill = currentSkill(name)
        saved = {target = math.min(300, (math.floor(skill / 75) + 1) * 75)}
    end
    for key, b in pairs(choices) do selected(b, key == name) end
    setRange(saved.manual and saved.first or currentSkill(name), saved.target, saved.manual)
end

local function create()
    window = CreateFrame("Frame", "ForeverProfessionPlansFrame", UIParent, "BackdropTemplate")
    window:Hide()
    window:SetSize(820, 540)
    window:SetScale(math.min(1, (UIParent:GetWidth() - 12) / 820, (UIParent:GetHeight() - 12) / 540))
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    if api then
        api.WindowBackground(window)
        api.DialogHeading(window, "Profession plans", "learning")
    else
        P.SuiteUI.surface(window)
        P.SuiteUI.heading(window, "Forever Profession Plans", icon, 34)
    end
    P.SuiteUI.region(window, 12, -46, 150, 470)
    P.SuiteUI.region(window, 171, -49, 633, 135)
    P.SuiteUI.region(window, 171, -249, 633, 248)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() window:Hide() end)
    window.close = close
    table.insert(UISpecialFrames, "ForeverProfessionPlansFrame")
    label(window, "GameFontNormal", "Professions", 21, -55)
    local nav = api and api.TabButton or button
    for i, name in ipairs(P.order) do
        local pick = name
        choices[name] = nav(window, pick, 17, -78 - (i - 1) * 33, 140, function() choose(pick) end)
    end
    pane = CreateFrame("Frame", nil, window)
    pane:SetPoint("TOPLEFT", 182, -52)
    pane:SetPoint("BOTTOMRIGHT", -20, 16)
    title = label(pane, "GameFontNormalLarge", "", 0, -4)
    startLabel = label(pane, "GameFontHighlightSmall", "Current skill", 0, -27)
    label(pane, "GameFontHighlightSmall", "Target", 83, -27)
    fromBox, toBox = edit(pane, 6), edit(pane, 89)
    local function apply(generate)
        local range = db.ranges[profession]
        local from = tonumber(fromBox:GetText())
        local manual = range.manual or from ~= range.first
        if not manual then from = currentSkill(profession) end
        return setRange(from, tonumber(toBox:GetText()), manual, generate)
    end
    local function generate() apply(true) end
    fromBox:SetScript("OnEnterPressed", generate)
    toBox:SetScript("OnEnterPressed", generate)
    button(pane, "Generate plan", 145, -42, 107, generate)
    button(pane, "My skill", 258, -42, 76, function()
        local skill = P.Skill(profession)
        if skill and skill > 0 then
            skill = math.min(300, skill)
            setRange(skill, tonumber(toBox:GetText()) or db.ranges[profession].target, false, true)
        else status:SetText("This character has no recorded skill in " .. profession .. ".") end
    end)
    bagButton = button(pane, "", 340, -42, 129, function()
        db.bags = not db.bags
        bagButton:SetText(db.bags and "Use bags: on" or "Use bags: off")
        render(false)
    end)
    bagButton:SetText(db.bags and "Use bags: on" or "Use bags: off")
    local refresh = button(pane, "Refresh prices", 475, -42, 132, function()
        if not apply() then return end
        local ids = P.PlanItems(build(profession, db.ranges[profession], db.bags))
        for id in pairs(compareMaterials or {}) do ids[id] = true end
        status:SetText(api.RefreshPrices(ids))
    end)
    refresh:SetShown(api ~= nil)
    total = label(pane, "GameFontNormal", "", 0, -81)
    status = label(pane, "GameFontHighlightSmall", "", 0, -103)
    status:SetWidth(603)
    for i, name in ipairs({"Craft order", "Shopping list", "Compare recipes", "Budget"}) do
        local pick = name
        tabs[name] = nav(pane, name, (i - 1) * 119, -139, 116, function()
            tab = pick
            for key, b in pairs(tabs) do selected(b, key == tab) end
            render(true)
        end)
    end
    pinButton = button(pane, "Pin next craft", 480, -139, 127, function()
        local target = db.ranges[profession].target
        if db.pin and db.pin.profession == profession and db.pin.target == target then db.pin = nil
        else db.pin = {profession = profession, target = target} end
        P.UpdatePin(db, openView)
        render(false)
    end)
    addButton = button(pane, "Add to shopping", 0, -167, 148, function()
        if not apply() then return end
        if not (api and api.AddShoppingPlan) then
            status:SetText("Update Forever Profit to 0.62.0 or later to add a plan.")
            return
        end
        local requests, supplies = P.ShoppingRequests(build(profession, db.ranges[profession], true))
        if #requests == 0 and not next(supplies) then
            status:SetText("This range has no crafts or supplies to add.")
            return
        end
        if api.AddShoppingPlan(profession, requests, supplies) then
            status:SetText(green .. profession .. " plan added to Forever Profit. Add again to replace this plan.|r")
        else
            status:SetText(amber .. "Could not add this plan. Your shopping list is unchanged.|r")
        end
    end)
    openButton = button(pane, "Open shopping", 154, -167, 137, function() api.OpenShopping() end)
    previous = button(pane, "Previous stretch", 0, -167, 140, function() bandIndex = bandIndex - 1; render(true) end)
    following = button(pane, "Next stretch", 146, -167, 130, function() bandIndex = bandIndex + 1; render(true) end)
    bandLabel = label(pane, "GameFontNormal", "", 292, -173)
    budgetLabel = label(pane, "GameFontHighlight", "Gold budget", 0, -173)
    budgetBox = CreateFrame("EditBox", nil, pane, "InputBoxTemplate")
    budgetBox:SetPoint("TOPLEFT", 90, -167)
    budgetBox:SetSize(93, 24)
    budgetBox:SetAutoFocus(false)
    budgetBox:SetMaxLetters(16)
    budgetBox:SetText(tostring(db.budget / 10000))
    local function calculate()
        local value = P.ParseGold(budgetBox:GetText())
        if not value then status:SetText("Enter a gold amount such as 20g or 0.50."); return end
        budgetBox:ClearFocus()
        db.budget = value
        render(true)
    end
    budgetBox:SetScript("OnEnterPressed", calculate)
    budgetBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    budgetButton = button(pane, "Calculate", 195, -167, 100, calculate)
    selected(tabs[tab], true)
    scroll = CreateFrame("ScrollFrame", "ForeverProfessionPlansScroll", pane, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -205)
    scroll:SetPoint("BOTTOMRIGHT", -29, 32)
    page = CreateFrame("Frame", nil, scroll)
    page:SetSize(580, 1)
    scroll:SetScrollChild(page)
    label(pane, "GameFontDisableSmall", "~ estimated crafts   /   Shift-left-click an item to fill the auction house search box.", 0, -452):SetWidth(607)
    window:SetScript("OnShow", function() choose(P.routes[db.selected] and db.selected or profession) end)
    window:SetScript("OnUpdate", function()
        local now = GetTime()
        if now < nextCheck then return end
        nextCheck = now + 1
        local market = P.Market()
        if dirty or now >= nextAge or lastRevision ~= (market.shared and market.shared.priceRevision) then render(false) end
    end)
end

openView = function(context)
    if not window then create() end
    window:Show()
    if type(context) == "table" and P.routes[context.profession] then
        db.ranges[context.profession] = {first = context.first, manual = context.manual, target = context.planTarget or context.target}
        tab = "Craft order"
        for key, b in pairs(tabs) do selected(b, key == tab) end
        choose(context.profession)
    elseif type(context) == "number" then
        local info = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID and C_TradeSkillUI.GetProfessionInfoBySkillLineID(context)
        for _, name in ipairs(P.order) do
            if P.routes[name].id == context or (info and P.routes[name].id == info.parentProfessionID) then choose(name); break end
        end
    elseif P.routes[context] then choose(context) end
    return window
end

local function openPlanner()
    if api then return api.Open() end
    return openView()
end

local function createLauncher()
    P.launcher = P.launcher or P.SuiteUI.launcher({
        title = "Forever Profession Plans", icon = icon, x = 1, y = -1,
        settings = function() return db end, target = "Skill plan",
        click = function()
            if window and window:IsVisible() then window:Hide() else openPlanner() end
        end,
        rightTarget = "Plan shopping list", rightClick = function()
            if openPlanner() then
                tab = "Shopping list"
                for key, b in pairs(tabs) do selected(b, key == tab) end
                render(true)
            end
        end,
    })
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
events:RegisterEvent("NEW_RECIPE_LEARNED")
events:RegisterEvent("SPELLS_CHANGED")
events:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "ForeverProfessionPlans" then return end
        db = type(ForeverProfessionPlansDB) == "table" and ForeverProfessionPlansDB or {}
        db.ranges = type(db.ranges) == "table" and db.ranges or {}
        db.choices = type(db.choices) == "table" and db.choices or {}
        db.budget = type(db.budget) == "number" and db.budget >= 0 and db.budget or 200000
        db.learned = type(db.learned) == "table" and db.learned or {}
        P.learnedRecipes = db.learned
        api = ForeverProfitPlansAPI
        if api then
            api.Register({openView = openView, vendorBooks = P.vendorBooks, shiftSearch = P.ShiftSearch, changed = function() render(false) end})
            if db.bags == nil then db.bags = true end
        end
        if not P.routes[db.selected] then
            for _, name in ipairs(P.order) do if P.Skill(name) then db.selected = name; break end end
        end
        ForeverProfessionPlansDB = db
        createLauncher()
        events:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        createLauncher()
        P.UpdatePin(db, openView)
        events:UnregisterEvent("PLAYER_LOGIN")
    else
        dirty = true
        if event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" or event == "NEW_RECIPE_LEARNED" then
            P.RememberRecipes()
        end
        if db and db.pin then P.UpdatePin(db, openView) end
    end
end)

SLASH_FOREVERPROFESSIONPLANS1 = "/profplans"
SLASH_FOREVERPROFESSIONPLANS2 = "/professionplans"
SlashCmdList.FOREVERPROFESSIONPLANS = function(message)
    if not openPlanner() then return end
    message = (message or ""):lower():match("^%s*(.-)%s*$")
    if message == "" then return end
    local name, first, target = message:match("^(.-)%s+(%d+)%s*[- ]%s*(%d+)$")
    if not name then name, target = message:match("^(.-)%s+(%d+)$") end
    for _, pick in ipairs(P.order) do
        if pick:lower() == (name or message) then
            choose(pick)
            if first then setRange(tonumber(first), tonumber(target), true, true)
            elseif target then setRange(currentSkill(pick), tonumber(target), false, true) end
            return
        end
    end
    status:SetText("Use /profplans Leatherworking 225, or /profplans Leatherworking 215 225.")
end
