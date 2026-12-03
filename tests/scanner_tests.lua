local S=FP.scanner
local function tick(seconds) CLOCK=CLOCK+(seconds or 1);FP.ScanTick() end
local function prep()
    resetMarket();TestRecipes({[1]={id=1,name='Vest',outputID=10,outputCount=1,reagents={{itemID=20,quantity=6}}}})
    FP.db.plan={[1]=2};C_AuctionHouse.ReplicateItems=function() end
    C_AuctionHouse.SendSearchQuery=function(k) S.lastSent=k end
end
local function commodity(rows,full)
    C_AuctionHouse.HasFullCommoditySearchResults=function() return full~=false end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return #rows end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(_,i) return rows[i] end
end
test('scanning requires an open auction house',function() prep();FP.ahOpen=false;assert(not TestSendFullScan());assert(not FP.StartTargetScan('recipes'));assert(not S.job) end)
test('target queue deduplicates shared reagents',function()
    prep();FP.db.recipes[2]={id=2,name='Boots',professionID=165,learned=true,outputID=11,reagents={{itemID=20,quantity=4}}};FP.recipeSession[2]=true
    near(#FP.ScanTargets('recipes'),3)
end)
test('targeted scans respect server throttle readiness',function()
    prep();local sends=0;C_AuctionHouse.SendSearchQuery=function() sends=sends+1 end
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    FP.StartTargetScan('recipes');near(sends,0);C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end
    tick();near(sends,1)
end)
test('unrelated response cannot advance the scan queue',function()
    prep();FP.StartTargetScan('recipes');commodity({{unitPrice=100,quantity=5}})
    FP.SearchEvent(99,true);assert(S.job.sent and S.job.index==1);near(S.job.done,0)
end)
test('commodity price bands exclude owned units',function()
    prep();commodity({{unitPrice=100,quantity=10,numOwnerItems=3},{unitPrice=200,quantity=5}})
    FP.SearchEvent(20,true);local p=FP.GetPrice(20,nil,'reagent');near(p.quantity,12)
    local cost,covered=FP.QuoteCost(p,10);near(cost,1300);assert(covered)
end)
test('item stack buyouts are converted into unit prices and own auctions excluded',function()
    prep();C_AuctionHouse.HasFullItemSearchResults=function() return true end
    local rows={{buyoutAmount=1000,quantity=5},{buyoutAmount=10,quantity=1,containsOwnerItem=true},{minBid=10,quantity=1}}
    C_AuctionHouse.GetNumItemSearchResults=function() return #rows end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return rows[i] end
    FP.SearchEvent(key(20),false);local p=FP.GetPrice(20,nil,'reagent');near(p.unit,200);near(p.quantity,5)
end)
test('partial results do not replace a complete quote',function()
    prep();save(10,500,2);FP.StartTargetScan('recipes');commodity({{unitPrice=100,quantity=2}},false)
    FP.SearchEvent(10,true);near(FP.GetPrice(10,nil,'output').unit,500);assert(S.job.more=='commodity')
end)
test('pagination is paced and commits once complete',function()
    local calls=0;C_AuctionHouse.RequestMoreCommoditySearchResults=function() calls=calls+1 end
    FP.ScanTick();near(calls,0);tick();near(calls,1);tick();near(calls,1)
    commodity({{unitPrice=100,quantity=2},{unitPrice=200,quantity=8}});FP.SearchEvent(10,true)
    near(FP.GetPrice(10,nil,'output').quantity,10);near(S.job.done,1);assert(not S.job.current)
end)
test('search timeout keeps earlier cache and advances',function()
    prep();save(10,600);FP.StartTargetScan('recipes');tick(21)
    near(S.job.failures,1);near(FP.GetPrice(10,nil,'output').unit,600)
end)
test('already-completed pagination return is consumed without waiting for another event',function()
    prep();FP.StartTargetScan('recipes');commodity({{unitPrice=100,quantity=2}},false);FP.SearchEvent(10,true)
    C_AuctionHouse.RequestMoreCommoditySearchResults=function()
        commodity({{unitPrice=100,quantity=2},{unitPrice=200,quantity=8}});return true
    end
    tick();near(FP.GetPrice(10,nil,'output').quantity,10);near(S.job.done,1)
end)
test('empty completed search invalidates the former price',function()
    prep();save(10,600);FP.StartTargetScan('recipes');commodity({});FP.SearchEvent(10,true)
    assert(not FP.GetPrice(10,nil,'output'));near(S.job.done,1)
end)
test('read-only results from native searches update the cache',function()
    prep();commodity({{unitPrice=40,quantity=12}});FP.SearchEvent(20,true)
    assert(not S.job);near(FP.GetPrice(20,nil,'reagent').unit,40)
end)
test('API failure cannot mark search successful',function()
    prep();C_AuctionHouse.SendSearchQuery=function() error('unavailable') end
    FP.StartTargetScan('recipes');near(S.job.failures,1);assert(FP.lastError)
end)

local rows
local function snapshot()
    prep();rows={{id=20,count=5,buyout=500},{id=20,count=10,buyout=2000},{id=30,count=1,buyout=0}}
    C_AuctionHouse.GetNumReplicateItems=function() return #rows end
    C_AuctionHouse.GetReplicateItemLink=function(i) return 'item:'..rows[i+1].id end
    C_AuctionHouse.GetReplicateItemInfo=function(i)
        local r=rows[i+1]
        return 'Item',0,r.missingQuantity and 0 or r.count,1,true,1,'',0,0,r.buyout,0,nil,nil,r.owner,nil,0,r.id,r.ready~=false
    end
end
test('snapshot is not committed before its matching event',function()
    snapshot();save(20,900);TestSendFullScan();near(FP.GetPrice(20,nil,'output').unit,900)
    tick();near(FP.GetPrice(20,nil,'output').unit,900);assert(S.job.phase=='waiting')
end)
test('full snapshot aggregates units and completes atomically',function()
    FP.ReplicateEvent();tick();assert(not S.job);near(FP.GetPrice(20,nil,'output').unit,100);near(FP.GetPrice(20,nil,'output').quantity,15)
    assert(not FP.GetPrice(30,nil,'output'));assert(FP.market.lastFullScan)
end)
test('full scan has local cooldown',function() assert(not TestSendFullScan());assert(FP.FullScanWait()>0) end)
test('empty full snapshot removes stale market entries',function()
    snapshot();rows={};save(20,900);TestSendFullScan();FP.ReplicateEvent();tick();assert(next(FP.market.quotes)==nil)
    assert(not FP.GetPrice(20,nil,'output')) -- Empty snapshots also invalidate account-shared prices.
end)
test('incomplete snapshot retains old prices until all metadata resolves',function()
    snapshot();rows[2].missingQuantity=true;save(20,900);TestSendFullScan();FP.ReplicateEvent();tick()
    near(FP.GetPrice(20,nil,'output').unit,900);assert(S.job.phase=='loading')
    rows[2].missingQuantity=false;tick();near(FP.GetPrice(20,nil,'output').quantity,15)
end)
test('unresolved item keeps its old price marked incomplete after the bounded wait',function()
    snapshot();rows[1].missingQuantity=true;save(20,900);TestSendFullScan();FP.ReplicateEvent();tick();tick(121)
    assert(not S.job);local price=FP.GetPrice(20,nil,'output');near(price.unit,900);assert(price.stale and price.incomplete)
end)
test('snapshot count changing cancels commit',function()
    snapshot();save(20,900);TestSendFullScan();FP.ReplicateEvent();rows[4]={id=20,count=1,buyout=1};tick()
    assert(not S.job);near(FP.GetPrice(20,nil,'output').unit,900)
end)
test('large full snapshot yields between chunks and commits only after the last row',function()
    snapshot();rows={};for i=1,650 do rows[i]={id=20,count=1,buyout=100} end
    save(20,900);TestSendFullScan();FP.ReplicateEvent();tick()
    near(S.job.cursor,200);near(FP.GetPrice(20,nil,'output').unit,900)
    tick();tick();tick();assert(not S.job);near(FP.GetPrice(20,nil,'output').quantity,650)
end)
test('metadata retry work also yields and never double-counts resolved rows',function()
    snapshot();rows={};for i=1,450 do rows[i]={id=20,count=1,buyout=100,missingQuantity=true} end
    TestSendFullScan();FP.ReplicateEvent();tick();tick();tick();assert(S.job.phase=='loading')
    for _,r in ipairs(rows) do r.missingQuantity=false end
    tick();assert(S.job);tick();assert(S.job);tick();assert(not S.job)
    near(FP.GetPrice(20,nil,'output').quantity,450)
end)
test('cancelled full scan ignores late snapshot event',function()
    snapshot();save(20,900);TestSendFullScan();FP.CancelScan();FP.ReplicateEvent();tick()
    assert(not S.job);near(FP.GetPrice(20,nil,'output').unit,900)
end)
test('closing auction house cancels scan',function()
    prep();FP.StartTargetScan('recipes');events.dispatch(nil,'AUCTION_HOUSE_CLOSED');assert(not S.job and not FP.ahOpen)
end)
test('server error stops pending requests without deleting saved data',function()
    snapshot();save(20,900);TestSendFullScan();events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1)
    assert(not S.job);near(FP.GetPrice(20,nil,'output').unit,900)
end)
test('newer search observation survives older full snapshot',function()
    snapshot();TestSendFullScan();FP.ReplicateEvent();NOW=NOW+2;save(20,1234);tick();near(FP.GetPrice(20,nil,'output').unit,1234)
end)
test('foreign query yields an active scan while its own query does not',function()
    prep();S.hooked=nil;FP.ScannerHooks();FP.StartTargetScan('recipes');assert(S.job)
    local job=S.job;assert(not job.external)
    C_AuctionHouse.SendSearchQuery(key(99),{},false);assert(S.job==job and job.external)
end)
test('price depth beyond retained bands is explicitly unknown',function()
    prep();local o=FP.NewObservation(key(20));for i=1,110 do FP.AddListing(o,i,1) end;FP.SaveObservation(FP.FinishObservation(o))
    local p=FP.GetPrice(20,nil,'reagent');near(p.quantity,110);local cost,covered=FP.QuoteCost(p,101);assert(not cost and not covered)
end)
