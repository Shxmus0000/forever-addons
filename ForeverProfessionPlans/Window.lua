local _, P = ...
local window, db, pane, page, scroll, fromBox, toBox, total, status, bagButton, title
local icon = "Interface\\Icons\\INV_Scroll_03"
local profession, tab = "Leatherworking", "Craft order"
local choices, tabs, labels = {}, {}, {}
local dirty, lastRevision, nextCheck, nextAge = false, nil, 0, 0
local api, skipButton, startLabel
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

local function planKey(name, range)
    return name .. "/" .. (range.manual and range.first or "current") .. "/" .. range.target
end

local function currentSkill(name)
    return math.min(300, math.max(1, P.Skill(name) or 1))
end

local function build(name, range, stock, bagsOnly)
    local skill, cap = P.Skill(name)
    local first = range.manual and range.first or math.min(300, math.max(1, skill or 1))
    return P.Build(name, math.min(first, range.target), range.target, {
        cap = cap, useBags = stock, countItem = stock and not bagsOnly and api and api.CountStock or nil
    }), first
end

local function materialText(mats)
    local parts = {}
    for id, qty in pairs(mats or {}) do parts[#parts + 1] = P.items[id] .. " x" .. qty end
    table.sort(parts)
    return table.concat(parts, "   /   ")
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

local function showRows(rows, itemIDs, reset)
    local y = 2
    for i, line in ipairs(rows) do
        local text = labels[i]
        if not text then
            text = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            text:SetJustifyH("LEFT")
            text:SetJustifyV("TOP")
            local hover = CreateFrame("Frame", nil, page)
            hover:SetAllPoints(text)
            hover:EnableMouse(true)
            hover:SetScript("OnEnter", showItemTip)
            hover:SetScript("OnLeave", P.SuiteUI.hideTooltip)
            hover:SetScript("OnHide", P.SuiteUI.hideTooltip)
            text.hover = hover
            labels[i] = text
        end
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", 0, -y)
        text:SetWidth(page:GetWidth() - 8)
        text:SetText(line)
        text:Show()
        local hover = text.hover
        local changed = hover.itemID ~= itemIDs[i]
        hover.itemID = itemIDs[i]
        hover:SetShown(hover.itemID ~= nil)
        if changed and hover.itemID and GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == hover then showItemTip(hover) end
        y = y + math.ceil(text:GetStringHeight()) + 9
    end
    for i = #rows + 1, #labels do labels[i]:Hide(); labels[i].hover:Hide() end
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
    local plan, first = build(profession, range, db.bags)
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
    local key = planKey(profession, range)
    status:SetText(api and api.Status(key) or state)
    if skipButton then skipButton:SetShown(api.CanSkip(key) and true or false) end
    local rows, itemIDs = {}, {}
    if first >= range.target then
        rows[1] = green .. "Target reached.|r Choose a higher target to see the next steps."
    elseif tab == "Craft order" then
        if P.guidance[profession] then rows[#rows + 1] = muted .. P.guidance[profession] .. "|r" end
        for i, step in ipairs(plan.steps) do
            local body = craftTitle(step)
            if next(step.buy) then
                body = body .. "   " .. (cost.costs[i] and green .. P.Money(cost.costs[i]) or amber .. "Price pending") .. "|r"
            end
            if step.detail then body = body .. "\n" .. muted .. step.detail .. "|r" end
            if step.materials then body = body .. "\n" .. cream .. materialText(step.materials) .. "|r" end
            if step.keep and step.keep > 0 then
                body = body .. "\n" .. green .. "Keep " .. step.keep .. " x " .. P.items[step.output] .. " for later steps.|r"
            end
            rows[#rows + 1] = body
            itemIDs[#rows] = step.output
        end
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
    showRows(rows, itemIDs, reset)
    lastRevision = market.shared and market.shared.priceRevision
    nextAge = GetTime() + 30
    dirty = false
end

local function setRange(first, target, manual)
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
    render(true)
    return true
end

local function choose(name)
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
    P.SuiteUI.region(window, 171, -218, 633, 279)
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
    local function apply()
        local range = db.ranges[profession]
        local from = tonumber(fromBox:GetText())
        local manual = range.manual or from ~= range.first
        if not manual then from = currentSkill(profession) end
        return setRange(from, tonumber(toBox:GetText()), manual)
    end
    fromBox:SetScript("OnEnterPressed", apply)
    toBox:SetScript("OnEnterPressed", apply)
    button(pane, "Generate plan", 145, -42, 107, apply)
    button(pane, "My skill", 258, -42, 76, function()
        local skill = P.Skill(profession)
        if skill and skill > 0 then
            skill = math.min(300, skill)
            setRange(skill, tonumber(toBox:GetText()) or db.ranges[profession].target)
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
        if api then status:SetText(api.RefreshPrices(build(profession, db.ranges[profession], db.bags).shopping)) end
    end)
    refresh:SetShown(api ~= nil)
    total = label(pane, "GameFontNormal", "", 0, -81)
    status = label(pane, "GameFontHighlightSmall", "", 0, -103)
    status:SetWidth(603)
    for i, name in ipairs({"Craft order", "Shopping list"}) do
        local pick = name
        tabs[name] = nav(pane, name, (i - 1) * 124, -139, 120, function()
            tab = pick
            for key, b in pairs(tabs) do selected(b, key == tab) end
            render(true)
        end)
    end
    local buyButton = button(pane, "Buy entire plan", 453, -139, 154, function()
        if not apply() then return end
        if not api then status:SetText("Enable Forever Profit 0.40 or later to buy this plan."); return end
        local name, range = profession, db.ranges[profession]
        api.Buy(planKey(name, range), function(bagsOnly) return build(name, range, true, bagsOnly).shopping end,
            {profession = name, first = range.first, manual = range.manual, target = range.target})
        render(false)
    end)
    buyButton:SetShown(api ~= nil)
    if api then
        skipButton = button(pane, "Skip material", 324, -139, 121, function()
            api.Skip(planKey(profession, db.ranges[profession]))
        end)
        skipButton:Hide()
    end
    selected(tabs[tab], true)
    scroll = CreateFrame("ScrollFrame", "ForeverProfessionPlansScroll", pane, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -176)
    scroll:SetPoint("BOTTOMRIGHT", -29, 32)
    page = CreateFrame("Frame", nil, scroll)
    page:SetSize(580, 1)
    scroll:SetScrollChild(page)
    label(pane, "GameFontDisableSmall", api and "~ estimated crafts   /   Checkout credits bags, mailbox and incoming purchases" or "~ estimated crafts", 0, -452):SetWidth(607)
    window:SetScript("OnShow", function() choose(P.routes[db.selected] and db.selected or profession) end)
    window:SetScript("OnUpdate", function()
        local now = GetTime()
        if now < nextCheck then return end
        nextCheck = now + 1
        local market = P.Market()
        if dirty or now >= nextAge or lastRevision ~= (market.shared and market.shared.priceRevision) then render(false) end
    end)
end

local function openView(context)
    if not window then create() end
    window:Show()
    if type(context) == "table" and P.routes[context.profession] then
        db.ranges[context.profession] = {first = context.first, manual = context.manual, target = context.target}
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
events:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "ForeverProfessionPlans" then return end
        db = type(ForeverProfessionPlansDB) == "table" and ForeverProfessionPlansDB or {}
        db.ranges = type(db.ranges) == "table" and db.ranges or {}
        api = ForeverProfitPlansAPI
        if api then
            api.Register({openView = openView, vendorBooks = P.vendorBooks, changed = function() render(false) end})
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
        events:UnregisterEvent("PLAYER_LOGIN")
    else dirty = true end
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
            if first then setRange(tonumber(first), tonumber(target), true)
            elseif target then setRange(currentSkill(pick), tonumber(target)) end
            return
        end
    end
    status:SetText("Use /profplans Leatherworking 225, or /profplans Leatherworking 215 225.")
end
