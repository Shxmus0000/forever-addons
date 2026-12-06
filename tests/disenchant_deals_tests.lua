local originalAPI, originalMoney, originalFullName = FP.Copy(C_AuctionHouse), GetMoney, UnitFullName
local originalRequest, originalInfo = C_Item.RequestLoadItemDataByID, C_Item.GetItemInfo
local originalTooltip, originalNoDE = C_TooltipInfo, ITEM_DISENCHANT_NOT_DISENCHANTABLE

function DisenchantDealsFixture(rows)
    local listings = {{id=10940,quantity=100,buyout=10000},{id=10939,quantity=100,buyout=40000},{id=10978,quantity=100,buyout=100000}}
    for _, r in ipairs(rows or {{id=90001,buyout=300}}) do listings[#listings+1]=r end
    local state=VendorDealsFixture(listings)
    FP.db.settings.cut=.05;FP.db.settings.maxAge=3600;FP.db.settings.disenchantDealMinUnitProfit=0;FP.db.settings.disenchantDealAffordable=false
    FP.db.settings.disenchantDealSort='profit'
    FP.AccountMarket().inventory=nil
    C_TooltipInfo=nil;ITEM_DISENCHANT_NOT_DISENCHANTABLE=nil
    FACTS[90001]={name='Cheap leather tunic',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true,sell=90}
    FACTS[10940]={name='Strange Dust',class=7};FACTS[10939]={name='Greater Magic Essence',class=7};FACTS[10978]={name='Small Glimmering Shard',class=7}
    function state.full(start)
        assert(TestSendFullScan(start or FP.StartDisenchantDealScan));state.tick();FP.ReplicateEvent()
        for _=1,20 do if not FP.scanner.job then break end;state.tick() end
        assert(not FP.scanner.job)
    end
    function state.finish(start) state.full(start);FP.DisenchantDealsTick() end
    return state
end
local function only() local rows=FP.DisenchantDealRows();near(#rows,1);return rows[1] end
local function listing(cost,quantity,link)
    return {itemKey=key(90001,20),buyoutAmount=cost,quantity=quantity or 1,itemLink=link or 'item:90001',
        containsOwnerItem=false,containsAccountItem=false}
end

test('DE full scan finds unrelated equipment using weighted yields and the auction cut',function()
    local s=DisenchantDealsFixture();FP.db.recipes={};s.finish();local row=only()
    near(row.estimate.gross,357.5);near(row.estimate.net,339.625);near(row.profit,39.625);near(row.cost,300)
    near(row.estimate.samples,0);near(row.quantity,1);near(s.requests,1);near(FP.market.disenchantDeals.scanned,4)
end)

test('DE deal profit uses whole stack cost and excludes expensive price bands',function()
    DisenchantDealsFixture({{id=90001,quantity=3,buyout=600},{id=90001,quantity=2,buyout=600},{id=90001,buyout=350}}).finish()
    local row=only();near(row.quantity,5);near(row.cost,1200);near(row.profit,339.625*5-1200);near(row.minimumCost,600);near(row.unit,200)
    near(row.averageProfit,139.625);near(row.profit100,13962.5);near(row.unitPurchaseQuantity,3)
    near(row.unitAvailable,3)
end)

test('DE average and hundred projection use one cheapest item rather than the available batch',function()
    DisenchantDealsFixture({{id=90001,buyout=300},{id=90001,buyout=320},{id=90001,quantity=10,buyout=3300}}).finish()
    local row=only();near(row.quantity,12);near(row.cost,3920)
    near(row.averageProfit,39.625);near(row.profit100,3962.5);near(row.unitPurchaseQuantity,1)
    assert(math.abs(row.averageProfit-row.profit/row.quantity)>1)
    -- Copper is rounded only for display, never before multiplying the projection.
    assert(FP.Money(row.averageProfit)=='0s 40c' and FP.Money(row.profit100)=='39s 63c')
end)

test('DE default ranking uses average profit rather than stock quantity with alternate unit sorts',function()
    local s=DisenchantDealsFixture({{id=90001,quantity=20,buyout=6000},{id=90002,buyout=400},{id=90003,buyout=310}})
    FACTS[90002]={name='Opaque Wand',quality=2,class=2,level=20,equip='INVTYPE_RANGED',gear=true}
    FACTS[90003]={name='Alpha Tunic',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true}
    s.finish();local rows=FP.DisenchantDealRows()
    near(rows[1].itemID,90002);near(rows[2].itemID,90001);near(rows[3].itemID,90003)
    assert(rows[1].profit<rows[2].profit);near(rows[1].averageProfit,122.5)
    FP.db.settings.disenchantDealSort='cost';rows=FP.DisenchantDealRows()
    near(rows[1].itemID,90001);near(rows[2].itemID,90003);near(rows[3].itemID,90002)
    FP.db.settings.disenchantDealSort='name';rows=FP.DisenchantDealRows()
    near(rows[1].itemID,90003);near(rows[2].itemID,90001);near(rows[3].itemID,90002)
    FP.db.settings.disenchantDealSort='unknown';near(FP.DisenchantDealRows()[1].itemID,90002)
end)

test('DE stack unit price notes clear when a single auction exists at that price',function()
    local s=DisenchantDealsFixture({{id=90001,quantity=3,buyout=600}});s.finish()
    near(only().unitPurchaseQuantity,3)
    s.items(key(90001,20),{listing(600,3),listing(200,1)});FP.DisenchantDealsTick()
    near(only().unitPurchaseQuantity,1);near(only().averageProfit,139.625)
    near(only().unitAvailable,4)
end)

test('DE legacy cached rows wait for valuation and projections follow material and cut changes',function()
    DisenchantDealsFixture().finish();local row=only()
    row.averageProfit,row.profit100=nil,nil;near(#FP.DisenchantDealRows(),0)
    save(10940,200);FP.DisenchantDealsTick();row=only()
    near(row.averageProfit,217.75);near(row.profit100,21775)
    FP.db.settings.cut=.15;near(#FP.DisenchantDealRows(),0);FP.DisenchantDealsTick()
    near(only().averageProfit,163.25);near(only().profit100,16325)
end)

test('a yield update discards cached profit and revalues the same checked gear price',function()
    local s=DisenchantDealsFixture();local facts=FACTS[90001]
    facts.class,facts.level,facts.equip=2,23,'INVTYPE_WEAPON'
    s.finish()
    local row=only();local identity=row.identity
    local db=FP.market.disenchantDeals;local group=db.groups[identity]
    db.yieldVersion=nil;group.materialIDs={10998};row.averageProfit=9999
    near(#FP.DisenchantDealRows(),0)
    assert(db.groups[identity]==group and not group.materialIDs)
    FP.DisenchantDealsTick()
    row=only();near(row.unit,300);near(row.averageProfit,270);near(s.requests,1)
    near(db.groups[identity].materialIDs[2],10939)
end)

test('DE per-item settings do not reuse aggregate minimums and survive initialization',function()
    DisenchantDealsFixture();FP.db.settings.disenchantDealMinProfit=10000
    FP.db.settings.disenchantDealMinUnitProfit=nil;FP.db.settings.disenchantDealSort=nil;FP.Init()
    near(FP.db.settings.disenchantDealMinUnitProfit,0);assert(FP.db.settings.disenchantDealSort=='profit')
    FP.db.settings.disenchantDealMinUnitProfit=50;FP.db.settings.disenchantDealSort='cost';FP.Init()
    near(FP.db.settings.disenchantDealMinUnitProfit,50);assert(FP.db.settings.disenchantDealSort=='cost')
    FP.db.settings.disenchantDealMinUnitProfit=0/0;FP.db.settings.disenchantDealSort={};FP.Init()
    near(FP.db.settings.disenchantDealMinUnitProfit,0);assert(FP.db.settings.disenchantDealSort=='profit')
    FP.db.settings.disenchantWheelMinReturn=nil;FP.Init()
    near(FP.db.settings.disenchantWheelMinReturn,25)
    FP.db.settings.disenchantWheelMinReturn=0;FP.Init()
    near(FP.db.settings.disenchantWheelMinReturn,0)
    FP.db.settings.disenchantWheelMinReturn=math.huge;FP.Init()
    near(FP.db.settings.disenchantWheelMinReturn,25)
end)

test('DE deals exclude bid-only equal net value and losses',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=0},{id=90001,buyout=340},{id=90001,buyout=350}})
    s.finish();near(#FP.DisenchantDealRows(),0)
    save(10940,80);save(10939,400);save(10978,1000);FP.DisenchantDealsTick()
    near(#FP.DisenchantDealRows(),0)
end)

test('DE deals exclude white items bags shirts tabards and prohibited items',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=1},{id=90002,buyout=1},{id=90003,buyout=1},{id=90004,buyout=1},{id=90005,buyout=1}})
    for id,equip in pairs({[90002]='INVTYPE_BAG',[90003]='INVTYPE_BODY',[90004]='INVTYPE_TABARD'}) do
        FACTS[id]={quality=2,class=4,level=20,equip=equip,gear=true}
    end
    FACTS[90005]={quality=1,class=4,level=20,gear=true}
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    C_TooltipInfo={GetHyperlink=function(link) return {lines=link=='item:90001' and {{leftText=ITEM_DISENCHANT_NOT_DISENCHANTABLE}} or {}} end}
    s.finish();near(#FP.DisenchantDealRows(),0)
end)

test('DE deals exclude the current character and known alts but not other realms',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=1,owner='Tester'},{id=90001,buyout=1,owner='CraftAlt'},
        {id=90001,buyout=200,owner='CraftAlt',fullName='CraftAlt-OtherRealm'},{id=90001,buyout=1,status=1}})
    FP.AccountPlanning().characters['CraftAlt-TestRealm']={name='CraftAlt',recipes={},professions={}}
    s.finish();local row=only();near(row.quantity,1);near(row.cost,200)
end)

test('DE scan ignores manual material prices and vendor purchase quotes',function()
    local s=DisenchantDealsFixture();FP.SetOverride(10940,99999);FP.market.vendors[10939]={unit=1,at=NOW}
    s.finish();near(only().estimate.net,339.625);assert(not only().estimate.manual)
end)

test('missing or stale material prices cannot advertise DE profit',function()
    local s=DisenchantDealsFixture();table.remove(s.rows,2);s.finish();near(#FP.DisenchantDealRows(),0)
    local missing=FP.DisenchantDealProgress();near(missing,1)
    save(10939,400);FP.DisenchantDealsTick();only()
    NOW=NOW+3601;FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0);near(FP.DisenchantDealProgress(),1)
    NOW=NOW-3601
end)

test('material repricing can reveal an item that was initially unprofitable',function()
    DisenchantDealsFixture({{id=90001,buyout=400}}).finish();near(#FP.DisenchantDealRows(),0)
    save(10940,200);FP.DisenchantDealsTick();near(only().profit,517.75-400)
    save(10940,50);assert(only().updating);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
end)

test('DE results use weapon probabilities and keep exact variants separate',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=300,link='item:90001:0:0:0:0:0:123'},
        {id=90001,buyout=400,link='item:90001:0:0:0:0:0:456'}})
    FACTS[90001].class=2
    C_AuctionHouse.MakeItemKey=function(id,level,suffix) return key(id,level,suffix) end
    s.finish();local rows=FP.DisenchantDealRows();near(#rows,2);near(rows[1].estimate.net,522.5);near(rows[1].profit,222.5)
    assert(rows[1].identity~=rows[2].identity)
end)

test('complete live checks replace DE costs but partial checks preserve them',function()
    local s=DisenchantDealsFixture();s.finish()
    s.items(key(90001,20),{listing(10)},false);FP.DisenchantDealsTick();near(only().cost,300)
    s.items(key(90001,20),{listing(200)});FP.DisenchantDealsTick();near(only().cost,200)
    s.items(key(90001,20),{});FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
end)

test('live DE checks reject ambiguous ownership and current account listings',function()
    local s=DisenchantDealsFixture();s.finish()
    local own=listing(10);own.containsAccountItem=true
    local uncertain=listing(10);uncertain.containsOwnerItem=nil
    s.items(key(90001,20),{own,uncertain,listing(250)});FP.DisenchantDealsTick();near(only().quantity,1);near(only().cost,250)
end)

test('newer same-second empty checks cannot be resurrected by an older full DE snapshot',function()
    local s=DisenchantDealsFixture();s.finish();local old=FP.NewDisenchantDealScan()
    FP.CollectDisenchantDeal(old,key(90001,20),'item:90001',1,100)
    s.items(key(90001,20),{});FP.CommitDisenchantDeals(old,nil,1);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
end)

test('cancelled full DE scans preserve the last completed snapshot',function()
    local s=DisenchantDealsFixture();s.finish();FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil;s.rows={}
    assert(TestSendFullScan(FP.StartDisenchantDealScan));FP.CancelScan();FP.ReplicateEvent();FP.DisenchantDealsTick();near(only().cost,300)
    FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil;s.finish();near(#FP.DisenchantDealRows(),0)
end)

test('DE rechecks refresh only old material prices first and work during full-scan cooldown',function()
    DisenchantDealsFixture().finish();assert(FP.FullScanWait()>0)
    FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-601
    FP.SharedObservation(FP.KeyString(key(10978))).at=NOW-540
    assert(FP.RecheckDisenchantDeals())
    local targets=FP.scanner.job.targets;near(#targets,2)
    near(targets[1].itemID,10940);near(targets[2].itemID,90001)
    FP.CancelScan()
end)

test('DE material reuse respects a shorter configured maximum age',function()
    DisenchantDealsFixture().finish();assert(FP.FullScanWait()>0);assert(FP.RecheckDisenchantDeals())
    near(#FP.scanner.job.targets,1);FP.CancelScan()
    FP.db.settings.maxAge=120
    FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-121
    assert(FP.RecheckDisenchantDeals());near(#FP.scanner.job.targets,2);near(FP.scanner.job.targets[1].itemID,10940)
    FP.CancelScan()
end)

test('DE finds the exact item with quantity one and refuses expired valuations',function()
    DisenchantDealsFixture().finish();local row=only();local original=FP.FindOnAH;local found
    FP.FindOnAH=function(id,quantity,k) found={id,quantity,k};return true end
    assert(FP.FindDisenchantDeal(row.identity));near(found[1],90001);near(found[2],1);assert(found[3]==row.key)
    FP.db.settings.cut=.15;assert(not FP.FindDisenchantDeal(row.identity));FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1)
    NOW=NOW+3601;assert(not FP.FindDisenchantDeal(row.identity));near(#FP.DisenchantDealRows(),0);NOW=NOW-3601
    FP.FindOnAH=original
end)

test('confirmed purchases mark DE listings for rechecking',function()
    DisenchantDealsFixture().finish();FP.ConfirmShoppingPurchase(90001,1);assert(only().needsRecheck)
end)

test('DE valuations are bounded per tick and do no idle item reads',function()
    local s=DisenchantDealsFixture({});local scan=FP.NewDisenchantDealScan()
    for i=1,65 do FACTS[91000+i]=FP.Copy(FACTS[90001]);FP.CollectDisenchantDeal(scan,key(91000+i),'item:'..(91000+i),1,100) end
    save(10940,100);save(10939,400);save(10978,1000);FP.CommitDisenchantDeals(scan,nil,65)
    local get=FP.DisenchantEstimate;local reads=0;FP.DisenchantEstimate=function(...) reads=reads+1;return get(...) end
    FP.DisenchantDealsTick();near(reads,20);near(#FP.DisenchantDealRows(),20)
    for _=1,3 do FP.DisenchantDealsTick() end;near(reads,65);near(#FP.DisenchantDealRows(),65)
    for _=1,100 do FP.DisenchantDealsTick() end;near(reads,65)
    save(99,100);FP.DisenchantDealsTick();near(reads,65);FP.DisenchantEstimate=get
end)

test('DE missing metadata retries recover or stop without endless background work',function()
    local s=DisenchantDealsFixture();local scan=FP.NewDisenchantDealScan();FP.CollectDisenchantDeal(scan,key(90001,20),'item:90001',1,100)
    save(10940,100);save(10939,400);save(10978,1000);FACTS[90001].loading=true
    FP.CommitDisenchantDeals(scan,nil,1);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
    FACTS[90001].loading=nil;CLOCK=CLOCK+1;FP.DisenchantDealsTick();only()
    local nextScan=FP.NewDisenchantDealScan();FP.CollectDisenchantDeal(nextScan,key(90001,20),'item:90001',1,100)
    FACTS[90001].loading=true;FP.CommitDisenchantDeals(nextScan,nil,1)
    for _=1,23 do FP.DisenchantDealsTick();CLOCK=CLOCK+1 end
    local loads=s.loads;local _,queued=FP.DisenchantDealProgress();near(queued,0)
    for _=1,10 do FP.DisenchantDealsTick();CLOCK=CLOCK+1 end;near(s.loads,loads)
end)

test('DE profit filter is per item while affordability still requires a whole auction',function()
    DisenchantDealsFixture({{id=90001,quantity=3,buyout=600}}).finish()
    GetMoney=function() return 500 end;near(#FP.DisenchantDealRows('',0,true),0)
    near(#FP.DisenchantDealRows('tunic',139,false),1);near(#FP.DisenchantDealRows('tunic',140,false),0)
    near(#FP.DisenchantDealRows('absent',0,false),0)
end)

test('DE missing links recover only when loaded metadata matches the exact variant',function()
    DisenchantDealsFixture();save(10940,100);save(10939,400);save(10978,1000)
    local scan=FP.NewDisenchantDealScan();FP.CollectDisenchantDeal(scan,key(90001,20),nil,1,100)
    FP.CollectDisenchantDeal(scan,key(90001,20,123),nil,1,1)
    FP.CommitDisenchantDeals(scan,nil,2);FP.DisenchantDealsTick();near(only().cost,100)
    near(FP.DisenchantDealProgress(),1)
end)

test('a new DE pane does not treat saved vendor deals as a completed DE scan',function()
    DisenchantDealsFixture();FP.market.vendorDeals={rows={fake={}},missing={},fullAt=NOW}
    FP.Navigate('deals','disenchant',true);local f=FP.frame.disenchantDeals
    assert(not f.recheck.enabled);assert(f.lastScan:GetText():find('Not scanned',1,true))
    FP.frame:Hide();FP.market.vendorDeals=nil
end)

test('DE tab shows unit expectations keeps its filters separate and reuses the panel',function()
    DisenchantDealsFixture().finish();FP.Navigate('deals','disenchant',true);local f=FP.frame.disenchantDeals
    assert(f:IsVisible() and f.current);assert(f.summary:GetText():find('expected profit',1,true))
    assert(f.details:GetText():find('DE net:',1,true));assert(f.rows[1].status:GetText():find('Estimated',1,true))
    near(f.current.profit,39.625);f.minimum:SetText('0.003');f.minimum:GetScript('OnEnterPressed')(f.minimum)
    near(FP.db.settings.disenchantDealMinUnitProfit,30);near(FP.db.settings.vendorDealMinUnitProfit,0)
    Click(f.vendorTab);assert(not f:IsVisible() and FP.frame.deals:IsVisible())
    Click(FP.frame.deals.disenchantTab);assert(f==FP.frame.disenchantDeals and f:IsVisible())
    FP.ahOpen=false;FP.RefreshVendorDealsUI();assert(not f.scan.enabled and not f.find.enabled)
    FP.frame:Hide();local rows=FP.DisenchantDealRows;FP.DisenchantDealRows=function() error('hidden DE panel queried') end
    FP.RefreshVendorDealsUI();FP.DisenchantDealRows=rows
end)

for k in pairs(C_AuctionHouse) do C_AuctionHouse[k]=nil end
for k,v in pairs(originalAPI) do C_AuctionHouse[k]=v end
C_Item.GetItemInfo,C_Item.RequestLoadItemDataByID=originalInfo,originalRequest
GetMoney,UnitFullName=originalMoney,originalFullName
C_TooltipInfo,ITEM_DISENCHANT_NOT_DISENCHANTABLE=originalTooltip,originalNoDE
FP.scanner.job,FP.disenchantDealFocus=nil,nil
if FP.frame then FP.frame:Hide() end
