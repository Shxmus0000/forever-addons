local originalMoney, originalCombat = GetMoney, InCombatLockdown
local originalFindPopup, originalShowPopup = StaticPopup_FindVisible, StaticPopup_Show
local function offer(id, price, count, suffix)
    return {auctionID=id, buyoutAmount=price, quantity=count or 1, itemKey=key(90001,20,suffix),
        itemLink='item:90001:0:0:0:0:0:'..(suffix or 0), containsOwnerItem=false, containsAccountItem=false}
end

function DealBuyFixture(listings)
    FP.dealBuy=nil;FP.dealBuyAttempts=nil
    for _,which in ipairs({'BUYOUT_AUCTION','BID_AUCTION'}) do
        local popup=FP.Call(StaticPopup_FindVisible,which);if popup then popup:Hide() end
    end
    if AuctionHouseFrame then AuctionHouseFrame.BuyDialog=nil end
    FP.itemPurchaseIntents,FP.purchaseListings,FP.preparedBuyoutReceipts={},{},{}
    C_Item.GetDetailedItemLevelInfo=nil;InCombatLockdown=function() return false end
    local s=DisenchantDealsFixture();s.finish(FP.StartVendorDealScan)
    AuctionHouseFrame.BuyDialog=nil
    s.listings=listings or {offer(101,200),offer(102,250),offer(103,300)}
    s.balance,s.buys,s.acked,s.ready,s.full,s.counts,s.materialPrices=10000,{},{},true,true,{}, {[10940]=100,[10939]=400,[10978]=1000}
    s.identity=FP.KeyString(key(90001,20));s.key=key(90001,20)
    GetMoney=function() return s.balance end
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return s.ready end
    C_AuctionHouse.HasFullItemSearchResults=function() return s.full end
    local function listingsFor(k) return k.itemID==90001 and s.listings or s.otherListings or {} end
    C_AuctionHouse.GetNumItemSearchResults=function(k) return #listingsFor(k) end
    C_AuctionHouse.GetItemSearchResultInfo=function(k,i) if s.missing~=i then return listingsFor(k)[i] end end
    C_AuctionHouse.GetAuctionInfoByID=function() return {itemKey=s.key} end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 1 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id) return {unitPrice=s.materialPrices[id],quantity=100,containsOwnerItem=false,containsAccountItem=false} end
    C_AuctionHouse.SendSearchQuery=function(k) s.counts[#s.counts+1]=k.itemID end
    C_AuctionHouse.RequestMoreItemSearchResults=function() s.more=(s.more or 0)+1;return false end
    AuctionHouseUtil.IsAuctionIDUniqueShadowlandsCrafted=function() return false end
    AuctionHouseFrame.StartItemBuyout=REAL_START_ITEM_BUYOUT
    AuctionHouseFrame.StartItemPurchase=REAL_START_ITEM_PURCHASE
    StaticPopup_FindVisible=function(which) if s.popup and s.popup:IsShown() and s.popup.which==which then return s.popup end end
    StaticPopup_Show=function(which,_,_,data)
        if s.noPopup then return end
        s.popup=CreateFrame('Frame');s.popup.which,s.popup.data=which,data
        s.popup.button1=CreateFrame('Button',nil,s.popup)
        s.popup.button1:SetScript('OnClick',function()
            REAL_BUYOUT_ACCEPT(s.popup)
            s.popup.button1:Disable()
        end)
        s.popup:Show();return s.popup
    end
    function s.accept()
        assert(s.popup and s.popup:IsShown(),'Native confirmation must be visible before accepting')
        s.nativeClick=true;Click(s.popup.button1);s.nativeClick=false
    end
    function s.buy()
        Click(FP.dealBuyFrame.buy)
        if s.popup and s.popup:IsShown() and s.popup.button1.enabled then s.accept() end
    end
    function s.ack(id)
        if not s.acked[id] then
            for i=#s.listings,1,-1 do if s.listings[i].auctionID==id then
                s.balance=s.balance-s.listings[i].buyoutAmount;table.remove(s.listings,i);break
            end end
            s.acked[id]=true
        end
        if s.popup and s.popup.data.auctionID==id then s.popup:Hide() end
        events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',id)
    end
    C_AuctionHouse.PlaceBid=function(id,price)
        assert(s.nativeClick,'Protected purchase attempted outside a player click on the native confirmation')
        s.buys[#s.buys+1]={id=id,price=price}
        if s.blocked then events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','C_AuctionHouse.PlaceBid()');return end
        if s.syncError then events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1) end
        if s.sync then s.ack(id) end
    end
    FP.PurchaseHooks();FP.ScannerHooks()
    function s.tick(seconds)
        seconds=seconds or 1;CLOCK=CLOCK+seconds;NOW=NOW+seconds
        FP.ScanTick();FP.DisenchantDealsTick();FP.DealBuyTick()
    end
    function s.responses()
        for _=1,12 do
            local scan=FP.scanner.job
            if not scan then break end
            if scan.current and scan.sent then
                local k=scan.current.key
                if k.itemID==90001 or k.itemID==90002 then FP.SearchEvent(k,false) else FP.SearchEvent(k.itemID,true) end
            end
            s.tick()
        end
        FP.DealBuyTick()
    end
    function s.start(quantity)
        assert(FP.StartDealBuy(s.identity,quantity or 3));s.responses()
        return FP.dealBuy
    end
    return s
end

test('DE purchase quantity rejects zero fractions negative and excessive requests',function()
    for _,value in ipairs({'',0,-1,1.5,201,'abc',math.huge}) do assert(not FP.DealBuyQuantity(value)) end
    near(FP.DealBuyQuantity('5'),5);near(FP.DealBuyQuantity(200),200)
end)

test('DE purchase plan selects cheapest exact variants and excludes own bid-only and losing auctions',function()
    local rows={offer(101,200),offer(102,100),offer(103,10,1,7),offer(104,10),offer(105,20),offer(106,0),offer(107,340),offer(108,30)}
    rows[4].containsOwnerItem=true;rows[5].containsAccountItem=true;rows[8].containsAccountItem=nil
    local plan=FP.DealPurchasePlan(rows,key(90001,20),339.625,2,1000)
    near(plan.quantity,2);near(plan.cost,300);near(plan.items[1].auctionID,102);near(plan.profit,379.25)
end)

test('DE buying plans whole stacks without overbuying and prefers an exact affordable combination',function()
    local rows={offer(101,20,2),offer(102,36,3),offer(103,100,5)}
    local plan=FP.DealPurchasePlan(rows,key(90001,20),100,3,100)
    near(plan.quantity,3);near(plan.cost,36);near(#plan.items,1);near(plan.items[1].auctionID,102)
    plan=FP.DealPurchasePlan(rows,key(90001,20),100,5,55);near(plan.quantity,3);near(plan.cost,36)
end)

test('DE purchase planner agrees with exhaustive whole-auction choices within gold and quantity limits',function()
    local rows={offer(1,21,2),offer(2,8,1),offer(3,32,3),offer(4,16,2),offer(5,25,3),offer(6,13,1)}
    for requested=1,8 do for gold=1,90,7 do
        local bestQuantity,bestCost=0,0
        for mask=0,63 do
            local quantity,cost=0,0
            for i,row in ipairs(rows) do if math.floor(mask/2^(i-1))%2==1 then quantity=quantity+row.quantity;cost=cost+row.buyoutAmount end end
            if quantity<=requested and cost<=gold and (quantity>bestQuantity or (quantity==bestQuantity and cost<bestCost)) then
                bestQuantity,bestCost=quantity,cost
            end
        end
        local plan=FP.DealPurchasePlan(rows,key(90001,20),100,requested,gold)
        near(plan.quantity,bestQuantity);near(plan.cost,bestCost)
    end end
end)

test('duplicate DE auction IDs cannot be purchased twice and conflicting costs are excluded',function()
    local rows={offer(101,200),offer(101,200),offer(102,100),offer(102,150)}
    local plan=FP.DealPurchasePlan(rows,key(90001,20),400,5,10000)
    near(plan.quantity,1);near(plan.items[1].auctionID,101)
end)

test('conflicting ownership or variant data for a duplicate DE auction prevents its purchase',function()
    local rows={offer(101,200),offer(101,200),offer(102,100,1,7),offer(102,100)}
    rows[2].containsOwnerItem=true
    near(FP.DealPurchasePlan(rows,key(90001,20),400,5,10000).quantity,0)
end)

test('opening DE Buy refreshes old materials before equipment and never buys from the scan or timer',function()
    local s=DealBuyFixture()
    for _,id in ipairs({10939,10940,10978}) do FP.SharedObservation(FP.KeyString(key(id))).at=NOW-601 end
    local job=s.start(3)
    assert(job.phase=='ready');near(#s.buys,0);near(#s.counts,4)
    near(s.counts[1],10939);near(s.counts[4],90001);near(job.plan.cost,750);near(job.plan.quantity,3)
    for _=1,5 do s.tick() end;near(#s.buys,0)
end)

test('DE Buy reuses nine-minute market materials while still requesting a live auction quote',function()
    local s=DealBuyFixture()
    for _,id in ipairs({10939,10940,10978}) do FP.SharedObservation(FP.KeyString(key(id))).at=NOW-540 end
    local job=s.start(1)
    assert(job.phase=='ready');near(#s.counts,1);near(s.counts[1],90001);near(#s.buys,0)
end)

test('DE buy requires a new click after each matching confirmation and stops at the requested quantity',function()
    local s=DealBuyFixture();local job=s.start(2)
    s.buy();near(#s.buys,1);near(job.done,0);assert(job.pending)
    assert(not FP.BuyNextDealAuction());near(#s.buys,1)
    s.ack(999);near(job.done,0);s.ack(101);near(job.done,1);near(job.spent,200)
    s.tick();near(#s.buys,1);s.buy();near(#s.buys,2)
    s.ack(102);assert(job.phase=='complete');near(job.done,2);near(job.spent,450)
    s.ack(102);near(job.done,2);s.tick();near(#s.buys,2);assert(not FP.DealBuyBusy())
    near(FP.IncomingPurchase(90001),2)
end)

test('synchronous DE buy confirmations preserve the receipt and do not send the next buyout',function()
    local s=DealBuyFixture();s.sync=true;local job=s.start(2)
    s.buy();near(job.done,1);near(#s.buys,1);near(FP.IncomingPurchase(90001),1)
    assert(FP.itemPurchaseIntents[101].recorded==1);assert(not job.pending or job.pending.submitted)
    events.dispatch(nil,'ITEM_PURCHASED',90001);near(job.done,1);near(FP.IncomingPurchase(90001),1)
    s.tick();near(#s.buys,1)
end)

test('the item-only receipt can confirm a unique intent but cannot count the next auction from a duplicate event',function()
    local s=DealBuyFixture();local job=s.start(2);s.buy()
    events.dispatch(nil,'ITEM_PURCHASED',90001);near(job.done,1);near(FP.IncomingPurchase(90001),1);s.popup:Hide()
    s.tick();s.buy();events.dispatch(nil,'ITEM_PURCHASED',90001)
    near(job.done,1);near(FP.IncomingPurchase(90001),1);assert(job.pending)
    s.ack(102);near(job.done,2);near(FP.IncomingPurchase(90001),2)
end)

test('DE buying counts a whole stack receipt and cannot exceed the requested units',function()
    local s=DealBuyFixture({offer(101,600,3),offer(102,450,2),offer(103,400,2)})
    local job=s.start(3);s.buy();s.ack(101)
    near(job.done,3);near(FP.IncomingPurchase(90001),3);near(job.spent,600);assert(job.phase=='complete')
end)

test('DE price changes require review before any higher buyout is submitted',function()
    local s=DealBuyFixture();local job=s.start(2)
    s.listings[1].buyoutAmount=225
    s.buy();near(#s.buys,0);assert(job.message:find('changed',1,true))
    s.buy();near(#s.buys,1);near(s.buys[1].price,225)
end)

test('DE auctions that disappear advance to a reviewed replacement without spending',function()
    local s=DealBuyFixture();local job=s.start(2);table.remove(s.listings,1)
    s.buy();near(#s.buys,0);near(job.plan.items[1].auctionID,102)
end)

test('DE material price drops and missing quotes cannot allow a now unprofitable buy',function()
    local s=DealBuyFixture();local job=s.start(1)
    save(10940,1);save(10939,1);save(10978,1)
    s.buy();near(#s.buys,0);assert(job.phase=='paused')
    s=DealBuyFixture();job=s.start(1)
    FP.SharedObservation(FP.KeyString(key(10940))).complete=false
    s.buy();near(#s.buys,0);assert(job.phase=='paused')
end)

test('DE buying cannot spend more than currently available gold',function()
    local s=DealBuyFixture();s.balance=450;local job=s.start(5)
    near(job.plan.quantity,2);near(job.plan.cost,450)
    s.balance=100;s.buy();near(#s.buys,0);assert(job.phase=='paused')
end)

test('DE buying refuses partial result pages and loading rows until a complete search arrives',function()
    local s=DealBuyFixture();s.full=false;assert(FP.StartDealBuy(s.identity,2));s.responses()
    assert(FP.dealBuy.phase=='scanning');assert(not FP.dealBuyFrame.buy.enabled);near(#s.buys,0)
    s.full=true;s.missing=2;s.responses();assert(FP.dealBuy.phase=='scanning')
    s.missing=nil;s.responses();assert(FP.dealBuy.phase=='ready');near(#s.buys,0)
end)

test('a failed DE material refresh cannot fall back to the previous cached profitable quote',function()
    local s=DealBuyFixture();FP.SharedObservation(FP.KeyString(key(10939))).at=NOW-601
    assert(FP.StartDealBuy(s.identity,2))
    s.tick(21);s.responses();assert(FP.dealBuy.phase=='paused');near(#s.buys,0)
    assert(not FP.dealBuyFrame.buy.enabled)
end)

test('DE buy enforces fresh quotes throttling and matching purchase receipts',function()
    local s=DealBuyFixture();local job=s.start(2);s.ready=false
    s.buy();near(#s.buys,0);assert(not FP.dealBuyFrame.buy.enabled);s.ready=true;s.tick(.1)
    s.buy();assert(not FP.BuyNextDealAuction());s.ack(101);assert(FP.DealBuyReadiness(job));near(#s.buys,1)
    s.tick(31);assert(job.phase=='paused');assert(not FP.BuyNextDealAuction());near(#s.buys,1)
end)

test('DE purchase timeouts never assume success or repeat an uncertain buyout',function()
    local s=DealBuyFixture();local job=s.start(2);s.buy()
    s.tick(13);assert(job.phase=='paused' and job.pending);near(job.done,0);near(FP.IncomingPurchase(90001),0)
    assert(not FP.RefreshDealBuy());for _=1,5 do s.tick() end;near(#s.buys,1)
    s.ack(101);near(job.done,1);near(FP.IncomingPurchase(90001),1);near(#s.buys,1)
end)

test('DE purchase API failures cannot create purchased quantities or automatic retries',function()
    local s=DealBuyFixture();s.noPopup=true;local job=s.start(1);s.buy()
    assert(job.phase=='paused');near(job.done,0);near(FP.IncomingPurchase(90001),0);assert(not job.pending or job.pending.submitted)
    for _=1,20 do s.tick() end;near(#s.buys,0);assert(FP.dealBuyFrame.refresh.enabled)
end)

test('client restrictions clear the blocked purchase and allow a fresh native confirmation',function()
    local s=DealBuyFixture();s.blocked=true;local job=s.start(1);s.buy();s.tick()
    assert(job.phase=='paused' and not job.pending);near(job.done,0);near(FP.IncomingPurchase(90001),0)
    assert(not s.popup:IsShown() and FP.dealBuyFrame.refresh.enabled)
    assert(FP.dealBuyFrame.buy:GetText()~='Waiting...');assert(not job.attempted[101])
    events.dispatch(nil,'ITEM_PURCHASED',90001);near(FP.IncomingPurchase(90001),0)
    s.blocked=false;Click(FP.dealBuyFrame.refresh);s.responses();s.buy();s.ack(101)
    near(job.done,1);near(job.spent,200);near(FP.IncomingPurchase(90001),1)
end)

test('synchronous DE server errors are not overwritten by the purchase post-hook',function()
    local s=DealBuyFixture();s.syncError=true;local job=s.start(1);s.buy()
    assert(job.phase=='paused');near(job.done,0);near(FP.IncomingPurchase(90001),0)
    assert(not FP.itemPurchaseIntents[101]);assert(not job.pending or job.pending.submitted)
end)

test('closing the DE helper stops purchases while a late confirmation only records its submitted auction',function()
    local s=DealBuyFixture();local job=s.start(2);s.buy();FP.dealBuyFrame:Hide()
    assert(job.phase=='stopped');s.ack(101);near(job.done,1);near(job.spent,200);assert(job.phase=='stopped')
    s.tick();near(#s.buys,1);assert(not FP.BuyNextDealAuction())
end)

test('late server errors and confirmations cannot revive a closed DE purchase helper',function()
    local s=DealBuyFixture();local job=s.start(2);s.buy();FP.dealBuyFrame:Hide()
    events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1);assert(job.phase=='stopped')
    events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','PlaceBid');assert(job.phase=='stopped')
    s.nativeClick=true;C_AuctionHouse.PlaceBid(101,200);s.nativeClick=false -- Native retries share confirmation evidence.
    s.ack(101);assert(job.phase=='stopped');near(job.done,1);assert(not FP.BuyNextDealAuction())
    near(FP.IncomingPurchase(90001),1);events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1)
    s.ack(101);near(FP.IncomingPurchase(90001),1)
end)

test('reopening a DE helper in the same AH visit does not repeat an uncertain auction',function()
    local s=DealBuyFixture();s.start(1);s.buy();FP.dealBuyFrame:Hide()
    assert(FP.StartDealBuy(s.identity,1));s.responses()
    near(FP.dealBuy.plan.items[1].auctionID,102)
end)

test('DE buying stops when the AH closes or combat begins',function()
    for _,event in ipairs({'AUCTION_HOUSE_CLOSED','PLAYER_REGEN_DISABLED'}) do
        local s=DealBuyFixture();local job=s.start(2);events.dispatch(nil,event)
        assert(job.phase=='stopped');assert(not FP.BuyNextDealAuction());near(#s.buys,0)
    end
end)

test('a different character market or AH visit invalidates a DE purchase session',function()
    local s=DealBuyFixture();local job=s.start(2);job.market='Other market';s.tick()
    assert(job.phase=='stopped');near(#s.buys,0)
    s=DealBuyFixture();job=s.start(2);job.visit='Other visit';s.tick();assert(job.phase=='stopped')
end)

test('external auction searches stop DE buying and cannot silently change the purchase item',function()
    local s=DealBuyFixture();FP.scanner.hooked=nil;FP.ScannerHooks();local job=s.start(2)
    C_AuctionHouse.SendSearchQuery(key(80001),{},false);assert(job.phase=='stopped')
    assert(not FP.BuyNextDealAuction());near(#s.buys,0)
end)

test('automatic scans and full scans yield while a DE purchase is being reviewed',function()
    local s=DealBuyFixture();s.start(2)
    local count=#s.counts;FP.AutoScanTick();FP.ListedTick();assert(not FP.RefreshOwnedAuctions())
    assert(not FP.StartFullScan());assert(not FP.StartTargetScan('recipes'));near(#s.counts,count)
end)

test('both deal pages offer quantity controls while DE Buy retains exact totals',function()
    local s=DealBuyFixture();FP.Navigate('deals','disenchant',true)
    local pane=FP.frame.disenchantDeals;assert(pane.buy and pane.buyQuantity);pane.buyQuantity:SetText('2');FP.RefreshVendorDealsUI()
    Click(pane.buy);s.responses();local f=FP.dealBuyFrame
    assert(f:IsVisible() and f.buy.enabled);assert(f.buy:GetText():find('2s 0c',1,true))
    assert(f.totals:GetText():find('remaining cost',1,true));near(FP.dealBuy.requested,2)
    f:Hide();assert(pane.buy.enabled and pane.find.enabled)
    FP.Navigate('deals',nil,true);assert(FP.frame.deals.buy and FP.frame.deals.buyQuantity)
end)

test('DE quantity resets on a different selection and invalid input cannot enable Buy',function()
    DealBuyFixture();FP.Navigate('deals','disenchant',true);local pane=FP.frame.disenchantDeals
    pane.buyQuantity:SetText('2.5');FP.RefreshVendorDealsUI();assert(not pane.buy.enabled)
    pane.buyQuantity:SetText('201');FP.RefreshVendorDealsUI();assert(not pane.buy.enabled)
    pane.buyQuantity:SetText('5');pane.buyIdentity='previous item';FP.RefreshVendorDealsUI()
    assert(pane.buyQuantity:GetText()=='1' and pane.buy.enabled)
end)

test('closing a DE purchase search cancels only that search and leaves no purchase loop',function()
    local s=DealBuyFixture();assert(FP.StartDealBuy(s.identity,3));assert(FP.scanner.job)
    FP.dealBuyFrame:Hide();assert(not FP.scanner.job and not FP.DealBuyBusy())
    for _=1,10 do s.tick() end;near(#s.buys,0)
end)

test('a completed DE batch cannot restart from Refresh prices',function()
    local s=DealBuyFixture();s.sync=true;s.start(1);s.buy()
    assert(not FP.RefreshDealBuy());assert(not FP.scanner.job);near(#s.buys,1)
end)

test('DE Buy opens the native confirmation and never directly calls the protected purchase API',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    assert(job.phase=='confirming' and job.pending and not job.pending.submitted)
    near(s.popup.data.auctionID,101);near(s.popup.data.buyout,200);near(#s.buys,0)
    assert(FP.dealBuyFrame.buy:GetText()=='Confirm in WoW popup')
    assert(not FP.itemPurchaseIntents[101])
    events.dispatch(nil,'ITEM_PURCHASED',90001);near(job.done,0);near(FP.IncomingPurchase(90001),0)
    s.tick(130);assert(job.phase=='confirming');near(#s.buys,0)
    s.accept();assert(job.phase=='waiting');s.ack(101);near(job.done,1);near(FP.IncomingPurchase(90001),1)
end)

test('cancelling the native buyout clears only the unsent offer and allows buying it again',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    s.popup:Hide();s.tick();assert(job.phase=='ready' and not job.pending);assert(not job.attempted[101])
    near(job.plan.items[1].auctionID,101);near(#s.buys,0);near(FP.IncomingPurchase(90001),0)
    assert(FP.dealBuyFrame.buy.enabled and FP.dealBuyFrame.refresh.enabled)
    s.buy();s.ack(101);near(job.done,1)
end)

test('cancelling an old native confirmation requests fresh prices without a stuck pending state',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    s.tick(31);s.popup:Hide();s.tick();assert(job.phase=='paused' and not job.pending)
    assert(FP.dealBuyFrame.refresh.enabled);near(#s.buys,0)
end)

test('closing the helper before native Accept closes only its own popup without counting a purchase',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    FP.dealBuyFrame:Hide();assert(not s.popup:IsShown());assert(job.phase=='stopped' and not job.pending)
    near(#s.buys,0);near(FP.IncomingPurchase(90001),0);assert(not job.attempted[101])
    assert(FP.StartDealBuy(s.identity,1));s.responses();near(FP.dealBuy.plan.items[1].auctionID,101)
end)

test('DE confirmations do not replace or close another native auction confirmation',function()
    local s=DealBuyFixture();local job=s.start(2)
    local other=StaticPopup_Show('BUYOUT_AUCTION',nil,nil,{auctionID=999,buyout=800})
    Click(FP.dealBuyFrame.buy);assert(job.phase=='paused' and not job.pending)
    assert(s.popup==other and other:IsShown());near(#s.buys,0)
    FP.dealBuyFrame:Hide();assert(other:IsShown())
end)

test('an unrelated blocked action cannot reject a pending native buyout',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','SomeOtherFunction')
    assert(job.phase=='confirming' and job.pending);s.accept();s.ack(101);near(job.done,1)
end)

test('an unrelated AH error before Accept does not turn a confirmation into a submitted buyout',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1);assert(job.phase=='confirming')
    s.tick();s.popup:Hide();s.tick();assert(job.phase=='ready' and not job.pending);near(#s.buys,0)
end)

local function wheelFixture(listings, constrained)
    NewAH(); FP.ahAttached=nil
    local s=DealBuyFixture(listings)
    if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end
    FP.db.settings.disenchantWheelBuy=false; FP.recentDisenchantQuotes={}
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        if constrained then popup.button1.HasAccessConstraints=function() return true end end
        return popup
    end
    FP.Navigate('deals','disenchant',true)
    assert(FP.RecheckDisenchantDeals(s.identity)); s.responses(); s.tick()
    return s,FP.frame.disenchantDeals
end

test('the DE cap stays enforced in the quantity helper and keeps native chaining available',function()
    local s=DealBuyFixture({offer(101,200),offer(102,250),offer(103,300)})
    FP.db.settings.disenchantDealMaxUnitPrice=250
    local job=s.start(3)
    near(job.plan.quantity,2); near(job.plan.cost,450); assert(FP.dealBuyFrame.chain:IsShown())
    s.listings[1].buyoutAmount=251; s.listings[2].buyoutAmount=260
    Click(FP.dealBuyFrame.buy); assert(job.phase=='paused' and not s.popup); near(#s.buys,0)
    FP.db.settings.disenchantDealMaxUnitPrice=nil; FP.dealBuyFrame:Hide()
end)

test('a single enabled scroll submits exactly one matching DE buyout without opening the quantity helper',function()
    local s,f=wheelFixture(); local row=f.rows[1]; local wheel=row:GetScript('OnMouseWheel')
    wheel(row,-1); near(#s.buys,0); assert(not s.popup)
    f.wheel:SetChecked(true); Click(f.wheel); assert(row.mouseWheel)
    wheel(row,1); near(#s.buys,0)
    local queries=#s.counts
    wheel(row,-1); wheel(row,-1); near(#s.buys,1); near(s.buys[1].id,101); near(s.buys[1].price,200)
    near(#s.counts,queries); assert(not FP.dealBuyFrame:IsShown() and FP.dealBuy.pending.submitted)
    s.ack(101); near(FP.dealBuy.done,1); assert(FP.dealBuy.phase=='complete')
    FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

test('turning on the DE wheel refreshes an old material before checking the top equipment',function()
    local s,f=wheelFixture()
    FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-601
    local queries=#s.counts
    f.wheel:SetChecked(true); Click(f.wheel)
    assert(FP.DisenchantWheelWaiting())
    s.responses(); s.tick()
    near(#s.counts,queries+2); near(s.counts[queries+1],10940); near(s.counts[queries+2],90001)
    near(#s.buys,0)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1); near(#s.buys,1)
    FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

local function secondWheelDeal(s)
    FACTS[90002]={name='A second deal',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    local other=key(90002,20)
    local listing=offer(201,225)
    listing.itemKey,listing.itemLink=other,'item:90002'
    s.otherListings={listing}
    local scan=FP.NewDisenchantDealScan()
    FP.CollectDisenchantDeal(scan,other,'item:90002',1,225,false)
    FP.CommitDisenchantDeals(scan,FP.KeyString(other)); FP.DisenchantDealsTick()
end

test('wheel buys the displayed top through receipt and valuation updates, then checks the promoted deal',function()
    local s,f=wheelFixture({offer(101,200),offer(102,200),offer(103,250)})
    secondWheelDeal(s)
    FP.db.settings.disenchantDealSort='name'; FP.RefreshVendorDealsUI()
    near(f.rows[1].data.itemID,90002)
    f.wheel:SetChecked(true); Click(f.wheel)
    near(f.rows[1].data.itemID,90001); near(f.rows[1].data.unitAvailable,2)
    local queries=#s.counts
    f.rows[1].data.updating=true
    local hovered=f.rows[2]
    hovered:GetScript('OnMouseWheel')(hovered,-1)
    near(#s.buys,1); near(s.buys[1].id,101)
    s.ack(101); s.ack(101); s.tick()
    near(#s.counts,queries); near(#s.buys,1); near(f.rows[1].data.unitAvailable,1)
    assert(not FP.DisenchantWheelWaiting() and f.buyTop.enabled)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1)
    near(#s.buys,2); near(s.buys[2].id,102); near(s.buys[2].price,200)
    s.ack(102); s.tick(); assert(FP.DisenchantWheelWaiting())
    hovered:GetScript('OnMouseWheel')(hovered,-1); near(#s.buys,2)
    s.responses(); s.responses()
    near(#s.counts,queries+2); near(s.counts[queries+1],90001); near(s.counts[queries+2],90002)
    near(f.rows[1].data.itemID,90002); near(f.rows[2].data.unit,250); near(#s.buys,2)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1); near(#s.buys,3); near(s.buys[3].id,201)
    assert(FP.db.settings.disenchantDealSort=='name')
    FP.db.settings.disenchantDealSort='profit'; FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

test('wheel keeps a grouped equipment price ready only when a different auction ID is available',function()
    local s,f=wheelFixture({offer(101,200),offer(102,250)})
    FACTS[90001].stackSize=1
    s.listings[1].quantity=3
    assert(FP.RecheckDisenchantDeals(s.identity)); s.responses(); s.tick()
    near(f.rows[1].data.unitAvailable,3); near(f.rows[1].data.unitPurchaseQuantity,1)
    f.wheel:SetChecked(true); Click(f.wheel)
    local queries=#s.counts
    local wheel=f.buyTop:GetScript('OnMouseWheel')
    wheel(f.buyTop,-1); near(#s.buys,1); near(s.buys[1].id,101)
    s.ack(101)
    table.insert(s.listings,1,offer(103,200,2)); s.tick()
    near(#s.counts,queries); near(f.rows[1].data.unitAvailable,2)
    wheel(f.buyTop,-1); near(#s.buys,2); near(s.buys[2].id,103)
    s.ack(103)
    table.insert(s.listings,1,offer(103,200)); s.tick()
    assert(FP.DisenchantWheelWaiting()); near(#s.buys,2)
    FP.CancelScan(); FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

test('scrolling a changed DE buyout refreshes and reranks the table without submitting a purchase',function()
    local s,f=wheelFixture()
    secondWheelDeal(s)
    near(f.rows[1].data.itemID,90001); near(f.rows[2].data.itemID,90002)
    f.wheel:SetChecked(true); Click(f.wheel)
    s.listings[1].buyoutAmount=280
    local row=f.rows[1]; row:GetScript('OnMouseWheel')(row,-1)
    assert(FP.scanner.job and FP.scanner.job.purpose=='disenchantDeals'); near(#FP.scanner.job.targets,1)
    assert(not s.popup); near(#s.buys,0); s.responses(); s.tick()
    near(f.rows[1].data.itemID,90001); near(f.rows[1].data.unit,250);near(f.wheelCandidate.itemID,90002)
    assert(FP.CheckDisenchantWheelTop(f.wheelCandidate));s.responses();s.tick()
    near(f.rows[1].data.itemID,90002);near(f.rows[2].data.unit,250)
    near(#s.buys,0); assert(not s.popup)
    FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

test('scroll buying waits for the exact item key and consistent link on the live buyout',function()
    local s,f=wheelFixture()
    f.wheel:SetChecked(true);Click(f.wheel)
    s.listings[1].itemKey=nil
    local wheel=f.buyTop:GetScript('OnMouseWheel')
    wheel(f.buyTop,-1)
    near(#s.buys,0);assert(not s.popup and FP.DisenchantWheelWaiting())
    s.listings[1].itemKey=s.key
    s.responses();s.tick()
    local link=s.listings[1].itemLink
    for _, badLink in ipairs({'item:90002','item:90001:0:0:0:0:0:7'}) do
        s.listings[1].itemLink=badLink
        wheel(f.buyTop,-1)
        near(#s.buys,0);assert(not s.popup and FP.DisenchantWheelWaiting())
        s.listings[1].itemLink=link
        s.responses();s.tick()
    end
    wheel(f.buyTop,-1)
    near(#s.buys,1);near(s.buys[1].id,101);s.ack(101)
    FP.db.settings.disenchantWheelBuy=false;FP.frame:Hide()
end)

test('scrolling a whole-stack DE deal cannot buy extra items',function()
    local s,f=wheelFixture({offer(101,600,3),offer(102,250)})
    near(f.rows[1].data.unitPurchaseQuantity,3)
    f.wheel:SetChecked(true); Click(f.wheel)
    assert(not f.rows[1].data and not f.buyTop.enabled)
    local row=f.rows[1]; row:GetScript('OnMouseWheel')(row,-1)
    near(#s.buys,0); assert(not s.popup)
    FP.CancelScan(); FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

test('minimum return skips thin deals and rejects a stale wheel row after the threshold changes',function()
    local s,f=wheelFixture({offer(101,300)})
    near(f.rows[1].data.averageProfit,39.625)
    assert(not f.minReturn:IsShown())
    f.wheel:SetChecked(true);Click(f.wheel)
    assert(f.minReturn:IsShown() and f.minReturn:GetText()=='25' and not f.rows[1].data)
    f.minReturn:SetText('10')
    f.minReturn:GetScript('OnEnterPressed')(f.minReturn)
    local row=f.rows[1].data
    assert(row and f.returnHeader:GetText()=='EST. RETURN' and f.rows[1].profit100:GetText():find('13.2%%'))
    FP.SetDisenchantWheelMinReturn(25)
    assert(not FP.BuyDisenchantFromWheel(row));near(#s.buys,0)
    s.responses()
    assert(not f.rows[1].data)
    f.minReturn:SetText('0')
    f.minReturn:GetScript('OnEnterPressed')(f.minReturn)
    assert(f.rows[1].data)
    f.wheelArea:GetScript('OnMouseWheel')(f.wheelArea,-1)
    near(#s.buys,1);near(s.buys[1].price,300)
    FP.SetDisenchantWheelMinReturn(25)
    assert(FP.dealBuy.pending.submitted)
    s.ack(101);assert(FP.dealBuy.phase=='complete')
    FP.db.settings.disenchantWheelBuy=false;FP.frame:Hide()
end)

test('raising minimum return closes a native wheel confirmation that has not been submitted',function()
    local s,f=wheelFixture(nil,true)
    f.wheel:SetChecked(true);Click(f.wheel)
    f.wheelArea:GetScript('OnMouseWheel')(f.wheelArea,-1)
    assert(s.popup:IsShown() and FP.dealBuy.pending and not FP.dealBuy.pending.submitted)
    f.minReturn:SetText('75')
    f.minReturn:GetScript('OnEnterPressed')(f.minReturn)
    assert(not s.popup:IsShown() and FP.dealBuy.phase=='stopped')
    near(#s.buys,0)
    FP.SetDisenchantWheelMinReturn(25)
    FP.db.settings.disenchantWheelBuy=false;FP.frame:Hide()
end)

test('a restricted native button stays available for a manual click and cancelling releases the inline buyer',function()
    local s,f=wheelFixture(nil,true)
    f.wheel:SetChecked(true); Click(f.wheel)
    local row=f.rows[1]; row:GetScript('OnMouseWheel')(row,-1)
    near(#s.buys,0); assert(s.popup:IsShown() and FP.dealBuy.phase=='confirming' and not FP.dealBuyFrame:IsShown())
    s.popup:Hide(); s.tick(); assert(FP.dealBuy.phase=='stopped' and not FP.DealBuyBusy())
    FP.db.settings.disenchantWheelBuy=false; FP.frame:Hide()
end)

test('a blocked wheel buy falls back to the visible native confirmation for the visit',function()
    local visit=FP.cancelVisit
    FP.cancelVisit=(visit or 0)+1000
    local s,f=wheelFixture()
    f.wheel:SetChecked(true);Click(f.wheel)
    local wheel=f.buyTop:GetScript('OnMouseWheel')
    s.blocked=true;wheel(f.buyTop,-1);s.tick()
    near(#s.buys,1);near(FP.IncomingPurchase(90001),0);assert(not FP.DealBuyBusy())
    s.blocked=false;wheel(f.buyTop,-1)
    near(#s.buys,1);assert(s.popup:IsShown() and f.buyTop:GetText()=='Click WoW Buyout')
    s.accept();s.ack(101);near(#s.buys,2);near(FP.dealBuy.done,1)
    FP.db.settings.disenchantWheelBuy=false;FP.frame:Hide();FP.cancelVisit=visit
end)

test('an auction that sold before the scroll releases the buyer and excludes that auction ID',function()
    local s,f=wheelFixture({offer(101,200),offer(102,200)})
    local errors=Enum.AuctionHouseError
    Enum.AuctionHouseError={ItemNotFound=99}
    f.wheel:SetChecked(true);Click(f.wheel)
    local wheel=f.wheelArea:GetScript('OnMouseWheel')
    wheel(f.wheelArea,-1);near(#s.buys,1);near(s.buys[1].id,101)
    events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',Enum.AuctionHouseError.ItemNotFound)
    s.tick()
    assert(not FP.DealBuyBusy() and not s.popup:IsShown())
    near(FP.IncomingPurchase(90001),0)
    s.responses();s.tick()
    near(#s.buys,1)
    wheel(f.wheelArea,-1);near(#s.buys,2);near(s.buys[2].id,102)
    s.ack(102);near(FP.IncomingPurchase(90001),1)
    Enum.AuctionHouseError=errors;FP.db.settings.disenchantWheelBuy=false;FP.frame:Hide()
end)

FP.dealBuy=nil;FP.dealBuyAttempts=nil
if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end
GetMoney,InCombatLockdown=originalMoney,originalCombat
StaticPopup_FindVisible,StaticPopup_Show=originalFindPopup,originalShowPopup
