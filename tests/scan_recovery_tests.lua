local S=FP.scanner
local originalProfile=debugprofilestop
local function tick(seconds)
    seconds=seconds or .1;CLOCK=CLOCK+seconds;NOW=NOW+seconds;FP.ScanTick()
end
local function fixture(rows)
    FACTS[80001]={name='Cheap material',sell=100,class=7,level=1}
    local state=VendorDealsFixture(rows or {{id=80001,buyout=50}})
    S.hooked=nil;FP.ScannerHooks()
    return state
end
local function sent()
    assert(FP.StartFullScan());tick(1.1);assert(S.job.phase=='waiting')
end

test('full requests wait for the AH opening grace and continuous readiness',function()
    local state=fixture();FP.BeginFullScanVisit();assert(FP.StartFullScan())
    tick(10);near(state.requests,0);near(FP.FullScanWait(),0)
    assert(S.message:find('letting the auction house load',1,true))
    tick(5.1);near(state.requests,0);tick(.5)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end;tick(.2)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end;tick(.2);tick(.9);near(state.requests,0)
    tick(.2);near(state.requests,1);assert(S.job.phase=='waiting');near(FP.FullScanWait(),905)
    assert(FP.FullScanDiagnostic():find('request sent',1,true))
end)

test('busy AH preparation times out without consuming the full scan cooldown',function()
    local state=fixture();C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    assert(FP.StartFullScan());tick(31);assert(not S.job and not S.lateFull);near(state.requests,0)
    near(FP.FullScanWait(),0);assert(S.message:find('not sent',1,true))
end)

test('slow response notice starts when the request is sent and preserves cached prices',function()
    local state=fixture();save(80001,900);FP.BeginFullScanVisit();assert(FP.StartFullScan())
    tick(15.1);tick(1.1);near(state.requests,1);tick(29);assert(S.job)
    assert(S.message:find('(29s)',1,true));tick(1.1)
    assert(not S.job and S.lateFull);near(FP.GetPrice(80001,nil,'output').unit,900)
    assert(S.fullFailure and S.message:find('response delayed',1,true));assert(FP.FullScanWait()>800)
    assert(FP.FullScanDiagnostic():find('waiting for late response',1,true))
    assert(not FP.FullScanDiagnostic():find('no server response',1,true))
end)

test('first-scan server delay remains visible in both deal tabs without a cached result',function()
    fixture();sent();tick(31)
    FP.ShowWindow('deals');FP.RefreshVendorDealsUI()
    assert(AuctionHouseFrame.ForeverProfitDeals.vendor.status:GetText():find('response delayed',1,true))
    FP.Navigate('deals','disenchant');FP.RefreshVendorDealsUI()
    assert(AuctionHouseFrame.ForeverProfitDeals.disenchant.status:GetText():find('response delayed',1,true))
end)

test('a late full response is used once without making another server request',function()
    local state=fixture();sent();tick(31);assert(S.lateFull and not S.job)
    FP.ReplicateEvent();assert(S.job and not S.lateFull);tick()
    assert(not S.job and not S.fullFailure);near(state.requests,1);near(FP.GetPrice(80001,nil,'output').unit,50)
    near(#FP.VendorDealRows(),1);assert(FP.FullScanDiagnostic():find('complete',1,true))
    assert(not FP.FullScanDiagnostic():find('No full AH response',1,true))
    FP.ReplicateEvent();near(state.requests,1);assert(not S.job)
end)

test('closing or cancelling a timed-out scan rejects its late reply',function()
    fixture();save(80001,900);sent();tick(31);FP.CancelScan();FP.ReplicateEvent();assert(not S.job)
    near(FP.GetPrice(80001,nil,'output').unit,900)
    fixture();sent();tick(31);events.dispatch(nil,'AUCTION_HOUSE_CLOSED');FP.ReplicateEvent()
    assert(not S.job and not S.lateFull and not FP.market.lastFullScan)
end)

test('a replacement scan supersedes late recovery while native searches preserve it',function()
    fixture();sent();tick(31)
    assert(FP.StartTargetScan('recipe',nil,{targets={{key=key(80001),itemID=80001}}}))
    assert(not S.lateFull);FP.ReplicateEvent();assert(S.job.kind=='targets');assert(not FP.market.lastFullScan)
    fixture();sent();tick(31);C_AuctionHouse.SendSearchQuery(key(80001),{},false)
    assert(S.lateFull);FP.ReplicateEvent();assert(S.job and S.job.kind=='full');tick()
    assert(not S.job and FP.market.lastFullScan)
end)

test('expired recovery cannot turn a stale replicate buffer into a new scan',function()
    fixture();save(80001,900);sent();tick(901);FP.ReplicateEvent()
    assert(not S.job);tick();assert(not S.lateFull);near(FP.GetPrice(80001,nil,'output').unit,900)
end)

test('full cooldown survives character and market changes and imports old request times',function()
    fixture();sent();FP.CancelScan();local market=FP.market
    FP.market={};near(FP.FullScanWait(),905);FP.market=market
    ForeverProfitAccountDB.auctionScan=nil
    FP.InitScanner();near(FP.FullScanWait(),905)
    FP.market={};near(FP.FullScanWait(),905);FP.market=market
end)

test('an observed external full request consumes cooldown without importing its prices',function()
    local state=fixture();C_AuctionHouse.ReplicateItems();near(state.requests,1);near(FP.FullScanWait(),905)
    assert(not FP.StartFullScan());FP.ReplicateEvent();assert(not FP.market.lastFullScan)
    assert(FP.FullScanDiagnostic():find('another auction addon',1,true))
end)

test('failed API invocation does not spend cooldown or leave a waiting job',function()
    fixture();C_AuctionHouse.ReplicateItems=function() error('request blocked') end
    assert(FP.StartFullScan());tick(1.1);assert(not S.job);near(FP.FullScanWait(),0)
    assert(FP.FullScanDiagnostic():find('could not send',1,true));assert(FP.lastError:find('request blocked',1,true))
end)

test('synchronous and repeated replicate events do not lose or duplicate a snapshot',function()
    fixture();C_AuctionHouse.ReplicateItems=function() FP.ReplicateEvent();FP.ReplicateEvent() end
    assert(FP.StartFullScan());tick(1.1);assert(S.job.phase=='reading');near(FP.FullScanWait(),905)
    tick();near(FP.GetPrice(80001,nil,'output').quantity,1);assert(not S.job)
end)

test('missing full scan APIs fail immediately instead of pretending a request was sent',function()
    fixture();C_AuctionHouse.ReplicateItems=nil;assert(not FP.StartFullScan());near(FP.FullScanWait(),0)
    assert(S.message:find('does not provide full AH scans',1,true))
end)

test('fast full reads yield to a time budget and reuse exact-link item keys',function()
    local rows={};for i=1,1200 do rows[i]={id=80001,buyout=50} end
    fixture(rows);sent();FP.ReplicateEvent()
    local profile=0;debugprofilestop=function() profile=profile+1.1;return profile end
    local original=FP.ItemKey;local keys=0;FP.ItemKey=function(...) keys=keys+1;return original(...) end
    tick();near(S.job.cursor,50);assert(not FP.market.lastFullScan)
    debugprofilestop=function() return 0 end;tick();near(S.job.cursor,550);tick();near(S.job.cursor,1050)
    tick();assert(not S.job);near(keys,1)
    FP.ItemKey=original;debugprofilestop=originalProfile
    near(FP.GetPrice(80001,nil,'output').quantity,1200)
end)

test('the faster reader preserves exact levels and suffixes for different gear links',function()
    local one='item:80001:0:0:0:0:0:11';local two='item:80001:0:0:0:0:0:12'
    fixture({{id=80001,buyout=50,link=one},{id=80001,buyout=60,link=two}})
    local original=FP.ItemKey;FP.ItemKey=function(id,link) return {itemID=id,itemLevel=20,itemSuffix=link==one and 11 or 12} end
    sent();FP.ReplicateEvent();tick();FP.ItemKey=original
    near(FP.market.quotes['80001:20:11:0'].unit,50);near(FP.market.quotes['80001:20:12:0'].unit,60)
end)

test('full metadata loading detects a changed snapshot without replacing saved prices',function()
    local state=fixture({{id=80001,buyout=50}});save(80001,900);FACTS[80001].loading=true;sent();FP.ReplicateEvent();tick()
    assert(S.job.phase=='loading');state.rows={};tick(1);assert(not S.job)
    FACTS[80001].loading=false
    near(FP.GetPrice(80001,nil,'output').unit,900)
end)

test('complete search metadata is retried locally without another server query',function()
    fixture();local available=false;local requests=0
    C_AuctionHouse.SendSearchQuery=function() requests=requests+1 end
    C_AuctionHouse.HasFullItemSearchResults=function() return true end
    C_AuctionHouse.GetNumItemSearchResults=function() return 1 end
    C_AuctionHouse.GetItemSearchResultInfo=function() if available then return {quantity=1,buyoutAmount=50} end end
    save(80001,900);assert(FP.StartTargetScan('recipes',nil,{targets={{key=key(80001),itemID=80001}}}))
    FP.SearchEvent(key(80001),false);assert(S.job.readRetry);near(FP.GetPrice(80001,nil,'output').unit,900)
    available=true;tick(.3);near(S.job.done,1);near(requests,1);near(FP.GetPrice(80001,nil,'output').unit,50)
end)

test('paged search progress renews its wait and duplicate page events do not resend',function()
    fixture();local count=1;local more=0
    C_AuctionHouse.HasFullCommoditySearchResults=function() return false end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return count end
    C_AuctionHouse.RequestMoreCommoditySearchResults=function() more=more+1;return false end
    assert(FP.StartTargetScan('recipes',nil,{targets={{key=key(80001),itemID=80001}}}))
    FP.SearchEvent(80001,true);tick(19);near(more,1);FP.SearchEvent(80001,true);tick(.7);near(more,1)
    count=2;FP.SearchEvent(80001,true);tick(1);near(more,2);assert(S.job.current)
    tick(21);near(S.job.failures,1)
end)

test('searches remain paced and respect server busy signals at the faster interval',function()
    fixture();local calls=0
    C_AuctionHouse.SendSearchQuery=function() calls=calls+1 end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 0 end
    assert(FP.StartTargetScan('recipes',nil,{targets={{key=key(80001),itemID=80001},{key=key(80002),itemID=80002}}}))
    FP.SearchEvent(80001,true);tick(.64);near(calls,1)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end;tick(.1);near(calls,1)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end;tick(.01);near(calls,2)
end)

test('recipe browsing invalidates a timed-out full scan before sending its query',function()
    fixture();sent();tick(31)
    local refresh,foreign=FP.RefreshProfessions,FP.ForeignProfessionOpen
    FP.RefreshProfessions=function() return true end;FP.ForeignProfessionOpen=function() return false end
    C_AuctionHouse.SendBrowseQuery=function() end;C_AuctionHouse.HasFullBrowseResults=function() return false end
    assert(FP.StartRecipeMarketScan());assert(S.job.kind=='recipeBrowse' and not S.lateFull)
    FP.ReplicateEvent();assert(not FP.market.lastFullScan)
    FP.RefreshProfessions,FP.ForeignProfessionOpen=refresh,foreign
end)

test('repeated incomplete snapshot rows request their item data only once per retry interval',function()
    local rows={};for i=1,450 do rows[i]={id=80001,buyout=50} end
    local state=fixture(rows);FACTS[80001].loading=true;sent();FP.ReplicateEvent();tick();tick();tick();near(state.loads,1)
    FACTS[80001].loading=false
    for _=1,4 do tick(1) end
    assert(not S.job);near(FP.GetPrice(80001,nil,'output').quantity,450)
end)

test('missing target keys do not repeatedly request metadata on every frame',function()
    local state=fixture();local original=FP.ItemKey;local reads=0
    FP.ItemKey=function() reads=reads+1;return nil end
    assert(FP.StartTargetScan('recipes',nil,{targets={{itemID=80001}}}));near(reads,1)
    for _=1,20 do tick(.01) end;near(reads,1);near(state.loads,1)
    tick(.31);near(reads,2);near(state.loads,2)
    FP.ItemKey=original
end)

test('recipe browsing yields metadata resolution when its frame budget is used',function()
    fixture();local read=FP.ReadRecipeItem;local calls,profile=0,0
    FP.ReadRecipeItem=function() calls=calls+1;return {},'ready' end
    debugprofilestop=function() profile=profile+2.1;return profile end
    local job={kind='recipeBrowse',phase='resolve',started=CLOCK,resolveDeadline=CLOCK+25,cursor=1,items={1,2,3,4},pending={}}
    S.job=job;FP.ScanTick();near(calls,1);near(job.cursor,2)
    FP.ReadRecipeItem=read;debugprofilestop=originalProfile
end)

debugprofilestop=originalProfile
FP.CancelScan();if FP.frame then FP.frame:Hide() end
