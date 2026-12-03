local oldAPI,oldInfo,oldRequest=FP.Copy(C_AuctionHouse),C_Item.GetItemInfo,C_Item.RequestLoadItemDataByID
local oldMoney,oldName,oldCombat=GetMoney,UnitFullName,InCombatLockdown
local oldFind,oldShow,oldProfile=StaticPopup_FindVisible,StaticPopup_Show,debugprofilestop
local S=FP.scanner

local function cleanup()
    FP.StopDealBuy();if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end
    FP.CancelScan();FP.lastBuySearch=nil
    for _,which in ipairs({'BUYOUT_AUCTION','BID_AUCTION'}) do
        local popup=FP.Call(StaticPopup_FindVisible,which);if popup then popup:Hide() end
    end
end

test('browsing and clicking native item and commodity results retain background progress without timeouts',function()
    for _,commodity in ipairs({false,true}) do
        local s=ScanDurabilityFixture();local job=s.targets();s.reply(80001);s.tick()
        FACTS[99]={gear=not commodity};assert(FP.FindOnAH(99,2))
        FP.ScanForegroundEvent('item',commodity and 99 or key(99),commodity);s.tick()
        local requests=#s.sent
        for _=1,4 do CLOCK=CLOCK+70;FP.ScanTick() end
        assert(S.job==job and job.external);near(job.done,1);near(job.failures,0);near(#s.sent,requests)
        assert(AuctionHouseFrame.selection.itemKey.itemID==99)
        AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick()
        assert(not job.external and job.sent);near(job.current.itemID,80002)
        s.reply(80002);s.tick();s.reply(80003);s.tick();assert(job.completed);near(job.done,3)
        cleanup()
    end
end)

test('typing in the native search box gives the player priority before a background query is sent',function()
    local s=ScanDurabilityFixture();local ah=AuctionHouseFrame
    ah.SearchBar=CreateFrame('Frame',nil,ah);ah.SearchBar.SearchBox=CreateFrame('EditBox',nil,ah.SearchBar)
    ah.SearchBar.SearchBox:SetFocus();local job=s.targets();near(#s.sent,0)
    CLOCK=CLOCK+180;FP.ScanTick();near(#s.sent,0);assert(S.job==job and job.external)
    ah.SearchBar.SearchBox:ClearFocus();AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick()
    near(#s.sent,1);assert(not job.external and job.sent);near(job.failures,0);cleanup()
end)

test('native buyout confirmations keep target scans paused until the player returns to the addon',function()
    local s=ScanDurabilityFixture();local job=s.targets()
    local popup=CreateFrame('Frame',nil,UIParent)
    local saved=StaticPopup_FindVisible
    StaticPopup_FindVisible=function(which) return which=='BUYOUT_AUCTION' and popup:IsShown() and popup or nil end
    local requests=#s.sent;CLOCK=CLOCK+90;FP.ScanTick();assert(job.external);near(#s.sent,requests)
    s.reply(80001);near(job.done,0);popup:Hide();StaticPopup_FindVisible=saved
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick();s.reply(80001);near(job.done,1);near(job.failures,0)
    cleanup()
end)

local function respondPurchase(s)
    for _=1,15 do
        local scan=FP.ActiveSearchScan()
        if not scan or scan.purpose~='dealBuy' then break end
        if scan.current and scan.sent then
            local k=scan.current.key;FP.SearchEvent(k.itemID==90001 and k or k.itemID,k.itemID~=90001)
        end
        s.tick(.7)
    end
    FP.DealBuyTick()
end

test('normal Buy quantity runs its price check beside a recipe scan and resumes only the unfinished ingredient',function()
    local s=AuctionBuyFixture();local ok,background=FP.StartTargetScan('recipes',nil,
        {targets={{itemID=10940,key=key(10940)},{itemID=10939,key=key(10939)}}})
    assert(ok);s.tick();FP.SearchEvent(10940,true);s.tick();near(background.done,1)
    FP.RefreshAuctionBuyControls();assert(s.controls.buy.enabled and not s.controls.scan.enabled)
    s.controls.quantity:SetText('1');Click(s.controls.buy)
    assert(S.job==background and S.purchaseJob and background.purchaseHold)
    respondPurchase(s);local buy=FP.dealBuy;assert(buy.phase=='ready')
    Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown());local requests=#s.counts
    s.tick(110);near(#s.counts,requests);near(background.failures,0);assert(S.job==background)
    s.accept();s.ack(101);near(buy.done,1);near(buy.spent,600);s.tick();assert(background.external)
    AuctionHouseFrame:SetDisplayMode(FP.recipeMode);s.tick()
    assert(not background.purchaseHold and not background.external and background.sent)
    near(background.done,1);near(background.current.itemID,10939)
    FP.SearchEvent(10939,true);s.tick();assert(background.completed);near(background.done,2);cleanup()
end)

test('cached Buy quantity confirmation also holds the background queue without an extra query or click',function()
    local s=AuctionBuyFixture();local ok,background=FP.StartTargetScan('recipes',nil,
        {targets={{itemID=10940,key=key(10940)}}});assert(ok)
    FP.SearchEvent(s.key,false);local requests=#s.counts
    s.controls.quantity:SetText('1');Click(s.controls.buy)
    assert(S.job==background and background.purchaseHold and not S.purchaseJob)
    assert(FP.dealBuy.phase=='confirming' and s.popup:IsShown());near(#s.counts,requests);near(#s.buys,0)
    s.accept();s.ack(101);near(FP.dealBuy.done,1);cleanup()
end)

test('ordinary quantity purchases and native browsing leave full snapshot processing running',function()
    NewAH();FP.ahAttached=nil;local s=ConcurrentDealBuyFixture('disenchant');s.begin()
    FP.AttachAuctionUI();assert(FP.FindOnAH(90001,1,s.key));local cursor=s.background.cursor
    s.tick();assert(s.background.cursor>cursor)
    assert(FP.StartAuctionItemBuy(s.key,1));s.respond();assert(FP.dealBuy.phase=='ready')
    cursor=s.background.cursor;Click(FP.dealBuyFrame.buy);s.tick();assert(s.background.cursor>cursor)
    assert(s.popup:IsShown());s.accept();s.ack(101);near(FP.dealBuy.done,1)
    s.finishScan();assert(s.background.completed);s.cleanup()
end)

test('shopping search and Next step remain usable during an active price scan',function()
    local f=ShoppingLayoutFixture();assert(FP.StartTargetScan('recipes'));local scan=S.job
    FP.Refresh();assert(f.searchNext.enabled)
    Click(f.searchNext);assert(S.job==scan and scan.external and AuctionHouseFrame.selection)
    cleanup()
    WorkflowFixture();assert(FP.StartTargetScan('recipes'));scan=S.job
    local step=FP.WorkflowState();assert(step.stage=='Buy' and step.enabled)
    assert(FP.WorkflowAction(step));assert(S.job==scan and scan.external and AuctionHouseFrame.selection)
    cleanup()
end)

test('bulk cancellations pause target requests without discarding scan progress',function()
    local state=CancelBatchFixture();state.searches=0
    C_AuctionHouse.SendSearchQuery=function() state.searches=state.searches+1 end
    C_AuctionHouse.HasSearchResults=function() return false end
    S.hooked=nil;FP.ScannerHooks()
    local ok,scan=FP.StartTargetScan('recipes',nil,
        {targets={{itemID=101,key=key(101)}}});assert(ok)
    near(scan.failures,0)
    assert(FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1])));assert(S.job==scan)
    CLOCK=CLOCK+90;FP.ScanTick();assert(S.job==scan and scan.external);near(scan.failures,0)
    FP.StopCancelBatch();AuctionHouseFrame:SetDisplayMode(FP.recipeMode);CLOCK=CLOCK+1;FP.ScanTick()
    assert(S.job==scan and not scan.external);near(scan.failures,0);cleanup()
end)

C_AuctionHouse=oldAPI;C_Item.GetItemInfo,C_Item.RequestLoadItemDataByID=oldInfo,oldRequest
GetMoney,UnitFullName,InCombatLockdown=oldMoney,oldName,oldCombat
StaticPopup_FindVisible,StaticPopup_Show,debugprofilestop=oldFind,oldShow,oldProfile
S.hooked=nil;FP.ScannerHooks();if AuctionHouseFrame then AuctionHouseFrame:Hide() end
