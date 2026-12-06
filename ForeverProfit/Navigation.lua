local _, FP = ...
local sections = {{"recipes", "Recipes"}, {"planning", "Skill plans"}, {"wishlist", "Wishlist"}, {"flips", "Flips"}, {"history", "History"},
    {"professions", "Professions"}, {"settings", "Settings"}}
-- Keep action links and cached views reachable without duplicating the AH tabs.
local actionSections = {stock = true, shopping = true, selling = true, deals = true}

function FP.RefreshNavigationTabs(f)
    local step = 816 / (FP.professionPlans and #sections or #sections - 1)
    local x = 12
    for _, spec in ipairs(sections) do
        local key = spec[1]
        if key ~= "planning" or FP.professionPlans then
            local tab = f.tabs[key]
            if not tab then
                tab = FP.TabButton(f, spec[2], x, -56, step - 3, function() FP.Navigate(key, nil, true) end)
                f.tabs[key] = tab
            else
                tab:ClearAllPoints()
                tab:SetPoint("TOPLEFT", x, -56)
                tab:SetWidth(step - 3)
            end
            tab:SetSelected((f.section or "recipes") == key)
            x = x + step
        end
    end
end

function FP.CreateSectionTabs(parent, section, x, y, selected)
    local specs = section == "shopping" and {{"materials", "Materials"}, {"queue", "Craft queue"}} or
        {{"general", "General"}, {"selling", "Selling"}}
    local tabs = {}
    for i, spec in ipairs(specs) do
        local key = spec[1]
        local tab = FP.TabButton(parent, spec[2], x + (i - 1) * 155, y, 147,
            function() FP.Navigate(section, key, true) end)
        tab:SetSelected(key == (selected or specs[1][1])); tabs[key] = tab
    end
    return tabs
end

local function workspace()
    if FP.frame then return FP.frame end
    local f = CreateFrame("Frame", "ForeverProfitFrame", UIParent, "BackdropTemplate")
    FP.frame = f
    f:SetSize(840, 556); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true); f:EnableMouse(true); FP.WindowBackground(f)
    FP.HeaderArt(f, 44)
    f.logo = FP.CreateItemIcon(f, 36, 15, -7); f.logo:SetTexture(FP.Icons.logo); f.logo:SetTexCoord(0, 1, 0, 1)
    FP.Label(f, "Forever Profit", 62, -10, 440, "GameFontNormalLarge", FP.Palette.heading)
    FP.Label(f, "Professions and auction tools", 63, -29, 440, nil, FP.Palette.muted)
    FP.Label(f, "v" .. FP.version, 710, -17, 85, nil, FP.Palette.muted):SetJustifyH("RIGHT")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3); close:SetScript("OnClick", function() f:Hide() end)
    f.tabs = {}
    FP.RefreshNavigationTabs(f)
    f.content = CreateFrame("Frame", nil, f); f.content:SetPoint("TOPLEFT", 10, -94); f.content:SetSize(820, 472)
    f.views = {}
    FP.RegisterLayoutDialog(f)
    table.insert(UISpecialFrames, "ForeverProfitFrame")
    return f
end

local function dock(host, view)
    if not view.fpDocked then
        view.fpDocked = true; view:SetParent(host.content); view:SetScale(1); view:SetFrameStrata("DIALOG")
        view:SetMovable(false); view:RegisterForDrag()
        view:SetScript("OnDragStart", nil); view:SetScript("OnDragStop", nil)
        if view.close then view.close:Hide() end
        view:HookScript("OnHide", function()
            if not FP.navigationSwitching and host.activeView == view then host:Hide() end
        end)
        host.views[#host.views + 1] = view
    end
    view:ClearAllPoints(); view:SetPoint("TOP", host.content, "TOP", 0, 0)
    host.content:SetHeight(view:GetHeight()); host:SetHeight(view:GetHeight() + 104)
    host:SetScale(math.min(1, UIParent:GetWidth() / 880, UIParent:GetHeight() / (host:GetHeight() + 60)))
    host.activeView = view; view:Show()
end

function FP.Navigate(section, detail, main, context)
    if not FP.db then return false end
    if FP.Call(InCombatLockdown) then FP.Say("Open Forever Profit after combat."); return false end
    section = section or "recipes"
    if section == "planning" and not FP.professionPlans then
        FP.Say("Enable Forever Profession Plans to open skill plans.")
        return false
    end
    -- Recipe purchases live exclusively in the AH; even old command/action
    -- links must not reopen the retired standalone buying view.
    if section == "recipes" and detail == "buy" then return FP.OpenAuctionRecipeMarket(context) end
    if not main and FP.ahOpen and (section == "selling" or section == "deals" or
        (section == "recipes" and detail ~= "buy") or (section == "shopping" and detail ~= "queue")) and FP.AttachAuctionUI() then
        if FP.frame then FP.frame:Hide() end
        if section == "selling" then return FP.OpenAuctionSelling(detail) end
        if section == "deals" then return FP.OpenAuctionDeals(detail) end
        AuctionHouseFrame:SetDisplayMode(section == "shopping" and FP.shoppingMode or FP.recipeMode)
        FP.Refresh(); return true
    end
    local valid = actionSections[section]
    for _, spec in ipairs(sections) do if spec[1] == section then valid = true; break end end
    if not valid then return false end
    local f = workspace()
    local previousView, previousSection, previousDetail = f.activeView, f.section, f.detail
    FP.navigationSwitching, FP.navigationHost = true, f.content
    local ok, view = pcall(function()
        for _, view in ipairs(f.views) do view:Hide() end
        f.section, f.detail = section, detail
        local view
        if section == "recipes" or (section == "shopping" and detail ~= "queue") or section == "selling" then
            if not f[section] then
                local build = section == "recipes" and FP.CreateRecipePanel or section == "shopping" and FP.CreateShoppingPanel or FP.CreateSellingPanel
                f[section] = build(f.content, true)
            end
            view = f[section]
            if section == "selling" then view.mode, view.page, view.selected = detail or "inventory", 1, nil end
        elseif section == "deals" then
            local key = detail == "disenchant" and "disenchantDeals" or "deals"
            if not f[key] then f[key] = FP.CreateVendorDealsPanel(f.content, detail) end
            view = f[key]
        elseif section == "stock" or section == "history" or section == "shopping" then
            FP.OpenToolsView(section == "stock" and "stock" or section == "history" and "profit" or "queue"); view = FP.toolsFrame
        elseif section == "planning" then
            view = FP.professionPlans.openView(context)
        elseif section == "wishlist" then
            if not f.wishlist then f.wishlist = FP.CreateWishlistPanel(f.content) end
            view = f.wishlist
        elseif section == "flips" then
            if not f.flips then f.flips = FP.CreateFlipPanel(f.content) end
            view = f.flips
        elseif section == "professions" then FP.OpenProfessionsView(); view = FP.professionsFrame
        elseif section == "settings" then
            if detail == "selling" then FP.OpenSellSettingsView(); view = FP.sellSettingsFrame
            else FP.OpenSettingsView(); view = FP.settingsFrame end
        end
        return view
    end)
    FP.navigationHost = nil
    if not ok then
        f.section, f.detail, f.activeView = previousSection, previousDetail, previousView
        if previousView then previousView:Show() end
        FP.navigationSwitching = nil
        error(view, 0)
    end
    if view then
        dock(f, view)
        for key, tab in pairs(f.tabs) do tab:SetSelected(key == section) end
        f:Show()
    end
    FP.navigationSwitching = nil
    if view and section == "selling" and FP.ahOpen and (detail == "listed" or FP.listed.ownedReady ~= true) then
        FP.listed.needOwned = true; FP.RefreshOwnedAuctions()
    end
    if view and (section == "recipes" or section == "shopping") then FP.QueueRecipeScan() end
    FP.Refresh(); return view ~= nil
end

function FP.ShowWindow(kind) return FP.Navigate(kind or "recipes") end
function FP.ShowTools(mode) return FP.Navigate(mode == "stock" and "stock" or mode == "profit" and "history" or "shopping", mode == "queue" and "queue" or nil, true) end
FP.ShowRecipeMarket = FP.OpenAuctionRecipeMarket
FP.OpenRecipeMarketView = FP.OpenAuctionRecipeMarket
function FP.ShowProfessions() return FP.Navigate("professions", nil, true) end
function FP.ShowSettings() return FP.Navigate("settings", "general", true) end
function FP.ShowSellSettings() return FP.Navigate("settings", "selling", true) end
function FP.ShowSellingTools(mode)
    return FP.Navigate("selling", mode, FP.frame and FP.frame:IsVisible() and FP.frame.section == "selling")
end
