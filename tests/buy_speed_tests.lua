local originalAPI, originalMoney, originalCombat = FP.Copy(C_AuctionHouse), GetMoney, InCombatLockdown
local originalFind, originalShow, originalDetailed = StaticPopup_FindVisible, StaticPopup_Show, C_Item.GetDetailedItemLevelInfo
local originalTooltip, originalNoDE = C_TooltipInfo, ITEM_DISENCHANT_NOT_DISENCHANTABLE

local function recent(s)
    FP.SearchEvent(s.commodity and s.key.itemID or s.key,s.commodity==true)
    assert(FP.lastBuySearch and FP.lastBuySearch.identity==s.identity)
end
local function stop()
    FP.StopDealBuy();if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end
    FP.CancelScan();FP.lastBuySearch=nil
end

test('a Buy quantity click reuses current complete listings and opens only the native confirmation',function()
    local s=AuctionBuyFixture();recent(s)
    s.controls.quantity:SetText('2');Click(s.controls.buy)
    assert(FP.dealBuy.phase=='confirming' and s.popup:IsShown());near(#s.counts,0);near(#s.buys,0)
    near(s.popup.data.auctionID,101);near(s.popup.data.buyout,600)
    for _=1,5 do s.tick(.1) end;near(#s.buys,0)
    s.accept();near(#s.buys,1);s.ack(101);near(FP.dealBuy.done,1)
    assert(FP.dealBuyFrame.buy.enabled);near(#s.buys,1);stop()
end)

test('a cold Buy click prepares prices but never opens or accepts a confirmation from a response',function()
    local s=AuctionBuyFixture();s.controls.quantity:SetText('2');Click(s.controls.buy)
    assert(FP.dealBuy.phase=='scanning' and not s.popup)
    s.responses();assert(FP.dealBuy.phase=='ready' and not s.popup);near(#s.counts,1);near(#s.buys,0)
    for _=1,5 do s.tick(.1) end;assert(not s.popup);near(#s.buys,0)
    Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown());near(#s.buys,0);stop()
end)

test('vendor and disenchant deal buttons skip the helper click after a recent matching check',function()
    for _,mode in ipairs({'vendor','disenchant'}) do
        local s=mode=='vendor' and VendorBuyFixture(false) or DealBuyFixture()
        recent(s);FP.Navigate('deals',mode)
        local host=AuctionHouseFrame.ForeverProfitDeals
        local f=host and (mode=='vendor' and host.vendor or host.disenchant) or
            (mode=='vendor' and FP.frame.deals or FP.frame.disenchantDeals)
        f.buyQuantity:SetText('2');Click(f.buy)
        assert(FP.dealBuy.mode==mode and FP.dealBuy.phase=='confirming' and s.popup:IsShown())
        near(#s.counts,0);near(#s.buys,0);stop()
    end
end)

test('recent vendor commodity results still need a server quote and a native confirmation click',function()
    local s=VendorBuyFixture(true);recent(s)
    assert(FP.StartDealBuy(s.identity,5,'vendor',true));near(#s.counts,0)
    assert(s.commodityPopup:IsShown());near(s.quoteRequests,1);near(s.commodityPopup.quantity,5);near(#s.buys,0)
    s.tick(.1);near(#s.buys,0);s.acceptCommodity();near(#s.buys,1)
    s.ackCommodity();near(FP.dealBuy.done,5);near(FP.dealBuy.spent,650);stop()
end)

test('quick vendor buying rejects a higher commodity quote before it can be accepted',function()
    local s=VendorBuyFixture(true);recent(s);s.overrideQuote=700
    FP.StartDealBuy(s.identity,5,'vendor',true)
    assert(FP.dealBuy.phase=='paused' and not FP.dealBuy.pending and not s.commodityPopup:IsShown())
    near(#s.buys,0);stop()
end)

test('saved full scan prices alone never qualify for immediate purchase confirmation',function()
    local s=DealBuyFixture();assert(FP.SharedObservation(s.identity))
    assert(FP.StartDealBuy(s.identity,1,'disenchant',true));assert(FP.dealBuy.phase=='scanning' and not s.popup)
    s.responses();assert(FP.dealBuy.phase=='ready' and not s.popup);near(#s.counts,1);near(#s.buys,0);stop()
end)

test('recent item reuse rejects expired wrong-visit replaced-market and superseded quote evidence',function()
    for _,change in ipairs({
        function() CLOCK=CLOCK+31 end,
        function() FP.lastBuySearch.visit={} end,
        function() FP.lastBuySearch.market={} end,
        function() FP.lastBuySearch.at=CLOCK+1 end,
        function(s) local q=FP.Copy(FP.SharedObservation(s.identity));FP.SaveObservation(q) end,
        function(s) FP.SharedObservation(s.identity).complete=false end,
        function(s) FP.lastBuySearch.identity=FP.KeyString(key(s.key.itemID,99)) end,
    }) do
        local s=AuctionBuyFixture();recent(s);change(s)
        assert(FP.StartAuctionItemBuy(s.key,1,true));assert(FP.dealBuy.phase=='scanning' and not s.popup)
        near(#s.buys,0);stop()
    end
end)

test('incomplete current rows cannot reuse a previously complete purchase search',function()
    local s=AuctionBuyFixture();recent(s);s.full=false
    assert(FP.StartAuctionItemBuy(s.key,1,true));assert(FP.dealBuy.phase=='scanning' and not s.popup)
    s.responses();assert(FP.dealBuy.phase=='scanning');near(#s.buys,0);stop()
    s=AuctionBuyFixture();recent(s);s.missing=2
    assert(FP.StartAuctionItemBuy(s.key,1,true));assert(FP.dealBuy.phase=='scanning' and not s.popup);stop()
end)

test('new searches and partial responses invalidate evidence used by the quick buy path',function()
    local s=AuctionBuyFixture();recent(s)
    C_AuctionHouse.SendSearchQuery(key(90002),{},false);assert(not FP.lastBuySearch)
    recent(s);s.full=false;FP.SearchEvent(s.key,false);assert(not FP.lastBuySearch)
    s.full=true;assert(FP.StartAuctionItemBuy(s.key,1,true));assert(not s.popup);stop()
end)

test('a synchronous cached search replay is invalidated when its request returns',function()
    local s=AuctionBuyFixture();C_AuctionHouse.SendSearchQuery=function() FP.SearchEvent(s.key,false) end
    FP.scanner.hooked=nil;FP.ScannerHooks();C_AuctionHouse.SendSearchQuery(s.key,{},false)
    assert(not FP.lastBuySearch);assert(FP.StartAuctionItemBuy(s.key,1,true));assert(not s.popup);near(#s.buys,0);stop()
end)

test('fresh disenchant materials are reused while stale or incomplete materials alone are refreshed',function()
    local s=DealBuyFixture();local q=FP.SharedObservation(FP.KeyString(key(10940)));q.at=NOW-601
    q=FP.SharedObservation(FP.KeyString(key(10978)));q.complete=false
    assert(FP.StartDealBuy(s.identity,1));local scan=FP.dealBuy.scan
    near(#scan.targets,3);near(scan.targets[1].itemID,10940);near(scan.targets[2].itemID,10978);near(scan.targets[3].itemID,90001)
    s.responses();assert(FP.dealBuy.phase=='ready');near(#s.counts,3);near(#s.buys,0);stop()
end)

test('explicit Refresh prices rechecks every disenchant material even when its quote is recent',function()
    local s=DealBuyFixture();s.start(1);near(#s.counts,1)
    s.materialPrices={[10940]=1,[10939]=1,[10978]=1}
    Click(FP.dealBuyFrame.refresh);near(#FP.dealBuy.scan.targets,4);s.responses()
    near(#s.counts,5);assert(FP.dealBuy.phase=='paused' and not FP.dealBuyFrame.buy.enabled)
    near(#s.buys,0);stop()
end)

test('reused material prices expire the buy button before the newer item quote expires',function()
    local s=DealBuyFixture()
    for _,id in ipairs({10939,10940,10978}) do FP.SharedObservation(FP.KeyString(key(id))).at=NOW-598 end
    recent(s);assert(FP.StartDealBuy(s.identity,1));assert(FP.dealBuy.phase=='ready')
    s.tick(3);assert(FP.dealBuy.phase=='paused' and not FP.dealBuyFrame.buy.enabled)
    assert(not FP.BuyNextDealAuction());near(#s.buys,0);stop()
end)

test('materials that age out during a delayed item search must be rechecked before buying',function()
    local s=DealBuyFixture()
    for _,id in ipairs({10939,10940,10978}) do FP.SharedObservation(FP.KeyString(key(id))).at=NOW-598 end
    assert(FP.StartDealBuy(s.identity,1));s.tick(3);s.responses()
    assert(FP.dealBuy.phase=='paused' and not FP.dealBuyFrame.buy.enabled);near(#s.buys,0);stop()
end)

test('manual overrides cannot replace missing auction material quotes for buying',function()
    local s=DealBuyFixture();local id=FP.KeyString(key(10940))
    FP.market.quotes[id]=nil;FP.AccountPlanning().quotes[id]=nil
    FP.market.overrides[10940]={unit=10000,at=NOW}
    assert(FP.StartDealBuy(s.identity,1));near(#FP.dealBuy.scan.targets,2)
    near(FP.dealBuy.scan.targets[1].itemID,10940);stop()
end)

test('a recent Buy click during throttling prepares the offer but cannot queue a future confirmation',function()
    local s=AuctionBuyFixture();recent(s);s.ready=false;Click(s.controls.buy)
    assert(FP.dealBuy.phase=='ready' and not FP.dealBuyFrame.buy.enabled and not s.popup);near(#s.counts,0)
    s.ready=true;s.tick(.1);assert(FP.dealBuyFrame.buy.enabled and not s.popup);near(#s.buys,0)
    Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown());near(#s.buys,0);stop()
end)

test('removing the artificial wait still prevents another purchase until a matching receipt arrives',function()
    local s=AuctionBuyFixture();local job=s.start(2);s.buy()
    assert(not FP.dealBuyFrame.buy.enabled);s.ack(999);near(job.done,0);assert(not FP.BuyNextDealAuction())
    s.tick(.1);near(#s.buys,1);s.ack(101);assert(FP.dealBuyFrame.buy.enabled)
    assert(not FP.lastBuySearch);Click(FP.dealBuyFrame.buy);near(s.popup.data.auctionID,102)
    near(#s.buys,1);s.accept();near(#s.buys,2);stop()
end)

test('grouped listings start their required recheck without an extra post-receipt delay',function()
    local s=AuctionBuyFixture();FACTS[90001].stackSize=1
    s.listings[1].quantity=3;s.listings[2],s.listings[3]=nil,nil
    local job=s.start(2);s.buy();s.ack(101);assert(job.refreshAfterPurchase)
    s.tick(.01);assert(job.phase=='scanning' and not job.refreshAfterPurchase);near(#s.buys,1);stop()
end)

test('quick buying cannot bypass an active purchase confirmation or silently buy a second auction',function()
    local s=AuctionBuyFixture();recent(s);Click(s.controls.buy)
    local job,popup=FP.dealBuy,s.popup
    assert(not FP.StartAuctionItemBuy(s.key,2,true));assert(FP.dealBuy==job and s.popup==popup)
    near(#s.buys,0);s.accept();near(#s.buys,1);assert(not FP.BuyNextDealAuction());near(#s.buys,1);stop()
end)

C_AuctionHouse,GetMoney,InCombatLockdown=originalAPI,originalMoney,originalCombat
StaticPopup_FindVisible,StaticPopup_Show,C_Item.GetDetailedItemLevelInfo=originalFind,originalShow,originalDetailed
C_TooltipInfo,ITEM_DISENCHANT_NOT_DISENCHANTABLE=originalTooltip,originalNoDE
FP.lastBuySearch=nil
