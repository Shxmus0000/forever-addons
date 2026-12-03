local function fixture()
    local recipe = FirstSaleFixture()
    for _, frame in ipairs(FRAMES) do if frame:GetParent() == UIParent then frame:Hide() end end
    FP.ahOpen = false; AuctionHouseFrame:Hide()
    FP.db.settings.workflowVisible = false
    FP.db.settings.automaticLayout = true
    if GameTooltip then GameTooltip:Hide() end
    FP.Navigate('recipes', nil, true)
    return recipe
end

test('main navigation omits dedicated AH tabs and keeps one active view', function()
    fixture()
    assert(not FP.frame.tabs.stock and not FP.frame.tabs.shopping and not FP.frame.tabs.selling and not FP.frame.tabs.deals)
    local count=0;for _ in pairs(FP.frame.tabs) do count=count+1 end;near(count,6)
    for _, key in ipairs({'recipes','planning','wishlist','history','professions','settings'}) do
        Click(FP.frame.tabs[key]); assert(FP.frame.section == key and FP.frame.tabs[key].selected)
        local visible = 0
        for _, view in ipairs(FP.frame.views) do if view:IsVisible() then visible = visible + 1 end end
        near(visible, 1); assert(FP.frame.activeView:GetParent() == FP.frame.content)
        assert(FP.frame.activeView:IsVisible() and FP.frame:IsVisible())
    end
end)

test('recipe buying stays in the AH while shopping and settings retain their relevant navigation', function()
    fixture(); assert(not FP.ShowRecipeMarket(165)); assert(FP.frame.recipes:IsVisible())
    AuctionHouseFrame:Show(); FP.ahOpen=true; assert(FP.ShowRecipeMarket(165))
    assert(AuctionHouseFrame.ForeverProfitRecipeMarket.panel:IsVisible() and not FP.frame:IsVisible())
    FP.Navigate('recipes',nil,true); assert(FP.frame.recipes:IsVisible())
    FP.ShowTools('queue'); assert(FP.frame.section == 'shopping' and FP.toolsFrame.mode == 'queue')
    Click(FP.toolsFrame.queueTabs.materials); assert(FP.frame.shopping:IsVisible())
    FP.ShowSellSettings(); assert(FP.frame.section == 'settings' and FP.sellSettingsFrame:IsVisible())
    FP.ShowSettings(); assert(FP.settingsFrame:IsVisible() and not FP.sellSettingsFrame:IsVisible())
end)

test('switching from buying recipes to learning opportunities clears the AH-only mode', function()
    fixture(); AuctionHouseFrame:Show(); FP.ahOpen=true; FP.ShowRecipeMarket(165); FP.ShowPlanner('learn')
    assert(not FP.plannerFrame.recipeMarketOnly and FP.frame.section == 'planning')
    assert(FP.plannerFrame.tabs.learn:IsVisible() and not FP.plannerFrame.marketTabs)
end)

test('reopening all main views does not allocate more frames', function()
    fixture()
    local function visit()
        for _, key in ipairs({'recipes','shopping','selling','planning','stock','history','professions','settings'}) do FP.Navigate(key, nil, true) end
        FP.ShowRecipeMarket(165); FP.ShowTools('queue'); FP.ShowSellSettings()
    end
    visit(); local count = #FRAMES
    for _ = 1, 4 do visit() end
    near(#FRAMES, count)
end)

test('closing the workspace hides its children even though IsShown remains true', function()
    fixture(); local panel = FP.frame.recipes
    FP.frame:Hide(); assert(panel:IsShown() and not panel:IsVisible())
    local calculate = FP.Calculate; FP.Calculate = function() error('closed views must not price recipes') end
    FP.Refresh(); FP.Calculate = calculate
end)

test('AH navigation still opens native tabs and closes a second workspace', function()
    fixture(); AuctionHouseFrame:Show(); FP.ahOpen = true
    FP.ShowWindow('shopping')
    assert(AuctionHouseFrame.ForeverProfitShopping:IsVisible() and not FP.frame:IsVisible())
    FP.ShowSellingTools('listed'); assert(AuctionHouseFrame.ForeverProfitSelling:IsVisible())
    FP.ShowWindow('recipes'); assert(AuctionHouseFrame.ForeverProfitRecipes:IsVisible())
end)

test('a recipe text filter avoids calculating excluded recipes', function()
    local recipe = fixture(); local original = FP.Calculate; local count = 0
    FP.Calculate = function(...) count = count + 1; return original(...) end
    FP.search = 'no matching recipe'; near(#FP.RankedRecipes(), 0); near(count, 0)
    FP.search = 'barbaric'; near(#FP.RankedRecipes(), 1); near(count, 1)
    FP.Calculate = original; FP.search = nil
end)

test('item metadata is shared within a redraw and refreshed on the next redraw', function()
    fixture(); local render, info = FP.Render, C_Item.GetItemInfo; local reads, seen = 0, {}
    C_Item.GetItemInfo = function(...) reads = reads + 1; return info(...) end
    FP.Render = function()
        seen[#seen+1] = FP.ItemFacts(200).sellPrice
        for _ = 1, 20 do FP.ItemFacts(200) end
    end
    FP.frame:Hide(); FP.Refresh(); near(reads, 1)
    FACTS[200].sell = 9999; FP.Refresh(); near(reads, 2); near(seen[2], 9999)
    FP.Render, C_Item.GetItemInfo = render, info
end)

test('a failed renderer cannot leave stale metadata cached forever', function()
    fixture(); local original = FP.Render
    FP.Render = function() FP.ItemFacts(200); error('test renderer failure') end
    assert(not pcall(FP.Refresh)); assert(not FP.refreshFacts)
    FP.Render = original; FACTS[200].sell = 123; near(FP.ItemFacts(200).sellPrice, 123); FP.Refresh()
end)

test('nested refreshes are deferred instead of recursively rebuilding every panel', function()
    fixture(); local original = FP.Render; local count = 0
    FP.Render = function() count = count + 1; if count == 1 then FP.Refresh() end end
    FP.Refresh(); near(count, 1); assert(FP.refreshPending)
    FP.Refresh(); near(count, 2); assert(not FP.refreshPending)
    FP.Render = original
end)

test('selling countdowns update without rebuilding inventory or repricing recipes', function()
    if FP.frame then FP.frame:Hide() end
    local panel = PayoutFixture()
    FP.db.sellSettings.payoutsOnly = true; FP.RefreshSellingUI()
    local inventory, calculate = FP.SellingInventory, FP.Calculate
    FP.SellingInventory = function() error('clock rebuilt inventory') end
    FP.Calculate = function() error('clock recalculated recipes') end
    FP.PayoutTick(); CLOCK = CLOCK + 2; NOW = NOW + 2; FP.PayoutTick()
    assert(panel.rows[1].value:GetText() == '9m 58s')
    FP.SellingInventory, FP.Calculate = inventory, calculate
end)

test('reused price editor controls save to the currently displayed item', function()
    fixture(); FP.ShowPriceEditor({20, 30}); local f = FP.priceFrame; local count = #FRAMES
    FP.ShowPriceEditor({200, 200}); near(#FRAMES, count); assert(FP.priceFrame == f)
    assert(f.rows[1].itemID == 200 and not f.rows[2].edit:IsShown())
    f.rows[1].edit:SetText('.01'); Click(f.rows[1].save)
    near(FP.market.overrides[200].unit, 100); assert(not FP.market.overrides[20])
end)

test('sale comparison reuses its frame and targets the current recipe', function()
    local recipe = fixture(); FP.ShowSelling(recipe.id); local f = FP.sellingFrame; local count = #FRAMES
    FP.ShowSelling(recipe.id); assert(FP.sellingFrame == f); near(#FRAMES, count)
    f.deposit:SetText('.0123'); Click(f.save)
    near(FP.market.depositOverrides[FP.DepositIdentity(recipe, FP.db.settings)].total, 123)
end)

test('saved numeric settings recover from nonfinite values without contaminating profit', function()
    fixture(); FP.db.settings.cut = 0/0; FP.db.settings.batch = math.huge
    FP.db.settings.duration = -math.huge; FP.db.settings.recipeAssessmentCrafts = 0/0
    FP.db.sellSettings.skipCheapCount = math.huge
    FP.Init(); near(FP.db.settings.cut, .05); near(FP.db.settings.batch, 1)
    near(FP.db.settings.duration, 2); near(FP.db.settings.recipeAssessmentCrafts, 10)
    near(FP.db.sellSettings.skipCheapCount, 3); assert(FP.Money(0/0) == '--' and FP.Money(math.huge) == '--')
end)

test('learning cost rejects NaN and infinity while accepting a free trainer recipe', function()
    local recipe = fixture(); FP.db.catalog[recipe.id] = recipe
    assert(not FP.SetLearningCost(recipe.id, 0/0)); assert(not FP.SetLearningCost(recipe.id, math.huge))
    assert(FP.SetLearningCost(recipe.id, 0)); near(FP.db.learningCosts[recipe.id].cost, 0)
end)

test('combined duplicate requests cannot overflow the queue limit', function()
    local recipe = fixture(); FP.db.plan = {}; local owner = FP.CharacterKey()
    assert(not FP.CanAddRequests({{recipe=recipe,owner=owner,crafts=600},{recipe=recipe,owner=owner,crafts=600}}))
    for _, n in ipairs({0,-1,.5,math.huge,0/0}) do assert(not FP.CanAddRequests({{recipe=recipe,owner=owner,crafts=n}})) end
    assert(FP.CanAddRequests({{recipe=recipe,owner=owner,crafts=500},{recipe=recipe,owner=owner,crafts=500}}))
end)

test('queued recipe selection cannot affect a hidden or changing profession', function()
    local recipe = fixture(); local after, open = C_Timer.After, FP.OpenProfession
    local changing, base = C_TradeSkillUI.IsDataSourceChanging, C_TradeSkillUI.GetBaseProfessionInfo
    local page = CreateFrame('Frame', nil, UIParent); local selected, callbacks = 0, {}
    page.SelectRecipe = function() selected = selected + 1 end; FP.nativeProfessionPage = page
    FP.OpenProfession = function() return true end
    C_Timer.After = function(_, callback) callbacks[#callbacks+1] = callback end
    C_TradeSkillUI.IsDataSourceChanging = function() return true end
    assert(FP.SelectQueuedRecipe(recipe)); callbacks[#callbacks](); near(selected, 0)
    C_TradeSkillUI.IsDataSourceChanging = function() return false end
    assert(FP.SelectQueuedRecipe(recipe)); page:Hide(); callbacks[#callbacks](); near(selected, 0)
    page:Show(); C_TradeSkillUI.GetBaseProfessionInfo = function() return {professionID=171} end
    assert(FP.SelectQueuedRecipe(recipe)); callbacks[#callbacks](); near(selected, 0)
    C_Timer.After, FP.OpenProfession = after, open
    C_TradeSkillUI.IsDataSourceChanging, C_TradeSkillUI.GetBaseProfessionInfo = changing, base
    page:Hide()
end)

test('budget and levelling results reject changed recipe knowledge before modifying plans', function()
    local recipe = fixture(); local before = FP.db.plan[recipe.id]
    local revision = FP.AccountPlanning().revision
    local budget = {economics={},recipeRevision=revision-1}
    assert(not FP.AcceptBudgetPlan(budget)); assert(FP.db.plan[recipe.id] == before)
    local levels = {steps={{recipe=recipe,crafts=1}},recipeRevision=revision-1}
    assert(not FP.AcceptLevelPlan(levels)); assert(FP.db.plan[recipe.id] == before)
end)

test('large visible profession refreshes yield and keep highest-level recipes first', function()
    fixture(); local api = C_TradeSkillUI
    local all, info, read, base = api.GetAllRecipeIDs, api.GetRecipeInfo, FP.ReadRecipe, api.GetBaseProfessionInfo
    local ids, seen = {}, {}
    for i = 1, 65 do ids[i] = 5000 + i end
    api.GetAllRecipeIDs = function() return ids end
    api.GetBaseProfessionInfo = function() return {professionID=165} end
    api.GetRecipeInfo = function(id) return {learned=true,maxTrivialLevel=id} end
    FP.ReadRecipe = function(id) seen[#seen+1] = id; return true end
    FP.ScanRecipes(); near(#seen, 20); near(seen[1], 5065); assert(FP.visibleRecipeScan)
    FP.ProfessionTick(); near(#seen, 40)
    FP.ProfessionTick(); near(#seen, 60)
    FP.ProfessionTick(); near(#seen, 65); assert(not FP.visibleRecipeScan)
    for i = 2, #seen do assert(seen[i-1] > seen[i]) end
    api.GetAllRecipeIDs, api.GetRecipeInfo, FP.ReadRecipe, api.GetBaseProfessionInfo = all, info, read, base
end)

test('a changed profession source stops unfinished visible recipe reads', function()
    fixture(); local read, linked = FP.ReadRecipe, C_TradeSkillUI.IsTradeSkillLinked; local count = 0
    FP.visibleRecipeScan = {entries={{id=1}},index=1,count=0,rootID=165,started=GetTime()}
    FP.ReadRecipe = function() count = count + 1 end
    C_TradeSkillUI.IsTradeSkillLinked = function() return true end
    FP.VisibleRecipeScanTick(); near(count, 0); assert(not FP.visibleRecipeScan)
    FP.ReadRecipe, C_TradeSkillUI.IsTradeSkillLinked = read, linked
end)

test('source-recipe indexes persist across frames and rebuild after knowledge changes', function()
    local recipe = fixture(); local ingredient = {id=9000,name='Make leather',outputID=20,outputCount=1,professionID=165,reagents={{itemID=30,quantity=1}}}
    TestRecipes({[recipe.id]=recipe,[ingredient.id]=ingredient}); save(30,1,100)
    FP.db.settings.buyOrCraft = true; FP.sourceIndex = nil
    local known, calls = FP.KnownCrafters, 0
    FP.KnownCrafters = function(...) calls = calls + 1; return known(...) end
    FP.RecipeSourcePrices(recipe,1); near(calls,1)
    CLOCK=CLOCK+1; FP.RecipeSourcePrices(recipe,1); near(calls,1)
    FP.ArchiveRecipe(ingredient,true); FP.RecipeSourcePrices(recipe,1); near(calls,2)
    FP.KnownCrafters = known
end)

test('fully loaded metadata does not restart its sweep every five seconds', function()
    fixture(); FP.frame:Hide(); FP.db.settings.autoRecipeScan = false; FP.autoScan.warm = nil
    FP.QueueRecipeScan()
    for _ = 1, 20 do FP.AutoScanTick(); if not FP.autoScan.warm then break end end
    assert(not FP.autoScan.warm and FP.autoScan.nextWarm >= GetTime()+299)
    local targets = FP.ScanTargets
    FP.ScanTargets = function() error('unnecessary metadata sweep') end
    for _ = 1, 60 do CLOCK=CLOCK+1; FP.AutoScanTick() end
    FP.ScanTargets = targets
end)

test('a fully priced automatic scan waits before repeating and reacts to new work', function()
    fixture(); FP.ahOpen=true; AuctionHouseFrame:Show(); FP.ShowWindow('recipes')
    FP.db.settings.autoRecipeScan=true; FP.autoScan.paused=nil; FP.autoScan.attempts={}
    FP.discoveryJob,FP.discoveryDue,FP.visibleRecipeScan=nil,nil,nil
    FP.autoScan.warm=nil; FP.autoScan.nextWarm=GetTime()+300; FP.autoScan.nextCheck=0; FP.scanner.job=nil
    local targets, state = FP.ScanTargets, FP.ScanTargetState; local reads=0
    FP.ScanTargets=function() reads=reads+1; return {{itemID=20,identity='20'}} end
    FP.ScanTargetState=function() return 'priced' end
    FP.AutoScanTick(); near(reads,1)
    for _=1,20 do CLOCK=CLOCK+1; FP.AutoScanTick() end
    near(reads,1)
    FP.QueueRecipeScan(); FP.autoScan.nextWarm=GetTime()+300; CLOCK=CLOCK+1; FP.AutoScanTick(); near(reads,2)
    FP.ScanTargets, FP.ScanTargetState = targets, state
end)

test('stable window layouts skip repacking and react to a moved obstruction', function()
    LayoutFixture(1366,768); local space, count = FP.LayoutSpace, 0
    FP.LayoutSpace=function(...) count=count+1; return space(...) end
    for _=1,10 do CLOCK=CLOCK+1; FP.LayoutTick() end
    near(count,0)
    local obstruction=CreateFrame('Frame','BankFrame',UIParent);obstruction:SetSize(180,200)
    obstruction:SetPoint('TOPLEFT',UIParent,'TOPLEFT',1100,-80)
    CLOCK=CLOCK+1;FP.LayoutTick();assert(count>0)
    obstruction:Hide(); FP.LayoutSpace=space
end)

test('main menu and native profession stay separate when automatically arranged', function()
    local ah, profession = LayoutFixture(1366,768)
    ah:Hide(); FP.ahOpen=false; FP.Navigate('recipes',nil,true)
    FP.RequestLayout(); FP.LayoutTick()
    assert(not FP.LayoutOverlaps(FP.FrameBounds(FP.frame),FP.FrameBounds(profession)))
    local bounds=FP.FrameBounds(FP.frame)
    assert(bounds.x>=0 and bounds.y>=0 and bounds.x+bounds.w<=UIParent:GetWidth() and bounds.y+bounds.h<=UIParent:GetHeight())
end)

test('a navigation build failure restores the last view and clears temporary state', function()
    fixture(); local open=FP.OpenSettingsView; local view=FP.frame.activeView
    FP.OpenSettingsView=function() error('test navigation failure') end
    assert(not pcall(FP.ShowSettings)); assert(not FP.navigationHost and not FP.navigationSwitching)
    assert(FP.frame.activeView==view and view:IsVisible() and FP.frame.section=='recipes')
    FP.OpenSettingsView=open;FP.ShowSettings();assert(FP.settingsFrame:IsVisible())
end)

test('profit history reuses its aggregation until a confirmed transaction arrives', function()
    fixture(); local db=FP.LedgerDB();db.entries={};FP.profitReportCache=nil
    FP.RecordPurchase(20,1,25,'test purchase')
    local first, totals=FP.ProfitReport('item',false);near(totals.spend,25)
    local again=FP.ProfitReport('item',false);assert(first==again)
    FP.RecordPurchase(20,2,40,'test purchase')
    local updated,total=FP.ProfitReport('item',false);assert(updated~=first);near(total.spend,65)
    assert(FP.ProfitReport('day',false)~=updated)
end)

test('invalid accounting amounts cannot poison recorded costs or consume craft inputs', function()
    local recipe=fixture();local db=FP.LedgerDB();local count=#db.entries
    assert(not FP.RecordPurchase(20,1,0/0,'bad'));assert(not FP.RecordPurchase(20,1,math.huge,'bad'))
    assert(not FP.RecordSale(20,1,100,0/0));assert(not FP.RecordSale(20,1,100,200))
    assert(not FP.RecordCraft(recipe,0/0));assert(not FP.RecordCraft(recipe,1,0))
    near(#db.entries,count)
end)

test('selling an empty bag does not calculate the entire recipe book', function()
    fixture(); local carried, calculate=FP.CarriedSaleItems,FP.Calculate
    FP.CarriedSaleItems=function() return {} end
    FP.Calculate=function() error('empty bag repriced recipes') end
    near(#FP.SellingInventory(),0)
    FP.CarriedSaleItems,FP.Calculate=carried,calculate
end)

test('sale advice skips crafts that cannot use the carried item', function()
    fixture(); local calculate=FP.Calculate;local calls=0
    FP.Calculate=function(...) calls=calls+1;return calculate(...) end
    FP.ReagentKeepReasons({[999999]=true});near(calls,0)
    FP.ReagentKeepReasons({[20]=true});near(calls,1)
    FP.Calculate=calculate
end)

test('main selling view disables auction actions away from an auctioneer', function()
    fixture();FP.Navigate('selling',nil,true)
    assert(not FP.frame.selling.scan.enabled and not FP.frame.selling.refreshOwned.enabled and not FP.frame.selling.primary.enabled)
end)

test('the minimap opens the main menu at the AH and Find reveals native buying', function()
    fixture();FP.ahOpen=true;AuctionHouseFrame:Show();FP.frame:Hide();FP.CreateLauncher();Click(FP.launcher)
    assert(FP.frame:IsVisible())
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end
    assert(FP.FindOnAH(20,5));assert(not FP.frame:IsVisible())
    assert(AuctionHouseFrame.displayMode==AuctionHouseFrameDisplayMode.CommoditiesBuy)
end)

test('sale comparison reuse saves the deposit against the newly selected output', function()
    local recipe=fixture();local nextRecipe=FP.Copy(recipe);nextRecipe.id=recipe.id+99;nextRecipe.outputID=201;nextRecipe.outputLink=nil
    TestRecipes({[recipe.id]=recipe,[nextRecipe.id]=nextRecipe});FACTS[201]={name='Other output',sell=100,bind=0}
    FP.ShowSelling(recipe.id);FP.ShowSelling(nextRecipe.id)
    local f=FP.sellingFrame;local identity=FP.DepositIdentity(nextRecipe,FP.db.settings)
    f.deposit:SetText('.04');Click(f.save);near(FP.market.depositOverrides[identity].total,400)
    assert(not FP.market.depositOverrides[FP.DepositIdentity(recipe,FP.db.settings)])
end)
