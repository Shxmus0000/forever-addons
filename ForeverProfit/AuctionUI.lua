local _, FP = ...

function FP.AttachAuctionScanProgress(ah)
    if ah.ForeverProfitScanProgress then return end
    -- The header is shared by every native/addon tab. Overlay only the title
    -- area, leaving the portrait, close button and all auction controls free.
    local bar = CreateFrame("Frame", nil, ah, "BackdropTemplate")
    ah.ForeverProfitScanProgress = bar
    bar:SetPoint("TOPLEFT", 96, -4); bar:SetSize(ah:GetWidth() - 140, 18)
    bar:SetFrameLevel(ah:GetFrameLevel() + 20); bar:EnableMouse(false)
    bar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    bar:SetBackdropColor(.045, .055, .065, 1)
    bar.fill = bar:CreateTexture(nil, "ARTWORK"); bar.fill:SetHeight(16)
    bar.label = FP.Label(bar, "", 6, -3, bar:GetWidth() - 12)
    bar.label:SetJustifyH("CENTER"); bar.label:SetWordWrap(false)
    bar:Hide()
end

function FP.RefreshAuctionScanProgress()
    local ah = AuctionHouseFrame
    local bar = ah and ah.ForeverProfitScanProgress
    if not bar then return end
    if not FP.ahOpen or not ah:IsVisible() then
        bar:Hide(); bar.job, bar.finishedUntil, bar.nextUpdate = nil, nil, nil
        return
    end
    local now, job = GetTime(), FP.scanner.job or FP.scanner.lateFull or FP.scanner.purchaseJob
    if not job and not bar.job and not bar.finishedUntil then return end
    if job == bar.job and bar.nextUpdate and now < bar.nextUpdate then return end
    bar.nextUpdate = now + .1
    local text, value, role
    if job then
        bar.job, bar.finishedUntil = job, nil
        text, value, role = FP.ScanProgress(job)
    elseif bar.job then
        text, value, role = FP.ScanProgress(bar.job, true)
        bar.job, bar.finishedUntil = nil, now + 5
    elseif now >= bar.finishedUntil then
        bar:Hide(); bar.finishedUntil = nil; return
    else return end
    -- A brief completion/stopped result then restores the native window title.
    bar.fraction, bar.indeterminate = value, value == nil and job ~= nil
    local width = math.max(80, ah:GetWidth() - 140)
    if bar:GetWidth() ~= width then bar:SetWidth(width); bar.label:SetWidth(width - 12) end
    if bar.label:GetText() ~= text then bar.label:SetText(text) end
    if bar.role ~= role then
        bar.role = role
        local color = FP.Palette[role]
        bar.fill:SetColorTexture(color[1] * .35, color[2] * .35, color[3] * .35, 1)
        bar:SetBackdropBorderColor(color[1] * .7, color[2] * .7, color[3] * .7, 1)
    end
    local inner, offset = width - 2, 0
    local fill = inner * (value or (bar.indeterminate and .18 or 0))
    if bar.indeterminate then offset = (inner - fill) * (1 - math.abs((now % 3) / 1.5 - 1)) end
    if bar.fillWidth ~= fill then bar.fill:SetWidth(math.max(.01, fill)); bar.fillWidth = fill end
    if bar.offset ~= offset then
        bar.fill:ClearAllPoints(); bar.fill:SetPoint("TOPLEFT", 1 + offset, -1); bar.offset = offset
    end
    bar.fill:SetShown(fill > 0); bar:Show()
end

function FP.LayoutAuctionTabs(ah)
    if ah.fpLayingOutTabs then return end
    ah.fpLayingOutTabs = true
    -- PanelTabButtonTemplate's artwork extends 3px left and 8px right.
    -- Keep that artwork and the full click targets apart, including active tabs.
    local leftArt, rightArt, gap, height = 3, 8, 3, 32
    local spacing = rightArt + leftArt + gap
    local totalWidth = rightArt + math.max(0, #ah.Tabs - 1) * spacing
    for _, tab in ipairs(ah.Tabs) do
        -- Keep the native end caps and text inset, without the extra auction padding.
        PanelTemplates_TabResize(tab, 0)
        totalWidth = totalWidth + tab:GetWidth()
        height = math.max(height, tab:GetHeight())
        for _, region in ipairs(tab.TabTextures or {}) do height = math.max(height, region:GetHeight()) end
    end
    -- Longer labels or extra tabs shrink together instead of wrapping or clipping.
    local scale = math.min(1, math.max(1, ah:GetWidth() - 28) / math.max(1, totalWidth))
    local x = 20 / scale
    for _, tab in ipairs(ah.Tabs) do
        if tab:GetScale() ~= scale then tab:SetScale(scale) end
        tab:ClearAllPoints(); tab:SetPoint("BOTTOMLEFT", ah, "BOTTOMLEFT", x, -28)
        x = x + tab:GetWidth() + spacing
    end
    ah.fpTabRows, ah.fpTabsHeight = 1, math.ceil(height * scale)
    ah.fpLayingOutTabs = nil
    FP.RequestLayout()
end

function FP.AttachAuctionUI()
    local ah = AuctionHouseFrame
    if FP.ahAttached then return true end
    if not ah or not ah.Tabs or not ah.tabsForDisplayMode or not AuctionHouseFrameDisplayMode or
        not ah.SetDisplayMode or FP.Call(InCombatLockdown) then return false end
    local recipes, shopping, selling = FP.CreateRecipePanel(ah), FP.CreateShoppingPanel(ah), FP.CreateSellingPanel(ah)
    recipes:SetPoint("TOPLEFT", 8, -30); shopping:SetPoint("TOPLEFT", 8, -30); selling:SetPoint("TOPLEFT", 8, -30)
    recipes:Hide(); shopping:Hide(); selling:Hide()
    ah.ForeverProfitRecipes, ah.ForeverProfitShopping = recipes, shopping
    ah.ForeverProfitSelling = selling
    local deals = CreateFrame("Frame", nil, ah)
    deals:SetSize(784, 472); deals:SetPoint("TOPLEFT", 8, -30); deals:Hide()
    ah.ForeverProfitDeals = deals
    deals:SetScript("OnShow", function() if FP.frame then FP.frame:Hide() end end)
    for _, spec in ipairs({{"vendor", "ForeverProfitVendorDeals"}, {"disenchant", "ForeverProfitDisenchantDeals"}}) do
        local kind = spec[1]
        local page = CreateFrame("Frame", nil, deals)
        page:SetSize(784, 472); page:SetPoint("TOPLEFT", 0, 0); page:Hide(); ah[spec[2]] = page
        page:SetScript("OnShow", function()
            deals.mode = kind
            if not deals[kind] then
                deals[kind] = FP.CreateVendorDealsPanel(page, kind, true)
                deals[kind]:SetPoint("TOPLEFT", 0, 0)
            end
            FP.RefreshVendorDealsUI()
        end)
    end
    local market = CreateFrame("Frame", nil, ah)
    market:SetSize(784, 472); market:SetPoint("TOPLEFT", 8, -30); market:Hide()
    ah.ForeverProfitRecipeMarket = market
    market:SetScript("OnShow", function()
        if FP.frame then FP.frame:Hide() end
        if not market.panel then market.panel = FP.CreateRecipeMarketPanel(market); market.panel:SetPoint("TOPLEFT", 0, 0) end
        FP.RefreshRecipeMarketUI()
    end)
    FP.recipeMode, FP.shoppingMode, FP.sellingMode = {"ForeverProfitRecipes"}, {"ForeverProfitShopping"}, {"ForeverProfitSelling"}
    FP.vendorDealsMode = {"ForeverProfitDeals", "ForeverProfitVendorDeals"}
    FP.disenchantDealsMode = {"ForeverProfitDeals", "ForeverProfitDisenchantDeals"}
    FP.recipeMarketMode = {"ForeverProfitRecipeMarket"}
    FP.dealsMode = FP.vendorDealsMode -- Compatibility for older action links.
    AuctionHouseFrameDisplayMode.ForeverProfitRecipes = FP.recipeMode
    AuctionHouseFrameDisplayMode.ForeverProfitShopping = FP.shoppingMode
    AuctionHouseFrameDisplayMode.ForeverProfitSelling = FP.sellingMode
    AuctionHouseFrameDisplayMode.ForeverProfitVendorDeals = FP.vendorDealsMode
    AuctionHouseFrameDisplayMode.ForeverProfitDisenchantDeals = FP.disenchantDealsMode
    AuctionHouseFrameDisplayMode.ForeverProfitRecipeMarket = FP.recipeMarketMode
    for _, spec in ipairs({ {"Recipes", "ForeverProfitRecipesTab", FP.recipeMode},
        {"Shopping", "ForeverProfitShoppingTab", FP.shoppingMode},
        {"Selling", "ForeverProfitSellingTab", FP.sellingMode},
        {"Vendor", "ForeverProfitVendorDealsTab", FP.vendorDealsMode},
        {"Disenchanting", "ForeverProfitDisenchantDealsTab", FP.disenchantDealsMode},
        {"Buy recipes", "ForeverProfitRecipeMarketTab", FP.recipeMarketMode} }) do
        local tab = CreateFrame("Button", spec[2], ah, "AuctionHouseFrameDisplayModeTabTemplate")
        tab:SetText(spec[1]); tab.displayMode = spec[3]
        -- Do not rely on a template's OnLoad registering dynamically created tabs.
        local found
        for i, existing in ipairs(ah.Tabs) do if existing == tab then found = i end end
        if not found then table.insert(ah.Tabs, tab); found = #ah.Tabs end
        tab:SetID(found); ah.tabsForDisplayMode[spec[3]] = found
        PanelTemplates_TabResize(tab, 0)
    end
    PanelTemplates_SetNumTabs(ah, #ah.Tabs)
    for _, tab in ipairs(ah.Tabs) do
        -- Native OnShow and display-size events can resize tabs after attachment.
        tab:HookScript("OnShow", function() FP.LayoutAuctionTabs(ah) end)
        tab:HookScript("OnSizeChanged", function() FP.LayoutAuctionTabs(ah) end)
    end
    FP.LayoutAuctionTabs(ah)
    ah:HookScript("OnSizeChanged", function(self) FP.LayoutAuctionTabs(self) end)
    hooksecurefunc(ah, "SetDisplayMode", function(self, mode)
        if mode == FP.recipeMode or mode == FP.shoppingMode then
            FP.QueueRecipeScan()
            self:SetTitle("Forever Profit - " .. (mode == FP.recipeMode and "Recipes" or "Shopping List"))
        elseif mode == FP.sellingMode then
            self:SetTitle("Forever Profit - Selling tools")
        elseif mode == FP.vendorDealsMode or mode == FP.disenchantDealsMode then
            self:SetTitle(mode == FP.vendorDealsMode and "Forever Profit - Vendor deals" or "Forever Profit - Disenchanting deals")
        elseif mode == FP.recipeMarketMode then
            self:SetTitle("Forever Profit - Buy recipes")
        end
        FP.Refresh()
    end)
    ah:HookScript("OnHide", function()
        FP.ahOpen = false
        if FP.scanner.job or FP.scanner.lateFull then FP.CancelScan("Auction house closed. Scan stopped.", false) end
    end)
    FP.ahAttached = true
    FP.AttachAuctionScanProgress(ah)
    FP.AttachAuctionBuyControls()
    FP.AttachAuctionSearchFilter()
    FP.AttachSellingUI()
    return true
end

function FP.SelectAuctionDeals(mode)
    return FP.OpenAuctionDeals(mode)
end

function FP.OpenAuctionDeals(mode)
    if not FP.ahOpen or not FP.AttachAuctionUI() then return false end
    local host = AuctionHouseFrame.ForeverProfitDeals
    if FP.frame then FP.frame:Hide() end
    mode = mode or host.mode
    AuctionHouseFrame:SetDisplayMode(mode == "disenchant" and FP.disenchantDealsMode or FP.vendorDealsMode)
    return true
end

function FP.OpenAuctionRecipeMarket(professionID)
    if not FP.db then return false end
    if FP.Call(InCombatLockdown) then FP.Say("Open Buy recipes after combat."); return false end
    if not FP.ahOpen or not FP.AttachAuctionUI() then
        FP.Say("Visit the auction house and open Buy recipes to compare and purchase recipe books."); return false
    end
    local host = AuctionHouseFrame.ForeverProfitRecipeMarket
    host.professionID = professionID or (host.panel and host.panel.professionID) or host.professionID or FP.professionFilter
    if FP.frame then FP.frame:Hide() end
    AuctionHouseFrame:SetDisplayMode(FP.recipeMarketMode)
    if host.panel then
        host.panel:Show()
        host.panel.page, host.panel.selected, host.panel.selectedMarketItem = 1, nil, nil
        host.panel.professionID = host.professionID or host.panel.professionID
        host.panel.controls.learn.crafts:SetText(tostring(FP.db.settings.recipeAssessmentCrafts or 10))
    end
    FP.RefreshRecipeMarketUI(); return true
end

function FP.FindOnAH(itemID, quantity, exactKey)
    if FP.DealBuyBusy() then FP.StopDealBuy("Buying stopped to open the normal auction controls.") end
    if not FP.ahOpen or not FP.AttachAuctionUI() then
        FP.scanner.message = "Visit the auction house to find this ingredient."; FP.Refresh(); return false
    end
    local key = exactKey or FP.ItemKey(itemID)
    local info = key and FP.Call(C_AuctionHouse.GetItemKeyInfo, key)
    if not info then
        FP.Call(C_Item and C_Item.RequestLoadItemDataByID, itemID)
        FP.scanner.message = "Item information is loading. Click Find again in a moment."; FP.Refresh(); return false
    end
    if FP.Call(C_AuctionHouse.IsThrottledMessageSystemReady) ~= true then
        FP.scanner.message = "The auction house is busy. Try Find again shortly."; FP.Refresh(); return false
    end
    local price = FP.GetPrice(itemID, nil, "output")
    if FP.frame then FP.frame:Hide() end
    FP.YieldScanToSearch("SendSearchQuery", key)
    -- Re-enter browse even when another item is already open. The native item
    -- list starts/refreshes its search from OnShow; a second QueryItem here can
    -- race that request and leave the list stuck on "Searching...".
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    AuctionHouseFrame:SelectBrowseResult({ itemKey = key, minPrice = price and price.unit or 0 })
    if not info.isCommodity and FP.DealBuyQuantity(quantity) then
        local controls = AuctionHouseFrame.ItemBuyFrame and AuctionHouseFrame.ItemBuyFrame.ForeverProfitActions
        if controls then controls.quantity:SetText(tostring(quantity)) end
    end
    if info.isCommodity and FP.Positive(quantity) then
        local event = AuctionHouseFrameMixin and AuctionHouseFrameMixin.Event and
            AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged
        if event and AuctionHouseFrame.TriggerEvent then
            -- Notify both the quantity input and the native price/selection list. The
            -- native list retains this request while results load and caps it to stock.
            AuctionHouseFrame:TriggerEvent(event, math.ceil(quantity))
        end
    end
    return true
end

-- Use the native page's identity, including level, suffix and pet species. A
-- text search can match several items, so never guess an item from its name.
function FP.ViewedAuctionItem(frame)
    local ah = AuctionHouseFrame
    if not FP.ahOpen or not ah or not frame or not frame:IsVisible() then return end
    if frame == ah.ItemBuyFrame and FP.KeyString(frame.itemKey) then return FP.Copy(frame.itemKey), false end
    if frame == ah.CommoditiesBuyFrame then
        local display = frame.BuyDisplay
        local id = display and display.GetItemID and display:GetItemID()
        if FP.Positive(id) then return {itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0}, true end
    end
end

function FP.ScanViewedAuctionItem(frame)
    local key = FP.ViewedAuctionItem(frame)
    if not key or FP.Call(InCombatLockdown) or FP.DealBuyBusy() or FP.CancelBatchBusy() or
        FP.scanner.job or FP.FullScanActive() then return false end
    local ok = FP.StartTargetScan("selected item", nil, {targets = {{itemID = key.itemID, key = key}}, purpose = "manualItem"})
    local controls = frame.ForeverProfitActions
    if controls and ok then controls.scanJob = FP.scanner.job end
    FP.RefreshAuctionBuyControls()
    return ok
end

function FP.RefreshAuctionBuyControls()
    local ah = AuctionHouseFrame
    if not ah then return end
    for _, field in ipairs({"ItemBuyFrame", "CommoditiesBuyFrame"}) do
        local frame = ah[field]
        local controls = frame and frame.ForeverProfitActions
        if controls and frame:IsVisible() then
            local key = FP.ViewedAuctionItem(frame)
            local identity = FP.KeyString(key)
            if controls.identity ~= identity then
                controls.identity, controls.scanJob = identity, nil
                if controls.quantity then controls.quantity:SetText("1") end
            end
            local busy = FP.scanner.job or FP.FullScanActive() or FP.DealBuyBusy() or FP.CancelBatchBusy() or FP.Call(InCombatLockdown)
            controls.scan:SetEnabled(identity ~= nil and not busy)
            local scan = controls.scanJob
            controls.scan:SetText(scan and FP.scanner.job == scan and "Scanning..." or
                scan and scan.completed and scan.failures == 0 and "Scan saved" or scan and "Retry scan" or "Scan item")
            if controls.buy then
                controls.buy:SetEnabled(identity ~= nil and not busy and FP.DealBuyQuantity(controls.quantity:GetText()) ~= nil)
            end
            if controls.wishlist then
                controls.wishlist:SetEnabled(identity ~= nil and not FP.Call(InCombatLockdown))
                controls.wishlist.icon:SetAtlas(key and FP.WishlistEntry(key) and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off")
            end
        end
    end
end

function FP.AttachAuctionBuyControls()
    local ah = AuctionHouseFrame
    if not ah then return end
    for _, field in ipairs({"ItemBuyFrame", "CommoditiesBuyFrame"}) do
        local frame = ah[field]
        if frame and not frame.ForeverProfitActions then
            local controls = CreateFrame("Frame", nil, frame)
            frame.ForeverProfitActions = controls
            -- Both native pages leave space between Back and the result count.
            controls:SetPoint("TOPLEFT", 127, -8); controls:SetSize(316, 24)
            controls.scan = FP.Button(controls, "Scan item", 0, 0, 92, function() FP.ScanViewedAuctionItem(frame) end)
            controls.scan:SetScript("OnEnter", function(self)
                FP.ShowHelpTooltip(self, "Scan this item", controls.scanJob and FP.scanner.message or
                    "Refresh all listings for this item and save the prices throughout Forever Profit.", "ANCHOR_BOTTOM")
            end)
            controls.scan:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            if field == "ItemBuyFrame" then
                FP.Label(controls, "Qty", 98, -6, 24)
                controls.quantity = FP.Entry(controls, 128, 0, 42, "1")
                controls.quantity:SetMaxLetters(3)
                controls.quantity:SetScript("OnEnter", function(self)
                    FP.ShowHelpTooltip(self, "Quantity to buy", "Enter 1-200 items. Whole auctions only; the helper never buys more than requested.", "ANCHOR_BOTTOM")
                end)
                controls.quantity:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
                controls.buy = FP.Button(controls, "Buy quantity", 178, 0, 104, function()
                    local key, commodity = FP.ViewedAuctionItem(frame)
                    local quantity = FP.DealBuyQuantity(controls.quantity:GetText())
                    if key and not commodity and quantity then
                        controls.quantity:ClearFocus(); FP.StartAuctionItemBuy(key, quantity, true)
                        FP.RefreshAuctionBuyControls()
                    end
                end)
                controls.buy:SetScript("OnEnter", function(self)
                    FP.ShowHelpTooltip(self, "Buy quantity", "Recent complete listings open WoW's confirmation immediately. Otherwise, the helper checks prices first. You confirm every purchase in WoW.", "ANCHOR_BOTTOM")
                end)
                controls.buy:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
                controls.quantity:SetScript("OnTextChanged", function() FP.RefreshAuctionBuyControls() end)
                controls.quantity:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
            end
            controls.wishlist = CreateFrame("Button", nil, controls)
            controls.wishlist:SetPoint("TOPLEFT", field == "ItemBuyFrame" and 290 or 100, 0); controls.wishlist:SetSize(26, 24)
            controls.wishlist.icon = controls.wishlist:CreateTexture(nil, "ARTWORK"); controls.wishlist.icon:SetAllPoints()
            controls.wishlist:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
            controls.wishlist:SetScript("OnClick", function() FP.SaveViewedWishlistItem(frame) end)
            controls.wishlist:SetScript("OnEnter", function(self)
                FP.ShowHelpTooltip(self, "Forever Profit wishlist", "Save this item and its quantity for later, then open your wishlist.\nIf already saved, opens the wishlist without changing its quantity.\nAlso available from the minimap menu or /fprofit wishlist.", "ANCHOR_BOTTOM")
            end)
            controls.wishlist:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            frame:HookScript("OnShow", FP.RefreshAuctionBuyControls)
            frame:HookScript("OnHide", function()
                local job = FP.dealBuy
                if job and job.mode == "item" and FP.DealBuyBusy() then FP.StopDealBuy("Buying stopped when you left the item listings.") end
            end)
            local setter = field == "ItemBuyFrame" and "SetItemKey" or "SetItemIDAndPrice"
            if type(frame[setter]) == "function" then
                hooksecurefunc(frame, setter, function()
                    local job = FP.dealBuy
                    if job and job.mode == "item" and FP.DealBuyBusy() and FP.KeyString(frame.itemKey) ~= job.identity then
                        FP.StopDealBuy("Buying stopped because the selected item changed.")
                    end
                    FP.RefreshAuctionBuyControls()
                end)
            end
        end
    end
    FP.RefreshAuctionBuyControls()
end
