local originalAPI,originalInfo=FP.Copy(C_AuctionHouse),C_Item.GetItemInfo
local originalMoney,originalFullName,originalRequest=GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID
local originalProfile,originalTime=debugprofilestop,time
local S=FP.scanner
local function tick(seconds)
    seconds=seconds or .1;CLOCK=CLOCK+seconds;NOW=NOW+seconds;FP.ScanTick()
end
local function fixture(rows) return ScanDurabilityFixture(rows) end
local function sent()
    assert(FP.StartFullScan());tick(1.1);assert(S.job.phase=='waiting');return S.job
end

test('full scan readiness observes traffic between ticks even if the API is ready at every poll',function()
    local s=fixture();assert(FP.StartFullScan());tick(.4)
    for _,event in ipairs({'AUCTION_HOUSE_THROTTLED_MESSAGE_SENT','AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED',
        'AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED','AUCTION_HOUSE_THROTTLED_SYSTEM_READY'}) do
        events.dispatch(nil,event)
    end
    tick(.8);near(s.requests,0);tick(.3);near(s.requests,0);tick(.9);near(s.requests,0)
    tick(.2);near(s.requests,1);assert(S.job.phase=='waiting')
    assert(FP.FullScanDiagnostic():find('AH traffic sent/queued/replies 1/1/1',1,true))
    FP.CancelScan()
end)

test('AH traffic acknowledgements cannot substitute for the full snapshot response',function()
    local s=fixture();save(80001,900);sent()
    for _=1,5 do
        events.dispatch(nil,'AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED')
        events.dispatch(nil,'AUCTION_HOUSE_THROTTLED_SYSTEM_READY');tick(10)
    end
    assert(S.lateFull and not S.job);near(s.requests,1)
    near(S.lateFull.attempt.responseEvents,0);near(FP.GetPrice(80001,nil,'output').unit,900)
    assert(not FP.market.lastFullScan)
end)

test('a slow full response remains pending after the former two-minute cutoff',function()
    local s=fixture();save(80001,900);local job=sent();tick(121)
    assert(S.lateFull==job and not S.job and job.passive)
    assert(not FP.FullScanActive() and FP.FullScanPending())
    assert(job.attempt.status=='waiting in background');near(s.requests,1)
    near(FP.GetPrice(80001,nil,'output').unit,900);assert(not FP.market.lastFullScan)
    assert(FP.ScanProgress(job):find('in background',1,true))
end)

test('a response after four minutes populates prices and deals without sending a second request',function()
    local s=fixture();local job=sent();tick(121);tick(119)
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');assert(S.job==job and FP.FullScanActive())
    tick();assert(not S.job and not S.lateFull and not S.fullFailure)
    near(s.requests,1);near(FP.GetPrice(80001,nil,'output').unit,50);near(#FP.VendorDealRows(),1)
    near(job.attempt.responseDelay,240);assert(job.attempt.status=='complete')
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');near(s.requests,1)
end)

test('late recovery accepts a confirmed response near the end of its bounded window',function()
    local s=fixture();sent();tick(899);assert(S.lateFull and FP.FullScanPending())
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick()
    assert(FP.market.lastFullScan and not S.lateFull);near(s.requests,1)
end)

test('an expired response is rejected even if no tick ran to expire the passive job first',function()
    local s=fixture();save(80001,900);sent();tick(121)
    CLOCK=CLOCK+780;NOW=NOW+780;events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE')
    assert(not S.job);near(FP.GetPrice(80001,nil,'output').unit,900);assert(not FP.market.lastFullScan)
    tick();assert(not S.lateFull and not FP.FullScanPending());near(s.requests,1)
    assert(FP.FullScanDiagnostic():find('no server response',1,true))
end)

test('a populated or changed replicate buffer without its event never becomes a fresh quote',function()
    local s=fixture();save(80001,900);local job=sent()
    s.rows={{id=80001,buyout=1},{id=80001,buyout=2}};tick(121)
    near(job.attempt.bufferBefore,1);near(job.attempt.bufferAfter,2)
    near(FP.GetPrice(80001,nil,'output').unit,900);assert(not FP.market.lastFullScan)
    tick(780);assert(not S.lateFull and not FP.market.lastFullScan);near(s.requests,1)
end)

test('automatic target scans cannot silently discard a pending late full response',function()
    local s=fixture();local job=sent();tick(121)
    assert(not FP.StartTargetScan('recipes',nil,{automatic=true,targets={{key=key(80001),itemID=80001}}}))
    assert(S.lateFull==job and not S.job);near(#s.sent,0)
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick();assert(FP.market.lastFullScan)
end)

test('a user-requested targeted scan can replace passive recovery and rejects the obsolete full reply',function()
    local s=fixture();save(80001,900);sent();tick(121)
    assert(FP.StartTargetScan('recipes',nil,{targets={{key=key(80001),itemID=80001}}}))
    local job=S.job;assert(job.kind=='targets' and not S.lateFull)
    assert(FP.FullScanDiagnostic():find('superseded',1,true))
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');assert(S.job==job and not FP.market.lastFullScan)
    s.reply(80001);tick();assert(not S.job);near(FP.GetPrice(80001,nil,'output').unit,50)
end)

test('native searches and newer prices survive a passive full response',function()
    local s=fixture();local job=sent();tick(121);s.tabs(job,true)
    C_AuctionHouse.SendSearchQuery(key(80001),{},false)
    save(80001,123);events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick()
    near(s.requests,1);near(FP.GetPrice(80001,nil,'output').unit,123);assert(FP.market.lastFullScan)
end)

test('Stop remains enabled during passive recovery while recipe scans become available',function()
    fixture();sent();tick(121)
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode);FP.Refresh()
    local recipes=AuctionHouseFrame.ForeverProfitRecipes
    assert(recipes.cancel.enabled and recipes.scan.enabled and not recipes.full.enabled)
    FP.OpenAuctionDeals('vendor');FP.RefreshVendorDealsUI()
    local vendor=AuctionHouseFrame.ForeverProfitDeals.vendor;assert(vendor.stop.enabled)
    CLOCK=CLOCK+.2;FP.RefreshAuctionScanProgress()
    local bar=AuctionHouseFrame.ForeverProfitScanProgress
    assert(bar:IsVisible() and bar.label:GetText():find('in background',1,true) and bar.fraction==nil)
    Click(vendor.stop);events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick()
    assert(not S.job and not S.lateFull and not FP.market.lastFullScan)
end)

test('closing the AH cancels passive recovery and reopening cannot revive its old response',function()
    fixture();save(80001,900);sent();tick(121)
    events.dispatch(nil,'AUCTION_HOUSE_CLOSED');assert(not S.lateFull)
    events.dispatch(nil,'AUCTION_HOUSE_SHOW');events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick()
    assert(not S.job and not FP.market.lastFullScan);near(FP.GetPrice(80001,nil,'output').unit,900)
end)

test('the full scan cooldown includes a safety margin for whole-second saved timestamps',function()
    local s=fixture();time=function() return math.floor(NOW) end
    local job=sent();local at=job.attempt.sent;FP.CancelScan()
    NOW=at+900.1;near(FP.FullScanWait(),5);assert(not FP.StartFullScan())
    NOW=at+904.9;near(FP.FullScanWait(),1);assert(not FP.StartFullScan());near(s.requests,1)
    NOW=at+905.1;CLOCK=job.sentAt+905.1
    near(FP.FullScanWait(),0);assert(FP.StartFullScan());tick(1.1);near(s.requests,2)
    time=originalTime;FP.CancelScan()
end)

test('large snapshot reads finish across long frame gaps without discarding completed work',function()
    local rows={};for i=1,650 do rows[i]={id=80001,buyout=50} end
    local s=fixture(rows);debugprofilestop=nil;save(80001,900);sent()
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE')
    for i=1,3 do
        tick(60);assert(S.job and S.job.cursor==i*200);near(FP.GetPrice(80001,nil,'output').unit,900)
    end
    tick(60);assert(not S.job);near(s.requests,1);near(FP.GetPrice(80001,nil,'output').quantity,650)
    debugprofilestop=originalProfile
end)

test('long-running reads still reject a replaced snapshot and preserve existing prices',function()
    local rows={};for i=1,650 do rows[i]={id=80001,buyout=50} end
    local s=fixture(rows);debugprofilestop=nil;save(80001,900);sent()
    events.dispatch(nil,'REPLICATE_ITEM_LIST_UPDATE');tick(130);assert(S.job and S.job.cursor==200)
    s.rows={};tick();assert(not S.job and not FP.market.lastFullScan);near(FP.GetPrice(80001,nil,'output').unit,900)
    debugprofilestop=originalProfile
end)

C_AuctionHouse=originalAPI;C_Item.GetItemInfo=originalInfo
GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID=originalMoney,originalFullName,originalRequest
debugprofilestop,time=originalProfile,originalTime
S.job,S.lateFull,S.hooked,S.lastAuctionActivity=nil,nil,nil,nil;FP.ScannerHooks()
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
