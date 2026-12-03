local originalAPI,originalInfo=FP.Copy(C_AuctionHouse),C_Item.GetItemInfo
local originalMoney,originalFullName,originalRequest=GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID
local S=FP.scanner
local function bar() return AuctionHouseFrame.ForeverProfitScanProgress end
local function redraw() CLOCK=CLOCK+.11;FP.RefreshAuctionScanProgress() end

test('scan percentages count finished targets including failures instead of the item being requested',function()
    local s=ScanDurabilityFixture();local job=s.targets();redraw()
    near(job.index,1);near(bar().fraction,0);assert(bar().label:GetText():find('0 / 3 items (0%)',1,true))
    s.reply(80001);redraw();near(bar().fraction,1/3)
    job.failures=1;redraw();near(bar().fraction,2/3)
    assert(bar().label:GetText():find('1 unavailable',1,true));FP.CancelScan()
end)

test('full progress counts resolved listings and does not finish while metadata remains missing',function()
    local job={kind='full',phase='reading',count=1000,cursor=200,pending={1,2},attempt={}}
    local text,value=FP.ScanProgress(job);near(value,.198);assert(text:find('198 / 1000',1,true))
    job.phase,job.cursor,job.retryCursor,job.nextPending='loading',1000,2,{}
    text,value=FP.ScanProgress(job);near(value,.999);assert(text:find('loading item data',1,true))
    job.completed,job.attempt.unresolved=true,1
    local role;text,value,role=FP.ScanProgress(job,true)
    near(value,.999);assert(role=='warning' and text:find('1 listings unresolved',1,true))
end)

test('unknown server and discovery totals use waiting text instead of invented percentages',function()
    ScanDurabilityFixture();assert(TestSendFullScan());redraw()
    assert(bar().indeterminate and bar().fraction==nil and not bar().label:GetText():find('%%'))
    local offset=bar().offset;redraw();assert(bar().offset~=offset)
    CLOCK=CLOCK+31;FP.ScanTick();redraw();assert(bar():IsVisible() and bar().label:GetText():find('late server reply',1,true))
    FP.CancelScan()
    local text,value=FP.ScanProgress({kind='recipeBrowse',phase='waiting',items={1,2}})
    assert(value==nil and text:find('2 found',1,true))
    text,value=FP.ScanProgress({kind='recipeBrowse',phase='resolve',items={1,2},cursor=3,pending={[2]=true}})
    assert(value==nil and text:find('loading recipe data',1,true))
end)

test('one shared progress bar stays visible through every AH tab and follows the parent scale',function()
    local s=ScanDurabilityFixture();local job=s.targets();s.reply(80001);redraw();local shared=bar()
    for _,mode in ipairs({FP.recipeMode,FP.shoppingMode,FP.sellingMode,FP.vendorDealsMode,FP.disenchantDealsMode,FP.recipeMarketMode,
        AuctionHouseFrameDisplayMode.Buy,AuctionHouseFrameDisplayMode.ItemSell,AuctionHouseFrameDisplayMode.Auctions}) do
        AuctionHouseFrame:SetDisplayMode(mode);redraw()
        assert(bar()==shared and shared:IsVisible() and S.job==job);near(shared.fraction,1/3)
    end
    assert(FP.FindOnAH(80001,1));redraw();assert(shared:IsVisible())
    FACTS[80002]={gear=true};assert(FP.FindOnAH(80002,1));redraw();assert(shared:IsVisible())
    AuctionHouseFrame:SetPoint('TOPLEFT',100,-100);AuctionHouseFrame:SetScale(.75)
    near(shared:GetEffectiveScale(),AuctionHouseFrame:GetEffectiveScale())
    local r,p=FP.FrameBounds(shared),FP.FrameBounds(AuctionHouseFrame)
    assert(r.x>p.x and r.x+r.w<p.x+p.w and r.y>=p.y and r.y+r.h<p.y+24*.75)
    near(#AuctionHouseFrame.Tabs,9);FP.AttachAuctionUI();assert(bar()==shared);FP.CancelScan()
end)

test('yielding a recipe scan preserves the displayed percentage and resumes its progress',function()
    local s=ScanDurabilityFixture();local job=s.targets();s.reply(80001);s.tick();redraw()
    C_AuctionHouse.SendSearchQuery(key(99),{},false);redraw()
    assert(bar().role=='warning' and bar().label:GetText():find('paused for auction controls',1,true));near(bar().fraction,1/3)
    s.reply(99);s.tick();redraw();assert(bar().role=='warning');near(bar().fraction,1/3)
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick();redraw();assert(bar().role=='price');near(bar().fraction,1/3)
    s.reply(80002);s.tick();redraw();near(bar().fraction,2/3);FP.CancelScan()
end)

test('completion and cancellation show briefly then restore the header without retaining scan data',function()
    local s=ScanDurabilityFixture();s.targets()
    for id=80001,80003 do s.reply(id);s.tick() end
    redraw();assert(bar().role=='positive' and bar():IsVisible() and not bar().job);near(bar().fraction,1)
    assert(bar().label:GetText():find('complete',1,true));CLOCK=CLOCK+6;redraw();assert(not bar():IsShown())
    s.targets();FP.CancelScan();redraw();assert(bar().label:GetText():find('stopped',1,true) and not bar().job)
    CLOCK=CLOCK+6;redraw();assert(not bar():IsShown())
    assert(TestSendFullScan());FP.ReplicateEvent();s.tick();redraw()
    assert(bar().role=='positive' and bar().label:GetText():find('Full AH scan complete',1,true))
end)

test('closing the AH clears progress and reopening cannot display or restart the old scan',function()
    local s=ScanDurabilityFixture();redraw();assert(not bar():IsShown());s.targets();redraw();assert(bar():IsShown())
    AuctionHouseFrame:Hide();assert(not S.job and not bar():IsShown() and not bar().job)
    FP.ahOpen=true;AuctionHouseFrame:Show();redraw();assert(not bar():IsShown() and not S.job)
end)

test('progress refresh is throttled and never fetches prices or redraws the other UI panels',function()
    local s=ScanDurabilityFixture();s.targets();redraw()
    local refresh,facts,read=FP.Refresh,FP.ItemFacts,FP.ReadSearchResults
    FP.Refresh=function() error('Progress caused a full redraw') end
    FP.ItemFacts=function() error('Progress fetched item data') end
    FP.ReadSearchResults=function() error('Progress read auctions') end
    local updates,setText=0,bar().label.SetText
    bar().label.SetText=function(self,text) updates=updates+1;setText(self,text) end
    for _=1,50 do FP.RefreshAuctionScanProgress() end;near(updates,0)
    S.job.done=1;redraw();near(updates,1);near(bar().fraction,1/3)
    assert(not bar():GetScript('OnUpdate'))
    FP.Refresh,FP.ItemFacts,FP.ReadSearchResults=refresh,facts,read;FP.CancelScan()
end)

C_AuctionHouse=originalAPI;C_Item.GetItemInfo=originalInfo
GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID=originalMoney,originalFullName,originalRequest
S.job,S.lateFull,S.hooked=nil,nil,nil;FP.ScannerHooks()
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
