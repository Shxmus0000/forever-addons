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
FP.AutoPanelVisible=originalVisible
resetMarket();FP.db.settings.autoRecipeScan=true;FP.professionFilter=nil;FP.onlyProfitable=false;FP.search=nil
FP.discoveryJob=nil;FP.discoveryDue=nil
