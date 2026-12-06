local originalAPI, originalTooltip, originalProfile = FP.Copy(C_AuctionHouse), C_TooltipInfo, debugprofilestop
local originalInfo, originalInstant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant

function LiveDealsFixture(rows, focused)
    local s = DisenchantDealsFixture(rows or {{id=90001,buyout=200}})
    debugprofilestop = nil -- The fallback reader processes exactly 200 rows/frame.
    FACTS[80001] = {name='Vendor bargain',class=7,sell=100}
    for i=#s.rows+1,1000 do s.rows[i]={id=80099,buyout=0} end
    function s.begin()
        assert(TestSendFullScan(focused and FP.StartDisenchantDealScan or FP.StartVendorDealScan))
        s.job=FP.scanner.job;FP.ReplicateEvent()
    end
    function s.step()
        CLOCK=CLOCK+.6;FP.ScanTick();FP.DisenchantDealsTick()
    end
    function s.complete()
        for _=1,250 do if not FP.scanner.job then break end;s.step() end
        assert(not FP.scanner.job)
        for _=1,50 do local _,n=FP.DisenchantDealProgress();if n==0 then break end;FP.DisenchantDealsTick() end
    end
    return s
end

test('live results wait for a real full-scan reply and never expose the buffered snapshot',function()
    local s=LiveDealsFixture({{id=80001,buyout=50}})
    assert(TestSendFullScan(FP.StartVendorDealScan))
    for _=1,4 do FP.DisenchantDealsTick() end
    assert(not FP.LiveDealDatabase('vendorDeals'));near(#FP.VendorDealRows(),0)
    FP.ReplicateEvent();s.step();near(#FP.VendorDealRows(),1);assert(FP.scanner.job)
    assert(FP.VendorDealRows()[1].liveScan);FP.CancelScan()
end)

test('vendor deals stream cheapest prices and quantities without saving an incomplete snapshot',function()
    local s=LiveDealsFixture({{id=80001,quantity=2,buyout=120}})
    s.rows[201]={id=80001,quantity=3,buyout=90};s.rows[202]={id=80001,quantity=4,buyout=120}
    s.begin();s.step();local row=FP.VendorDealRows()[1]
    near(row.unit,60);near(row.unitAvailable,2);assert(not FP.market.vendorDeals)
    assert(not FP.SharedObservation(FP.KeyString(key(80001))))
    s.step();row=FP.VendorDealRows()[1];near(row.unit,30);near(row.unitAvailable,7);near(row.quantity,9)
    s.complete();row=FP.VendorDealRows()[1];assert(not row.liveScan);near(row.unitAvailable,7);near(row.quantity,9)
end)

test('disenchant deals appear during reading with live material values and per-item profit',function()
    local s=LiveDealsFixture();s.begin();s.step();local row=FP.DisenchantDealRows()[1]
    assert(FP.scanner.job==s.job and row.liveScan and not row.cachedMaterials)
    near(row.unit,200);near(row.averageProfit,139.625);near(row.profit100,13962.5)
    assert(not FP.market.disenchantDeals);assert(not FP.SharedObservation(FP.KeyString(key(10940))))
    local group=s.job.disenchantDeals.groups[row.identity];assert(group.tiers and not group.levels)
    s.complete();row=FP.DisenchantDealRows()[1];assert(not row.liveScan);near(row.averageProfit,139.625)
end)

test('focused previews use the snapshot material prices before resolving equipment',function()
    local s=LiveDealsFixture(nil,true)
    save(10940,200);save(10939,400);save(10978,1000)
    for i=5,500 do s.rows[i]={id=90001,buyout=200} end
    s.begin();s.step();assert(s.job.phase=='materials' and not next(s.job.disenchantDeals.groups))
    for _=1,4 do s.step() end
    assert(s.job.phase=='reading');s.step()
    local row=FP.DisenchantDealRows()[1]
    assert(row.liveScan and not row.cachedMaterials);near(row.averageProfit,139.625)
    assert(FP.DisenchantMaterialNeedsCheck(10940) and not FP.DisenchantMaterialNeedsCheck(10939))
    assert(not FP.LiveDealDatabase('vendorDeals'));s.complete()
    near(FP.DisenchantDealRows()[1].averageProfit,139.625)
end)

test('cold equipment scans price materials at the end of the snapshot before publishing live deals',function()
    local s=LiveDealsFixture(nil,true)
    s.rows[1]={id=10940,buyout=0}
    for i=5,500 do s.rows[i]={id=90001,buyout=200} end
    s.rows[1000]={id=10940,buyout=100}
    s.begin();s.step();near(#FP.DisenchantDealRows(),0)
    for _=1,4 do s.step() end
    assert(s.job.phase=='reading');near(#FP.DisenchantDealRows(),0)
    s.step();assert(FP.scanner.job and #s.job.equipmentRows>0)
    near(FP.DisenchantDealRows()[1].averageProfit,139.625);s.complete()
end)

test('early capped equipment rows wait for a fresh material quote during the snapshot',function()
    local s=LiveDealsFixture(nil,true)
    s.rows[1]={id=10940,buyout=0};s.rows[601]={id=10940,buyout=100}
    save(10940,1000).at=NOW-601
    FP.db.settings.disenchantDealMaxUnitPrice=250
    s.begin();s.step();s.step()
    assert(s.job.phase=='materials' and next(s.job.disenchantDeals.groups))
    near(#FP.DisenchantDealRows(),0)
    s.step();s.step()
    assert(s.job.phase=='materials');near(FP.DisenchantDealRows()[1].averageProfit,139.625)
    s.complete();FP.db.settings.disenchantDealMaxUnitPrice=nil
end)

test('editing the cap reprioritizes buffered gear and refilters the same running snapshot',function()
    NewAH();FP.ahAttached=nil
    local s=LiveDealsFixture({{id=90001,buyout=110},{id=90002,buyout=230}},true)
    FACTS[90002]={name='Second armor',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true}
    FP.db.settings.disenchantDealMaxUnitPrice=150
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.step();s.step();FP.RefreshVendorDealsUI()
    assert(s.job.phase=='materials' and f.rows[1].data.itemID==90001 and not f.rows[2].data)
    f.cap:SetText('0.02');f.cap:GetScript('OnTextChanged')(f.cap,true)
    near(FP.db.settings.disenchantDealMaxUnitPrice,200);near(#FP.DisenchantDealRows('',0,false,200),1)
    f.cap:SetText('0.025');f.cap:GetScript('OnTextChanged')(f.cap,true)
    near(FP.db.settings.disenchantDealMaxUnitPrice,250)
    s.step();FP.RefreshVendorDealsUI()
    assert(s.job.phase=='materials' and f.rows[2].data.itemID==90002)
    f.cap:SetText('0.01');f.cap:GetScript('OnTextChanged')(f.cap,true)
    assert(not f.rows[1].data and FP.scanner.job==s.job)
    f.cap:SetText('1.');f.cap:GetScript('OnTextChanged')(f.cap,true)
    assert(f.capError and not f.buy.enabled)
    f.cap:SetText('0.025');f.cap:GetScript('OnTextChanged')(f.cap,true)
    assert(f.rows[1].data and f.rows[2].data and f.buy.enabled)
    s.complete();near(#FP.DisenchantDealRows(),2);near(s.requests,1)
    FP.db.settings.disenchantDealMaxUnitPrice=nil;FP.RefreshVendorDealsUI()
end)

test('live disenchant rows require all material quotes and reject manual or expired prices',function()
    local s=LiveDealsFixture()
    for i=1,3 do s.rows[i]={id=80099,buyout=0} end
    save(10940,100);save(10939,400);save(10978,1000)
    NOW=NOW+3601;FP.SetOverride(10978,100000)
    s.begin();s.step();near(#FP.DisenchantDealRows(),0)
    save(10940,100);save(10939,400);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
    save(10978,1000);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1);FP.CancelScan()
end)

test('a later cheaper material hides obsolete live profits before repricing finishes',function()
    local s=LiveDealsFixture({{id=90001,buyout=300}});s.rows[201]={id=10940,buyout=1}
    s.begin();s.step();near(#FP.DisenchantDealRows(),1)
    CLOCK=CLOCK+.1;FP.ScanTick();near(#FP.DisenchantDealRows(),0)
    FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0);s.complete();near(#FP.DisenchantDealRows(),0)
end)

test('newer foreground material prices revalue even currently unprofitable live candidates',function()
    local s=LiveDealsFixture({{id=90001,buyout=400}});s.begin();s.step();near(#FP.DisenchantDealRows(),0)
    NOW=NOW+1;save(10940,200);FP.DisenchantDealsTick()
    near(FP.DisenchantDealRows()[1].averageProfit,117.75);s.complete()
    near(FP.DisenchantDealRows()[1].averageProfit,117.75)
end)

test('newer empty material checks suppress older full-scan DE estimates immediately',function()
    local s=LiveDealsFixture();s.begin();s.step();near(#FP.DisenchantDealRows(),1)
    assert(NOW==s.job.at);FP.SaveObservation(FP.FinishObservation(FP.NewObservation(key(10940))))
    near(#FP.DisenchantDealRows(),0);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
    s.complete();near(#FP.DisenchantDealRows(),0)
end)

test('live valuation never consumes collecting price bands or double counts later listings',function()
    local s=LiveDealsFixture({{id=90001,buyout=300}})
    s.rows[201]={id=90001,quantity=2,buyout=400};s.rows[202]={id=90001,buyout=200}
    s.begin();s.step();s.step();local row=FP.DisenchantDealRows()[1]
    near(row.unitAvailable,3);near(row.unit,200)
    assert(s.job.disenchantDeals.groups[row.identity].tiers[300]==1)
    s.complete();row=FP.DisenchantDealRows()[1];near(row.unitAvailable,3);near(row.quantity,4)
    near(row.profit,339.625*4-900)
end)

test('cancelling live deals restores saved deals and preserves their prices without live flags',function()
    local s=LiveDealsFixture({{id=80001,buyout=50},{id=90001,buyout=200}})
    -- Establish a complete prior snapshot first.
    s.begin();s.complete();local vendor,de=FP.market.vendorDeals,FP.market.disenchantDeals
    local oldVendor,oldDE=FP.VendorDealRows()[1],FP.DisenchantDealRows()[1]
    local quote=FP.SharedObservation(FP.KeyString(key(80001)))
    FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil
    s.rows[4].buyout=10;s.rows[5].buyout=100;s.begin();s.step()
    near(FP.VendorDealRows()[1].unit,10);near(FP.DisenchantDealRows()[1].unit,100)
    FP.CancelScan();assert(FP.market.vendorDeals==vendor and FP.market.disenchantDeals==de)
    assert(FP.VendorDealRows()[1]==oldVendor and FP.DisenchantDealRows()[1]==oldDE)
    assert(FP.SharedObservation(FP.KeyString(key(80001)))==quote)
    assert(not oldVendor.liveScan and not oldDE.liveScan)
end)

test('replaced replicate buffers discard live opportunities without creating saved data',function()
    local s=LiveDealsFixture();s.begin();s.step();near(#FP.DisenchantDealRows(),1)
    s.rows[#s.rows+1]={id=80099,buyout=0};s.step()
    assert(not FP.scanner.job and not FP.LiveDealDatabase('disenchantDeals'))
    near(#FP.DisenchantDealRows(),0);assert(not FP.market.disenchantDeals)
end)

test('newer empty foreground checks suppress live rows and survive final snapshot commit',function()
    local s=LiveDealsFixture({{id=80001,buyout=50},{id=90001,buyout=200}});s.begin();s.step()
    local vi,di=FP.VendorDealRows()[1].identity,FP.DisenchantDealRows()[1].identity
    FP.CommitVendorDeals(FP.NewVendorDealScan(),vi)
    FP.CommitDisenchantDeals(FP.NewDisenchantDealScan(),di)
    near(#FP.VendorDealRows(),0);near(#FP.DisenchantDealRows(),0)
    s.complete();near(#FP.VendorDealRows(),0);near(#FP.DisenchantDealRows(),0)
end)

test('live vendor metadata retries coalesced stacks without duplicate final quantities',function()
    local s=LiveDealsFixture({{id=80001,buyout=50},{id=80001,buyout=50}})
    local info=C_Item.GetItemInfo
    C_Item.GetItemInfo=function(item)
        if tonumber(tostring(item):match('(%d+)'))==80001 then
            return 'Vendor bargain','item:80001',1,1,1,'','',20,'',0,nil,7,1,0
        end
        return info(item)
    end
    s.begin();s.step();near(#FP.VendorDealRows(),0);near(#s.job.vendorDeals.pending,1)
    C_Item.GetItemInfo=info;CLOCK=CLOCK+1.1;FP.DisenchantDealsTick()
    local row=FP.VendorDealRows()[1];near(row.unitAvailable,2)
    s.rows[401]={id=80001,buyout=50};s.step();s.step();near(FP.VendorDealRows()[1].unitAvailable,3)
    s.complete();FP.VendorDealsTick();near(FP.VendorDealRows()[1].unitAvailable,3)
end)

test('live DE valuation is bounded and deduplicates repeated equipment listings',function()
    local listings={}
    for i=1,45 do listings[#listings+1]={id=92000+i,buyout=100} end
    local s=LiveDealsFixture(listings)
    for i=1,45 do FACTS[92000+i]={name='Armor '..i,quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true} end
    for i=50,180 do s.rows[i]={id=92001,buyout=100} end
    local estimate,reads=FP.DisenchantEstimate,0
    FP.DisenchantEstimate=function(...) reads=reads+1;return estimate(...) end
    s.begin();s.step();near(reads,20);near(#FP.DisenchantDealRows(),20)
    FP.DisenchantDealsTick();near(reads,40);FP.DisenchantDealsTick();near(reads,45)
    local row=FP.LiveDealDatabase('disenchantDeals').rows[FP.KeyString(key(92001,20))];near(row.unitAvailable,132)
    FP.DisenchantEstimate=estimate;FP.CancelScan()
end)

test('live deals respect the time budget as well as the item count budget',function()
    local s=LiveDealsFixture({{id=90001,buyout=100},{id=90002,buyout=100}})
    FACTS[90002]={name='Second armor',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true}
    s.begin();CLOCK=CLOCK+.1;FP.ScanTick()
    local clock=0;debugprofilestop=function() clock=clock+3;return clock end
    FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1)
    FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),2)
    debugprofilestop=nil;FP.CancelScan()
end)

test('live-only UI refreshes are throttled instead of redrawing on every collected listing',function()
    local s=LiveDealsFixture({{id=80001,buyout=50}});s.begin()
    local refresh,redraws=FP.RefreshVendorDealsUI,0
    FP.RefreshVendorDealsUI=function() redraws=redraws+1 end
    s.step();near(redraws,1)
    local job=s.job
    for _=1,100 do FP.CollectVendorDeal(job.vendorDeals,key(80001),'item:80001',1,50,true);FP.DisenchantDealsTick() end
    near(redraws,1);CLOCK=CLOCK+.5;FP.DisenchantDealsTick();near(redraws,2)
    FP.RefreshVendorDealsUI=refresh;FP.CancelScan()
end)

test('completed scans hand visible live DE rows to final valuation without a blank list',function()
    local s=LiveDealsFixture();s.begin();s.step();local identity=FP.DisenchantDealRows()[1].identity
    while FP.scanner.job do CLOCK=CLOCK+.1;FP.ScanTick() end
    local row=FP.DisenchantDealRows()[1]
    assert(row and row.identity==identity and row.updating and not row.liveScan)
    FP.DisenchantDealsTick();row=FP.DisenchantDealRows()[1];assert(not row.updating)
end)

test('focused previews suppress cached profit when the snapshot is missing a material',function()
    local s=LiveDealsFixture(nil,true);s.rows[3]={id=80099,buyout=0}
    for i=5,500 do s.rows[i]={id=90001,buyout=200} end
    save(10940,100);save(10939,400);save(10978,1000)
    s.begin();for _=1,6 do s.step() end
    assert(s.job.phase=='reading' and next(s.job.disenchantDeals.groups))
    near(#FP.DisenchantDealRows(),0);s.complete();near(#FP.DisenchantDealRows(),0)
end)

test('live filters and sorting work and selection follows an item across inserted pages',function()
    NewAH();FP.ahAttached=nil
    local s=LiveDealsFixture({{id=80001,buyout=50}})
    for i=1,8 do
        FACTS[81000+i]={name='Better bargain '..i,class=7,sell=100+i}
        s.rows[200+i]={id=81000+i,buyout=20}
    end
    FP.Navigate('deals','vendor');s.begin();s.step();FP.RefreshVendorDealsUI()
    local f=AuctionHouseFrame.ForeverProfitDeals.vendor;local selected=f.selected
    assert(f.summary:GetText():find('found so far',1,true));near(f.page,1)
    s.step();FP.RefreshVendorDealsUI();assert(f.selected==selected);near(f.page,3)
    assert(f.current.itemID==80001 and f.buy.enabled and f.find.enabled)
    Click(f.previous);near(f.page,2);assert(f.selected~=selected)
    f.search:SetText('Vendor bargain');f.search:GetScript('OnTextChanged')(f.search)
    near(f.page,1);assert(f.current.itemID==80001)
    near(#FP.VendorDealRows('',90),0);near(#FP.VendorDealRows('better'),8)
    f.search:SetText('');FP.CancelScan()
end)

test('live deals survive native tab changes and use the same provisional values in hover details',function()
    NewAH();FP.ahAttached=nil
    local s=LiveDealsFixture();FP.Navigate('deals','disenchant');s.begin();s.step();FP.RefreshVendorDealsUI()
    local ah=AuctionHouseFrame;local f=ah.ForeverProfitDeals.disenchant
    assert(f.rows[1].available:GetText():find('Found:',1,true))
    f.rows[1]:GetScript('OnEnter')(f.rows[1])
    assert(GameTooltip:IsShown());assert(f.rows[1].data.estimate.complete)
    ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy);s.step();assert(FP.scanner.job==s.job)
    FP.Navigate('deals','disenchant');assert(f.rows[1].data.liveScan)
    ah:SetDisplayMode(FP.vendorDealsMode);assert(FP.scanner.job==s.job);ah:SetDisplayMode(FP.disenchantDealsMode)
    assert(f.current.liveScan);GameTooltip:Hide();FP.CancelScan()
end)

test('live candidates apply the same eligibility and own-auction exclusions as committed deals',function()
    local s=LiveDealsFixture({{id=11288,buyout=1},{id=90001,buyout=1,owner='Tester'},{id=90002,buyout=1}})
    FACTS[11288]={name='Greater Magic Wand',quality=2,class=2,level=23,gear=true}
    FACTS[90002]={name='A bag',quality=2,class=1,level=20,equip='INVTYPE_BAG'}
    s.begin();s.step();near(#FP.DisenchantDealRows(),0);FP.CancelScan()
end)

test('a delayed full response starts live results only when its reply is received',function()
    local s=LiveDealsFixture();assert(TestSendFullScan(FP.StartVendorDealScan))
    CLOCK=CLOCK+31;FP.ScanTick();assert(FP.scanner.lateFull and not FP.scanner.job)
    FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
    FP.ReplicateEvent();s.step();near(#FP.DisenchantDealRows(),1);assert(FP.scanner.job)
    FP.CancelScan()
end)

test('vendor targeted rechecks refresh their visible results before the queue finishes',function()
    NewAH();FP.ahAttached=nil
    local s=LiveDealsFixture({{id=80001,buyout=50},{id=81001,buyout=40}})
    FACTS[81001]={name='Second vendor bargain',class=7,sell=100}
    s.begin();s.complete();FP.Navigate('deals','vendor')
    local f=AuctionHouseFrame.ForeverProfitDeals.vendor
    assert(FP.RecheckVendorDeals());CLOCK=CLOCK+1;FP.ScanTick()
    local target=FP.scanner.job.current;local id=target.itemID
    s.commodities(id,{{unitPrice=10,quantity=2,containsOwnerItem=false,containsAccountItem=false}})
    CLOCK=CLOCK+1;FP.VendorDealsTick();assert(FP.scanner.job)
    local found=false;for _,button in ipairs(f.rows) do
        if button.data and button.data.itemID==id then near(button.data.unit,10);found=true end
    end
    assert(found);FP.CancelScan()
end)

C_AuctionHouse,C_TooltipInfo,debugprofilestop=originalAPI,originalTooltip,originalProfile
C_Item.GetItemInfo,C_Item.GetItemInfoInstant=originalInfo,originalInstant
FP.CancelScan();FP.scanner.hooked=nil;FP.ScannerHooks();if FP.frame then FP.frame:Hide() end
