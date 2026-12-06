local _, B = ...
local UI = B.SuiteUI
local PAGE = 13
local icon = "Interface\\Icons\\INV_Misc_Book_09"
local panel, entry, selected, book, results, first

local function label(parent, x, y, width, font)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    text:SetPoint("TOPLEFT", x, y)
    text:SetWidth(width)
    text:SetJustifyH("LEFT")
    return text
end

local function button(parent, text, x, y, w, h, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", x, y)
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
            panel:Hide()
            EventRegistry:TriggerEvent("Professions.ShowSelectedCraftingPage")
        else
            panel.status:SetText("The crafting page is unavailable for this recipe.")
        end
    end
end

local function refreshDetails()
    panel.detailsTitle:SetText(selected and selected.name or "No matching recipes")
    panel.category:SetText(selected and (B.categories[selected.category] or book.name) or "")
    panel.output:Hide()
    panel.native:SetShown(selected ~= nil)
    panel.status:SetText("")
    panel.scroll:SetVerticalScroll(0)
    for _, r in ipairs(panel.materialRows) do r:Hide() end
    if not selected then return end
    if selected.output > 0 then
        panel.output.link = "item:" .. selected.output
        panel.output.text:SetText(B.ItemName(selected.output))
        panel.output:Show()
    end
    local slots = B.Materials(selected)
    local used = 0
    local function material(text, id)
        used = used + 1
        local r = panel.materialRows[used]
        if not r then
            r = row(panel.materials, 0, -(used - 1) * 37, 218, 36)
            bindHover(r)
            panel.materialRows[used] = r
        end
        r.link = id and ("item:" .. id)
        r.text:SetText(text)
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
    panel.materials:SetHeight(math.max(1, used * 37))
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
        if selected and recipe == selected then r:LockHighlight() else r:UnlockHighlight() end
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
        if r.book == book then r:LockHighlight() else r:UnlockHighlight() end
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

local function attach(frame)
    local parent = frame.BookPage
    if not parent or entry then return end
    entry = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    entry:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -55, -23)
    entry:SetSize(120, 23); entry:SetText("Browse recipes")
    panel = CreateFrame("Frame", "ForeverProfessionBrowserPage", parent, "BackdropTemplate")
    panel:Hide()
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -43)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 9)
    panel:SetFrameLevel(parent:GetFrameLevel() + 20)
    panel:EnableMouse(true)
    UI.surface(panel, "window")
    panel.books, panel.rows, panel.materialRows = {}, {}, {}
    label(panel, 12, -12, 132, "GameFontNormal"):SetText("Professions")
    label(panel, 150, -12, 235, "GameFontNormal"):SetText("Search recipes")
    label(panel, 409, -12, 230, "GameFontNormal"):SetText("Recipe details")
    for i, profession in ipairs(B.books) do
        local r = row(panel, 7, -39 - (i - 1) * 25, 132, 24)
        r.book = profession
        r.text:SetText(profession.name)
        r:SetScript("OnClick", function(self) selectBook(self.book) end)
        panel.books[i] = r
    end
    panel.search = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    panel.search:SetSize(220, 23); panel.search:SetPoint("TOPLEFT", 157, -35)
    panel.search:SetAutoFocus(false)
    panel.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    panel.search:SetScript("OnTextChanged", search)
    for i = 1, PAGE do
        local r = row(panel, 145, -68 - (i - 1) * 30, 245, 29)
        r:SetScript("OnClick", function(self) selected = self.recipe; drawList(); refreshDetails() end)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", function(_, n) page(n > 0 and -1 or 1) end)
        bindHover(r)
        panel.rows[i] = r
    end
    panel.prev = button(panel, "<", 148, -463, 38, 23, function() page(-1) end)
    panel.counter = label(panel, 192, -469, 144)
    panel.next = button(panel, ">", 346, -463, 38, 23, function() page(1) end)
    panel.detailsTitle = label(panel, 409, -44, 228, "GameFontNormalLarge")
    panel.category = label(panel, 409, -96, 228, "GameFontHighlightSmall")
    panel.output = row(panel, 405, -124, 235, 36)
    bindHover(panel.output)
    label(panel, 409, -170, 230, "GameFontNormal"):SetText("Materials per craft")
    panel.scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", 405, -193)
    panel.scroll:SetPoint("BOTTOMRIGHT", panel, "TOPLEFT", 624, -380)
    panel.materials = CreateFrame("Frame", nil, panel.scroll)
    panel.materials:SetSize(218, 1); panel.scroll:SetScrollChild(panel.materials)
    panel.status = label(panel, 409, -396, 220)
    panel.native = button(panel, "Open in crafting page", 409, -460, 180, 25, nativeRecipe)
    panel:SetScript("OnShow", function() entry:SetText("My professions") end)
    panel:SetScript("OnHide", function(self) self.search:ClearFocus(); entry:SetText("Browse recipes") end)
    parent:HookScript("OnHide", function() panel:Hide() end)
    entry:SetScript("OnClick", function() if panel:IsShown() then panel:Hide() else B.Open() end end)
end

function B.Open(profession)
    if InCombatLockdown() then print("Forever Profession Browser: open the profession window after combat."); return end
    if not ProfessionsFrame and ProfessionsFrame_LoadUI then ProfessionsFrame_LoadUI() end
    local frame = ProfessionsFrame
    if not frame or not frame.BookPage or not frame.SelectBookPage then
        print("Forever Profession Browser: the WoW Forever Professions window is unavailable."); return
    end
    attach(frame)
    frame:SelectBookPage()
    ShowUIPanel(frame)
    if not frame.BookPage:IsShown() then frame:SelectBookPage() end
    panel:Show()
    selectBook(B.FindBook(profession) or B.FindBook(B.db.profession) or B.FindBook("Enchanting"))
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
