local _, B = ...
local UI = B.SuiteUI
local PAGE = 13
local icon = "Interface\\Icons\\INV_Misc_Book_09"
local panel, tab, selected, book, results, first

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

local function row(parent, x, y, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", x, y)
    b:SetSize(width, height)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    b.text = label(b, 5, -3, width - 9)
    return b
end

local function listRow(parent, y, width, height)
    local r = row(parent, 4, y, width, height)
    r.text:SetHeight(height - 3)
    r.text:SetJustifyV("MIDDLE")
    r.selection = UI.region(r, 0, 0, width, height, "selected")
    r.selection:Hide()
    r.marker = UI.region(r, 0, 0, 2, height, "heading")
    r.marker:Hide()
    return r
end

local function markRow(r, active)
    r.selection:SetShown(active)
    r.marker:SetShown(active)
    r.text:SetTextColor(unpack(active and UI.colors.heading or UI.colors.body))
end

local function hover(owner)
    if not owner.link then return end
    local tip = UI.beginTooltip(owner)
    if tip then tip:SetHyperlink(owner.link); tip:Show() end
end

local function bindHover(owner)
    owner:SetScript("OnEnter", hover)
    owner:SetScript("OnLeave", UI.hideTooltip)
    owner:HookScript("OnHide", UI.hideTooltip)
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

local function refreshDetails()
    panel.detailsTitle:SetText(selected and selected.name or "No matching recipes")
    panel.category:SetText(selected and (B.categories[selected.category] or book.name) or "")
    panel.materialHeading:SetShown(selected ~= nil)
    panel.scroll:SetShown(selected ~= nil)
    panel.output:Hide()
    panel.native:SetShown(selected ~= nil)
    panel.status:SetText("")
    panel.scroll:SetVerticalScroll(0)
    for _, r in ipairs(panel.materialRows) do r:Hide() end
    if not selected then return end
    if selected.output > 0 then
        panel.output.link = "item:" .. selected.output
        panel.output.text:SetText("Creates: " .. B.ItemName(selected.output))
        panel.output:SetHeight(math.max(22, panel.output.text:GetStringHeight() + 8))
        panel.output:Show()
    end
    panel.materialHeading:ClearAllPoints()
    panel.materialHeading:SetPoint("TOPLEFT", panel.output:IsShown() and panel.output or panel.category, "BOTTOMLEFT", 0, -13)
    local slots = B.Materials(selected)
    local used, height = 0, 0
    local width = math.max(10, panel.scroll:GetWidth())
    local function material(text, id)
        used = used + 1
        local r = panel.materialRows[used]
        if not r then
            r = row(panel.materials, 0, 0, width, 22)
            bindHover(r)
            panel.materialRows[used] = r
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -height)
        r:SetWidth(width)
        r.text:SetWidth(width - 9)
        r.link = id and ("item:" .. id)
        r.text:SetText(text)
        r:SetHeight(math.max(22, r.text:GetStringHeight() + 8))
        height = height + r:GetHeight()
        r:Show()
    end
    for _, slot in ipairs(slots) do
        local count = slot.count and (slot.count .. " × ") or ""
        local suffix = slot.optional and " (optional)" or ""
        if #slot.choices == 0 then material(count .. (slot.label or "Special reagent") .. suffix) end
        for k, id in ipairs(slot.choices) do
            local owned = C_Item.GetItemCount and C_Item.GetItemCount(id)
            local bags = owned and (" (" .. owned .. " in bags)") or ""
            material((k > 1 and "or " or "") .. count .. B.ItemName(id) .. suffix .. bags, id)
        end
    end
    if used == 0 then material("No item reagents listed.") end
    panel.materials:SetSize(width, math.max(1, height))
    if ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost and #slots > 0 then
        local total = B.MaterialQuote(slots)
        panel.status:SetText(total and ("Materials: " .. GetMoneyString(total))
            or "Forever Profit: price unavailable")
    end
end

local function drawList()
    for i, r in ipairs(panel.rows) do
        local recipe = results[first + i - 1]
        r.recipe = recipe
        r.link = recipe and (recipe.output > 0 and "item:" .. recipe.output or "spell:" .. recipe.id)
        r.text:SetText(recipe and recipe.name or "")
        r:SetShown(recipe ~= nil)
        markRow(r, selected ~= nil and recipe == selected)
    end
    panel.prev:SetEnabled(first > 1)
    panel.next:SetEnabled(first + PAGE <= #results)
    panel.counter:SetText(#results == 0 and "0 recipes" or
        string.format("%d–%d / %d", first, math.min(first + PAGE - 1, #results), #results))
end

local function search()
    if not book then return end
    results = B.Search(book, panel.search:GetText())
    first, selected = 1, results[1]
    drawList()
    refreshDetails()
end

local function selectBook(nextBook)
    book = nextBook
    B.db.profession = book.id
    if panel.search:GetText() ~= "" then panel.search:SetText("") end
    for _, r in ipairs(panel.books) do
        markRow(r, r.book == book)
    end
    search()
end

local function page(delta)
    local start = first + delta * PAGE
    if start < 1 or start > #results then return end
    first, selected = start, results[start]
    drawList()
    refreshDetails()
end

local function column(title, left, width)
    local pane = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    pane:SetPoint("TOPLEFT", left, -4)
    if width then
        pane:SetWidth(width)
        pane:SetPoint("BOTTOMLEFT", left, 4)
    else
        pane:SetPoint("BOTTOMRIGHT", -4, 4)
    end
    UI.surface(pane, "panel")
    UI.header(pane, 24)
    label(pane, 10, -9, 120, "GameFontNormal"):SetText(title)
    return pane
end

local function createPage(frame)
    panel = CreateFrame("Frame", "ForeverProfessionBrowserPage", frame, "BackdropTemplate")
    panel:Hide()
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -48)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 9)
    panel:EnableMouse(true)
    UI.surface(panel, "window")
    panel.books, panel.rows, panel.materialRows = {}, {}, {}
    local professions = column("Professions", 4, 132)
    local recipes = column("Search recipes", 140, 238)
    local details = column("Recipe details", 382)
    for i, profession in ipairs(B.books) do
        local r = listRow(professions, -34 - (i - 1) * 26, 124, 25)
        r.book = profession
        r.text:SetText(profession.name)
        r:SetScript("OnClick", function(self) selectBook(self.book) end)
        panel.books[i] = r
    end
    panel.search = CreateFrame("EditBox", nil, recipes, "InputBoxTemplate")
    panel.search:SetSize(214, 23); panel.search:SetPoint("TOPLEFT", 14, -35)
    panel.search:SetAutoFocus(false)
    panel.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    panel.search:SetScript("OnTextChanged", search)
    for i = 1, PAGE do
        local r = listRow(recipes, -67 - (i - 1) * 31, 230, 30)
        r:SetScript("OnClick", function(self) selected = self.recipe; drawList(); refreshDetails() end)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", function(_, n) page(n > 0 and -1 or 1) end)
        bindHover(r)
        panel.rows[i] = r
    end
    panel.prev = button(recipes, "<", 34, 23, function() page(-1) end)
    panel.prev:SetPoint("BOTTOMLEFT", 7, 8)
    panel.next = button(recipes, ">", 34, 23, function() page(1) end)
    panel.next:SetPoint("BOTTOMRIGHT", -7, 8)
    panel.counter = recipes:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.counter:SetPoint("BOTTOM", recipes, "BOTTOM", 0, 13)
    panel.detailsTitle = details:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.detailsTitle:SetPoint("TOPLEFT", 10, -38)
    panel.detailsTitle:SetPoint("TOPRIGHT", -10, -38)
    panel.detailsTitle:SetJustifyH("LEFT")
    panel.category = details:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.category:SetPoint("TOPLEFT", panel.detailsTitle, "BOTTOMLEFT", 0, -5)
    panel.category:SetPoint("TOPRIGHT", panel.detailsTitle, "BOTTOMRIGHT", 0, -5)
    panel.category:SetJustifyH("LEFT")
    panel.category:SetTextColor(unpack(UI.colors.muted))
    panel.output = row(details, 0, 0, 225, 32)
    panel.output:ClearAllPoints()
    panel.output:SetPoint("TOPLEFT", panel.category, "BOTTOMLEFT", 0, -7)
    bindHover(panel.output)
    panel.materialHeading = details:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.materialHeading:SetText("Materials per craft")
    panel.materialHeading:SetPoint("TOPLEFT", panel.category, "BOTTOMLEFT", 0, -13)
    panel.scroll = CreateFrame("ScrollFrame", nil, details, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", panel.materialHeading, "BOTTOMLEFT", -4, -5)
    panel.scroll:SetPoint("BOTTOMRIGHT", details, "BOTTOMRIGHT", -27, 84)
    panel.materials = CreateFrame("Frame", nil, panel.scroll)
    panel.materials:SetSize(1, 1); panel.scroll:SetScrollChild(panel.materials)
    panel.status = details:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.status:SetPoint("BOTTOMLEFT", 10, 43)
    panel.status:SetPoint("BOTTOMRIGHT", -10, 43)
    panel.status:SetJustifyH("LEFT")
    panel.native = button(details, "Open in crafting page", 180, 25, nativeRecipe)
    panel.native:SetPoint("BOTTOMLEFT", 8, 7)
    panel:SetScript("OnHide", function(self)
        self.search:ClearFocus()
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
        refreshDetails()
    end
end

local function launcher()
    if not B.minimap then
        B.minimap = UI.launcher({title="Forever Profession Browser", icon=icon, x=1, y=0,
            settings=function() return B.db end, target="Browse recipes", rightTarget="Enchanting",
            click=function() if panel and panel:IsVisible() then HideUIPanel(ProfessionsFrame) else B.Open() end end,
            rightClick=function() B.Open("Enchanting") end})
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGIN" or name == "ForeverProfessionBrowser" then
        ForeverProfessionBrowserDB = ForeverProfessionBrowserDB or {}
        B.db = ForeverProfessionBrowserDB
        launcher()
    end
    if B.db and ProfessionsFrame then attach(ProfessionsFrame) end
end)
SLASH_FOREVERPROFESSIONBROWSER1 = "/fpb"
SlashCmdList.FOREVERPROFESSIONBROWSER = function(input) B.Open((input or ""):match("^%s*(.-)%s*$")) end
