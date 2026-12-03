local originalAPI,originalInfo=FP.Copy(C_AuctionHouse),C_Item.GetItemInfo
local originalMoney,originalFullName,originalRequest=GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID
local originalFind,originalShow,originalCombat=StaticPopup_FindVisible,StaticPopup_Show,InCombatLockdown
local S=FP.scanner
local function tick(seconds) seconds=seconds or 1;CLOCK=CLOCK+seconds;NOW=NOW+seconds;FP.ScanTick() end
local function essence()
    local s=CommodityUndercutFixture(11082)
    FACTS[11082]={name='Greater Astral Essence',class=7,level=25,sell=0,stackSize=20}
    C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=true} end
    s.owned={{auctionID=91,itemKey=key(11082,25),buyoutAmount=2177,quantity=7,status=0}}
    s.bands={{itemID=11082,unitPrice=2176,quantity=13,numOwnerItems=0,containsOwnerItem=false,containsAccountItem=false,auctionID=90},
        {itemID=11082,unitPrice=2177,quantity=7,numOwnerItems=7,containsOwnerItem=true,containsAccountItem=true,auctionID=91}}
    C_AuctionHouse.GetNumCommoditySearchResults=function() return #s.bands end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(_,i) return s.bands[i] end
    s.refreshes=0
    C_AuctionHouse.RefreshCommoditySearchResults=function(id) near(id,11082);s.refreshes=s.refreshes+1 end
    S.hooked=nil;FP.ScannerHooks()
    return s
end
local function itemRows(k, rows)
    C_AuctionHouse.HasFullItemSearchResults=function() return true end
    C_AuctionHouse.GetNumItemSearchResults=function() return #rows end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return rows[i] end
    return FP.ReadSearchResults(k,false)
end
local function itemRow(k,id,cost,quantity)
    return {itemKey=k,auctionID=id,buyoutAmount=cost,quantity=quantity or 1,itemLink='item:'..k.itemID,
        containsOwnerItem=false,containsAccountItem=false}
end

test('Greater Astral Essence owned level 25 matches the commodity response at level zero',function()
    local s=essence();local job=s.start();near(job.current.key.itemLevel,0)
    near(s.owned[1].itemKey.itemLevel,25);s.updated();tick();s.finishCompanion();assert(job.completed)
    local state=FP.AuctionCompetition(s.owned[1]);near(state.unit,2177);near(state.lowest,2176);near(state.cheaper,13)
    assert(state.status:find('Undercut',1,true));near(FP.GetAuctionPrice(11082,nil,s.owned[1].itemKey).unit,2176)
end)

test('commodity identities normalize for dusts essences shards and other stackable trade goods',function()
    for _,id in ipairs({10940,11083,11082,11135,11175,14344,2318}) do
        local s=CommodityUndercutFixture(id);C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=true} end
        s.owned[1].itemKey.itemLevel=25;s.owned[2].itemKey.itemLevel=0
        local job=s.start();near(#job.targets,FP.EssenceCounterpart(id) and 2 or 1);near(job.current.key.itemLevel,0)
        s.updated();tick();s.finishCompanion();near(FP.AuctionCompetition(s.owned[1]).cheaper,30);assert(job.completed)
    end
end)

test('a commodity result still matches the owned key when item-key metadata is unavailable',function()
    local s=essence();C_AuctionHouse.GetItemKeyInfo=function() return nil end
    local job=s.start();near(job.current.key.itemLevel,25)
    s.updated();tick();s.finishCompanion();near(FP.AuctionCompetition(s.owned[1]).cheaper,13);assert(job.completed)
end)

test('commodity normalization does not collapse equipment levels suffixes or pet species',function()
    essence();C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=false} end
    for _,k in ipairs({key(90001,20),key(90001,30),key(90001,20,7),{itemID=82800,itemLevel=1,battlePetSpeciesID=39}}) do
        assert(FP.AuctionKey(k)==k)
    end
    local pet={itemID=82800,itemLevel=1,battlePetSpeciesID=39}
    assert(FP.AuctionKey(pet,true)==pet);assert(FP.AuctionKey(key(90001,20,7),true).itemSuffix==7)
end)

test('confirmed commodity posting prices match across level-bearing and zero-level keys',function()
    local s=essence();s.bands[2].auctionID=99;s.owned[1].itemKey=key(11082)
    s.bands[#s.bands+1]={unitPrice=311,quantity=7,numOwnerItems=7,containsOwnerItem=true,containsAccountItem=true,auctionID=100}
    FP.LedgerDB().auctions[91]={itemID=11082,itemKey=key(11082,25),commodity=true,quantity=7,buyout=15239}
    s.updated();near(FP.AuctionCompetition(s.owned[1]).unit,2177)
end)

test('cached commodity checks refresh before accepting unchanged or cheaper results',function()
    local s=essence();s.cached=true;save(11082,9999)
    local job=s.start();assert(job.refreshPending=='commodity');s.updated();s.received()
    near(job.done,0);near(FP.GetAuctionPrice(11082).unit,9999)
    tick();near(s.refreshes,1);assert(job.requestKind=='commodityRefresh')
    s.bands[1].unitPrice=2100;s.received();tick();s.finishCompanion();assert(job.completed)
    near(FP.GetAuctionPrice(11082).unit,2100);near(FP.AuctionCompetition(s.owned[1]).cheaper,13)
end)

test('cached synchronous search callbacks cannot finish a check before its explicit refresh',function()
    local s=essence();s.cached=true;save(11082,9999)
    C_AuctionHouse.SendSearchQuery=function() s.updated() end
    local job=s.start();near(job.done,0);assert(job.refreshPending);tick();s.received();tick()
    s.finishCompanion();assert(job.completed);near(s.refreshes,1)
end)

test('cached individual auctions also use a fresh server refresh',function()
    SellingFixture();local k=key(100,20);OWNED={{auctionID=1,itemKey=k,buyoutAmount=400,quantity=1,status=0}}
    C_AuctionHouse.HasSearchResults=function() return true end
    C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=false} end
    local refreshed=0;C_AuctionHouse.RefreshItemSearchResults=function(got) assert(FP.KeyString(got)==FP.KeyString(k));refreshed=refreshed+1 end
    C_AuctionHouse.SendSearchQuery=function() end
    itemRows(k,{itemRow(k,2,500)});assert(FP.StartListedScan(false));local job=S.job
    FP.SearchEvent(k,false);near(job.done,0);tick();near(refreshed,1)
    itemRows(k,{itemRow(k,2,350)});FP.SearchEvent(k,false);tick()
    assert(job.completed);near(FP.AuctionCompetition(OWNED[1]).cheaper,1)
end)

test('native commodity and item refreshes yield the scan before unkeyed completion can be misattributed',function()
    local s=essence();s.cached=true;s.start();tick();local job=S.job
    C_AuctionHouse.RefreshCommoditySearchResults=function() end;S.hooked=nil;FP.ScannerHooks()
    C_AuctionHouse.RefreshCommoditySearchResults(999);assert(job.external and job.external.itemID==999)
    s.received();near(job.done,0);FP.ScanForegroundEvent('item',999,true);tick()
    assert(job.external);AuctionHouseFrame:SetDisplayMode(FP.sellingMode);tick()
    assert(not job.external);near(job.done,0);FP.CancelScan()
end)

test('pagination never declares an undercut check complete before all commodity bands arrive',function()
    local s=essence();s.complete=false;local job=s.start();s.updated();near(job.done,0)
    assert(FP.AuctionCompetition(s.owned[1]).status=='Checking listings...')
    local more=0;C_AuctionHouse.RequestMoreCommoditySearchResults=function() more=more+1 end
    tick();near(more,1);s.bands[#s.bands+1]={unitPrice=2000,quantity=3,numOwnerItems=0,containsOwnerItem=false,containsAccountItem=false}
    s.complete=true;s.received();tick();s.finishCompanion();assert(job.completed);near(FP.AuctionCompetition(s.owned[1]).cheaper,16)
end)

test('failed undercut requests retry once and then continue to the remaining item types',function()
    local s=essence();s.owned[#s.owned+1]={auctionID=92,itemKey=key(11083,25),quantity=2,buyoutAmount=400,status=0}
    local job=s.start();events.dispatch(nil,'AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED')
    near(job.retries,1);near(job.failures,0);tick(1.6);assert(job.sent)
    events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR');near(job.failures,1);assert(S.job==job)
    local state=FP.AuctionCompetition(s.owned[1]);assert(state.status=='Check failed / retry' and state.checkReason:find('rejected',1,true))
    tick();near(job.current.itemID,11083);FP.CancelScan()
end)

test('a failed repeat check cannot present the earlier clear market as newly verified',function()
    local s=essence();s.bands[1].unitPrice=3000;s.updated()
    assert(FP.AuctionCompetition(s.owned[1]).status=='No cheaper listings')
    s.cached=false;local job=s.start();tick(21);near(job.retries,1);tick(1.6);tick(21)
    near(job.failures,1);local state=FP.AuctionCompetition(s.owned[1])
    assert(state.status=='Check failed / retry' and state.severity==-1);FP.CancelScan()
end)

test('an undercut query gets its response timeout after sending instead of while throttled',function()
    local s=essence();local ready=false;C_AuctionHouse.IsThrottledMessageSystemReady=function() return ready end
    local job=s.start();tick(21);near(job.failures,0);assert(not job.sent)
    ready=true;tick();assert(job.sent);s.updated();tick();s.finishCompanion();assert(job.completed)
end)

test('request errors after a full snapshot arrives do not discard its confirmed rows',function()
    local rows={};for i=1,650 do rows[i]={id=80001,buyout=50} end
    local s=ScanDurabilityFixture(rows);assert(TestSendFullScan());events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE')
    local job=S.job;tick();events.dispatch(nil,'AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED');assert(S.job==job)
    for _=1,5 do tick() end
    assert(job.completed);near(FP.GetAuctionPrice(80001).quantity,650);near(job.attempt.otherRequestErrors,1)
end)

test('a failed scan cancellation leaves no permanent checking state',function()
    local s=essence();s.start();FP.CancelScan();local state=FP.AuctionCompetition(s.owned[1])
    assert(state.status=='Check failed / retry' and state.checkReason:find('cancelled',1,true))
    s.updated();assert(FP.AuctionCompetition(s.owned[1]).status:find('Undercut',1,true))
end)

test('invalid commodity counts quantities prices and ownership totals preserve the last complete snapshot',function()
    local badValues={-1,0/0,math.huge,.5}
    for _,field in ipairs({'quantity','unitPrice','numOwnerItems'}) do
        for _,value in ipairs(badValues) do
            local s=essence();s.updated();local old=FP.CompetitionSnapshot(key(11082))
            s.bands[1][field]=value;local observation=FP.ReadSearchResults(key(11082),true)
            assert(not observation);assert(FP.CompetitionSnapshot(key(11082))==old)
        end
    end
    for _,value in ipairs(badValues) do
        essence();C_AuctionHouse.GetNumCommoditySearchResults=function() return value end
        assert(not FP.ReadSearchResults(key(11082),true))
    end
end)

test('commodity rows for another item cannot pollute Greater Astral Essence prices',function()
    local s=essence();s.updated();local old=FP.CompetitionSnapshot(key(11082))
    s.bands[1].itemID=11083;assert(not FP.ReadSearchResults(key(11082),true));assert(FP.CompetitionSnapshot(key(11082))==old)
end)

test('a confirmed single-owner commodity band resolves omitted owner quantity without losing the check',function()
    local s=essence();s.bands[2].numOwnerItems=nil;s.bands[2].totalNumberOfOwners=1
    s.start();s.updated();tick();near(FP.AuctionCompetition(s.owned[1]).cheaper,13)
    near(FP.GetAuctionPrice(11082).quantity,13)
end)

test('mixed current-character and account commodity bands never declare a clear market',function()
    local s=essence();s.bands[1]={unitPrice=2000,quantity=10,numOwnerItems=2,
        containsOwnerItem=true,containsAccountItem=true,totalNumberOfOwners=3,auctionID=99}
    s.updated();local state=FP.AuctionCompetition(s.owned[1])
    assert(state.status=='Ownership incomplete / rescan' and state.severity==-1)
end)

test('identical duplicate response events preserve a newly observed lower price',function()
    local s=essence();s.updated();tick(2);s.bands[1].unitPrice=2100;s.updated()
    assert(FP.AuctionCompetition(s.owned[1]).newLower)
    s.updated();assert(FP.AuctionCompetition(s.owned[1]).newLower)
    tick(2);s.updated();assert(not FP.AuctionCompetition(s.owned[1]).newLower)
end)

test('more cheaper and same-price offers are visible even when the lowest price has not changed',function()
    local s=essence();s.bands[#s.bands+1]={unitPrice=2177,quantity=3,numOwnerItems=0,containsOwnerItem=false,containsAccountItem=false}
    s.updated();tick(2);s.bands[1].quantity=15;s.bands[3].quantity=5;s.updated()
    local state=FP.AuctionCompetition(s.owned[1]);near(state.moreCheaper,2);near(state.moreEqual,2);assert(not state.newLower)
end)

test('grouped non-stackable bags use their auction price per item and retain available quantity',function()
    SellingFixture();local k=key(5764,25);FACTS[5764]={class=1,level=25,stackSize=1,sell=8000}
    local own={auctionID=1,itemKey=k,buyoutAmount=6075,quantity=1,status=0};OWNED={own}
    local rows={itemRow(k,2,6000,3),itemRow(k,1,6075)};rows[2].containsOwnerItem=true
    local observation=itemRows(k,rows);near(observation.unit,6000);near(observation.quantity,3)
    near(FP.QuoteCost(observation,3),18000);near(FP.AuctionCompetition(own).cheaper,3)
    local plan=FP.ItemPurchasePlan(rows,k,3,20000);near(plan.quantity,1);near(plan.cost,6000)
    assert(plan.items[1].grouped);near(FP.purchaseListings[2].quantity,1)
end)

test('genuine stack auctions retain whole-stack costs quantities and unit undercut comparisons',function()
    SellingFixture();local k=key(100,20);FACTS[100].stackSize=20
    OWNED={{auctionID=1,itemKey=k,buyoutAmount=2000,quantity=5,status=0}}
    local rows={itemRow(k,2,1500,5)};local observation=itemRows(k,rows)
    near(observation.unit,300);near(FP.AuctionCompetition(OWNED[1]).unit,400);near(FP.AuctionCompetition(OWNED[1]).cheaper,5)
    local plan=FP.ItemPurchasePlan(rows,k,5,1600);near(plan.quantity,5);near(plan.cost,1500);assert(not plan.items[1].grouped)
end)

test('ambiguous grouped stacks wait for complete data instead of inventing a unit price',function()
    SellingFixture();local k=key(100,20);local row=itemRow(k,2,1000,3);row.totalNumberOfOwners=2
    assert(not itemRows(k,{row}));row.totalNumberOfOwners=1;row.quantity=100
    assert(not itemRows(k,{row}))
end)

test('duplicate individual auction IDs count once and conflicting duplicates cannot verify a market',function()
    SellingFixture();local k=key(100,20);local row=itemRow(k,2,300)
    local observation=itemRows(k,{row,FP.Copy(row)});near(observation.quantity,1)
    local before=FP.CompetitionSnapshot(k);local conflicting=FP.Copy(row);conflicting.buyoutAmount=200
    assert(not itemRows(k,{row,conflicting}));assert(FP.CompetitionSnapshot(k)==before)
end)

test('individual checks exclude other levels suffixes pets bid-only and zero-quantity rows',function()
    SellingFixture();local k=key(100,20);OWNED={{itemKey=k,auctionID=1,quantity=1,buyoutAmount=400,status=0}}
    local pet=key(100,20);pet.battlePetSpeciesID=99
    local rows={itemRow(key(100,30),2,1),itemRow(key(100,20,7),3,1),itemRow(k,4,0),itemRow(k,5,1,0),itemRow(pet,6,1),itemRow(key(100,20),7,350)}
    local observation=itemRows(key(100,20),rows);near(observation.unit,350);near(observation.quantity,1)
    near(FP.AuctionCompetition(OWNED[1]).cheaper,1)
end)

test('vendor deal rechecks use group availability without requiring a whole grouped purchase',function()
    SellingFixture();local k=key(5764,25);FACTS[5764]={class=1,level=25,stackSize=1,sell=8000}
    FP.vendorDealFocus=FP.KeyString(k);itemRows(k,{itemRow(k,2,6000,3)})
    local row=FP.market.vendorDeals.rows[FP.KeyString(k)]
    near(row.unit,6000);near(row.unitProfit,2000);near(row.unitAvailable,3);near(row.unitPurchaseQuantity,1);near(row.minimumCost,6000)
    FP.vendorDealFocus=nil
end)

test('grouped purchases count one item then refresh before considering a dearer listing',function()
    local k=key(90001,20);local s=AuctionBuyFixture({itemRow(k,101,600,3),itemRow(k,102,700)})
    FACTS[90001].stackSize=1;local job=s.start(2);near(job.plan.items[1].quantity,1)
    s.buy();s.ack(101);near(job.done,1);near(job.spent,600);assert(job.refreshAfterPurchase and not job.plan)
    s.listings[1]=itemRow(k,103,600,2);s.listings[2]=itemRow(k,102,700)
    s.tick();assert(job.phase=='scanning');s.responses();near(job.plan.items[1].buyoutAmount,600)
    FP.StopDealBuy()
end)

C_AuctionHouse=originalAPI;C_Item.GetItemInfo=originalInfo
GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID=originalMoney,originalFullName,originalRequest
StaticPopup_FindVisible,StaticPopup_Show,InCombatLockdown=originalFind,originalShow,originalCombat
S.job,S.lateFull,S.hooked=nil,nil,nil;FP.ScannerHooks()
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
