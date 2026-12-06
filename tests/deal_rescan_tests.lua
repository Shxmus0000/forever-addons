local originalAPI, originalInstant = FP.Copy(C_AuctionHouse), C_Item.GetItemInfoInstant
local originalTooltip, originalProfile = C_TooltipInfo, debugprofilestop
local S = FP.scanner
local function item(cost, id)
    id = id or 90001
    return {itemKey=key(id,20),itemLink='item:'..id,quantity=1,buyoutAmount=cost,
        containsOwnerItem=false,containsAccountItem=false,auctionID=id}
end
local function vendor()
    FACTS[80001]={name='Vendor candidate',class=7,sell=100}
    local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();return s
end
local function tick(seconds)
    CLOCK=CLOCK+(seconds or 1);NOW=NOW+(seconds or 1);FP.ScanTick();FP.DisenchantDealsTick()
end

test('vendor empty checks remain recheckable and recover without a full scan',function()
    local s=vendor();local id=FP.VendorDealRows()[1].identity
    s.commodities(80001,{});near(#FP.VendorDealRows(),0);assert(FP.HasVendorRecheck())
    FP.Navigate('deals',nil,true);assert(FP.frame.deals.recheck.enabled)
    for _=1,2 do
        assert(FP.RecheckVendorDeals());near(#S.job.targets,1);tick()
        s.commodities(80001,{});tick();assert(not S.job)
    end
    assert(FP.RecheckVendorDeals());tick()
    s.commodities(80001,{{unitPrice=60,quantity=4,containsOwnerItem=false,containsAccountItem=false}});tick()
    near(FP.VendorDealRows()[1].unitProfit,40);near(s.requests,1);assert(not S.job)
    assert(FP.market.vendorDeals.watch[id]);FP.frame:Hide()
end)

test('DE empty checks preserve exact candidates and can restore removed deals',function()
    local s=DisenchantDealsFixture();s.finish();local row=FP.DisenchantDealRows()[1]
    s.items(row.key,{});FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),0)
    assert(FP.HasDisenchantRecheck());assert(FP.RecheckDisenchantDeals(row.identity))
    near(S.job.targets[1].itemID,90001);tick();s.items(row.key,{item(200)});FP.DisenchantDealsTick()
    near(FP.DisenchantDealRows()[1].unit,200);FP.CancelScan();near(s.requests,1)
end)

test('legacy empty DE and vendor checks migrate into recoverable candidate lists',function()
    local s=DisenchantDealsFixture();s.finish();local row=FP.DisenchantDealRows()[1];local db=FP.market.disenchantDeals
    db.groups[row.identity],db.rows[row.identity],db.watch=nil,nil,nil
    assert(FP.HasDisenchantRecheck());assert(FP.RecheckDisenchantDeals());near(S.job.targets[1].itemID,90001);FP.CancelScan()
    s=vendor();row=FP.VendorDealRows()[1];db=FP.market.vendorDeals
    db.rows[row.identity],db.watch=nil,nil
    assert(FP.HasVendorRecheck());assert(FP.RecheckVendorDeals());near(S.job.targets[1].itemID,80001);FP.CancelScan()
end)

test('DE rechecks do not query thousands of non-deal equipment candidates',function()
    local s=DisenchantDealsFixture();s.finish();local db=FP.market.disenchantDeals
    for i=1,3200 do
        local id=100000+i;db.groups[FP.KeyString(key(id,20))]={key=key(id,20),link='item:'..id,materialIDs={10940}}
    end
    assert(FP.RecheckDisenchantDeals());near(#S.job.targets,1);near(S.job.targets[1].itemID,90001)
    FP.CancelScan()
end)

test('capped DE rechecks skip expensive known items and reuse recent material quotes',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=200},{id=90002,buyout=300}})
    FACTS[90002]={name='Costlier armor',quality=2,class=4,level=20,gear=true}
    s.finish(); near(#FP.DisenchantDealRows(),2)
    assert(FP.RecheckDisenchantDeals(nil,200)); near(#S.job.targets,1); near(S.job.targets[1].itemID,90001)
    FP.CancelScan(); NOW=NOW+601
    assert(FP.RecheckDisenchantDeals(nil,200)); near(#S.job.targets,4)
    near(S.job.targets[1].itemID,10939);near(S.job.targets[4].itemID,90001)
    FP.CancelScan()
end)

test('unpriced DE snapshots refresh material dependencies without an equipment query storm',function()
    DisenchantDealsFixture({{id=90001,buyout=400}}).finish();near(#FP.DisenchantDealRows(),0)
    assert(not FP.RecheckDisenchantDeals());assert(S.message:find('Material prices are current',1,true))
    FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-601
    FP.SharedObservation(FP.KeyString(key(10939))).at=NOW-601
    FP.SharedObservation(FP.KeyString(key(10978))).at=NOW-601
    assert(FP.RecheckDisenchantDeals());near(#S.job.targets,3)
    for _,target in ipairs(S.job.targets) do assert(target.itemID~=90001) end
    FP.CancelScan();save(10940,200);save(10939,400);save(10978,1000);FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1)
    assert(FP.RecheckDisenchantDeals());near(S.job.targets[1].itemID,90001);FP.CancelScan()
end)

test('DE repricing retains labelled prior figures until bounded valuation replaces them',function()
    DisenchantDealsFixture().finish();local row=FP.DisenchantDealRows()[1]
    save(10940,200);assert(FP.DisenchantDealRows()[1]==row and row.updating)
    assert(FP.VendorDealStatus(row)=='Updating material values');assert(not FP.FindDisenchantDeal(row.identity))
    FP.DisenchantDealsTick();local updated=FP.DisenchantDealRows()[1]
    assert(updated and not updated.updating);near(updated.averageProfit,217.75)
end)

test('material notifications coalesce and do not rebuild unrelated yield groups',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=100},{id=90002,buyout=100}})
    FACTS[90002]={name='Rare armor',quality=3,class=4,level=21,equip='INVTYPE_CHEST',gear=true}
    s.finish();local db=FP.market.disenchantDeals;local revision=db.pricingRevision
    local old=FP.DisenchantEstimate;local reads=0
    FP.DisenchantEstimate=function(...) reads=reads+1;return old(...) end
    save(10940,110);save(10940,120);save(10940,130)
    FP.DisenchantDealsTick();near(reads,1);near(db.pricingRevision,revision+1)
    FP.DisenchantEstimate=old
end)

test('cached deal queries ignore empty replay events and explicitly refresh both listing types',function()
    local s=DisenchantDealsFixture();s.finish();local refreshed, sent=0,0
    for _,id in ipairs({10939,10940,10978}) do FP.SharedObservation(FP.KeyString(key(id))).at=NOW-601 end
    C_AuctionHouse.HasSearchResults=function() return true end
    C_AuctionHouse.SendSearchQuery=function(k,_,separate)
        assert(separate);sent=sent+1
        if k.itemID==90001 then s.items(k,{}) else s.commodities(k.itemID,{}) end
    end
    C_AuctionHouse.RefreshItemSearchResults=function(k) refreshed=refreshed+1;s.items(k,{item(220)}) end
    C_AuctionHouse.RefreshCommoditySearchResults=function(id)
        refreshed=refreshed+1
        local price=({[10939]=400,[10940]=100,[10978]=1000})[id]
        s.commodities(id,{{unitPrice=price,quantity=100,containsOwnerItem=false,containsAccountItem=false}})
    end
    assert(FP.RecheckDisenchantDeals());near(#FP.DisenchantDealRows(),1)
    for _=1,15 do if not S.job then break end;tick() end
    assert(not S.job);near(sent,4);near(refreshed,4);near(FP.DisenchantDealRows()[1].unit,220)
end)

test('cached replies determine a missing listing type without accepting stale empty results',function()
    local s=vendor();local refreshes=0
    C_AuctionHouse.GetItemKeyInfo=function() return nil end
    C_AuctionHouse.HasSearchResults=function() return true end
    C_AuctionHouse.SendSearchQuery=function() s.commodities(80001,{}) end
    C_AuctionHouse.RefreshCommoditySearchResults=function(id)
        refreshes=refreshes+1;s.commodities(id,{{unitPrice=55,quantity=1,containsOwnerItem=false,containsAccountItem=false}})
    end
    assert(FP.RecheckVendorDeals());tick();near(#FP.VendorDealRows(),1)
    for _=1,3 do tick() end
    assert(not S.job);near(refreshes,1);near(FP.VendorDealRows()[1].unit,55)
end)

test('a DE quote ignores cheaper variants and keeps the prior price if identity is unavailable',function()
    local s=DisenchantDealsFixture();s.finish();assert(FP.RecheckDisenchantDeals());tick()
    s.items(key(90001,20),{item(1,90002)});FP.DisenchantDealsTick()
    near(FP.DisenchantDealRows()[1].unit,300);assert(S.job.readRetry)
    local missing=item(1);missing.itemKey,missing.itemLink=nil,nil
    s.items(key(90001,20),{missing});FP.DisenchantDealsTick()
    near(FP.DisenchantDealRows()[1].unit,300);assert(S.job.readRetry)
    s.items(key(90001,20),{item(200),item(1,90002)});FP.DisenchantDealsTick()
    near(FP.DisenchantDealRows()[1].unit,200);FP.CancelScan()
end)

test('rechecks retry a silent item once and then release controls with previous prices',function()
    local s=vendor();local queries=0;C_AuctionHouse.SendSearchQuery=function() queries=queries+1 end
    assert(FP.RecheckVendorDeals());tick();tick(21);tick(2);tick(21);tick()
    assert(not S.job);near(queries,2);near(FP.VendorDealRows()[1].unit,50)
    assert(FP.VendorDealRows()[1].scanFailed);assert(FP.HasVendorRecheck())
    C_AuctionHouse.SendSearchQuery=function(k) s.commodities(k.itemID,{{unitPrice=65,quantity=2,containsOwnerItem=false,containsAccountItem=false}}) end
    assert(FP.RecheckVendorDeals());tick();tick();assert(not S.job)
    near(FP.VendorDealRows()[1].unit,65);assert(not FP.VendorDealRows()[1].scanFailed)
end)

test('repeated server failures stop a large recheck rather than holding controls for every item',function()
    local s=vendor();local db=FP.market.vendorDeals
    for id=80002,80021 do db.watch=db.watch or {};db.watch[FP.KeyString(key(id))]=key(id) end
    C_AuctionHouse.SendSearchQuery=function() error('offline server') end
    assert(FP.RecheckVendorDeals())
    for _=1,20 do if not S.job then break end;tick(2) end
    assert(not S.job);assert(S.message:find('3 failed items',1,true));near(FP.VendorDealRows()[1].unit,50)
    FP.lastError=nil
end)

test('a foreground search with a permanently busy server cannot strand a recheck',function()
    vendor();assert(FP.RecheckVendorDeals());FP.YieldScanToSearch('SendSearchQuery',key(99))
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    tick(51);assert(not S.job);assert(S.message:find('did not release',1,true));near(#FP.VendorDealRows(),1)
end)

test('time spent browsing does not consume a paused deal recheck stall limit',function()
    vendor();assert(FP.RecheckVendorDeals());local job=S.job
    FP.YieldScanToSearch('SendSearchQuery',key(99));tick(121)
    assert(S.job==job and not job.external and job.sent);near(job.failures,0);FP.CancelScan()
end)

test('a recheck watchdog ends endless partial-page activity without erasing deals',function()
    local s=vendor();assert(FP.RecheckVendorDeals());tick()
    C_AuctionHouse.RequestMoreCommoditySearchResults=function() return false end
    for i=1,6 do
        local bands={};for n=1,i do bands[n]={unitPrice=50+n,quantity=1,containsOwnerItem=false,containsAccountItem=false} end
        s.commodities(80001,bands,false)
        tick(16)
        if not S.job then break end
    end
    assert(not S.job);assert(S.message:find('90 seconds',1,true));near(FP.VendorDealRows()[1].unit,50)
end)

test('disenchant snapshots price materials before equipment and preserve other markets',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=200},{id=80001,buyout=20},{id=11288,buyout=1}})
    FACTS[80001]={name='Unrelated item',class=7,sell=100};FACTS[11288]={quality=2,class=2,level=20,gear=true}
    save(80001,777);local previous={rows={},keys={},checked={},missing={},fullAt=NOW-10};FP.market.vendorDeals=previous
    FP.market.lastFullScan=NOW-5
    assert(TestSendFullScan(FP.StartDisenchantDealScan));FP.ReplicateEvent()
    local job=S.job;assert(job and job.phase=='materials')
    assert(FP.ScanProgress(job):find('pricing disenchant materials',1,true))
    s.tick();assert(job.phase=='reading')
    FP.ScanRequestError();assert(S.job==job) -- unrelated query errors cannot revoke the received snapshot
    assert(job.snapshot[FP.KeyString(key(10940))]);assert(not job.snapshot[FP.KeyString(key(90001,20))])
    assert(not job.snapshot[FP.KeyString(key(80001))] and not job.snapshot[FP.KeyString(key(11288,20))])
    s.tick();FP.DisenchantDealsTick();assert(not S.job)
    assert(FP.market.vendorDeals==previous);near(FP.GetPrice(80001,nil,'output').unit,777)
    assert(FP.market.lastFullScan~=nil and FP.market.disenchantDeals.equipmentOnly)
    near(#FP.DisenchantDealRows(),1);near(s.requests,1)
end)

test('focused scans do not wait for unrelated cold metadata or include bags and restricted gear',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=200},{id=80001,buyout=1},{id=80002,buyout=1},{id=20406,buyout=1}})
    FACTS[80001]={class=7,loading=true};FACTS[80002]={class=1,loading=true};FACTS[20406]={class=4,loading=true}
    C_Item.GetItemInfoInstant=function(id) return id,'','','',1,id==80002 and 1 or 7,1 end
    s.finish();assert(not S.job);near(#FP.DisenchantDealRows(),1);near(s.loads,0)
    C_Item.GetItemInfoInstant=originalInstant
end)

test('DE equipment scanning reads each row once and skips links for unrelated rows',function()
    local rows={{id=90001,buyout=200}}
    for index=2,301 do rows[index]={id=80001,buyout=25} end
    local s=DisenchantDealsFixture(rows); FACTS[80001]={name='Unrelated item',class=7}
    local getLink=C_AuctionHouse.GetReplicateItemLink
    local getInfo=C_AuctionHouse.GetReplicateItemInfo
    local reads,links=0,0
    C_AuctionHouse.GetReplicateItemInfo=function(i) reads=reads+1; return getInfo(i) end
    C_AuctionHouse.GetReplicateItemLink=function(i) links=links+1; return getLink(i) end
    s.finish(); near(reads,#s.rows); near(links,4); near(#FP.DisenchantDealRows(),1)
end)

test('an incomplete equipment snapshot saves one recovery candidate per base item',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=340},{id=90001,quantity=2,buyout=380}})
    local link=C_AuctionHouse.GetReplicateItemLink
    C_AuctionHouse.GetReplicateItemLink=function(i) if i<3 then return link(i) end end
    s.finish()
    local db=FP.market.disenchantDeals
    near(db.partial.rows,2)
    near(db.missingEquipment[90001].unit,190);near(db.missingEquipment[90001].rows,2)
    local query=C_AuctionHouse.SendSellSearchQuery
    C_AuctionHouse.SendSellSearchQuery=function() end
    for id=90100,90159 do db.missingEquipment[id]={unit=id,rows=1} end
    assert(FP.RecoverMissingDisenchantGear(true));near(#S.job.targets,32)
    near(S.job.targets[1].key.itemID,90001);near(S.job.targets[1].key.itemLevel,0)
    FP.CancelScan();assert(FP.RecoverMissingDisenchantGear());near(#S.job.targets,61)
    FP.CancelScan();C_AuctionHouse.SendSellSearchQuery=query
end)

test('a new incomplete snapshot reuses recent exact gear and expires the price at its original deadline',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=200}});s.finish()
    local db=FP.market.disenchantDeals
    local identity=FP.KeyString(key(90001,20))
    local original=db.groups[identity]
    original.source,original.recovered='Recovered gear',true -- Data saved by 0.53 before per-item coverage existed.
    local getLink,send=C_AuctionHouse.GetReplicateItemLink,C_AuctionHouse.SendSellSearchQuery
    local queries=0
    C_AuctionHouse.GetReplicateItemLink=function(i) if i<3 then return getLink(i) end end
    C_AuctionHouse.SendSellSearchQuery=function() queries=queries+1 end
    NOW=original.at+960;s.finish()
    local row=FP.DisenchantDealRows()[1]
    assert(row.cachedRecovery and row.needsRecheck);near(row.at,original.at);near(row.unit,200)
    near(db.gearRecovery[90001].at,original.at);near(db.missingEquipment[90001].lastAttempt,original.at)
    assert(not FP.RecoverMissingDisenchantGear(true));near(queries,0)
    NOW=original.at+1801;FP.DisenchantDealsTick()
    near(#FP.DisenchantDealRows(),0)
    assert(FP.RecoverMissingDisenchantGear(true));near(S.job.targets[1].key.itemID,90001)
    FP.CancelScan();C_AuctionHouse.SendSellSearchQuery=send
end)

test('recovery skips recently checked bases but keeps cheaper new and previously empty gear eligible',function()
    DisenchantDealsFixture().finish()
    local db=FP.market.disenchantDeals
    local prior={[90001]={unit=230,rows=1,lastAttempt=NOW-100}}
    db.missingEquipment=prior
    db.gearRecovery={[90001]={at=NOW-100,unit=200},[90002]={at=NOW-100},[90003]={at=NOW-100,unit=200}}
    local scan=FP.NewDisenchantDealScan()
    scan.missingEquipment={[90001]={unit=230,rows=1},[90002]={unit=230,rows=1},[90003]={unit=190,rows=1}}
    local k=key(90001,20)
    FP.CollectDisenchantDeal(scan,k,'item:90001',1,225,false)
    FP.CommitDisenchantDeals(scan,nil,1);FP.DisenchantDealsTick()
    local row=FP.DisenchantDealRows()[1]
    assert(not row.cachedRecovery);near(row.unit,225)
    near(db.missingEquipment[90001].lastAttempt,prior[90001].lastAttempt)
    local send=C_AuctionHouse.SendSellSearchQuery;C_AuctionHouse.SendSellSearchQuery=function() end
    assert(FP.RecoverMissingDisenchantGear(true));near(#S.job.targets,2)
    near(S.job.targets[1].itemID,90003);near(S.job.targets[2].itemID,90002)
    FP.CancelScan();C_AuctionHouse.SendSellSearchQuery=send
end)

test('normal vendor full scans still cover every category after focused DE scans',function()
    local s=vendor();near(#FP.VendorDealRows(),1);assert(not FP.market.disenchantDeals.equipmentOnly)
end)

test('metadata arriving after a DE retry deadline requeues the affected item only',function()
    local s=DisenchantDealsFixture();s.finish();local id=FP.DisenchantDealRows()[1].identity
    C_TooltipInfo={GetHyperlink=function() return nil end}
    save(10940,110)
    for _=1,23 do CLOCK=CLOCK+1;FP.DisenchantDealsTick() end
    local _,queued=FP.DisenchantDealProgress();near(queued,0)
    assert(FP.market.disenchantDeals.unresolved[id]=='Item data loading')
    C_TooltipInfo={GetHyperlink=function() return {lines={{leftText='Leather armor'}}} end}
    FP.ClearDisenchantEligibility(90001);FP.RefreshDisenchantItem(90001)
    _,queued=FP.DisenchantDealProgress();near(queued,1)
    FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1);assert(not FP.market.disenchantDeals.unresolved[id])
    C_TooltipInfo=nil
end)

test('a queued DE item gets its own metadata retry window after a long queue wait',function()
    DisenchantDealsFixture();save(10940,100);save(10939,400);save(10978,1000)
    local scan=FP.NewDisenchantDealScan();FP.CollectDisenchantDeal(scan,key(90001,20),'item:90001',1,100)
    FP.CommitDisenchantDeals(scan,nil,1);CLOCK=CLOCK+25;FACTS[90001].loading=true
    FP.DisenchantDealsTick();local _,queued=FP.DisenchantDealProgress();near(queued,1)
    FACTS[90001].loading=nil;CLOCK=CLOCK+1;FP.DisenchantDealsTick();near(#FP.DisenchantDealRows(),1)
end)

test('canonical commodity rechecks retire old level-bearing aliases only after success',function()
    local s=vendor();local db=FP.market.vendorDeals;local old=FP.KeyString(key(80001,25));local canonical=FP.KeyString(key(80001))
    local row=db.rows[canonical];row.key=key(80001,25);row.identity=old
    db.rows[canonical],db.keys[canonical],db.watch[canonical]=nil,nil,nil
    db.rows[old],db.keys[old],db.watch[old]=row,row.key,row.key
    assert(FP.RecheckVendorDeals());tick();assert(db.rows[old])
    s.commodities(80001,{{unitPrice=60,quantity=2,containsOwnerItem=false,containsAccountItem=false}});tick()
    assert(not S.job and not db.rows[old] and not db.watch[old]);near(#FP.VendorDealRows(),1)
    near(FP.VendorDealRows()[1].unit,60);assert(db.watch[canonical])
end)

test('missing refresh APIs cannot promote cached empty replies into a verified rescan',function()
    local s=vendor();C_AuctionHouse.HasSearchResults=function() return true end
    C_AuctionHouse.RefreshCommoditySearchResults=nil
    C_AuctionHouse.SendSearchQuery=function() s.commodities(80001,{}) end
    assert(FP.RecheckVendorDeals())
    for _=1,10 do if not S.job then break end;tick(2) end
    assert(not S.job);near(FP.VendorDealRows()[1].unit,50);assert(FP.VendorDealRows()[1].scanFailed)
end)

test('partial full snapshots retain known DE and vendor candidates for ordinary rechecks',function()
    local s=DisenchantDealsFixture();s.finish();local row=FP.DisenchantDealRows()[1]
    local scan=FP.NewDisenchantDealScan();scan.partial={rows=1,items=1,unknown=0};scan.incompleteItems={[90001]=true}
    FP.CommitDisenchantDeals(scan,nil,1);assert(FP.HasDisenchantRecheck())
    assert(FP.RecheckDisenchantDeals(row.identity));near(S.job.targets[1].itemID,90001);FP.CancelScan()
    s=vendor();row=FP.VendorDealRows()[1]
    scan=FP.NewVendorDealScan();scan.partial={rows=1,items=1,unknown=0};scan.incompleteItems={[80001]=true}
    FP.CommitVendorDeals(scan,nil,1);assert(FP.HasVendorRecheck())
    assert(FP.RecheckVendorDeals(row.identity));near(S.job.targets[1].itemID,80001);FP.CancelScan()
end)

test('newer empty rechecks keep recovery keys when an older full snapshot commits',function()
    local s=DisenchantDealsFixture();s.finish();local row=FP.DisenchantDealRows()[1]
    local older=FP.NewDisenchantDealScan();s.items(row.key,{})
    FP.CommitDisenchantDeals(older,nil,0);assert(FP.HasDisenchantRecheck())
    assert(FP.RecheckDisenchantDeals());near(S.job.targets[1].itemID,90001);FP.CancelScan()
    s=vendor();row=FP.VendorDealRows()[1];older=FP.NewVendorDealScan();s.commodities(80001,{})
    FP.CommitVendorDeals(older,nil,0);assert(FP.HasVendorRecheck())
    assert(FP.RecheckVendorDeals());near(S.job.targets[1].itemID,80001);FP.CancelScan()
end)

test('a focused scan clears absent material prices without erasing unrelated quotes',function()
    local s=DisenchantDealsFixture();save(10940,99999);save(80003,777)
    table.remove(s.rows,1);s.finish()
    assert(not FP.DisenchantMarketPrice(10940));near(#FP.DisenchantDealRows(),0)
    near(FP.GetPrice(80003,nil,'output').unit,777);assert(FP.HasDisenchantRecheck())
end)

test('missing seller flags cannot turn a vendor recheck into a confirmed empty result',function()
    local s=vendor();assert(FP.RecheckVendorDeals());tick()
    local row=FP.VendorDealRows()[1]
    s.commodities(80001,{{unitPrice=40,quantity=2,numOwnerItems=0}})
    near(row.unit,50);assert(row.ownershipUnverified);near(#FP.VendorDealRows(),0);near(S.job.done,0);near(S.job.retries,1)
    tick(2);s.commodities(80001,{{unitPrice=40,quantity=2,numOwnerItems=0}});tick()
    assert(not S.job);assert(row.scanFailed);assert(FP.HasVendorRecheck())
    s.commodities(80001,{{unitPrice=60,quantity=2,containsOwnerItem=false,containsAccountItem=false}})
    near(FP.VendorDealRows()[1].unit,60)
end)

test('missing seller flags preserve a DE candidate through failed rechecks',function()
    local s=DisenchantDealsFixture();s.finish();assert(FP.RecheckDisenchantDeals());tick()
    local row=FP.DisenchantDealRows()[1]
    local offer=item(200);offer.containsOwnerItem=nil
    s.items(key(90001,20),{offer});near(row.unit,300);assert(row.ownershipUnverified);near(#FP.DisenchantDealRows(),0);near(S.job.retries,1)
    tick(2);s.items(key(90001,20),{offer});FP.DisenchantDealsTick()
    assert(row.scanFailed);near(row.unit,300);FP.CancelScan()
    s.items(key(90001,20),{item(200)});FP.DisenchantDealsTick();near(FP.DisenchantDealRows()[1].unit,200)
end)

test('vendor metadata waits preserve prior prices and use only exact native sample links',function()
    FACTS[80001]={name='Equipment',class=4,level=20,quality=2,sell=100,gear=true}
    local s=VendorDealsFixture({{id=80001,buyout=50}});s.full();local row=FP.VendorDealRows()[1]
    C_AuctionHouse.GetItemKeySampleLink=function() return 'item:80001:0:0:0:0:0:12' end
    s.items(row.key,{{itemKey=row.key,quantity=1,buyoutAmount=60,containsOwnerItem=false,containsAccountItem=false}})
    assert(FP.VendorDealRows()[1]==row and row.scanFailed);near(row.unit,50)
    FP.VendorDealsTick();assert(FP.VendorDealRows()[1]==row)
    C_AuctionHouse.GetItemKeySampleLink=function() return 'item:80001' end
    CLOCK=CLOCK+1;FP.VendorDealsTick();local fresh=FP.VendorDealRows()[1]
    near(fresh.unit,60);assert(not fresh.scanFailed);assert(fresh.link=='item:80001')
    C_AuctionHouse.GetItemKeySampleLink=nil
end)

C_AuctionHouse=originalAPI;C_Item.GetItemInfoInstant=originalInstant
C_TooltipInfo,debugprofilestop=originalTooltip,originalProfile
FP.CancelScan();S.hooked=nil;FP.ScannerHooks();if FP.frame then FP.frame:Hide() end
