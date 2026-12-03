local originalAPI,originalMoney,originalFullName=FP.Copy(C_AuctionHouse),GetMoney,UnitFullName
local originalInfo,originalRequest=C_Item.GetItemInfo,C_Item.RequestLoadItemDataByID
local S=FP.scanner

function ScanDurabilityFixture(rows)
    NewAH();FP.ahAttached=nil;FACTS[80001]={name='Scan material',class=7,sell=100}
    for _,name in ipairs({'ItemSellFrame','CommoditiesSellFrame','WoWTokenSellFrame'}) do
        AuctionHouseFrame[name]=AuctionHouseFrame[name] or CreateFrame('Frame',nil,AuctionHouseFrame)
        AuctionHouseFrame[name].GetItem=function() end
    end
    local s=VendorDealsFixture(rows or {{id=80001,quantity=5,buyout=250}})
    s.sent={};s.results={};s.browse={}
    C_AuctionHouse.SendSearchQuery=function(k) s.sent[#s.sent+1]=k.itemID end
    C_AuctionHouse.SendSellSearchQuery=function(k) s.sent[#s.sent+1]=k.itemID end
    C_AuctionHouse.SendBrowseQuery=function(query) s.query=query end
    C_AuctionHouse.SearchForItemKeys=function() end
    C_AuctionHouse.RequestMoreItemSearchResults=function() end
    C_AuctionHouse.RequestMoreCommoditySearchResults=function() end
    C_AuctionHouse.RequestMoreBrowseResults=function() end
    C_AuctionHouse.GetBrowseResults=function() return s.browse end
    C_AuctionHouse.HasFullBrowseResults=function() return true end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return s.partial~=true end
    C_AuctionHouse.GetNumCommoditySearchResults=function(id) return #(s.results[id] or {}) end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id,i) return s.results[id][i] end
    S.hooked=nil;FP.ScannerHooks();FP.AttachAuctionUI()
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    function s.reply(id)
        s.results[id]={{unitPrice=50,quantity=5,containsOwnerItem=false,containsAccountItem=false}}
        FP.SearchEvent(id,true)
    end
    function s.targets(automatic)
        local targets={}
        for i=1,3 do targets[i]={itemID=80000+i,key=key(80000+i)} end
        assert(FP.StartTargetScan('test',nil,{targets=targets,automatic=automatic}));return S.job
    end
    function s.tabs(job,late)
        for _,mode in ipairs({FP.recipeMode,FP.shoppingMode,FP.sellingMode,FP.vendorDealsMode,FP.disenchantDealsMode,FP.recipeMarketMode,
            AuctionHouseFrameDisplayMode.Buy,AuctionHouseFrameDisplayMode.ItemSell,AuctionHouseFrameDisplayMode.Auctions}) do
            AuctionHouseFrame:SetDisplayMode(mode)
            assert((late and S.lateFull or S.job)==job,'Tab discarded the scan')
        end
    end
    return s
end

test('full scan survives every AH tab while waiting and reading its snapshot',function()
    local rows={};for i=1,650 do rows[i]={id=80001,buyout=50} end
    local s=ScanDurabilityFixture(rows);assert(TestSendFullScan());local job=S.job;s.tabs(job)
    C_AuctionHouse.SendBrowseQuery({searchString='cloth'});assert(S.job==job)
    FP.ReplicateEvent();s.tick();near(job.cursor,200);s.tabs(job)
    for _=1,4 do s.tick() end
    assert(not S.job and FP.market.lastFullScan);near(FP.VendorDealRows()[1].unitAvailable,650)
end)

test('full scan late-response recovery is retained across all AH tabs and native searches',function()
    local s=ScanDurabilityFixture();assert(TestSendFullScan());local job=S.job
    CLOCK=CLOCK+31;FP.ScanTick();assert(S.lateFull==job and not S.job)
    s.tabs(job,true);C_AuctionHouse.SendSearchQuery(key(99),{},false);assert(S.lateFull==job)
    FP.ReplicateEvent();s.tick();assert(not S.job and not S.lateFull and FP.market.lastFullScan)
end)

test('foreground requests do not consume a preparing full scans readiness timeout',function()
    local s=ScanDurabilityFixture();S.openedAt=CLOCK-20
    assert(FP.StartFullScan());local job=S.job
    C_AuctionHouse.SendBrowseQuery({searchString='cloth'})
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    CLOCK=CLOCK+31;FP.ScanTick();assert(S.job==job and job.phase=='request');near(s.requests,0)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end
    events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    assert(job.external and job.phase=='request');near(s.requests,0)
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick();s.tick()
    assert(S.job==job and job.phase=='waiting');near(s.requests,1)
    FP.ReplicateEvent();s.tick();assert(FP.market.lastFullScan)
end)

test('manual and automatic target scans complete across all tabs without losing completed items',function()
    for _,automatic in ipairs({false,true}) do
        local s=ScanDurabilityFixture();local job=s.targets(automatic)
        s.reply(80001);s.tick();near(job.done,1);s.tabs(job)
        s.reply(80002);s.tick();s.reply(80003);s.tick()
        assert(not S.job and job.completed);near(job.done,3);near(job.failures,0);near(#s.sent,3)
    end
end)

test('a native Sell refresh keeps target progress and retries only the unfinished item',function()
    local s=ScanDurabilityFixture();local job=s.targets();s.reply(80001);s.tick()
    s.partial=true;s.reply(80002);assert(job.more=='commodity');s.partial=false
    AuctionHouseFrame.ItemSellFrame:SetScript('OnShow',function() C_AuctionHouse.SendSellSearchQuery(key(99),{},false) end)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell)
    assert(S.job==job and job.external);near(job.done,1)
    s.reply(80002);near(job.done,1)
    s.reply(99);s.tick();assert(job.external)
    CLOCK=CLOCK+180;FP.ScanTick();assert(S.job==job and job.external);near(job.failures,0)
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick();assert(not job.external and not job.more and job.sent)
    near(job.current.itemID,80002);near(s.sent[#s.sent],80002)
    s.reply(80002);s.tick();s.reply(80003);s.tick()
    near(job.done,3);near(job.failures,0);assert(job.completed)
    local first=0;for _,id in ipairs(s.sent) do if id==80001 then first=first+1 end end;near(first,1)
end)

test('foreground silence or errors release a yielded scan without charging a failed target',function()
    local s=ScanDurabilityFixture();local job=s.targets()
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode)
    C_AuctionHouse.SendSearchQuery(key(99),{},false)
    CLOCK=CLOCK+21;FP.ScanTick();assert(S.job==job and not job.external);near(job.failures,0);assert(job.sent)
    C_AuctionHouse.SendBrowseQuery({searchString='cloth'});assert(job.external)
    events.dispatch(nil,'AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED');s.tick()
    assert(S.job==job and not job.external);near(job.failures,0)
    events.dispatch(nil,'AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED');assert(S.job==job);near(job.failures,1)
    s.tick();near(job.current.itemID,80002);FP.CancelScan()
end)

test('native result pagination yields and resumes without mistaking scanner pages for user requests',function()
    local s=ScanDurabilityFixture();local job=s.targets()
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode)
    C_AuctionHouse.RequestMoreItemSearchResults(key(99));assert(job.external.identity==FP.KeyString(key(99)))
    FP.ScanForegroundEvent('item',key(99),false);s.tick();assert(not job.external and job.sent)
    C_AuctionHouse.RequestMoreCommoditySearchResults(98);assert(job.external.itemID==98)
    s.reply(98);s.tick();assert(not job.external and job.sent)
    C_AuctionHouse.RequestMoreBrowseResults();assert(job.external.kind=='browse')
    events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_ADDED');s.tick();assert(not job.external)
    s.partial=true;s.reply(80001);assert(job.more=='commodity');s.tick();assert(not job.external and job.waitingPage)
    s.partial=false;s.reply(80001);s.tick();s.reply(80002);s.tick();s.reply(80003);s.tick()
    assert(job.completed);near(job.done,3);near(job.failures,0)
end)

test('another full request invalidates the old snapshot instead of merging its results',function()
    for _,late in ipairs({false,true}) do
        local s=ScanDurabilityFixture();assert(TestSendFullScan())
        if late then CLOCK=CLOCK+31;FP.ScanTick();assert(S.lateFull) end
        C_AuctionHouse.ReplicateItems();assert(not S.job and not S.lateFull)
        FP.ReplicateEvent();s.tick();assert(not FP.market.lastFullScan)
    end
end)

test('native errors do not discard a full snapshot and Stop or closing still prevents resuming',function()
    local s=ScanDurabilityFixture();assert(TestSendFullScan());local job=S.job
    C_AuctionHouse.SendSearchQuery(key(99),{},false);events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR')
    assert(S.job==job);FP.ReplicateEvent();s.tick();assert(FP.market.lastFullScan)
    s=ScanDurabilityFixture();job=s.targets();C_AuctionHouse.SendSearchQuery(key(99),{},false)
    FP.CancelScan();s.reply(99);s.tick();assert(not S.job)
    s=ScanDurabilityFixture();job=s.targets();C_AuctionHouse.SendSearchQuery(key(99),{},false)
    AuctionHouseFrame:Hide();s.reply(99);CLOCK=CLOCK+25;FP.ScanTick();assert(not S.job and not FP.ahOpen)
end)

test('unrelated native browse results never enter a yielded recipe discovery scan',function()
    local s=ScanDurabilityFixture()
    local job={kind='recipeBrowse',purpose='recipeMarket',phase='waiting',started=CLOCK,at=NOW,
        items={900},seen={[900]=true},pending={},pages=1,deadline=CLOCK+20}
    S.job=job;C_AuctionHouse.SendBrowseQuery({searchString='unrelated'})
    s.browse={{itemKey=key(99)}};events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    assert(not job.seen[99]);s.tick();assert(job.external)
    AuctionHouseFrame:SetDisplayMode(FP.recipeMarketMode);s.tick();assert(S.job==job and job.phase=='waiting' and not job.external)
    near(#job.items,0);assert(s.query.itemClassFilters and s.query.searchString=='')
    s.browse={{itemKey=key(901)}};events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    assert(job.seen[901] and not job.seen[99]);FP.CancelScan()
end)

C_AuctionHouse=originalAPI;GetMoney,UnitFullName=originalMoney,originalFullName
C_Item.GetItemInfo,C_Item.RequestLoadItemDataByID=originalInfo,originalRequest
S.job,S.lateFull,S.hooked=nil,nil,nil;FP.ScannerHooks()
if FP.frame then FP.frame:Hide() end
