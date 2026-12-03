local S=FP.scanner
local function fixture()
    local page,infos=InlineProfessionFixture()
    FACTS[80001]={name='Cheap material',sell=100,class=7,level=1}
    local state=VendorDealsFixture({{id=80001,buyout=50}})
    FP.professionOpen=true;ProfessionsFrame:Show();page:Show()
    FP.discoveryJob,FP.visibleRecipeScan,FP.discoveryDue,FP.rosterCheckDue=nil,nil,nil,nil
    FP.discoveryRetries=0;FP.newRecipeIDs={};FP.visibleRecipeBookReady=true
    FP.recipeRefreshDeferred,FP.professionRefreshDeferred,FP.itemDataRefreshDeferred,FP.professionRosterDeferred=nil,nil,nil,nil
    FP.ShowWindow('deals');FP.Refresh()
    C_TradeSkillUI.GetBaseProfessionInfo=function() return {professionID=165} end
    C_TradeSkillUI.GetAllRecipeIDs=function() return {1} end
    C_TradeSkillUI.GetRecipeInfo=function() return infos[1] end
    C_TradeSkillUI.GetRecipeSchematic=function()
        return {quantityMin=1,quantityMax=1,outputItemID=10,
            reagentSlotSchematics={{required=true,quantityRequired=6,reagents={{itemID=20}}}}}
    end
    return state,page
end
ScanIsolationFixture=fixture
local function sent()
    assert(TestSendFullScan());assert(S.job and S.job.phase=='waiting')
end
local function tick(seconds)
    CLOCK=CLOCK+(seconds or .1);NOW=NOW+(seconds or .1);FP.ScanTick()
end

test('full scans suspend open profession discovery repricing and repeated metadata events',function()
    local state,page=fixture();sent()
    FP.visibleRecipeScan={entries={{id=1}},index=1,count=0,rootID=165,started=CLOCK}
    FP.discoveryDue=CLOCK;FP.recipeHistoryDue=CLOCK
    local read,calculate,materials,itemInfo=FP.ReadRecipe,FP.Calculate,FP.CalculateMaterials,C_TradeSkillUI.GetRecipeInfo
    local reads,costs,metadata=0,0,0
    FP.ReadRecipe=function(...) reads=reads+1;return read(...) end
    FP.Calculate=function(...) costs=costs+1;return calculate(...) end
    FP.CalculateMaterials=function(...) costs=costs+1;return materials(...) end
    C_TradeSkillUI.GetRecipeInfo=function(...) metadata=metadata+1;return itemInfo(...) end
    for _=1,100 do
        events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',80001,true)
        events.dispatch(nil,'TRADE_SKILL_LIST_UPDATE')
        FP.ProfessionTick();FP.VisibleRecipeScanTick();FP.AutoScanTick();FP.RecipeItemTick();FP.ChartTick()
    end
    FP.RefreshProfessionPrices();FP.QueueProfessionRefresh();FP.ScanRecipes()
    assert(not FP.BeginDiscovery());near(reads,0);near(costs,0);near(metadata,0)
    near(FP.visibleRecipeScan.index,1);near(state.requests,1)
    assert(TextOnly(page.ForeverProfitInline.details:GetText()):find('updates paused',1,true))
    assert(not page.ForeverProfitInline.add.enabled and not page.ForeverProfitInline.scan.enabled)
    assert(S.message:find('waiting for server',1,true))
    assert(FP.FullScanDiagnostic():find('deferred profession/item updates 100/100',1,true))
    FP.ReadRecipe,FP.Calculate,FP.CalculateMaterials,C_TradeSkillUI.GetRecipeInfo=read,calculate,materials,itemInfo
    FP.CancelScan()
end)

test('a full response reaches the scanner before unrelated event handlers and commits once',function()
    local state=fixture();sent()
    local purchase=FP.PurchaseEvent
    FP.PurchaseEvent=function() error('unrelated purchase handler must not run') end
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE')
    FP.PurchaseEvent=purchase
    assert(S.job.phase=='reading');near(S.job.attempt.responseEvents,1)
    tick();assert(not S.job);near(state.requests,1)
    near(FP.GetPrice(80001,nil,'output').unit,50)
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');assert(not S.job)
    assert(FP.FullScanDiagnostic():find('complete',1,true))
end)

test('native profession tree rebuilds reuse the profit filter without repricing during a full scan',function()
    local page=CompactProfessionFixture();FP.SetProfessionProfitable(true)
    local matches=page.fpProfitableRecipes;assert(matches and next(matches))
    FP.ahOpen=true
    C_AuctionHouse.ReplicateItems=function() end
    C_AuctionHouse.GetNumReplicateItems=function() return 0 end
    C_AuctionHouse.GetReplicateItemInfo=function() end
    sent()
    local calculate,materials=FP.Calculate,FP.CalculateMaterials
    FP.Calculate=function() error('native tree rebuilt profits during full scan') end
    FP.CalculateMaterials=function() error('native tree rebuilt recommendations during full scan') end
    page:Init(page.professionInfo)
    assert(page.fpProfitableRecipes==matches and FP.professionRefreshDeferred)
    FP.Calculate,FP.CalculateMaterials=calculate,materials
    FP.CancelScan();FP.FlushDeferredScanWork();assert(page.fpProfitSignature)
    FP.SetProfessionProfitable(false)
end)

test('queued callbacks defer during a full scan and flush once when it completes',function()
    local state=fixture();FP.visibleRecipeBookReady=nil
    local after=C_Timer.After;local callbacks={}
    C_Timer.After=function(_,fn) callbacks[#callbacks+1]=fn end
    events.dispatch(nil,'TRADE_SKILL_LIST_UPDATE')
    sent()
    while #callbacks>0 do local fn=table.remove(callbacks,1);fn() end
    C_Timer.After=after
    assert(FP.recipeRefreshDeferred and FP.professionRefreshDeferred)
    for _=1,100 do events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',80001,true) end
    local scan,items,refresh=FP.ScanRecipes,FP.RefreshRecipeItemData,FP.QueueProfessionRefresh
    local scans,sweeps,redraws=0,0,0
    FP.ScanRecipes=function() scans=scans+1 end
    FP.RefreshRecipeItemData=function() sweeps=sweeps+1 end
    FP.QueueProfessionRefresh=function() redraws=redraws+1 end
    FP.FlushDeferredScanWork();near(scans+sweeps+redraws,0)
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick()
    FP.FlushDeferredScanWork();FP.FlushDeferredScanWork()
    near(scans,1);near(sweeps,1);near(redraws,1);near(state.requests,1)
    FP.ScanRecipes,FP.RefreshRecipeItemData,FP.QueueProfessionRefresh=scan,items,refresh
end)

test('late reply recovery keeps background work paused and the request count unchanged',function()
    local state=fixture();sent();tick(31)
    assert(not S.job and S.lateFull and FP.FullScanActive())
    local read,calibration=FP.ReadRecipe,FP.DepositCalibrationTick
    FP.ReadRecipe=function() error('profession work resumed before late reply') end
    FP.DepositCalibrationTick=function() error('deposit warmup resumed before late reply') end
    FP.discoveryDue=CLOCK
    FP.ProfessionTick();FP.AutoScanTick();FP.ListedTick();assert(not FP.RefreshOwnedAuctions())
    FP.ReadRecipe,FP.DepositCalibrationTick=read,calibration
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick()
    assert(not FP.FullScanActive());near(state.requests,1);near(FP.GetPrice(80001,nil,'output').unit,50)
end)

test('Stop remains available in the deal panels while waiting for a late full response',function()
    fixture();sent();tick(31)
    FP.Navigate('deals','disenchant',true);FP.RefreshVendorDealsUI()
    local panel=FP.frame.disenchantDeals;assert(panel.stop.enabled)
    Click(panel.stop);assert(not FP.FullScanActive() and not S.lateFull)
    assert(not panel.stop.enabled)
end)

test('long server waits release deferred work while preserving passive recovery',function()
    fixture();save(80001,900);sent();tick(31)
    FP.recipeRefreshDeferred=true;tick(90)
    assert(not FP.FullScanActive() and S.lateFull and S.lateFull.passive and FP.FullScanPending())
    near(FP.GetPrice(80001,nil,'output').unit,900)
    assert(S.message:find('updates resumed',1,true))
    local scan=FP.ScanRecipes;local count=0;FP.ScanRecipes=function() count=count+1 end
    FP.FlushDeferredScanWork();FP.FlushDeferredScanWork();near(count,1);FP.ScanRecipes=scan
    FP.discoveryDue=nil;FP.discoveryJob={entries={},index=1,read=0,pending=0}
    FP.ProfessionTick();assert(S.message:find('response delayed',1,true))
end)

test('normal AH browsing retains late recovery and commits its response',function()
    fixture();sent();tick(31)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    assert(FP.FullScanActive() and S.lateFull)
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick();assert(FP.market.lastFullScan)
    assert(not FP.FullScanActive())
end)

test('cancelling a full scan restores profession controls and preserves pending work',function()
    local _,page=fixture();sent();FP.recipeRefreshDeferred=true
    FP.CancelScan();assert(not FP.FullScanActive())
    FP.FlushDeferredScanWork();FP.RefreshProfessionPrices()
    assert(not TextOnly(page.ForeverProfitInline.details:GetText()):find('updates paused',1,true))
    assert(not FP.recipeRefreshDeferred)
end)

test('pausing a visible recipe read does not consume its source timeout',function()
    fixture()
    FP.visibleRecipeScan={entries={{id=1}},index=1,count=0,rootID=165,started=CLOCK}
    sent();FP.ProfessionTick();tick(31);FP.ProfessionTick()
    FP.CancelScan()
    local read=FP.ReadRecipe;local count=0;FP.ReadRecipe=function() count=count+1;return true end
    FP.VisibleRecipeScanTick();near(count,1);assert(not FP.visibleRecipeScan)
    FP.ReadRecipe=read
end)

test('list notifications raised by recipe reads do not restart the same profession book',function()
    fixture();FP.visibleRecipeBookReady=nil
    local ids={};for i=1,55 do ids[i]=i end
    C_TradeSkillUI.GetAllRecipeIDs=function() return ids end
    local read=FP.ReadRecipe;local count=0
    FP.ReadRecipe=function()
        count=count+1;events.dispatch(nil,'TRADE_SKILL_LIST_UPDATE');return true
    end
    FP.ScanRecipes()
    for _=1,4 do FP.VisibleRecipeScanTick() end
    near(count,55);assert(not FP.visibleRecipeScan and FP.visibleRecipeBookReady)
    for _=1,100 do events.dispatch(nil,'TRADE_SKILL_LIST_UPDATE') end
    near(count,55);assert(not FP.visibleRecipeScan)
    FP.ReadRecipe=read
end)

test('unrelated item loads cannot restart discovery and matching loads keep retries bounded',function()
    fixture();FP.db.recipes[1].pendingItemData=true;FP.discoveryDue=nil;FP.discoveryRetries=2
    local function flush() CLOCK=CLOCK+.11;FP.FlushDeferredScanWork() end
    for _=1,40 do events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',80001,true) end
    flush()
    assert(not FP.discoveryDue);near(FP.discoveryRetries,2)
    events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',10,true)
    flush()
    assert(FP.discoveryDue);near(FP.discoveryRetries,2)
    local due=FP.discoveryDue;CLOCK=CLOCK+.1;events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',10,true)
    flush()
    near(FP.discoveryDue,due)
    FP.discoveryDue=nil;FP.discoveryRetries=4
    events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',10,true);flush();assert(not FP.discoveryDue)
    FP.ScheduleDiscovery(999);assert(FP.discoveryDue and FP.newRecipeIDs[999]);near(FP.discoveryRetries,0)
end)

test('switching profession source during a full scan schedules one fresh read after it',function()
    fixture();sent();assert(FP.visibleRecipeBookReady)
    for _=1,30 do events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED') end
    assert(not FP.visibleRecipeBookReady and FP.recipeRefreshDeferred)
    FP.CancelScan();local scan=FP.ScanRecipes;local count=0;FP.ScanRecipes=function() count=count+1 end
    FP.FlushDeferredScanWork();FP.FlushDeferredScanWork();near(count,1);FP.ScanRecipes=scan
end)

test('a real profession source change replaces an unfinished visible recipe read',function()
    fixture()
    local old={entries={{id=999}},index=1,count=0,rootID=165,started=CLOCK}
    FP.visibleRecipeScan=old;FP.visibleRecipeBookReady=nil
    local read=FP.ReadRecipe;local id
    FP.ReadRecipe=function(recipeID) id=recipeID;return true end
    events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED')
    assert(FP.visibleRecipeScan~=old and FP.visibleRecipeBookReady);near(id,1)
    FP.ReadRecipe=read
end)

FP.CancelScan();FP.visibleRecipeScan,FP.discoveryJob,FP.discoveryDue,FP.rosterCheckDue=nil,nil,nil,nil
FP.recipeRefreshDeferred,FP.professionRefreshDeferred,FP.itemDataRefreshDeferred,FP.professionRosterDeferred=nil,nil,nil,nil
FP.visibleRecipeBookReady=nil;FP.newRecipeIDs={};FP.discoveryRetries=0
