local S,A=FP.scanner,FP.autoScan
local originalVisible=FP.AutoPanelVisible
local panel=true
FP.AutoPanelVisible=function() return FP.ahOpen and panel end
local function prep()
    resetMarket();panel=true;FP.db.settings.autoRecipeScan=true;FP.professionFilter=nil
    FP.discoveryJob=nil;FP.discoveryDue=nil;FP.onlyProfitable=false;FP.search=nil
    TestRecipes({
        [1]={id=1,name='Vest',outputID=10,outputCount=1,reagents={{itemID=20,quantity=6}}},
        [2]={id=2,name='Meal',professionID=185,outputID=11,outputCount=1,reagents={{itemID=21,quantity=2}}},
    })
    FP.BeginScanVisit()
    C_AuctionHouse.SendSearchQuery=function(k) S.lastSent=k end
end
local function tick(seconds)
    CLOCK=CLOCK+(seconds or 1);FP.AutoScanTick();FP.ScanTick()
end
local function complete(id,unit)
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return unit and 1 or 0 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function() return {unitPrice=unit,quantity=100} end
    FP.SearchEvent(id,true)
end
local function finish(unit)
    for _=1,20 do
        if not S.job then return end
        if S.job.current and S.job.sent then complete(S.job.current.itemID,unit) end
        CLOCK=CLOCK+1;FP.ScanTick()
    end
    assert(not S.job,'scan never finished')
end
test('all recipes scan ignores profession, text and profit display filters',function()
    prep();FP.professionFilter=165;FP.search='Vest';FP.onlyProfitable=true
    local ids={};for _,target in ipairs(FP.ScanTargets('recipes')) do ids[target.itemID]=true end
    assert(ids[10] and ids[11] and ids[20] and ids[21]);near(#FP.ScanTargets('recipes'),4)
    near(#FP.ScanTargets('recipes',1),2)
end)
test('all-recipes targets include items from known recipes with unsupported ingredient alternatives',function()
    prep();FP.db.recipes[1].costUnsupported='Complex';FP.db.recipes[1].unsupported='Complex'
    FP.db.recipes[1].scanItems={22,23};FP.db.recipes[1].reagents={}
    local ids={};for _,t in ipairs(FP.ScanTargets('recipes')) do ids[t.itemID]=true end
    assert(ids[10] and ids[22] and ids[23]);assert(not FP.CanPlan(FP.db.recipes[1]))
end)
test('identical outputs and ingredient variants are searched only once',function()
    prep();FP.db.recipes[1].reagents={{itemID=10,quantity=1},{itemID=20,quantity=1}}
    FP.db.recipes[1].outputLink='item:10';near(#FP.ScanTargets('recipes'),4)
end)
test('unlearned and abandoned profession recipes do not enter automatic targets',function()
    prep();FP.db.recipes[2].learned=false;near(#FP.ScanTargets('recipes'),2)
    FP.db.recipes[2].learned=true;FP.db.recipes[2].professionID=9999;near(#FP.ScanTargets('recipes'),2)
end)
test('bound outputs skip auction searches but their required materials remain',function()
    prep();FACTS[10]={bind=1};local ids={};for _,t in ipairs(FP.ScanTargets('recipes')) do ids[t.itemID]=true end
    assert(not ids[10] and ids[20])
end)
test('automatic scan starts after discovery without pressing a scan button',function()
    prep();tick();assert(S.job and S.job.automatic);near(#S.job.targets,4)
end)
test('automatic scanning waits for pending recipe discovery',function()
    prep();FP.discoveryJob={};tick();assert(not S.job)
    FP.discoveryJob=nil;FP.discoveryDue=CLOCK+10;tick(3);assert(not S.job)
    FP.discoveryDue=nil;tick(3);assert(S.job)
end)
test('automatic scanning waits outside the addon tabs and while AH is closed',function()
    prep();panel=false;tick();assert(not S.job);panel=true;FP.ahOpen=false;tick(3);assert(not S.job)
    FP.ahOpen=true;tick(3);assert(S.job)
end)
test('fresh quotes and fresh empty searches are excluded from automatic refresh',function()
    prep();save(10,100);save(11,nil);tick();near(#S.job.targets,2)
    local c=FP.RecipeCoverage();near(c.priced,1);near(c.empty,1);near(c.missing,2)
end)
test('stale and clock-skewed quotes are refreshed automatically',function()
    prep();save(10,100).at=NOW-22000;save(11,nil).at=NOW+1;tick();near(#S.job.targets,4)
end)
test('manual price overrides do not masquerade as scanned AH coverage',function()
    prep();FP.SetOverride(10,100);tick();near(#S.job.targets,4)
end)
test('successful automatic scan fills coverage and is not repeatedly reissued',function()
    prep();tick();finish(100);near(FP.RecipeCoverage().priced,4);tick(5);assert(not S.job)
end)
test('empty complete searches remain no-buyout results instead of invented prices or retries',function()
    prep();tick();finish(nil);local c=FP.RecipeCoverage();near(c.empty,4);near(c.priced,0)
    tick(5);assert(not S.job and not FP.GetPrice(10,nil,'output'))
end)
test('fresh full snapshot covers absent items without redundant targeted queries',function()
    prep();FP.market.lastFullScan=NOW;save(10,100);tick();assert(not S.job)
    local c=FP.RecipeCoverage();near(c.priced,1);near(c.empty,3)
end)
test('newly discovered recipes join a later scan without restarting the active queue',function()
    prep();tick();local original=S.job
    FP.db.recipes[3]={id=3,name='Boots',professionID=165,learned=true,outputID=12,outputCount=1,reagents={{itemID=22,quantity=1}}}
    FP.recipeSession[3]=true;FP.QueueRecipeScan();tick();assert(S.job==original);near(#S.job.targets,4)
    finish(100);tick(3);assert(S.job and S.job~=original);near(#S.job.targets,2)
end)
test('failed automatic searches retry once after backoff and then stop for the visit',function()
    prep();C_AuctionHouse.SendSearchQuery=function() error('temporary failure') end
    tick();finish();assert(not S.job);tick(2);assert(not S.job)
    tick(11);assert(S.job);finish();tick(30);assert(not S.job)
    FP.BeginScanVisit();tick();assert(S.job)
end)
test('cancel pauses auto scans until explicitly resumed',function()
    prep();tick();FP.CancelScan();tick(5);assert(A.paused and not S.job)
    FP.ResumeRecipeScan();tick();assert(S.job and not A.paused)
end)
test('automatic toggle stops only automatic jobs and persists the preference',function()
    prep();tick();FP.ToggleRecipeScan();assert(not FP.db.settings.autoRecipeScan and not S.job)
    tick(10);assert(not S.job);FP.ToggleRecipeScan();tick();assert(S.job)
    FP.CancelScan();FP.StartTargetScan('recipes');FP.ToggleRecipeScan();assert(S.job and not S.job.automatic)
end)
test('manual jobs are not replaced by automatic work',function()
    prep();FP.StartTargetScan('recipes',1);local job=S.job;tick(3);assert(S.job==job and not job.automatic)
end)
test('a foreign search pauses a queued auto scan before it can compete for results',function()
    prep();S.hooked=nil;FP.ScannerHooks();C_AuctionHouse.SendSearchQuery(key(99),{},false)
    tick(3);assert(A.paused and not S.job)
    FP.ResumeRecipeScan();tick();assert(S.job and not A.paused)
end)
test('missing item metadata is requested before ownership or crafting is needed',function()
    prep();FACTS[10]={loading=true};local requested={};local previous=C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID=function(id) requested[id]=true end
    FP.ahOpen=false;tick();assert(requested[10] and not S.job);near(FP.RecipeCoverage().loading,1)
    FACTS[10]={sell=1900};near(FP.GetSaleInfo(FP.db.recipes[1],FP.db.settings).vendorUnit,1900)
    C_Item.RequestLoadItemDataByID=previous
end)
test('background warm-up obtains commodity deposits for hidden professions and all durations',function()
    prep();FP.professionFilter=165;FP.db.settings.autoRecipeScan=false;local durations={}
    C_AuctionHouse.CalculateCommodityDeposit=function(id,duration) durations[id..':'..duration]=true;return 100 end
    tick();for duration=1,3 do assert(durations['11:'..duration]) end
end)
test('item metadata loading yields between batches for large recipe books',function()
    prep();local records={};local requests=0;local previous=C_Item.RequestLoadItemDataByID
    for i=1,50 do
        records[i]={id=i,name='Craft '..i,outputID=1000+i,outputCount=1,reagents={{itemID=2000+i,quantity=1}}}
        FACTS[1000+i]={loading=true};FACTS[2000+i]={loading=true}
    end
    TestRecipes(records);FP.ahOpen=false;C_Item.RequestLoadItemDataByID=function() requests=requests+1 end
    tick();near(requests,20);assert(A.warm);tick();near(requests,40)
    C_Item.RequestLoadItemDataByID=previous
end)
test('measured gear deposit can be reused for a different batch after the item leaves bags',function()
    prep();FACTS[10]={class=4,level=25,sell=1900}
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end}
    C_Container={GetContainerNumSlots=function(bag) return bag==0 and 1 or 0 end,
        GetContainerItemInfo=function() return {itemID=10} end}
    C_AuctionHouse.GetItemKeyFromItem=function() return key(10,25) end
    C_AuctionHouse.CalculateItemDeposit=function(_,duration) return duration*100 end
    FP.db.settings.autoRecipeScan=false;tick()
    C_Container.GetContainerNumSlots=function() return 0 end;FP.InvalidateDeposits()
    local settings={batch=7,duration=3,maxAge=21600}
    near(FP.GetSaleInfo(FP.db.recipes[1],settings).deposit.total,2100)
    settings.duration=1;near(FP.GetSaleInfo(FP.db.recipes[1],settings).deposit.total,700)
    FP.market.itemDeposits[FP.KeyString(key(10,25))..':1'].at=NOW-3601
    assert(FP.GetSaleInfo(FP.db.recipes[1],settings).deposit.stale)
    C_Container=nil;ItemLocation=nil
end)
local api=ForeverProfitPlansAPI
local function shopping()
    prep()
    panel=false
    FP.db.plan,FP.db.browserRecipes,FP.db.browserMaterials={},{},{}
    FP.db.settings.useAltCrafting=true
    S.lastSent=nil
end
test('shopping additions coalesce across learned and browser recipes, including covered and fresh items',function()
    shopping()
    save(20,100);save(21,nil);BAGS[20]=25
    FP.db.settings.buyOrCraft=false
    assert(FP.AddToPlan(1,1) and FP.AccountPlanning().shoppingScanPending)
    assert(api.AddShoppingRecipe({id=3,name='Shirt',outputID=12},2,{[21]=4,[20]=2}))
    assert(api.AddShoppingMaterials({[22]=1}))
    tick(.2);assert(not S.job)
    tick(.4);assert(S.job.automatic and S.job.scope=='shopping')
    near(#S.job.targets,5)
    for i,id in ipairs({10,12,20,21,22}) do near(S.job.targets[i].itemID,id) end
    finish(35);near(api.MaterialCost(20,2),70);near(api.AuctionUnit(21),35)
    tick(10);assert(not S.job and not FP.ShoppingScanPending())
    FP.db.settings.buyOrCraft=true
end)
test('shopping passes survive reloads, wait for AH and busy controls and honor the saved toggle',function()
    shopping();FP.ahOpen=false
    assert(api.AddShoppingMaterials({[20]=2}))
    FP.Init();tick();assert(not S.job and FP.ShoppingScanPending())
    FP.ahOpen=true;FP.BeginScanVisit();FP.db.settings.autoRecipeScan=false
    tick();assert(not S.job);FP.ToggleRecipeScan()
    FP.dealBuy={phase='pending'};tick();assert(not S.job);FP.dealBuy=nil
    FP.cancelBatch={};tick();assert(not S.job);FP.cancelBatch=nil
    S.lateFull={sentAt=CLOCK,expires=CLOCK+300};FP.AutoScanTick();assert(not S.job);S.lateFull=nil
    tick();assert(S.job.scope=='shopping')
    FP.ahOpen=false;FP.ScanTick();assert(FP.ShoppingScanPending())
    FP.ahOpen=true;FP.BeginScanVisit();tick();assert(S.job.scope=='shopping')
    FP.CancelScan();tick(2);assert(not S.job and not FP.ShoppingScanPending())
end)
test('a manual job keeps its responses and an addition mid-shopping requests just one fresh pass',function()
    shopping()
    assert(FP.StartTargetScan('recipes',2))
    local first=S.job
    assert(api.AddShoppingMaterials({[20]=1}));tick();assert(S.job==first)
    finish(50);tick();local second=S.job
    assert(second.scope=='shopping')
    assert(api.AddShoppingMaterials({[21]=2}));assert(api.AddShoppingMaterials({[22]=2}))
    assert(S.job==second);finish(60);tick()
    assert(S.job~=second and S.job.scope=='shopping');near(#S.job.targets,3)
    finish(70);tick(10);assert(not S.job);near(api.MaterialCost(20,1),70)
end)
test('shopping gets priority between background recipe searches, never during a query',function()
    shopping();panel=true;tick();local background=S.job
    assert(background.scope=='recipes' and background.sent)
    FP.ChangePlan(1,1);tick();assert(S.job==background)
    complete(background.current.itemID,100);tick();tick()
    assert(S.job.scope=='shopping');finish(30)
    tick(3);assert(S.job.scope=='recipes')
    for _,target in ipairs(S.job.targets) do assert(target.itemID~=10 and target.itemID~=20) end
    finish(40)
end)
test('manual shopping fulfills queued work, failed adds, capped increases and removals do not queue again',function()
    shopping()
    assert(not api.AddShoppingMaterials({[20]=0}) and not FP.AddToPlan(400,1))
    assert(not FP.ShoppingScanPending())
    assert(api.AddShoppingRecipe({id=3,name='Shirt'},1,{[20]=2}))
    local _,plan=next(FP.db.browserRecipes)
    FP.ChangePlan(1,1000)
    assert(FP.StartTargetScan('shopping'));finish(25)
    FP.ChangePlan(1,1);FP.ChangePlan(1,-1)
    assert(not FP.ShoppingScanPending())
    FP.ChangeShoppingRecipe(plan,1);tick();assert(S.job.scope=='shopping')
    finish(30);FP.ChangeShoppingRecipe(plan,-1);FP.ChangeShoppingRecipe(plan)
    tick(3);assert(not S.job and not FP.ShoppingScanPending())
end)
test('cached shopping searches require a live refresh and preserve the old price on incomplete results',function()
    shopping();save(20,100)
    C_AuctionHouse.HasSearchResults=function() return true end
    C_AuctionHouse.SendSearchQuery=function() complete(20,3) end
    local refreshed=0
    C_AuctionHouse.RefreshCommoditySearchResults=function(id) near(id,20);refreshed=refreshed+1 end
    assert(api.AddShoppingMaterials({[20]=1}));tick()
    near(api.MaterialCost(20,1),100);near(refreshed,0)
    tick();near(refreshed,1)
    C_AuctionHouse.HasFullCommoditySearchResults=function() return false end
    FP.SearchEvent(20,true);near(api.MaterialCost(20,1),100)
    complete(20,45);tick();near(api.MaterialCost(20,1),45)
    assert(not S.job)
end)
test('saved purchases keep variant searches separate from normal auction keys',function()
    shopping()
    ForeverSetBuilderShopping={Rows=function() return {
        {id=29,variant='of the Bear'},{id=29,variant='of the Eagle'},{id=30},{id=31,vendor=true},
    } end}
    local sent=0
    C_AuctionHouse.SendSellSearchQuery=function(k,_,separate) near(k.itemID,29);assert(separate);sent=sent+1 end
    C_AuctionHouse.HasFullItemSearchResults=function() return true end
    C_AuctionHouse.GetNumItemSearchResults=function() return 2 end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,i)
        return {itemKey=key(29,19,i),quantity=1,buyoutAmount=i*100,auctionID=i,containsAccountItem=false,containsOwnerItem=false}
    end
    FACTS[29]={class=4,level=19,stackSize=1}
    FACTS[31]={bind=1}
    local old=FP.NewObservation(key(29,19,3));FP.AddListing(old,10,1)
    FP.SaveObservation(FP.FinishObservation(old))
    ForeverProfitSetShopping.Refresh(false);assert(not FP.ShoppingScanPending())
    ForeverProfitSetShopping.Refresh(true);tick()
    near(#S.job.targets,2);near(sent,1);FP.SearchEvent(key(29),false)
    near(FP.SharedObservation('29:19:1:0').unit,100);near(FP.SharedObservation('29:19:2:0').unit,200)
    assert(not FP.SharedObservation('29:19:3:0').unit)
    assert(not api.AuctionUnit(29))
    tick();finish(10);near(api.AuctionUnit(30),10)
    ForeverSetBuilderShopping=nil
end)
test('shopping waits on native item pages and resumes without replacing a purchase search',function()
    shopping()
    local oldFrame,oldModes=AuctionHouseFrame,AuctionHouseFrameDisplayMode
    local mode={}
    AuctionHouseFrameDisplayMode={ItemBuy=mode}
    AuctionHouseFrame={IsVisible=function() return true end,GetDisplayMode=function() return mode end}
    api.AddShoppingMaterials({[20]=1});tick()
    assert(S.job.external and not S.lastSent)
    mode={};tick();near(S.lastSent.itemID,20);finish(50)
    AuctionHouseFrame,AuctionHouseFrameDisplayMode=oldFrame,oldModes
end)
test('alt crafts retain the exact output and include unchosen intermediate ingredients',function()
    shopping()
    local alt={id=99,name='Alt vest',learned=true,professionID=165,outputID=15,outputCount=1,
        outputLink='item:15::::::77',reagents={{itemID=10,quantity=1}}}
    FACTS[15]={class=4,level=19}
    FP.AccountPlanning().characters.Alt={professions={[165]={active=true}},recipes={[99]=alt}}
    assert(FP.AddAssignedPlan(alt,'Alt',1))
    save(10,1);save(20,100)
    tick()
    near(#S.job.targets,3)
    near(S.job.targets[1].itemID,10);near(S.job.targets[2].key.itemSuffix,77);near(S.job.targets[3].itemID,20)
    FP.CancelScan()
end)
FP.db.plan,FP.db.browserRecipes,FP.db.browserMaterials={},{},{}
FP.AutoPanelVisible=originalVisible
resetMarket();FP.db.settings.autoRecipeScan=true;FP.professionFilter=nil;FP.onlyProfitable=false;FP.search=nil
FP.discoveryJob=nil;FP.discoveryDue=nil
