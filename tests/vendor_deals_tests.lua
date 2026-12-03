local originalAPI, originalInfo = FP.Copy(C_AuctionHouse), C_Item.GetItemInfo
local originalMoney, originalFullName = GetMoney, UnitFullName
local originalRequest = C_Item.RequestLoadItemDataByID

function VendorDealsFixture(rows)
    local facts = FACTS
    resetMarket(); FACTS = facts; FP.cancelBatch = nil; FP.db.settings.vendorDealMinUnitProfit = 0; FP.db.settings.vendorDealAffordable = false
    FP.db.settings.vendorDealSort = 'profit'
    FP.db.settings.professionProfitableOnly = false
    for _, frame in ipairs(FRAMES) do if frame:GetParent() == UIParent then frame:Hide() end end
    FP.ahOpen = true; AuctionHouseFrame:Show(); FP.vendorDealFocus = nil
    C_Item.GetItemInfo = originalInfo
    UnitFullName = function() return 'Tester', 'TestRealm' end
    GetMoney = function() return 10000 end
    local state = {rows = rows or {}, requests = 0, loads = 0, searches = 0}
    C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
    C_AuctionHouse.MakeItemKey = function(id) return key(id) end
    C_AuctionHouse.HasSearchResults = function() return false end
    C_AuctionHouse.GetItemKeyInfo = function(k) return {isCommodity = not (FACTS[k.itemID] and FACTS[k.itemID].gear)} end
    C_AuctionHouse.GetNumReplicateItems = function() return #state.rows end
    C_AuctionHouse.GetReplicateItemLink = function(i) local row=state.rows[i+1];return row.link or ('item:'..row.id) end
    C_AuctionHouse.GetReplicateItemInfo = function(i)
        local r=state.rows[i+1]
        return 'Item',0,r.quantity or 1,1,true,1,'',0,0,r.buyout or 0,0,nil,nil,r.owner or 'Seller',r.fullName,r.status or 0,r.id,r.ready~=false
    end
    C_AuctionHouse.ReplicateItems = function() state.requests=state.requests+1 end
    C_AuctionHouse.SendSearchQuery = function(k) state.searches=state.searches+1;state.key=k end
    C_Item.RequestLoadItemDataByID = function() state.loads=state.loads+1 end
    function state.tick() CLOCK=CLOCK+1;FP.ScanTick() end
    function state.full()
        assert(TestSendFullScan(FP.StartVendorDealScan));FP.ReplicateEvent()
        for _=1,20 do if not FP.scanner.job then break end;state.tick() end
    end
    function state.items(k, listings, full)
        C_AuctionHouse.HasFullItemSearchResults=function() return full~=false end
        C_AuctionHouse.GetNumItemSearchResults=function() return #listings end
        C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return listings[i] end
        FP.SearchEvent(k,false)
    end
    function state.commodities(id, listings, full)
        C_AuctionHouse.HasFullCommoditySearchResults=function() return full~=false end
        C_AuctionHouse.GetNumCommoditySearchResults=function() return #listings end
        C_AuctionHouse.GetCommoditySearchResultInfo=function(_,i) return listings[i] end
        FP.SearchEvent(id,true)
    end
    return state
end

local function fact(id, vendor)
    FACTS[id]={name='Vendor item '..id,sell=vendor,class=7,bind=0}
end
local function listing(cost, quantity, link)
    return {buyoutAmount=cost,quantity=quantity or 1,itemLink=link,containsOwnerItem=false,containsAccountItem=false}
end
local function only() local rows=FP.VendorDealRows();near(#rows,1);return rows[1] end

test('full AH vendor scan finds unrelated items and compares the whole stack buyout',function()
    fact(80001,150);local s=VendorDealsFixture({{id=80001,quantity=5,buyout=500}})
    FP.db.recipes={};s.full();local row=only()
    near(row.cost,500);near(row.vendor,750);near(row.profit,250);near(row.quantity,5)
    near(s.requests,1);near(FP.market.vendorDeals.scanned,1)
end)

test('vendor deals exclude bid-only equal loss unsellable sold and own listings',function()
    fact(80001,100);fact(80002,0)
    local s=VendorDealsFixture({{id=80001,buyout=0},{id=80001,buyout=100},{id=80001,buyout=101},
        {id=80002,buyout=1},{id=80001,buyout=1,status=1},{id=80001,buyout=1,owner='Tester'}})
    s.full();near(#FP.VendorDealRows(),0)
end)

test('several cheap stacks aggregate without including dearer listings',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,quantity=3,buyout=210},{id=80001,quantity=2,buyout=100},{id=80001,buyout=150}})
    s.full();local row=only();near(row.quantity,5);near(row.cost,310);near(row.vendor,500);near(row.profit,190)
    near(row.unit,50);near(row.unitVendor,100);near(row.unitProfit,50);near(row.unitPurchaseQuantity,1)
    near(row.unitAvailable,2)
end)

test('vendor unit profit uses the cheapest band rather than all-listing totals or their average',function()
    fact(80001,100);VendorDealsFixture({{id=80001,quantity=100,buyout=9000},{id=80001,quantity=2,buyout=100}}).full()
    local row=only();near(row.quantity,102);near(row.cost,9100);near(row.profit,1100)
    near(row.unit,50);near(row.unitVendor,100);near(row.unitProfit,50)
    assert(math.abs(row.unitProfit-row.profit/row.quantity)>1)
end)

test('vendor unit prices retain whole-auction requirements and prefer a single at the same price',function()
    fact(80001,100);FACTS[80001].gear=true
    local s=VendorDealsFixture({{id=80001,quantity=5,buyout=250},{id=80001,quantity=3,buyout=150}});s.full()
    local row=only();near(row.unit,50);near(row.unitProfit,50);near(row.unitPurchaseQuantity,3)
    GetMoney=function() return 100 end;near(#FP.VendorDealRows('',0,true),0)
    s.items(row.key,{listing(250,5,'item:80001'),listing(50,1,'item:80001')})
    row=only();near(row.unitPurchaseQuantity,1);near(row.unitProfit,50);near(#FP.VendorDealRows('',0,true),1)
    near(row.unitAvailable,6)
end)

test('vendor unit cost and sale value always come from the same cheapest offer',function()
    fact(80001,150);FACTS[80001].class=4;FACTS[80001].gear=true;FACTS[80001].level=20
    VendorDealsFixture();local scan=FP.NewVendorDealScan()
    local lower,higher='item:80001:1','item:80001:2'
    C_Item.GetItemInfo=function(item)
        local data={originalInfo(item)};data[11]=item==higher and 300 or 150;return unpack(data,1,14)
    end
    FP.CollectVendorDeal(scan,key(80001,20),higher,1,110,false)
    FP.CollectVendorDeal(scan,key(80001,20),lower,1,100,false)
    FP.CommitVendorDeals(scan,nil,2);local row=only()
    near(row.unitVendor,150);near(row.unitProfit,50);assert(row.link==lower)
    scan=FP.NewVendorDealScan()
    FP.CollectVendorDeal(scan,row.key,lower,1,100,false)
    FP.CollectVendorDeal(scan,row.key,higher,1,100,false)
    FP.CommitVendorDeals(scan,nil,2);row=only()
    near(row.unitVendor,300);near(row.unitProfit,200);assert(row.link==higher)
    C_Item.GetItemInfo=originalInfo
end)

test('vendor sorts and recheck priority use unit profit without additional item reads',function()
    fact(80001,100);fact(80002,400);fact(80003,150);FACTS[80003].name='Alpha item'
    local s=VendorDealsFixture({{id=80001,quantity=100,buyout=5000},{id=80002,buyout=200},{id=80003,buyout=120}});s.full()
    C_Item.GetItemInfo=function() error('Sort requested item metadata') end
    local rows=FP.VendorDealRows();near(rows[1].itemID,80002);near(rows[2].itemID,80001);near(rows[3].itemID,80003)
    FP.db.settings.vendorDealSort='cost';rows=FP.VendorDealRows()
    near(rows[1].itemID,80001);near(rows[2].itemID,80003);near(rows[3].itemID,80002)
    FP.db.settings.vendorDealSort='name';near(FP.VendorDealRows()[1].itemID,80003)
    FP.db.settings.vendorDealSort='invalid';near(FP.VendorDealRows()[1].itemID,80002)
    C_Item.GetItemInfo=originalInfo
    assert(FP.RecheckVendorDeals());near(FP.scanner.job.targets[1].itemID,80002);FP.CancelScan()
end)

test('legacy vendor snapshots recover uniform unit values but recheck ambiguous vendor values',function()
    fact(80001,100);FACTS[80001].gear=true
    local s=VendorDealsFixture({{id=80001,quantity=5,buyout=250}});s.full();local row=only()
    row.unitVendor,row.unitProfit,row.unitPurchaseQuantity=nil,nil,nil
    C_Item.GetItemInfo=function() error('Cached migration requested item metadata') end
    near(only().unitProfit,50);assert(not row.unitPurchaseQuantity)
    row.unitVendor,row.unitProfit=nil,nil;row.vendorMax=200
    near(#FP.VendorDealRows(),0);near(FP.market.vendorDeals.missing[row.identity],1)
    C_Item.GetItemInfo=originalInfo
    assert(FP.RecheckVendorDeals());FP.CancelScan()
    s.items(row.key,{listing(70,1,'item:80001')})
    row=only();near(row.unitVendor,100);near(row.unitProfit,30);near(row.unitPurchaseQuantity,1)
    assert(not FP.market.vendorDeals.missing[row.identity])
end)

test('vendor per-item settings preserve choices without inheriting the old aggregate threshold',function()
    VendorDealsFixture();FP.db.settings.vendorDealMinProfit=10000
    FP.db.settings.vendorDealMinUnitProfit=nil;FP.db.settings.vendorDealSort=nil;FP.Init()
    near(FP.db.settings.vendorDealMinUnitProfit,0);assert(FP.db.settings.vendorDealSort=='profit')
    FP.db.settings.vendorDealMinUnitProfit=50;FP.db.settings.vendorDealSort='name';FP.Init()
    near(FP.db.settings.vendorDealMinUnitProfit,50);assert(FP.db.settings.vendorDealSort=='name')
    FP.db.settings.vendorDealMinUnitProfit=0/0;FP.db.settings.vendorDealSort={};FP.Init()
    near(FP.db.settings.vendorDealMinUnitProfit,0);assert(FP.db.settings.vendorDealSort=='profit')
end)

test('vendor profit ignores auction selling cuts material prices and manual AH overrides',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=80}})
    local cut,overhead=FP.db.settings.cut,FP.db.settings.overhead
    FP.db.settings.cut,FP.db.settings.overhead=.99,999999
    FP.market.overrides[80001]={unit=1,at=NOW};FP.market.vendors[80001]={unit=100000,at=NOW}
    s.full();near(only().profit,20)
    FP.db.settings.cut,FP.db.settings.overhead=cut,overhead
end)

test('known alt sellers are excluded without hiding the same name on another realm',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=80,owner='Alt'},
        {id=80001,buyout=70,owner='Alt',fullName='Alt-Test Realm'},
        {id=80001,buyout=60,owner='Alt',fullName='Alt-OtherRealm'}})
    FP.AccountMarket().inventory={characters={alt={name='Alt'}}}
    s.full();near(only().cost,60);near(only().quantity,1)
end)

test('exact gear links keep vendor values and random suffixes separate',function()
    fact(80001,10);FACTS[80001].gear=true;FACTS[80001].class=4;FACTS[80001].level=20
    local low='item:80001:0:0:0:0:0:10';local high='item:80001:0:0:0:0:0:11'
    local s=VendorDealsFixture({{id=80001,link=low,buyout=150},{id=80001,link=high,buyout=150}})
    C_Item.GetItemInfo=function(item)
        local data={originalInfo(item)};if item==low then data[11]=100 elseif item==high then data[11]=300 end;return unpack(data)
    end
    s.full();local row=only();near(row.key.itemSuffix,11);near(row.profit,150);assert(row.link==high)
    C_Item.GetItemInfo=originalInfo
end)

test('invalid listing amounts cannot create vendor opportunities',function()
    fact(80001,100);VendorDealsFixture();local scan=FP.NewVendorDealScan()
    for _,n in ipairs({0,-1,math.huge,0/0}) do FP.CollectVendorDeal(scan,key(80001),nil,1,n,true) end
    FP.CollectVendorDeal(scan,key(80001),nil,1.5,1,true)
    FP.CommitVendorDeals(scan,nil,5);near(#FP.VendorDealRows(),0)
end)

test('missing vendor data retries and identical pending stacks are counted once each',function()
    fact(80001,100);local s=VendorDealsFixture();local loaded=false
    C_Item.GetItemInfo=function(item) local data={originalInfo(item)};if not loaded then data[11]=nil end;return unpack(data,1,14) end
    local scan=FP.NewVendorDealScan()
    for _=1,40 do FP.CollectVendorDeal(scan,key(80001),'item:80001',5,200,true) end
    near(#scan.pending,1);near(s.loads,1);FP.CommitVendorDeals(scan,nil,40);near(#FP.VendorDealRows(),0)
    loaded=true;FP.VendorDealsTick();local row=only();near(row.quantity,200);near(row.cost,8000);near(row.profit,12000)
    near(row.unitAvailable,200)
    assert(not FP.market.vendorDeals.missing[row.identity]);FP.VendorDealsTick();near(only().quantity,200)
    C_Item.GetItemInfo=originalInfo
end)

test('metadata retry work is bounded and stops when finished',function()
    VendorDealsFixture();local loaded=false;local reads=0
    C_Item.GetItemInfo=function(item) reads=reads+1;local data={originalInfo(item)};if not loaded then data[11]=nil end;return unpack(data,1,14) end
    local scan=FP.NewVendorDealScan()
    for id=80100,80164 do fact(id,100);FP.CollectVendorDeal(scan,key(id),nil,1,50,true) end
    FP.CommitVendorDeals(scan,nil,65);loaded=true;reads=0
    local refresh=FP.Refresh;FP.Refresh=function() end
    FP.VendorDealsTick();near(reads,20);near(#FP.VendorDealRows(),20)
    FP.VendorDealsTick();FP.VendorDealsTick();FP.VendorDealsTick();near(reads,65);near(#FP.VendorDealRows(),65)
    FP.VendorDealsTick();near(reads,65)
    FP.Refresh=refresh;C_Item.GetItemInfo=originalInfo
end)

test('unavailable vendor data is disclosed after retries expire without idle reads',function()
    fact(80001,100);VendorDealsFixture();local reads=0
    C_Item.GetItemInfo=function(item) reads=reads+1;local data={originalInfo(item)};data[11]=nil;return unpack(data,1,14) end
    local scan=FP.NewVendorDealScan();FP.CollectVendorDeal(scan,key(80001),nil,1,50,true);FP.CommitVendorDeals(scan,nil,1)
    CLOCK=CLOCK+21;local before=reads;for _=1,5 do FP.VendorDealsTick() end
    near(reads,before);near(FP.market.vendorDeals.missing[FP.KeyString(key(80001))],1)
    C_Item.GetItemInfo=originalInfo
end)

test('cancelled or incomplete full scans preserve previous vendor deals',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();local previous=FP.market.vendorDeals.rows
    FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil;s.rows={{id=80001,buyout=10}};FACTS[80001].loading=true
    assert(TestSendFullScan(FP.StartVendorDealScan));s.tick();FP.ReplicateEvent();s.tick();assert(FP.scanner.job)
    assert(FP.market.vendorDeals.rows==previous);FP.CancelScan();FP.ReplicateEvent();s.tick()
    assert(FP.market.vendorDeals.rows==previous);near(only().profit,50)
end)

test('a completed empty full scan removes previous vendor deals',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil;s.rows={};CLOCK=CLOCK+1;s.full();near(#FP.VendorDealRows(),0)
end)

test('live item rechecks update costs and remove deals when the price rises',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    s.items(key(80001),{listing(70)});near(only().profit,30);assert(only().source=='Rechecked')
    s.items(key(80001),{listing(101)});near(#FP.VendorDealRows(),0)
end)

test('partial native search results cannot erase or advertise a deal',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    s.items(key(80001),{},false);near(only().profit,50)
    s.items(key(80001),{});near(#FP.VendorDealRows(),0)
end)

test('commodity rechecks count only cheap price bands with confirmed external ownership',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    s.commodities(80001,{{unitPrice=20,quantity=5,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=80,quantity=2,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=110,quantity=100,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=1,quantity=20,containsOwnerItem=true,containsAccountItem=true,numOwnerItems=20},
        {unitPrice=1,quantity=100,containsOwnerItem=false,containsAccountItem=true},
        {unitPrice=1,quantity=100}})
    local row=only();near(row.quantity,7);near(row.cost,260);near(row.profit,440);near(row.minimumCost,20)
end)

test('live rechecks exclude current-character and other account auctions',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    local own,alt=listing(1),listing(2);own.containsOwnerItem=true;alt.containsAccountItem=true
    s.items(key(80001),{own,alt,{buyoutAmount=1,quantity=1}});near(#FP.VendorDealRows(),0)
end)

test('newer same-second empty searches beat an older full snapshot',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    local older=FP.NewVendorDealScan();FP.CollectVendorDeal(older,key(80001),nil,1,10,true)
    s.items(key(80001),{});FP.CommitVendorDeals(older,nil,1);near(#FP.VendorDealRows(),0)
end)

test('late vendor metadata cannot resurrect an opportunity removed by a newer check',function()
    fact(80001,100);local s=VendorDealsFixture();local loaded=false
    C_Item.GetItemInfo=function(item) local data={originalInfo(item)};if not loaded then data[11]=nil end;return unpack(data,1,14) end
    local older=FP.NewVendorDealScan();FP.CollectVendorDeal(older,key(80001),nil,1,10,true);FP.CommitVendorDeals(older,nil,1)
    s.items(key(80001),{});loaded=true;FP.VendorDealsTick();near(#FP.VendorDealRows(),0)
    C_Item.GetItemInfo=originalInfo
end)

test('a targeted recheck works during full-scan cooldown and obeys throttle readiness',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();assert(FP.FullScanWait()>0)
    assert(not TestSendFullScan(FP.StartVendorDealScan));near(s.requests,1)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    assert(FP.RecheckVendorDeals());near(s.searches,0)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end;s.tick();near(s.searches,1)
    near(s.key.itemID,80001);assert(FP.scanner.job.purpose=='vendorDeals');FP.CancelScan()
end)

test('vendor deal filtering uses per-item profit and the cheapest possible purchase',function()
    fact(80001,100);fact(80002,300);FACTS[80002].gear=true
    local s=VendorDealsFixture({{id=80001,quantity=100,buyout=5000},{id=80002,buyout=200}});s.full()
    GetMoney=function() return 60 end
    local rows=FP.VendorDealRows('',0,true);near(#rows,1);near(rows[1].itemID,80001)
    near(#FP.VendorDealRows('80002',101),0);near(#FP.VendorDealRows('80002',100),1)
    near(#FP.VendorDealRows('80001',51),0);near(#FP.VendorDealRows('80001',50),1)
    near(FP.VendorDealRows()[1].itemID,80002)
    assert(FP.VendorDealRows()[1].profit<FP.VendorDealRows()[2].profit)
end)

test('stale deals are labelled and confirmed purchases mark them for rechecking',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();local row=only()
    NOW=NOW+301;assert(FP.VendorDealStatus(row):find('Old scan',1,true))
    FP.ConfirmShoppingPurchase(80001,1);assert(row.needsRecheck)
    s.items(key(80001),{listing(60)});assert(not only().needsRecheck)
end)

test('the Deals tab reuses its frame and disables auction actions away from the AH',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    FP.Navigate('deals',nil,true);local f=FP.frame.deals;assert(f:IsVisible() and f.find.enabled)
    local frames=#FRAMES;FP.Navigate('recipes',nil,true);FP.Navigate('deals',nil,true);near(#FRAMES,frames)
    FP.ahOpen=false;FP.Refresh();assert(not f.scan.enabled and not f.recheck.enabled and not f.find.enabled)
    FP.frame:Hide()
end)

test('Find uses the exact variant and opens native buying with a safe initial quantity',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,quantity=20,buyout=1000}});s.full()
    FP.Navigate('deals',nil,true);local row=only();local find=FP.FindOnAH;local used
    FP.FindOnAH=function(id,quantity,k) used={id,quantity,k};return find(id,quantity,k) end
    assert(FP.FindVendorDeal(row.identity));near(used[1],80001);near(used[2],1);assert(used[3]==row.key)
    assert(not FP.frame:IsVisible());assert(AuctionHouseFrame.displayMode==AuctionHouseFrameDisplayMode.CommoditiesBuy)
    FP.FindOnAH=find
end)

test('hidden or removed deal selections cannot remain actionable',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();local row=only()
    FP.Navigate('deals',nil,true);local f=FP.frame.deals
    f.search:SetText('No such item');FP.RefreshVendorDealsUI();assert(not f.current and not f.find.enabled)
    s.items(row.key,{});assert(not FP.FindVendorDeal(row.identity));FP.frame:Hide()
end)

test('vendor snapshots survive reload-style state reuse but remain market-specific',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();local market=FP.market
    FP.market=FP.Copy(market);near(only().profit,50)
    FP.market={};near(#FP.VendorDealRows(),0);FP.market=market
end)

test('pagination and filters select only visible deals and validate the minimum profit',function()
    local source={};for id=80200,80207 do fact(id,100);source[#source+1]={id=id,buyout=50+(id-80200)} end
    local s=VendorDealsFixture(source);s.full();FP.Navigate('deals',nil,true);local f=FP.frame.deals
    f.search:SetText('');FP.RefreshVendorDealsUI();local selected=f.current.identity
    Click(f.next);assert(f.current.identity~=selected and f.current.identity==f.rows[1].identity)
    f.minimum:SetText('not a number');f.minimum:GetScript('OnEnterPressed')(f.minimum);assert(f.inputError)
    f.minimum:SetText('0.005');f.minimum:GetScript('OnEnterPressed')(f.minimum)
    near(FP.db.settings.vendorDealMinUnitProfit,50);assert(not f.inputError);near(f.page,1);near(f.current.unitProfit,50)
    assert(not f.rows[2]:IsShown());FP.frame:Hide()
end)

test('large scans yield and reuse vendor metadata for repeated listings',function()
    fact(80001,100);local source={};for i=1,450 do source[i]={id=80001,buyout=50} end
    local s=VendorDealsFixture(source);assert(TestSendFullScan(FP.StartVendorDealScan));FP.ReplicateEvent()
    local facts=FP.ItemFacts;local linkReads=0
    FP.ItemFacts=function(item) if item=='item:80001' then linkReads=linkReads+1 end;return facts(item) end
    s.tick();near(FP.scanner.job.cursor,200);assert(not FP.market.vendorDeals)
    s.tick();assert(FP.scanner.job);s.tick();near(only().quantity,450);near(linkReads,1)
    FP.ItemFacts=facts
end)

test('unknown sellers are candidates requiring a seller check',function()
    fact(80001,100);VendorDealsFixture();local scan=FP.NewVendorDealScan()
    FP.CollectVendorReplicate(scan,key(80001),'item:80001',1,50,nil,nil)
    FP.CommitVendorDeals(scan,nil,1);assert(only().ownershipUncertain);assert(FP.VendorDealStatus(only())=='Check seller')
end)

test('newer positive search results also win over an older full scan',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    local older=FP.NewVendorDealScan();FP.CollectVendorDeal(older,key(80001),nil,1,10,true)
    s.items(key(80001),{listing(80)});FP.CommitVendorDeals(older,nil,1);near(only().profit,20)
end)

test('switching markets discards outstanding vendor metadata work',function()
    fact(80001,100);VendorDealsFixture();local loaded=false
    C_Item.GetItemInfo=function(item) local data={originalInfo(item)};if not loaded then data[11]=nil end;return unpack(data,1,14) end
    local scan=FP.NewVendorDealScan();FP.CollectVendorDeal(scan,key(80001),nil,1,10,true);FP.CommitVendorDeals(scan,nil,1)
    local original=FP.market;FP.market={};loaded=true;FP.VendorDealsTick();assert(not FP.market.vendorDeals)
    FP.market=original;FP.VendorDealsTick();near(#FP.VendorDealRows(),0);C_Item.GetItemInfo=originalInfo
end)

test('failed target requests preserve existing deal estimates',function()
    fact(80001,100);local s=VendorDealsFixture({{id=80001,buyout=50}});s.full()
    C_AuctionHouse.SendSearchQuery=function() error('server unavailable') end
    FP.RecheckVendorDeals();s.tick();near(only().profit,50);assert(FP.lastError)
    FP.lastError=nil;FP.CancelScan()
end)

test('opening Deals preserves automatic and explicit manual scans',function()
    VendorDealsFixture()
    local automatic={kind='targets',automatic=true};FP.scanner.job=automatic
    FP.Navigate('deals',nil,true);assert(FP.scanner.job==automatic and not FP.frame.deals.scan.enabled)
    local manual={kind='full',phase='waiting'};FP.scanner.job=manual
    FP.Navigate('deals',nil,true);assert(FP.scanner.job==manual and not FP.frame.deals.scan.enabled and FP.frame.deals.stop.enabled)
    FP.scanner.job=nil;FP.frame:Hide()
end)

for k in pairs(C_AuctionHouse) do C_AuctionHouse[k]=nil end
for k,v in pairs(originalAPI) do C_AuctionHouse[k]=v end
C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID = originalInfo, originalRequest
GetMoney, UnitFullName = originalMoney, originalFullName
FP.scanner.job, FP.vendorDealFocus = nil, nil
if FP.frame then FP.frame:Hide() end
