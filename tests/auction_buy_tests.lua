local originalMoney, originalCombat = GetMoney, InCombatLockdown
local originalFind, originalShow = StaticPopup_FindVisible, StaticPopup_Show
local originalAPI = FP.Copy(C_AuctionHouse)

local function offer(id, price, quantity, suffix)
    return {auctionID=id, buyoutAmount=price, quantity=quantity or 1, itemKey=key(90001,20,suffix),
        itemLink='item:90001:0:0:0:0:0:'..(suffix or 0), containsOwnerItem=false, containsAccountItem=false}
end

function AuctionBuyFixture(rows)
    FP.dealBuy=nil;NewAH();FP.ahAttached=nil
    local s=DealBuyFixture(rows or {offer(101,600),offer(102,700),offer(103,800)})
    -- A bag, not an enchanting/vendor opportunity, with no learned recipe.
    FACTS[90001]={name='Green Silk Pack',class=1,level=20,sell=50,gear=true}
    FP.db.recipes={};FP.market.vendorDeals={rows={},keys={},checked={},missing={}};FP.market.disenchantDeals.groups={}
    FP.scanner.hooked=nil;FP.ScannerHooks();FP.AttachAuctionUI()
    AuctionHouseFrame:SelectBrowseResult({itemKey=s.key,minPrice=600})
    s.frame=AuctionHouseFrame.ItemBuyFrame;s.controls=s.frame.ForeverProfitActions
    function s.start(quantity)
        s.controls.quantity:SetText(tostring(quantity or 3));FP.RefreshAuctionBuyControls()
        Click(s.controls.buy);assert(FP.dealBuy and FP.dealBuy.mode=='item');s.responses()
        return FP.dealBuy
    end
    return s
end

test('native listing controls attach once and leave commodity quantity controls intact',function()
    local s=AuctionBuyFixture();local c=s.controls;local frames=#FRAMES
    assert(c.scan:IsVisible() and c.buy:IsVisible());near(#AuctionHouseFrame.Tabs,9)
    FP.AttachAuctionBuyControls();near(#FRAMES,frames)
    AuctionHouseFrame:SelectBrowseResult({itemKey=key(10940),minPrice=100})
    local commodity=AuctionHouseFrame.CommoditiesBuyFrame
    assert(commodity.ForeverProfitActions.scan:IsVisible() and not commodity.ForeverProfitActions.buy)
    assert(not c:IsVisible());assert(commodity.BuyDisplay.QuantityInput)
end)

test('manual Scan item refreshes exactly the viewed individual item without reopening its page',function()
    local s=AuctionBuyFixture();local nativeRequests=AuctionHouseFrame.searchRequests
    Click(s.controls.scan);local scan=FP.scanner.job
    assert(scan.purpose=='manualItem');near(#scan.targets,1);assert(not s.controls.scan.enabled)
    s.responses();FP.RefreshAuctionBuyControls()
    near(#s.counts,1);near(s.counts[1],90001);near(AuctionHouseFrame.searchRequests,nativeRequests)
    local price=FP.GetPrice(90001,nil,'output');near(price.unit,600);near(price.quantity,3)
    assert(s.frame:IsVisible() and s.controls.scan:GetText()=='Scan saved');near(#s.buys,0)
end)

test('manual Scan item uses exact suffix and pet keys rather than a base item name',function()
    local s=AuctionBuyFixture({offer(101,600,1,7)})
    s.key=key(90001,20,7);s.key.battlePetSpeciesID=42;s.listings[1].itemKey=s.key
    s.frame:SetItemKey(s.key);Click(s.controls.scan)
    assert(FP.KeyString(FP.scanner.job.targets[1].key)==FP.KeyString(s.key))
    s.responses();assert(FP.SharedObservation(FP.KeyString(s.key)).complete)
end)

test('manual Scan item supports commodity prices without changing the native requested quantity',function()
    local s=AuctionBuyFixture()
    AuctionHouseFrame:SelectBrowseResult({itemKey=key(10940),minPrice=100})
    AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged,5)
    local frame=AuctionHouseFrame.CommoditiesBuyFrame
    Click(frame.ForeverProfitActions.scan);s.responses()
    near(#s.counts,1);near(s.counts[1],10940);near(FP.GetPrice(10940,nil,'output').unit,100)
    near(frame.BuyDisplay:GetQuantitySelected(),5);near(#s.buys,0)
end)

test('manual item scans wait for all pages before replacing saved prices',function()
    local s=AuctionBuyFixture();Click(s.controls.scan);s.responses()
    s.listings={offer(104,500)};s.full=false
    Click(s.controls.scan);local scan=FP.scanner.job;s.responses()
    assert(FP.scanner.job==scan);near(FP.GetPrice(90001,nil,'output').unit,600);assert(s.more>0)
    s.full=true;s.responses();near(FP.GetPrice(90001,nil,'output').unit,500)
    near(scan.failures,0)
end)

test('timed out manual scans keep prior prices and expose a retry',function()
    local s=AuctionBuyFixture();Click(s.controls.scan);s.responses()
    Click(s.controls.scan);s.tick();s.tick(21);s.tick();FP.RefreshAuctionBuyControls()
    assert(not FP.scanner.job and s.controls.scan.enabled and s.controls.scan:GetText()=='Retry scan')
    near(FP.GetPrice(90001,nil,'output').unit,600);near(#s.buys,0)
end)

test('item scan respects throttle and cannot replace another active scan',function()
    local s=AuctionBuyFixture();s.ready=false;Click(s.controls.scan);local scan=FP.scanner.job
    for _=1,3 do s.tick() end;near(#s.counts,0)
    assert(not FP.ScanViewedAuctionItem(s.frame));assert(FP.scanner.job==scan)
    s.ready=true;s.tick();s.responses();near(#s.counts,1)
end)

test('normal quantity buying accepts bags above vendor and DE values without scanning enchanting mats',function()
    local s=AuctionBuyFixture();local job=s.start(3)
    assert(job.phase=='ready');near(job.plan.quantity,3);near(job.plan.cost,2100)
    near(#s.counts,1);near(s.counts[1],90001);near(#s.buys,0)
    assert(FP.dealBuyFrame.title:GetText()=='Buy quantity')
    assert(not FP.dealBuyFrame.totals:GetText():find('profit',1,true))
    for _=1,4 do s.tick() end;near(#s.buys,0)
end)

test('normal quantity buying confirms each cheapest auction and stops at the requested item count',function()
    local s=AuctionBuyFixture({offer(101,800),offer(102,600),offer(103,700)})
    local job=s.start(2);near(job.plan.cost,1300)
    Click(FP.dealBuyFrame.buy);near(#s.buys,0);assert(s.popup:IsShown())
    s.accept();near(s.buys[1].id,102);s.ack(102);s.tick()
    near(job.done,1);near(#s.buys,1)
    s.buy();near(s.buys[2].id,103);s.ack(103);s.tick()
    near(job.done,2);near(job.spent,1300);near(FP.IncomingPurchase(90001),2)
    assert(job.phase=='complete' and not FP.dealBuyFrame.buy.enabled);near(#s.buys,2)
end)

test('normal buying waits for conflicting rows then excludes own bid-only and other-variant listings',function()
    local rows={offer(1,100),offer(2,50),offer(3,1,1,7),offer(4,0),offer(5,10),offer(5,20),offer(6,700),offer(7,1)}
    rows[1].containsOwnerItem=true;rows[2].containsAccountItem=true;rows[8].containsAccountItem=nil
    local s=AuctionBuyFixture(rows);local job=s.start(5)
    assert(not job.plan and job.phase=='scanning');near(#s.buys,0)
    table.remove(s.listings,6);table.remove(s.listings,5);s.responses()
    near(job.plan.quantity,1);near(job.plan.cost,700);near(job.plan.items[1].auctionID,6)
end)

test('quantity buying respects whole stacks and available gold without overbuying',function()
    local s=AuctionBuyFixture({offer(1,20,2),offer(2,36,3),offer(3,100,5)})
    s.balance=55;local job=s.start(5)
    near(job.plan.quantity,3);near(job.plan.cost,36)
    s.buy();s.ack(2);s.tick();near(job.done,3);assert(job.phase=='paused');near(job.spent,36)
    near(#s.buys,1)
end)

test('a changed normal buyout price requires reviewing the updated cost before confirmation',function()
    local s=AuctionBuyFixture();local job=s.start(2)
    s.listings[1].buyoutAmount=650
    Click(FP.dealBuyFrame.buy);assert(not s.popup);near(#s.buys,0);near(job.plan.cost,1350)
    Click(FP.dealBuyFrame.buy);assert(s.popup and s.popup.data.buyout==650);near(#s.buys,0)
end)

test('invalid quantities and commodity keys cannot start individual-auction batches',function()
    local s=AuctionBuyFixture()
    for _,q in ipairs({'',0,-1,1.5,201,'abc'}) do
        s.controls.quantity:SetText(tostring(q));FP.RefreshAuctionBuyControls()
        assert(not s.controls.buy.enabled and not FP.StartAuctionItemBuy(s.key,q))
    end
    assert(not FP.StartAuctionItemBuy(key(10940),5));assert(not FP.dealBuy);near(#s.buys,0)
end)

test('Find on AH carries shopping quantity to noncommodity controls and editing survives refresh',function()
    local s=AuctionBuyFixture();assert(FP.FindOnAH(90001,5,s.key))
    near(tonumber(s.controls.quantity:GetText()),5)
    s.controls.quantity:SetText('7');FP.Refresh();near(tonumber(s.controls.quantity:GetText()),7)
    s.frame:SetItemKey(key(90001,20,7));near(tonumber(s.controls.quantity:GetText()),1)
end)

test('changing the item or leaving its listing page stops a pending quantity helper',function()
    local s=AuctionBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    s.frame:SetItemKey(key(90001,20,7));assert(job.phase=='stopped' and not s.popup:IsShown());near(#s.buys,0)
    s=AuctionBuyFixture();job=s.start(2)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    assert(job.phase=='stopped');near(#s.buys,0);assert(not s.controls:IsVisible())
end)

test('normal buying can price items beside a late full response but still respects combat',function()
    local s=AuctionBuyFixture();FP.scanner.lateFull={sentAt=CLOCK-30,expires=CLOCK+20}
    local late=FP.scanner.lateFull
    assert(FP.StartAuctionItemBuy(s.key,2));assert(FP.scanner.purchaseJob and FP.scanner.lateFull==late)
    assert(not FP.ScanViewedAuctionItem(s.frame));FP.StopDealBuy()
    FP.scanner.lateFull=nil;InCombatLockdown=function() return true end
    assert(not FP.StartAuctionItemBuy(s.key,2));assert(not FP.ScanViewedAuctionItem(s.frame));near(#s.buys,0)
    InCombatLockdown=originalCombat
end)

FP.dealBuy=nil;FP.dealBuyAttempts=nil
if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end
GetMoney,InCombatLockdown,StaticPopup_FindVisible,StaticPopup_Show=originalMoney,originalCombat,originalFind,originalShow
C_AuctionHouse=originalAPI;FP.scanner.hooked=nil;FP.ScannerHooks()
