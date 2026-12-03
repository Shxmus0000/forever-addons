local originalMoney, originalFindPopup, originalShowPopup = GetMoney, StaticPopup_FindVisible, StaticPopup_Show

function VendorBuyFixture(commodity, bands)
    local s = DealBuyFixture()
    s.commodity = commodity == true
    FACTS[90001].sell = 400
    if commodity then FACTS[90001].class, FACTS[90001].gear = 7, false;s.key=key(90001) end
    s.identity = FP.KeyString(s.key)
    s.bands = bands or {{unitPrice=100,quantity=2,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=150,quantity=10,containsOwnerItem=false,containsAccountItem=false}}
    local scan = FP.NewVendorDealScan()
    FP.CollectVendorDeal(scan,s.key,'item:90001',3,750,commodity,false)
    FP.CommitVendorDeals(scan,s.identity)
    local getCount, getRow = C_AuctionHouse.GetNumCommoditySearchResults, C_AuctionHouse.GetCommoditySearchResultInfo
    C_AuctionHouse.GetNumCommoditySearchResults=function(id) return id==90001 and #s.bands or getCount(id) end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id,i) return id==90001 and s.bands[i] or getRow(id,i) end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return s.full end
    C_AuctionHouse.CancelCommoditiesPurchase=function() s.cancelled=(s.cancelled or 0)+1 end
    C_AuctionHouse.RefreshCommoditySearchResults=function() s.nativeRefreshes=(s.nativeRefreshes or 0)+1 end
    s.commodityPopup=CreateFrame('Frame',nil,AuctionHouseFrame)
    local popup=s.commodityPopup
    popup.SetItemID=function(self,id,quantity,unit,total) self.itemID,self.quantity,self.preview=id,quantity,total end
    popup.SetState=function(self,state) self.state=state end
    popup:Hide()
    popup:SetScript('OnHide',function()
        C_AuctionHouse.CancelCommoditiesPurchase();C_AuctionHouse.RefreshCommoditySearchResults(popup.itemID)
        if s.nativeQuery then C_AuctionHouse.SendSearchQuery(s.key,{},false) end
    end)
    AuctionHouseFrame.BuyDialog=popup
    AuctionHouseFrame.StartCommoditiesPurchase=REAL_START_COMMODITY_BUY
    C_Timer.NewTimer=function() return {Cancel=function() end} end
    function s.quote(unit,total)
        s.quoteCost=total;events.dispatch(nil,'COMMODITY_PRICE_UPDATED',unit,total)
    end
    C_AuctionHouse.StartCommoditiesPurchase=function(id,quantity,unit)
        s.quoteRequests=(s.quoteRequests or 0)+1
        if not s.noQuote then s.quote(unit,s.overrideQuote or popup.preview) end
    end
    function s.ackCommodity()
        if not s.purchased then s.balance=s.balance-s.quoteCost;s.purchased=true end
        events.dispatch(nil,'COMMODITY_PURCHASED',90001,popup.quantity)
        events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED')
        popup:Hide()
    end
    C_AuctionHouse.ConfirmCommoditiesPurchase=function(id,quantity)
        assert(s.nativeClick,'Commodity bought outside a native button click')
        s.buys[#s.buys+1]={id=id,quantity=quantity,price=s.quoteCost}
        if s.blocked then events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','C_AuctionHouse.ConfirmCommoditiesPurchase()');return end
        if s.sync then s.ackCommodity() end
    end
    for _,name in ipairs({'StartCommoditiesPurchase','ConfirmCommoditiesPurchase','CancelCommoditiesPurchase'}) do FP.purchaseHooks[name]=nil end
    FP.PurchaseHooks()
    function s.acceptCommodity() s.nativeClick=true;REAL_COMMODITY_BUY_NOW(popup);s.nativeClick=false end
    function s.responses()
        for _=1,12 do
            local job=FP.scanner.job;if not job then break end
            if job.current and job.sent then FP.SearchEvent(commodity and job.current.key.itemID or job.current.key,commodity) end
            s.tick()
        end
        FP.DealBuyTick()
    end
    function s.start(quantity)
        assert(FP.StartDealBuy(s.identity,quantity or 3,'vendor'));s.responses();return FP.dealBuy
    end
    return s
end

test('vendor Buy scans only the selected item and uses vendor proceeds without an AH cut',function()
    local s=VendorBuyFixture(false);local job=s.start(3)
    near(#s.counts,1);near(job.plan.quantity,3);near(job.plan.cost,750);near(job.plan.profit,450)
    assert(FP.dealBuyFrame.title:GetText()=='Buy for vendoring')
    assert(FP.dealBuyFrame.totals:GetText():find('Profit at vendor',1,true))
    s.buy();s.ack(101);s.tick();s.buy();s.ack(102);s.tick();s.buy();s.ack(103)
    near(job.done,3);near(job.spent,750);assert(job.phase=='complete');near(FP.IncomingPurchase(90001),3)
end)

test('vendor equipment is revalued from its live link and cannot buy at or above its vendor price',function()
    local s=VendorBuyFixture(false);local job=s.start(3)
    FACTS[90001].sell=200;Click(FP.dealBuyFrame.buy);near(#s.buys,0);assert(job.phase=='paused')
    s=VendorBuyFixture(false);s.listings[1].itemLink=nil;job=s.start(1)
    near(job.plan.items[1].auctionID,102)
end)

test('vendor UI exposes quantity and launches the vendor valuation mode',function()
    local s=VendorBuyFixture(false);FP.Navigate('deals',nil,true)
    local f=FP.frame.deals;assert(f.buy and f.buyQuantity);f.buyQuantity:SetText('2');FP.RefreshVendorDealsUI()
    Click(f.buy);s.responses();assert(FP.dealBuy.mode=='vendor');near(FP.dealBuy.requested,2)
end)

test('commodity vendor plans respect depth profit affordability and exact quantity',function()
    local s=VendorBuyFixture(true);local job=s.start(5)
    near(job.plan.quantity,5);near(job.plan.cost,650);near(job.plan.profit,1350)
    local plan=FP.CommodityDealPurchasePlan(s.bands,s.key,150,5,10000)
    near(plan.quantity,2);near(plan.cost,200)
    plan=FP.CommodityDealPurchasePlan(s.bands,s.key,400,5,400)
    near(plan.quantity,3);near(plan.cost,350)
    s.bands[1].containsOwnerItem=true;plan=FP.CommodityDealPurchasePlan(s.bands,s.key,400,5,10000)
    near(plan.quantity,0)
end)

test('vendor commodities open the native quantity confirmation and count only a confirmed purchase',function()
    local s=VendorBuyFixture(true);local job=s.start(5);Click(FP.dealBuyFrame.buy)
    near(s.commodityPopup.quantity,5);near(s.commodityPopup.preview,650);near(#s.buys,0)
    assert(job.phase=='confirming' and job.pending);assert(FP.dealBuyFrame.suspended and not FP.dealBuyFrame:IsShown())
    s.tick();near(#s.buys,0);s.acceptCommodity();assert(job.phase=='waiting');near(job.done,0)
    s.ackCommodity();near(job.done,5);near(job.spent,650);near(FP.IncomingPurchase(90001),5)
    assert(job.phase=='complete' and FP.dealBuyFrame:IsShown());s.ackCommodity();near(job.done,5);near(FP.IncomingPurchase(90001),5)
end)

test('vendor commodity price rises are rejected before any purchase and allow refreshing',function()
    local s=VendorBuyFixture(true);s.overrideQuote=700;local job=s.start(5);Click(FP.dealBuyFrame.buy)
    assert(job.phase=='paused' and not job.pending);assert(not s.commodityPopup:IsShown());near(#s.buys,0)
    assert(FP.dealBuyFrame:IsShown() and FP.dealBuyFrame.refresh.enabled);near(FP.IncomingPurchase(90001),0)
end)

test('vendor commodity receipts track a cheaper final quote and synchronous confirmation once',function()
    local s=VendorBuyFixture(true);s.overrideQuote=600;s.sync=true;local job=s.start(5)
    Click(FP.dealBuyFrame.buy);s.acceptCommodity();near(job.done,5);near(job.spent,600);near(FP.IncomingPurchase(90001),5)
    s.ackCommodity();near(job.done,5);near(FP.IncomingPurchase(90001),5)
end)

test('cancelling a commodity quote restores the helper and does not reserve incoming mail',function()
    local s=VendorBuyFixture(true);local job=s.start(5);Click(FP.dealBuyFrame.buy)
    s.commodityPopup:Hide();s.tick();assert(job.phase=='ready' and not job.pending)
    assert(FP.dealBuyFrame:IsShown() and FP.dealBuyFrame.buy.enabled);near(FP.IncomingPurchase(90001),0);near(#s.buys,0)
end)

test('commodity quote timeout and unavailability recover without a false purchase',function()
    local s=VendorBuyFixture(true);s.noQuote=true;local job=s.start(5);Click(FP.dealBuyFrame.buy)
    s.tick(13);assert(job.phase=='paused' and not job.pending and FP.dealBuyFrame.refresh.enabled);near(#s.buys,0)
    s.noQuote=false;Click(FP.dealBuyFrame.refresh);s.responses();Click(FP.dealBuyFrame.buy)
    events.dispatch(nil,'COMMODITY_PRICE_UNAVAILABLE');assert(job.phase=='paused' and not job.pending);near(FP.IncomingPurchase(90001),0)
end)

test('a blocked native commodity purchase cannot leave Waiting or create incoming mail',function()
    local s=VendorBuyFixture(true);s.blocked=true;local job=s.start(5);Click(FP.dealBuyFrame.buy)
    s.acceptCommodity();s.tick();assert(job.phase=='paused' and not job.pending)
    near(job.done,0);near(FP.IncomingPurchase(90001),0);assert(FP.dealBuyFrame.refresh.enabled)
end)

test('a partial profitable commodity purchase leaves the remaining quantity for a new price check',function()
    local s=VendorBuyFixture(true,{{unitPrice=100,quantity=2,containsOwnerItem=false,containsAccountItem=false}})
    local job=s.start(5);Click(FP.dealBuyFrame.buy);s.acceptCommodity();s.ackCommodity();s.tick()
    near(job.done,2);near(job.spent,200);assert(job.phase=='paused' and FP.dealBuyFrame.refresh.enabled)
    near(#s.buys,1);near(FP.IncomingPurchase(90001),2)
end)

test('AH closure stops a commodity confirmation and late errors cannot reopen the helper',function()
    local s=VendorBuyFixture(true);local job=s.start(5);Click(FP.dealBuyFrame.buy)
    events.dispatch(nil,'AUCTION_HOUSE_CLOSED');assert(job.phase=='stopped');assert(not s.commodityPopup:IsShown())
    events.dispatch(nil,'COMMODITY_PURCHASE_FAILED');assert(job.phase=='stopped');near(#s.buys,0)
end)

test('commodity purchase timeout preserves a late receipt without repeating the quantity',function()
    local s=VendorBuyFixture(true);local job=s.start(5);Click(FP.dealBuyFrame.buy);s.acceptCommodity()
    s.tick(13);s.tick();assert(job.phase=='paused' and job.pending);near(job.done,0);near(#s.buys,1)
    assert(FP.dealBuyFrame:IsShown());FP.dealBuyFrame:Hide();assert(job.phase=='stopped')
    assert(not FP.StartDealBuy(s.identity,5,'vendor'));assert(FP.dealBuy==job);near(#s.buys,1)
    s.ackCommodity();near(job.done,5);near(job.spent,650);near(FP.IncomingPurchase(90001),5);assert(job.phase=='stopped')
end)

test('late commodity errors cannot restart a stopped submitted purchase',function()
    local s=VendorBuyFixture(true);local job=s.start(5);Click(FP.dealBuyFrame.buy);s.acceptCommodity()
    FP.StopDealBuy();events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1)
    events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','C_AuctionHouse.ConfirmCommoditiesPurchase()')
    assert(job.phase=='stopped');near(#s.buys,1)
end)

test('a commodity search with incomplete pages cannot show a Buy confirmation',function()
    local s=VendorBuyFixture(true);s.full=false
    assert(FP.StartDealBuy(s.identity,5,'vendor'));s.responses()
    assert(FP.dealBuy.phase=='scanning' and not FP.dealBuyFrame.buy.enabled);near(#s.buys,0)
    s.full=true;s.responses();assert(FP.dealBuy.phase=='ready')
end)

test('a native commodity refresh preserves the helper but another item search stops it',function()
    local s=VendorBuyFixture(true);s.nativeQuery=true;FP.scanner.hooked=nil;FP.ScannerHooks()
    local job=s.start(5);Click(FP.dealBuyFrame.buy);s.commodityPopup:Hide();s.tick()
    assert(job.phase=='ready' and not job.pending);near(#s.buys,0)
    Click(FP.dealBuyFrame.buy);s.quote(200,1000);assert(job.phase=='paused' and not job.pending)
    Click(FP.dealBuyFrame.refresh);s.responses();assert(job.phase=='ready')
    C_AuctionHouse.SendSearchQuery(key(80001),{},false);assert(job.phase=='stopped')
end)

FP.dealBuy=nil;FP.dealBuyAttempts=nil
if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end
GetMoney,StaticPopup_FindVisible,StaticPopup_Show=originalMoney,originalFindPopup,originalShowPopup
