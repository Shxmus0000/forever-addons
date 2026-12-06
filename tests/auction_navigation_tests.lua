local function fixture()
    RecipeMarketFixture(); SaveRecipeOffer(1000)
    local ah = NewAH(); FP.ahAttached, FP.ahOpen = nil, true
    ah:SetPoint('TOPLEFT', UIParent, 'TOPLEFT', 20, -30)
    for _, name in ipairs({'ItemSellFrame', 'CommoditiesSellFrame', 'WoWTokenSellFrame'}) do
        ah[name] = ah[name] or CreateFrame('Frame', nil, ah); ah[name].GetItem = function() end
    end
    FP.AttachAuctionUI(); if FP.frame then FP.frame:Hide() end
    FP.db.settings.autoScan = false
    return ah
end

test('focused auction pages contain no main menu or recipe-buying shortcut', function()
    local ah = fixture()
    for _, page in ipairs({ah.ForeverProfitRecipes, ah.ForeverProfitShopping, ah.ForeverProfitSelling}) do
        assert(not page.tabs and not page.navigation and not page.marketTabs)
        for _, child in ipairs(page.children) do
            local text = child:GetText()
            assert(text ~= 'Skill plans' and text ~= 'History' and text ~= 'Settings' and text ~= 'Buy recipes')
        end
        if page == ah.ForeverProfitSelling then
            assert(not page.guide)
        else
            assert(page.guide.fpGuided and page.guide:GetText() == 'Next step: guide me')
        end
    end
    FP.Navigate('settings', nil, true)
    assert(not FP.frame.tabs.planning and FP.frame.tabs.history:IsVisible())
    FP.Navigate('recipes', nil, true)
    assert(not FP.frame.guide and not FP.frame.recipes.guide)
end)

test('native bottom tabs select exactly one deal or recipe market page and retain its state', function()
    local ah = fixture()
    local specs = {{7, FP.vendorDealsMode, 'Vendor deals', 'vendor'},
        {8, FP.disenchantDealsMode, 'Disenchanting deals', 'disenchant'},
        {9, FP.recipeMarketMode, 'Buy recipes'}}
    for _, spec in ipairs(specs) do
        ah:SetDisplayMode(ah.Tabs[spec[1]].displayMode)
        assert(ah.displayMode == spec[2] and ah.title == 'Forever Profit - ' .. spec[3]); near(ah.selectedTab, spec[1])
        local host = ah.ForeverProfitDeals
        assert(host:IsVisible() == (spec[4] ~= nil))
        assert(ah.ForeverProfitRecipeMarket:IsVisible() == (spec[4] == nil))
        for _, kind in ipairs({'vendor', 'disenchant'}) do
            if host[kind] then
                assert(host[kind]:IsVisible() == (spec[4] == kind))
                assert(not host[kind].vendorTab and not host[kind].disenchantTab)
            end
        end
    end
    local market = ah.ForeverProfitRecipeMarket.panel; Click(market.rows[1]); local selected = market.selectedMarketItem
    local frames = #FRAMES
    for _ = 1, 3 do
        for _, spec in ipairs(specs) do ah:SetDisplayMode(spec[2]) end
    end
    near(#FRAMES, frames); assert(market.selectedMarketItem == selected)
end)

test('legacy buying links open the native market and cannot open buying outside the AH', function()
    local ah = fixture()
    for _, open in ipairs({function() return FP.Navigate('recipes', 'buy', true, 165) end,
        function() return FP.OpenRecipeMarketView(165) end, function() return FP.ShowRecipeMarket(165) end}) do
        FP.Navigate('recipes', nil, true); assert(open()); assert(not FP.frame:IsVisible())
        assert(ah.ForeverProfitRecipeMarket.panel:IsVisible() and ah.displayMode == FP.recipeMarketMode)
        ah:Hide(); FP.ahOpen = false; FP.Navigate('recipes', nil, true)
        assert(not open() and FP.frame.recipes:IsVisible())
        ah:Show(); FP.ahOpen = true
    end
end)

test('recipe buying retains its selection and assessment quantity when returning from the workspace', function()
    fixture(); FP.ShowRecipeMarket(165)
    local market = AuctionHouseFrame.ForeverProfitRecipeMarket.panel
    Click(market.rows[1]); local selection = market.selectedMarketItem
    market.controls.learn.crafts:SetText('3'); market.controls.learn.crafts:GetScript('OnEnterPressed')(market.controls.learn.crafts)
    FP.ShowProfessions(); assert(FP.professionsFrame:IsVisible())
    FP.frame:Hide(); AuctionHouseFrame:SetDisplayMode(FP.recipeMarketMode)
    assert(market.selectedMarketItem == selection and market.current.itemID == selection)
    assert(market.headers[4]:GetText() == 'AFTER 3 CRAFTS')
end)

test('recipe buying defers navigation in combat without changing the open page', function()
    local ah = fixture(); ah:SetDisplayMode(FP.recipeMode)
    local combat = InCombatLockdown; InCombatLockdown = function() return true end
    assert(not FP.ShowRecipeMarket(165)); assert(ah.displayMode == FP.recipeMode)
    assert(not ah.ForeverProfitRecipeMarket.panel)
    InCombatLockdown = combat
end)

test('hidden recipe buying page does not price opportunities during other page refreshes', function()
    fixture(); FP.ShowRecipeMarket(165); AuctionHouseFrame:SetDisplayMode(FP.recipeMode)
    local opportunities = FP.AuctionRecipeOpportunities
    FP.AuctionRecipeOpportunities = function() error('hidden recipe page repriced') end
    FP.RefreshRecipeMarketUI(); FP.Refresh()
    FP.AuctionRecipeOpportunities = opportunities
end)

test('commands and minimap still open the main tools removed from AH navigation', function()
    local ah = fixture()
    for _, section in ipairs({'history', 'professions', 'settings', 'recipes'}) do
        SlashCmdList.FOREVERPROFIT(section); assert(FP.frame.section == section and FP.frame:IsVisible())
    end
    FP.frame:Hide(); FP.launcher.ignoreClickUntil = nil
    FP.launcher:GetScript('OnClick')(FP.launcher, 'LeftButton')
    assert(FP.frame:IsVisible() and FP.frame.section == 'recipes')
    SlashCmdList.FOREVERPROFIT('vendor'); assert(ah.displayMode == FP.vendorDealsMode and not FP.frame:IsVisible())
    SlashCmdList.FOREVERPROFIT('disenchant'); assert(ah.displayMode == FP.disenchantDealsMode)
    SlashCmdList.FOREVERPROFIT('buyrecipes'); assert(ah.displayMode == FP.recipeMarketMode)
    SlashCmdList.FOREVERPROFIT('shopping'); assert(ah.displayMode == FP.shoppingMode)
    SlashCmdList.FOREVERPROFIT('selling'); assert(ah.displayMode == FP.sellingMode)
end)

test('compact bottom tabs fit one row and reuse frames when resized', function()
    local ah = fixture(); local frames = #FRAMES
    local originalWidth = ah:GetWidth()
    local labels = {'Buy', 'Sell', 'Auctions', 'Recipes', 'Shopping', 'Selling', 'Vendor', 'Disenchanting', 'Buy recipes'}
    for i, tab in ipairs(ah.Tabs) do assert(tab:GetText() == labels[i]); near(tab:GetScale(), 1) end
    -- Simulate longer localized text or another addon extending the native tab row.
    local originalText = ah.Tabs[8]:GetText(); ah.Tabs[8]:SetText('Disenchanting opportunities')
    for _, width in ipairs({800, 700, 1000, 800}) do
        ah:SetWidth(width); FP.LayoutAuctionTabs(ah)
        local rows, last = {}, nil
        for _, tab in ipairs(ah.Tabs) do
            local anchor, relative, relativeAnchor, x, y = tab:GetPoint(1)
            assert(anchor == 'BOTTOMLEFT' and relative == ah and relativeAnchor == 'BOTTOMLEFT')
            local scale = tab:GetScale()
            local left, right = (x - 3) * scale, (x + tab:GetWidth() + 8) * scale
            assert(left >= 0 and right <= width - 8 + .001)
            if last then near(y * scale, last.y); assert(left > last.right) end
            rows[y * scale] = true; last = {y=y * scale,right=right}
        end
        local count = 0; for _ in pairs(rows) do count = count + 1 end
        near(ah.fpTabRows, 1); near(count, 1)
        if width == 700 then assert(ah.Tabs[1]:GetScale() < 1) end
        if width == 1000 then near(ah.Tabs[1]:GetScale(), 1) end
    end
    near(#FRAMES, frames); ah.Tabs[8]:SetText(originalText); ah:SetWidth(originalWidth)
    FP.LayoutAuctionTabs(ah)
    for _, tab in ipairs(ah.Tabs) do near(tab:GetScale(), 1) end
end)

test('automatic window layout reserves room for the compact auction tab row', function()
    local ah, profession, details, guide = LayoutFixture(1366, 768)
    ah.Tabs[8]:SetText('Disenchanting opportunities'); ah.Tabs[9]:SetText('Buy profession recipe books')
    FP.LayoutAuctionTabs(ah); near(ah.fpTabRows, 1)
    CLOCK = CLOCK + 1; FP.RequestLayout(); FP.LayoutTick()
    local occupied = FP.FrameBounds(ah, 0, ah.fpTabsHeight)
    assert(occupied.y + occupied.h <= UIParent:GetHeight())
    for _, f in ipairs({profession, details, guide}) do
        if f:IsVisible() then assert(not FP.LayoutOverlaps(occupied, FP.FrameBounds(f))) end
    end
end)

test('prominent guide actions open the workflow without submitting purchases or crafts', function()
    WorkflowFixture(); local ah = AuctionHouseFrame
    local show, calls = FP.ShowWorkflow, 0
    FP.ShowWorkflow = function() calls = calls + 1; return show() end
    for _, mode in ipairs({FP.recipeMode, FP.shoppingMode}) do
        ah:SetDisplayMode(mode); local page = ah[mode[1]]
        Click(page.guide); assert(FP.db.settings.workflowVisible)
    end
    near(calls, 2); FP.ShowWorkflow = show
    local help, explanation = FP.ShowHelpTooltip
    FP.ShowHelpTooltip = function(_, _, text) explanation = text end
    ah.ForeverProfitShopping.guide:GetScript('OnEnter')(ah.ForeverProfitShopping.guide)
    assert(explanation:find('Scan > Buy > Collect > Craft > Sell', 1, true))
    assert(explanation:find('control of each purchase and craft', 1, true))
    FP.ShowHelpTooltip = help
end)

local function separatedTabArt(ah)
    local previous
    for _, tab in ipairs(ah.Tabs) do
        local _, _, _, x, y = tab:GetPoint(1)
        local scale = tab:GetScale()
        -- Read the actual XML anchors, including the selected texture overhang.
        local left = math.min(NATIVE_TAB_ANCHORS.Left.x, NATIVE_TAB_ANCHORS.LeftActive.x)
        local right = math.max(NATIVE_TAB_ANCHORS.Right.x, NATIVE_TAB_ANCHORS.RightActive.x)
        assert((x + left) * scale >= 0 and (x + tab:GetWidth() + right) * scale < ah:GetWidth())
        if previous then near(y * scale, previous.y); assert((x + left) * scale > previous.right) end
        previous = {right = (x + tab:GetWidth() + right) * scale, y = y * scale}
    end
end

test('native tab padding and selected artwork do not overlap in any auction mode', function()
    local ah = fixture()
    -- Keep the native 20px text inset without adding 20px of auction padding.
    near(ah.Tabs[8]:GetWidth(), ah.Tabs[8].Text:GetStringWidth() + 20)
    for _, mode in ipairs({FP.recipeMode, FP.shoppingMode, FP.sellingMode, FP.vendorDealsMode, FP.disenchantDealsMode, FP.recipeMarketMode,
        AuctionHouseFrameDisplayMode.Buy, AuctionHouseFrameDisplayMode.ItemSell, AuctionHouseFrameDisplayMode.Auctions}) do
        ah:SetDisplayMode(mode); separatedTabArt(ah)
        for i, tab in ipairs(ah.Tabs) do assert(tab.RightActive:IsShown() == (i == ah.selectedTab)) end
    end
end)

test('late native tab resizing and reopening reflow the row without recreating controls', function()
    local ah = fixture(); ah:SetDisplayMode(FP.disenchantDealsMode); local frames = #FRAMES
    local tab = ah.Tabs[8]; tab:SetText('Disenchanting opportunities and material profits')
    tab:Hide(); tab:Show(); separatedTabArt(ah)
    -- PanelTabButtonMixin also resizes after a display-size event with default padding.
    PanelTemplates_TabResize(tab, nil, nil, 70); separatedTabArt(ah)
    near(tab:GetWidth(), tab.Text:GetStringWidth() + 20)
    for _, other in ipairs(ah.Tabs) do other:Hide(); other:Show() end
    separatedTabArt(ah); assert(ah.displayMode == FP.disenchantDealsMode); near(#FRAMES, frames)
    assert(not ah.fpLayingOutTabs)
end)

test('taller native tab artwork stays in one row with room below the auction house', function()
    local ah = fixture(); ah.Tabs[1].RightActive:SetHeight(44); FP.LayoutAuctionTabs(ah)
    near(ah.fpTabRows, 1); near(ah.fpTabsHeight, 44)
    separatedTabArt(ah)
    local previousY
    for _, tab in ipairs(ah.Tabs) do
        local _, _, _, _, y = tab:GetPoint(1)
        if previousY then near(previousY, y) end
        previousY = y
        assert(-y + 12 <= ah.fpTabsHeight)
    end
end)

test('both deal filters put sorting alongside affordability without covering any input or row', function()
    local ah = fixture()
    for _, mode in ipairs({'vendor', 'disenchant'}) do
        for _, main in ipairs({false, true}) do
            FP.Navigate('deals', mode, main)
            local panel = main and FP.frame[mode == 'vendor' and 'deals' or 'disenchantDeals'] or ah.ForeverProfitDeals[mode]
            local search, minimum, affordable, caption, sort = FP.FrameBounds(panel.search), FP.FrameBounds(panel.minimum),
                FP.FrameBounds(panel.affordable), FP.FrameBounds(panel.affordableLabel), FP.FrameBounds(panel.sort)
            near(sort.y, affordable.y); assert(search.x + search.w < minimum.x and minimum.x + minimum.w < affordable.x)
            if panel.cap then
                local cap, label, wheel = FP.FrameBounds(panel.cap), FP.FrameBounds(panel.capLabel), FP.FrameBounds(panel.wheel)
                assert(minimum.x + minimum.w < label.x and label.x + label.w < cap.x and cap.x + cap.w < affordable.x)
                assert(wheel.y + wheel.h < FP.FrameBounds(panel.rows[1]).y)
            end
            assert(affordable.x + affordable.w <= caption.x and caption.x + caption.w < sort.x)
            local bounds = FP.FrameBounds(panel)
            assert(sort.x + sort.w <= bounds.x + bounds.w - 8 * panel:GetEffectiveScale() / UIParent:GetEffectiveScale())
            assert(sort.y + sort.h < FP.FrameBounds(panel.rows[1]).y)
            near(panel.pageSize, main and 6 or 4)
        end
    end
end)

test('selling view buttons reuse the native label and artwork without duplicate texture layers', function()
    local ah = fixture(); ah:SetDisplayMode(FP.sellingMode); local panel = ah.ForeverProfitSelling
    for _, button in ipairs({panel.inventory, panel.listed}) do
        assert(button.caption == button:GetFontString() and button.caption:GetText() == button:GetText())
        assert(not button.normalTexture)
        local labels = 0
        for _, child in ipairs(button.children) do if child.kind == 'FontString' then labels = labels + 1 end end
        near(labels, 1)
    end
    Click(panel.listed); assert(panel.listed.highlightLocked and not panel.inventory.highlightLocked)
    Click(panel.inventory); assert(panel.inventory.highlightLocked and not panel.listed.highlightLocked)
    for _, a in ipairs({panel.inventory, panel.listed, panel.scan, panel.stop, panel.refreshOwned}) do
        for _, b in ipairs({panel.inventory, panel.listed, panel.scan, panel.stop, panel.refreshOwned}) do
            if a ~= b then
                local r, s = FP.FrameBounds(a), FP.FrameBounds(b)
                assert(r.x + r.w <= s.x or s.x + s.w <= r.x or r.y + r.h <= s.y or s.y + s.h <= r.y)
            end
        end
    end
end)

test('main menu removes Next step and keeps one opaque backing through repeated navigation', function()
    fixture(); FP.Navigate('recipes', nil, true)
    local host, frames = FP.frame, #FRAMES
    assert(not host.guide and host.fpOpaqueBackground.color[4] == 1)
    local background = host.fpOpaqueBackground
    FP.WindowBackground(host); FP.WindowBackground(host); near(#FRAMES, frames)
    assert(host.fpOpaqueBackground == background)
    for _, section in ipairs({'recipes','history','professions','settings','selling','shopping'}) do
        FP.Navigate(section, nil, true)
        assert(not host.guide and not host.activeView.guide)
        assert(host.activeView.fpOpaqueBackground.color[4] == 1)
        for _, button in pairs(host.tabs) do assert(not button.normalTexture and button.caption == button:GetFontString()) end
    end
end)
