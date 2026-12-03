local S = FP.scanner
local originalInstant, originalDetailed = C_Item.GetItemInfoInstant, C_Item.GetDetailedItemLevelInfo
local originalInfo, originalProfile = C_Item.GetItemInfo, debugprofilestop
local function tick(seconds)
    seconds = seconds or .1; CLOCK = CLOCK + seconds; NOW = NOW + seconds; FP.ScanTick()
end

function FullMetadataFixture(rows)
    C_Item.GetItemInfoInstant, C_Item.GetDetailedItemLevelInfo = nil, nil
    debugprofilestop = nil
    local state = VendorDealsFixture(rows or {{id=80001,buyout=50}})
    FACTS[80001] = {name='Useful material',class=7,sell=100}
    FACTS[80002] = {name='Another material',class=7,sell=100}
    C_AuctionHouse.GetReplicateItemLink = function(index)
        local row=state.rows[index+1]
        if not row.missingLink then return row.link or (row.id and 'item:'..row.id) end
    end
    C_AuctionHouse.GetReplicateItemInfo = function(index)
        local r=state.rows[index+1]
        if r.unreadable then error('row data unavailable') end
        return nil,nil,r.missingQuantity and 0 or (r.quantity or 1),nil,nil,nil,nil,0,0,r.buyout,0,nil,nil,
            r.owner,r.fullName,r.status or 0,r.missingID and 0 or r.id,r.ready~=false
    end
    function state.begin()
        assert(TestSendFullScan()); FP.ReplicateEvent()
        while S.job and S.job.phase=='reading' do tick() end
    end
    function state.finish() state.begin();if S.job then tick(16) end;assert(not S.job) end
    return state
end

test('full scan prices and vendor deals do not wait for optional display metadata',function()
    local s=FullMetadataFixture({{id=80001,buyout=50,quantity=3,ready=false},{id=80001,buyout=80,ready=false}})
    s.finish();local price=FP.GetPrice(80001,nil,'output')
    near(price.unit,50/3);near(price.quantity,4);assert(not price.stale)
    near(#FP.VendorDealRows(),1);near(FP.VendorDealRows()[1].profit,270);near(s.loads,0)
    near(ForeverProfitAccountDB.auctionScan.attempt.optionalDetails,2)
end)

test('bid-only sold and own listings cannot block a full scan on item metadata',function()
    local s=FullMetadataFixture({{buyout=0,ready=false},{buyout=50,status=1,ready=false},
        {buyout=50,owner='Tester',ready=false},{id=80001,buyout=50}})
    s.finish();assert(FP.market.lastFullScan);near(s.loads,0)
    near(FP.GetPrice(80001,nil,'output').quantity,1)
end)

test('a replicate item link can supply an ID while optional row fields load',function()
    FullMetadataFixture({{id=80001,missingID=true,buyout=50,ready=false}}).finish()
    near(FP.GetPrice(80001,nil,'output').unit,50);assert(FP.market.lastFullScan)
end)

test('instant item class allows commodity prices before descriptive item data arrives',function()
    local s=FullMetadataFixture();FACTS[80001].loading=true
    C_Item.GetItemInfoInstant=function(id) return id,'','',nil,nil,7,1 end
    s.finish();assert(FP.market.lastFullScan);near(FP.GetPrice(80001,nil,'output').unit,50)
    assert(FP.market.vendorDeals.missing[FP.KeyString(key(80001))])
    FACTS[80001].loading=false;CLOCK=CLOCK+1;FP.VendorDealsTick()
    near(#FP.VendorDealRows(),1)
end)

test('one unresolved item saves other prices and keeps its previous value explicitly stale',function()
    local s=FullMetadataFixture({{id=80001,buyout=50},{id=80002,buyout=5,missingQuantity=true}})
    save(80002,900);local oldAt=FP.GetPrice(80002,nil,'output').age
    s.finish();near(FP.GetPrice(80001,nil,'output').unit,50)
    local price=FP.GetPrice(80002,nil,'output');near(price.unit,900);assert(price.stale and price.incomplete and price.age>oldAt)
    assert(not FP.market.lastFullScan and FP.market.lastPartialScan)
    assert(FP.ScanTargetState({key=key(80002)})=='missing')
    assert(FP.ScanTargetState({key=key(80001)})=='priced')
    assert(FP.ScanTargetState({key=key(80003)})=='missing')
    assert(not FP.SuggestListingPrice(FP.SharedObservation(FP.KeyString(key(80002))),key(80002)))
    assert(not FP.DisenchantMarketPrice(80002));near(#FP.VendorDealRows(),1)
    local attempt=ForeverProfitAccountDB.auctionScan.attempt
    assert(attempt.status=='partial');near(attempt.unresolved,1);near(attempt.incompleteItems,1);near(attempt.priced,1)
    assert(FP.FullScanDiagnostic():find('80002',1,true))
end)

test('instant container class without an AH key or level stays pending instead of storing a guessed key',function()
    local s=FullMetadataFixture();FACTS[80001].loading=true
    C_Item.GetItemInfoInstant=function(id) return id,'','',nil,nil,1,0 end
    C_AuctionHouse.GetItemKeyInfo=function() return nil end
    s.finish();assert(not FP.market.quotes['80001:0:0:0']);assert(not FP.market.lastFullScan)
end)

test('all price bands of an item are withheld if even one of its rows is unresolved',function()
    local s=FullMetadataFixture({{id=80001,buyout=50},{id=80001,buyout=10,missingQuantity=true},{id=80002,buyout=60}})
    save(80001,900);s.finish()
    local price=FP.GetPrice(80001,nil,'output');near(price.unit,900);assert(price.incomplete)
    near(FP.GetPrice(80002,nil,'output').unit,60)
    local rows=FP.VendorDealRows();near(#rows,2)
    for _,row in ipairs(rows) do if row.itemID==80001 then assert(row.needsRecheck);near(row.quantity,1) end end
end)

test('a missing equipment link never substitutes a base item variant',function()
    local s=FullMetadataFixture({{id=80001,buyout=50,missingLink=true},{id=80002,buyout=60}})
    FACTS[80001]={class=4,gear=true,quality=2,level=20,sell=100,link='item:80001:0:0:0:0:0:7'}
    s.finish();assert(not FP.market.quotes['80001:20:7:0']);assert(not FP.market.quotes['80001:20:0:0'])
    near(FP.GetPrice(80002,nil,'output').unit,60)
    assert(FP.FullScanDiagnostic():find('equipment link unavailable',1,true))
end)

test('a pending exact equipment level does not fall back to its base level',function()
    local s=FullMetadataFixture({{id=80001,buyout=50},{id=80002,buyout=60}})
    FACTS[80001]={class=4,gear=true,quality=2,level=20,sell=100}
    C_Item.GetDetailedItemLevelInfo=function() return nil end
    s.finish();assert(not FP.market.quotes['80001:20:0:0'])
    assert(FP.FullScanDiagnostic():find('equipment level unavailable',1,true))
end)

test('incomplete equipment excludes every variant of that item from new prices',function()
    local s=FullMetadataFixture({{id=80001,buyout=50,link='item:80001:0:0:0:0:0:7'},
        {id=80001,buyout=60,link='item:80001:0:0:0:0:0:8'},{id=80001,buyout=5,missingLink=true}})
    FACTS[80001]={class=4,gear=true,quality=2,level=20,sell=100}
    s.finish();assert(not FP.market.quotes['80001:20:7:0'] and not FP.market.quotes['80001:20:8:0'])
end)

test('pet species from full scan links remain separate instead of sharing a cage price',function()
    local s=FullMetadataFixture({{id=82800,buyout=50,link='battlepet:39:1:2'},
        {id=82800,buyout=70,link='battlepet:40:1:2'}})
    FACTS[82800]={class=15,sell=0};s.finish()
    near(FP.market.quotes['82800:0:0:39'].unit,50);near(FP.market.quotes['82800:0:0:40'].unit,70)
    assert(not FP.market.quotes['82800:0:0:0'])
end)

test('unidentified priced rows keep price coverage uncertain but retain confirmed vendor deals',function()
    local s=FullMetadataFixture({{buyout=10,missingLink=true},{id=80001,buyout=50}})
    save(80001,900);s.finish();local price=FP.GetPrice(80001,nil,'output')
    near(price.unit,900);assert(price.incomplete and price.stale);near(#FP.VendorDealRows(),1)
    near(FP.market.vendorDeals.partial.unknown,1);assert(not FP.market.lastFullScan)
end)

test('mismatched row and link identities cannot create a complete price',function()
    FullMetadataFixture({{id=80001,link='item:80002',buyout=50}}).finish()
    assert(not next(FP.market.quotes));near(ForeverProfitAccountDB.auctionScan.attempt.unknownRows,1)
    assert(FP.FullScanDiagnostic():find('item identity mismatch',1,true))
end)

test('rows resolved in an unfinished retry pass are not reported unresolved or counted twice',function()
    local rows={};for i=1,450 do rows[i]={id=i<=200 and 80001 or 80002,buyout=50,missingQuantity=true} end
    local s=FullMetadataFixture(rows);s.begin();assert(S.job.phase=='loading')
    for i=1,200 do rows[i].missingQuantity=false end
    tick(1);assert(S.job.retryCursor==201);tick(16)
    assert(not S.job);near(ForeverProfitAccountDB.auctionScan.attempt.unresolved,250)
    near(FP.GetPrice(80001,nil,'output').quantity,200)
    assert(not FP.GetPrice(80002,nil,'output'))
end)

test('metadata keeps loading while progress is made and commits every resolved row once',function()
    local rows={};for i=1,4 do rows[i]={id=80001,buyout=50,missingQuantity=true} end
    local s=FullMetadataFixture(rows);s.begin()
    for i=1,4 do rows[i].missingQuantity=false;tick(14) end
    assert(not S.job and FP.market.lastFullScan);near(FP.GetPrice(80001,nil,'output').quantity,4)
end)

test('continued metadata progress cannot keep a full scan running indefinitely',function()
    local rows={};for i=1,20 do rows[i]={id=80001,buyout=50,missingQuantity=true} end
    local s=FullMetadataFixture(rows);s.begin()
    for i=1,8 do rows[i].missingQuantity=false;tick(14);assert(S.job) end
    tick(9);assert(not S.job);near(ForeverProfitAccountDB.auctionScan.attempt.unresolved,12)
end)

test('a changed buffer is rejected even when the metadata wait has expired',function()
    local s=FullMetadataFixture({{id=80001,buyout=50,missingQuantity=true}})
    save(80001,900);s.begin();s.rows={};tick(121)
    assert(not S.job and S.fullFailure);local price=FP.GetPrice(80001,nil,'output')
    near(price.unit,900);assert(not price.incomplete);assert(not FP.market.vendorDeals)
end)

test('partial invalidations survive older alt caches and a complete recheck clears them',function()
    local s=FullMetadataFixture({{id=80001,buyout=50,missingQuantity=true}})
    save(80001,900);local identity=FP.KeyString(key(80001));local old=FP.Copy(FP.market.quotes[identity])
    s.finish();FP.market.quotes[identity]=old;FP.InitAccountPlanning()
    assert(FP.GetPrice(80001,nil,'output').incomplete)
    save(80001,75);local price=FP.GetPrice(80001,nil,'output')
    near(price.unit,75);assert(not price.incomplete and not price.stale)
    assert(FP.ScanTargetState({key=key(80001)})=='priced')
    FP.market.lastFullScan=old.at
    assert(FP.ScanTargetState({key=key(80003)})=='missing') -- An alt's earlier full scan cannot prove absence now.
end)

test('newer targeted prices survive an older incomplete full snapshot',function()
    local s=FullMetadataFixture({{id=80001,buyout=50,missingQuantity=true},{id=80002,buyout=50}})
    s.begin();NOW=NOW+1;save(80001,75);tick(16)
    local price=FP.GetPrice(80001,nil,'output');near(price.unit,75);assert(not price.stale and not price.incomplete)
end)

test('partial full scans still produce DE opportunities using complete material prices',function()
    C_Item.GetDetailedItemLevelInfo=nil
    local s=DisenchantDealsFixture({{id=90001,buyout=300},{id=80002,buyout=50}})
    FACTS[80002]={loading=true};s.finish()
    near(#FP.DisenchantDealRows(),1);near(FP.DisenchantDealRows()[1].profit,39.625)
    assert(FP.market.disenchantDeals.partial);assert(FP.FullScanDiagnostic():find('item key unavailable',1,true))
end)

test('an incomplete enchanting material cannot reuse a cached price to advertise DE profit',function()
    C_Item.GetDetailedItemLevelInfo=nil
    local s=DisenchantDealsFixture();save(10940,100)
    local reader=C_AuctionHouse.GetReplicateItemInfo
    C_AuctionHouse.GetReplicateItemInfo=function(i)
        if i==0 then return nil,nil,0,1,nil,nil,nil,0,0,10000,0,nil,nil,nil,nil,0,10940,false end
        return reader(i)
    end
    s.finish();near(#FP.DisenchantDealRows(),0);assert(not FP.DisenchantMarketPrice(10940))
    s.commodities(10940,{{unitPrice=100,quantity=100,containsOwnerItem=false,containsAccountItem=false}})
    FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1)
end)

test('the reported 185373-listing late reply saves prices and deals despite incomplete optional flags',function()
    local s=FullMetadataFixture();local count,reads=185373,0
    C_AuctionHouse.GetNumReplicateItems=function() return count end
    C_AuctionHouse.GetReplicateItemLink=function() return 'item:80001' end
    C_AuctionHouse.GetReplicateItemInfo=function()
        reads=reads+1;return nil,nil,1,nil,nil,nil,nil,0,0,50,0,nil,nil,nil,nil,0,80001,false
    end
    assert(TestSendFullScan());tick(31);assert(S.lateFull and not S.job)
    tick(11);FP.ReplicateEvent();assert(S.job.phase=='reading')
    while S.job do tick(1/60) end
    near(reads,count);near(s.requests,1);near(FP.GetPrice(80001,nil,'output').quantity,count)
    near(FP.VendorDealRows()[1].quantity,count);assert(FP.market.lastFullScan)
end)

C_Item.GetItemInfoInstant, C_Item.GetDetailedItemLevelInfo = originalInstant, originalDetailed
C_Item.GetItemInfo, debugprofilestop = originalInfo, originalProfile
FP.scanner.job=nil;FP.scanner.lateFull=nil
