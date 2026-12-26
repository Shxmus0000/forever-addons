local addonName, FP = ...
local events = CreateFrame("Frame")
local recipeRefreshPending, priceRefreshPending

local function queueRecipes()
    if recipeRefreshPending or not FP.professionOpen then return end
    if FP.FullScanActive() then FP.recipeRefreshDeferred = true; return end
    if FP.visibleRecipeScan then return end
    recipeRefreshPending = true
    C_Timer.After(0.5, function()
        recipeRefreshPending = false
        if FP.professionOpen and FP.db then
            if FP.FullScanActive() then FP.recipeRefreshDeferred = true; return end
            if FP.visibleRecipeScan then return end
            FP.ScanRecipes()
            if not FP.scanner.job and not FP.scanner.fullFailure and not FP.FullScanActive() then FP.scanner.message = FP.scanMessage end
            FP.Refresh()
        end
    end)
end

function FP.FlushDeferredScanWork()
    if FP.FullScanActive() then return end
    if FP.itemDataRefreshDeferred then
        FP.itemDataRefreshDeferred = nil
        FP.itemDataPending = nil
        FP.RefreshRecipeItemData(); FP.MatchDeliveredPayouts()
        FP.InvalidateDeposits(); FP.QueueRecipeScan()
        if FP.HasPendingRecipeData() then FP.ScheduleDiscovery(nil, true) end
        FP.refreshPending = true
    elseif FP.itemDataPending and GetTime() >= FP.itemDataPending.due then
        local pending = FP.itemDataPending; FP.itemDataPending = nil
        local relevant, loading = FP.RecipeDataImpact(pending.items)
        local books = FP.RefreshRecipeItemData(nil, pending.items)
        FP.MatchDeliveredPayouts(); FP.InvalidateDeposits()
        if relevant or loading or books then FP.QueueRecipeScan() end
        if loading then FP.ScheduleDiscovery(nil, true) end
        FP.refreshPending = true
    end
    if FP.professionRosterDeferred then
        FP.professionRosterDeferred = nil
        FP.UpdateDisenchanter(); FP.RefreshProfessions(); FP.ScheduleDiscovery()
        FP.refreshPending = true
    end
    if FP.recipeRefreshDeferred then FP.recipeRefreshDeferred = nil; queueRecipes() end
    if FP.professionRefreshDeferred then FP.professionRefreshDeferred = nil; FP.QueueProfessionRefresh() end
end

local function queuePrices()
    if priceRefreshPending then return end
    priceRefreshPending = true
    C_Timer.After(0.2, function() priceRefreshPending = false; FP.Refresh() end)
end

local function command(message)
    local cmd, rest = (message or ""):match("^(%S*)%s*(.-)$")
    cmd = string.lower(cmd or "")
    if cmd == "next" then FP.ShowWorkflow()
    elseif cmd == "recipes" then FP.Navigate("recipes", nil, true)
    elseif cmd == "plans" or cmd == "planning" then FP.OpenProfessionPlans()
    elseif cmd == "history" or cmd == "professions" or cmd == "settings" or cmd == "wishlist" then FP.Navigate(cmd, nil, true)
    elseif cmd == "shopping" then FP.ShowWindow("shopping")
    elseif cmd == "selling" then FP.ShowSellingTools("listed")
    elseif cmd == "vendor" or cmd == "disenchant" then FP.Navigate("deals", cmd)
    elseif cmd == "buyrecipes" then FP.ShowRecipeMarket()
    elseif cmd == "destroy" then FP.ShowDisenchantQueue()
    elseif cmd == "enchant" then FP.ShowEnchantQueue()
    elseif cmd == "scan" then FP.ScanRecipes(); FP.Say(FP.scanMessage)
    elseif cmd == "status" then
        local count = 0
        for _ in pairs(FP.db.recipes) do count = count + 1 end
        FP.Say("v" .. FP.version .. "; " .. count .. " recipes; market " .. FP.marketKey)
        FP.Say("Standalone scanner: " .. FP.scanner.message)
        local scanDiagnostic = FP.FullScanDiagnostic()
        if scanDiagnostic then FP.Say(scanDiagnostic) end
        FP.Say(FP.scanMessage)
        if FP.lastError then FP.Say("Last API error: " .. FP.lastError) end
        if type(FP.db.lastBlockedAction) == "string" then FP.Say("Last blocked action — " .. FP.db.lastBlockedAction) end
    elseif cmd == "price" then
        local id, amount = rest:match("^(%d+)%s+(%S+)$")
        if id and amount == "clear" then FP.SetOverride(tonumber(id), nil); FP.Say("Price override cleared.")
        elseif id and tonumber(amount) and FP.SetOverride(tonumber(id), tonumber(amount) * 10000) then
            FP.Say("Manual per-item price saved for " .. FP.ItemName(tonumber(id)) .. ".")
        else FP.Say("Use /fprofit price ITEMID GOLD_PER_ITEM, or /fprofit price ITEMID clear") end
    elseif cmd == "help" then
        FP.Say("/fprofit opens the main addon menu; /fprofit scan refreshes your recipes; /fprofit status shows diagnostics.")
        FP.Say("/fprofit next opens the persistent Scan > Buy > Collect > Craft > Sell guide.")
        FP.Say("/fprofit plans or /fprofit planning opens Forever Profession Plans for skill targets and material checkout.")
        FP.Say("/fprofit history, professions or settings opens the main addon menu. /fprofit buyrecipes opens the AH Buy recipes tab.")
        FP.Say("/fprofit wishlist opens your saved items to buy later. Use the wishlist star on AH listing pages to save an item.")
        FP.Say("/fprofit destroy opens the manual disenchant queue. You can also Shift-left-click the minimap icon.")
        FP.Say("/fprofit enchant opens the quantity helper for your selected enchanting recipe.")
        FP.Say("/fprofit price ITEMID GOLD_PER_ITEM sets a manual price; use clear instead of the price to remove it.")
    else FP.Toggle() end
end

events:SetScript("OnEvent", function(_, event, name, arg2, arg3, arg4)
    if event == "ADDON_LOADED" then
        if name == addonName then
            FP.Init()
            SLASH_FOREVERPROFIT1 = "/fprofit"
            SlashCmdList.FOREVERPROFIT = command
            FP.ScannerHooks()
        elseif name == "Blizzard_AuctionHouseUI" and FP.db then FP.AttachAuctionUI(); FP.PurchaseHooks() end
        if FP.db then FP.AttachProfessionUI(); FP.BagTooltipHooks(); FP.AttachBagValues() end
        return
    end
    if not FP.db then return end
    if event == "CURRENT_SPELL_CAST_CHANGED" then FP.DisenchantQueueEvent(event); return end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if (canaccessallvalues and not canaccessallvalues(name, arg2)) or name ~= addonName then return end
        -- Keep only this character's latest block, even across the UI reload
        -- WoW offers. Never dismiss the warning or retry the protected action.
        local action = type(arg2) == "string" and arg2 or "unknown function"
        local stamp = date and date("%Y-%m-%d %H:%M") or tostring(time())
        FP.db.lastBlockedAction = table.concat({stamp, "v" .. FP.version, event, action,
            InCombatLockdown() and "in combat" or "out of combat"}, " / ")
    end
    FP.AuctionSearchFilterEvent(event, name)
    if FP.ScanTrafficEvent(event) then return end
    -- A replication event belongs to the scanner. Unrelated inventory/crafting
    -- handlers must not delay it or prevent it reaching the waiting request.
    if event == "REPLICATE_ITEM_LIST_UPDATE" then FP.ReplicateEvent(); return end
    if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_LOGIN" then FP.InvalidateBagValues()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        FP.ClearDisenchantEligibility(name)
        if arg2 ~= false then FP.InvalidateBagValues(name) end
    end
    if event == "GET_ITEM_INFO_RECEIVED" and FP.FullScanActive() then
        FP.itemDataRefreshDeferred = true; FP.NoteDeferredScanWork("item"); return
    end
    if event == "GET_ITEM_INFO_RECEIVED" and arg2 ~= false then FP.RefreshDisenchantItem(name) end
    FP.PurchaseEvent(event, name, arg2)
    FP.DealBuyEvent(event, name, arg2)
    FP.DisenchantEvent(event, name, arg2, arg3)
    FP.DisenchantQueueEvent(event, name, arg2, arg3)
    FP.EnchantQueueEvent(event, name, arg2, arg3, arg4)
    FP.LedgerEvent(event, name, arg2, arg3)
    FP.CraftQueueEvent(event, name, arg2, arg3)
    FP.InventoryEvent(event)
    FP.CancelBatchEvent(event, name)
    if event == "PLAYER_LOGOUT" then
        -- Save completed recipe-book discoveries even when the player reloads immediately.
        while FP.priceMaintenance do FP.PriceMaintenanceTick(true) end
    end
    if event == "PLAYER_LOGIN" then
        FP.LedgerReconcile()
        FP.UpdateDisenchanter()
        FP.ScannerHooks(); FP.CreateLauncher(); FP.AttachAuctionUI(); FP.AttachProfessionUI(); FP.BagTooltipHooks()
        FP.RefreshProfessions(); FP.ScheduleDiscovery()
        FP.Say("Ready. Use the minimap coin or the Recipes and Shopping List tabs at the auction house.")
    elseif event == "TRADE_SKILL_SHOW" then
        FP.visibleRecipeBookReady, FP.visibleRecipeScan = nil, nil
        FP.professionOpen = true; FP.AttachProfessionUI(); FP.QueueProfessionRefresh(); queueRecipes(); FP.ScheduleDiscovery(); queuePrices()
    elseif event == "TRADE_SKILL_CLOSE" then FP.professionOpen = false; FP.ScheduleDiscovery()
    elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGING" then FP.RefreshProfessionPrices()
    elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
        if event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then FP.visibleRecipeBookReady, FP.visibleRecipeScan = nil, nil end
        if FP.FullScanActive() then
            FP.NoteDeferredScanWork("profession")
            if not FP.visibleRecipeBookReady then FP.recipeRefreshDeferred = true end
            FP.professionRefreshDeferred = true
        else
            FP.QueueProfessionRefresh(); queuePrices()
            -- List updates also report metadata loaded by our own reads. Once
            -- this source is read, retry incomplete recipes instead of starting
            -- the whole visible book again on every notification.
            if not FP.visibleRecipeBookReady then queueRecipes()
            elseif FP.HasPendingRecipeData() then FP.ScheduleDiscovery(nil, true) end
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if FP.Positive(name) then
            local pending = FP.itemDataPending or {items = {}, due = GetTime() + .1}
            FP.itemDataPending = pending; pending.items[name] = true
        end
    elseif event == "NEW_RECIPE_LEARNED" then FP.ScheduleDiscovery(name); queueRecipes()
    elseif event == "SKILL_LINES_CHANGED" or event == "SPELLS_CHANGED" then
        FP.discoveryJob = nil
        if FP.FullScanActive() then
            FP.professionRosterDeferred, FP.recipeRefreshDeferred = true, true
            FP.NoteDeferredScanWork("profession")
        else
            FP.UpdateDisenchanter()
            FP.RefreshProfessions(); FP.ScheduleDiscovery(); queueRecipes(); queuePrices()
        end
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then FP.ObserveMerchant()
    elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then FP.ObserveTrainer(); queuePrices()
    elseif event == "BAG_UPDATE_DELAYED" then FP.InvalidateDeposits(); FP.QueueRecipeScan(); queuePrices()
    elseif event == "AUCTION_HOUSE_SHOW" then
        FP.ahOpen = true; FP.AttachAuctionUI()
        FP.BeginDepositVisit()
        FP.BeginScanVisit()
        FP.BeginFullScanVisit()
        FP.listed.snapshots, FP.listed.checks, FP.listed.paused, FP.listed.nextCheck = {}, {}, false, 0
        FP.listed.needOwned, FP.listed.awaitOwned, FP.listed.nextOwned = true, nil, nil
        FP.listed.ownedReady = false
        if FP.frame then FP.frame:Hide() end
        FP.scanner.message = "Open Recipes or Shopping List to automatically fill missing prices for all learned recipes."
        queuePrices()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        FP.ahOpen = false
        if FP.essenceChoice then FP.essenceChoice:Hide() end
        FP.pendingPlanScan = nil
        FP.scanner.autoGearVisit = nil
        FP.vendorDealFocus = nil
        FP.disenchantDealFocus = nil
        FP.pendingCompetition = nil
        if FP.scanner.job or FP.scanner.purchaseJob or FP.scanner.lateFull then FP.CancelScan("Auction house closed. Scan stopped.", false) end
        queuePrices()
    elseif event == "PLAYER_REGEN_ENABLED" then
        FP.AttachAuctionUI(); FP.AttachProfessionUI(); FP.QueueProfessionRefresh(); FP.RequestLayout()
        FP.AttachBagValues(); FP.RefreshBagValues(); FP.RefreshBagTooltip()
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then FP.RequestLayout()
    elseif event == "MODIFIER_STATE_CHANGED" and (name == "LSHIFT" or name == "RSHIFT") then
        FP.RefreshBagTooltip()
        if GameTooltip and not FP.Call(GameTooltip.IsForbidden, GameTooltip) and GameTooltip:IsShown() then
            local owner = FP.Call(GameTooltip.GetOwner, GameTooltip)
            if owner and not FP.Call(owner.IsForbidden, owner) and owner.fpShiftDetails then owner:GetScript("OnEnter")(owner) end
        end
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        FP.listed.awaitOwned = nil; FP.listed.ownedReady = true; FP.listed.nextCheck = 0
        FP.listed.ownedAt = time()
        FP.listed.ownedRevision = (FP.listed.ownedRevision or 0) + 1
        FP.ObserveAuctionPayouts(); queuePrices()
    elseif event == "PLAYER_MONEY" or event == "MAIL_SHOW" or event == "MAIL_CLOSED" or
        event == "MAIL_INBOX_UPDATE" or event == "MAIL_SUCCESS" or event == "MAIL_SEND_SUCCESS" then
        -- Show cached/updating balances immediately; the queued inbox read
        -- refreshes them on completion without rebuilding bags on this event.
        FP.RefreshPayoutClocks()
    elseif event == "AUCTION_CANCELED" or event == "AUCTION_HOUSE_AUCTION_CREATED" then
        FP.listed.snapshots = {}; FP.listed.nextCheck = 0; queuePrices()
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        FP.ObserveAuctionBrowse()
        FP.ScanForegroundEvent("browse")
        FP.RecipeBrowseEvent(event, name)
        FP.DisenchantBrowseEvent(event, name)
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        local job = FP.scanner.job
        if not FP.ScanForegroundEvent("error") and job and (job.kind == "recipeBrowse" or job.kind == "disenchantBrowse") then
            FP.CancelScan(job.kind == "recipeBrowse" and "The recipe browse failed. Previous prices were kept." or
                "Quick scan could not browse equipment. Previous deals were kept.")
        end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        FP.SearchEvent(name, true)
    elseif event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
        FP.CommodityResultsReceived()
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        FP.SearchEvent(name, false)
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" or event == "AUCTION_HOUSE_SHOW_ERROR" then
        FP.ScanRequestError()
    end
end)

local tick, redraw = 0, 0
events:SetScript("OnUpdate", function(_, elapsed)
    if not FP.db then return end
    tick, redraw = tick + elapsed, redraw + elapsed
    -- Active scans use small frame-budgeted slices, instead of waiting 100 ms
    -- between every slice or ready query. Other background work stays at 10 Hz.
    local scanning = FP.scanner.job ~= nil or FP.scanner.purchaseJob ~= nil
    if scanning then FP.ScanTick() end
    local valuingEquipment = FP.DisenchantValuationActive()
    if valuingEquipment then FP.DisenchantDealsTick() end
    local processingBrowse = FP.AuctionSearchWorkPending()
    if processingBrowse then FP.AuctionSearchTick() end
    FP.MailboxTick()
    FP.PriceMaintenanceTick()
    if tick >= 0.1 then
        tick = 0; if not scanning then FP.ScanTick() end
        FP.FlushDeferredScanWork()
        FP.ProfessionTick(); FP.PlanScanTick(); FP.AutoScanTick(); FP.ListedTick()
        FP.LedgerTick(); FP.RecipeItemTick()
        FP.PurchaseTick(); FP.CraftQueueTick(); FP.WorkflowTick(); FP.BagTooltipTick()
        FP.PayoutTick(); FP.CancelBatchTick(); FP.LayoutTick(); FP.VendorDealsTick()
        if not valuingEquipment then FP.DisenchantDealsTick() end
        FP.DealBuyTick()
        FP.PlanCheckoutTick()
        FP.DisenchantQueueTick()
        FP.EnchantQueueTick()
        FP.RefreshAuctionScanProgress()
        if not processingBrowse then FP.AuctionSearchTick() end
        if FP.refreshPending then FP.Refresh() end
    end
    if redraw >= 5 then redraw = 0; FP.Refresh(true) end
end)

for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_DATA_SOURCE_CHANGING",
    "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "GET_ITEM_INFO_RECEIVED",
    "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED", "SPELLS_CHANGED",
    "MERCHANT_SHOW", "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED", "MODIFIER_STATE_CHANGED",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_RECEIVED",
    "COMMODITY_PURCHASED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PRICE_UPDATED",
    "ITEM_PURCHASED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_SHOW_ERROR",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED",
    "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED", "PLAYER_LOGOUT", "PLAYER_MONEY",
    "TRAINER_SHOW", "TRAINER_UPDATE", "TRADE_SHOW",
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED",
    "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SUCCESS", "MAIL_SEND_SUCCESS", "MERCHANT_CLOSED",
    "TRADE_SKILL_CRAFT_BEGIN", "TRADE_SKILL_ITEM_CRAFTED_RESULT", "AUCTION_HOUSE_AUCTIONS_EXPIRED",
    "AUCTION_MULTISELL_FAILURE", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "PLAYER_REGEN_DISABLED",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "CURRENT_SPELL_CAST_CHANGED" }) do
    -- Guard registration so a client event difference cannot prevent loading the addon.
    FP.Call(events.RegisterEvent, events, event)
end
