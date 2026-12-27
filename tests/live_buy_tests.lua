local originalAPI, originalTooltip, originalProfile = FP.Copy(C_AuctionHouse), C_TooltipInfo, debugprofilestop
local originalMoney, originalCombat, originalFind, originalShow = GetMoney, InCombatLockdown, StaticPopup_FindVisible, StaticPopup_Show

function ConcurrentDealBuyFixture(mode, cold, focused)
    mode = mode or 'disenchant'
    local s = mode == 'disenchant' and DealBuyFixture() or VendorBuyFixture(mode == 'commodity')
    debugprofilestop = nil
    s.mode = mode == 'commodity' and 'vendor' or mode
    if cold then
        FP.market.vendorDeals,FP.market.disenchantDeals=nil,nil
        FP.market.quotes={};FP.AccountPlanning().quotes={}
    end
    -- Replication and search APIs deliberately keep different buffers.
    s.rows={{id=10940,quantity=100,buyout=10000},{id=10939,quantity=100,buyout=40000},
        {id=10978,quantity=100,buyout=100000},{id=90001,buyout=200}}
    for i=5,20000 do s.rows[i]={id=80099,buyout=0} end
    function s.begin(reply)
        FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil
        assert(TestSendFullScan(focused and FP.StartDisenchantDealScan or FP.StartVendorDealScan))
        s.background=FP.scanner.job
        if reply~=false then FP.ReplicateEvent();s.tick() end
    end
    function s.respond()
        for _=1,24 do
            local scan=FP.ActiveSearchScan()
            if not scan or scan.purpose~='dealBuy' and not scan.wheelCheck then break end
            if scan.current and scan.sent then
                local k=scan.current.key
                local commodity=C_AuctionHouse.GetItemKeyInfo(k).isCommodity
                FP.SearchEvent(commodity and k.itemID or k,commodity)
            end
            s.tick(.7)
        end
        FP.DealBuyTick()
    end
    function s.startLive(quantity)
        assert(FP.StartDealBuy(s.identity,quantity or 1,s.mode));s.respond()
        assert(FP.dealBuy.phase=='ready',FP.dealBuy.message)
        return FP.dealBuy
    end
    function s.finishScan()
        for _=1,150 do if FP.scanner.job~=s.background then break end;s.tick(.01) end
        assert(s.background.completed and FP.scanner.job~=s.background)
    end
    function s.cleanup()
        FP.StopDealBuy();if FP.dealBuyFrame then FP.dealBuyFrame:Hide() end;FP.CancelScan()
    end
    return s
end

test('cold live DE deals can be bought while the original full scan keeps advancing',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',true);s.begin();FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant;assert(f.buy.enabled)
    local cursor=s.background.cursor;Click(f.buy);local scan=FP.dealBuy.scan
    assert(FP.scanner.purchaseJob==scan and FP.scanner.job==s.background)
    s.respond();local buy=FP.dealBuy
    assert(buy.phase=='ready' and s.background.cursor>cursor and not s.background.completed)
    near(#s.counts,4);near(#s.buys,0);near(buy.plan.items[1].buyoutAmount,200)
    cursor=s.background.cursor;s.buy();assert(buy.phase=='waiting');s.tick();assert(s.background.cursor>cursor)
    s.ack(101);near(buy.done,1);near(buy.spent,200);assert(FP.scanner.job==s.background)
    s.cleanup()
end)

test('live vendor item purchases keep the scan running through native confirmation and receipts',function()
    local s=ConcurrentDealBuyFixture('vendor',true);s.begin();local buy=s.startLive(2)
    near(#s.counts,1);near(buy.plan.profit,350)
    Click(FP.dealBuyFrame.buy);assert(buy.phase=='confirming' and s.popup:IsShown());near(#s.buys,0)
    local cursor=s.background.cursor;s.tick();assert(s.background.cursor>cursor)
    s.accept();s.ack(101);s.tick();s.buy();s.ack(102)
    near(buy.done,2);near(buy.spent,450);near(FP.IncomingPurchase(90001),2)
    assert(s.background==FP.scanner.job and not s.background.completed);s.cleanup()
end)

test('live commodity deals use WoW quantity confirmation alongside the full scan',function()
    local s=ConcurrentDealBuyFixture('commodity',true);s.begin();local buy=s.startLive(5)
    Click(FP.dealBuyFrame.buy);assert(buy.phase=='confirming' and s.commodityPopup:IsShown())
    near(s.commodityPopup.quantity,5);near(s.commodityPopup.preview,650);near(#s.buys,0)
    local cursor=s.background.cursor;s.tick();assert(s.background.cursor>cursor)
    s.acceptCommodity();s.ackCommodity();near(buy.done,5);near(buy.spent,650)
    assert(FP.scanner.job==s.background);near(s.requests,2);s.cleanup()
end)

test('focused equipment scans continue their reading and material pass while buying DE deals',function()
    local s=ConcurrentDealBuyFixture('disenchant',false,true);s.begin();local buy=s.startLive()
    assert(s.background.equipmentOnly and FP.scanner.job==s.background)
    s.buy();s.ack(101);s.finishScan();assert(buy.phase=='complete')
    assert(FP.market.disenchantDeals.equipmentOnly);s.cleanup()
end)

test('a focused equipment snapshot verifies a single for manual review while local reading continues',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',false,true)
    FP.db.settings.disenchantWheelBuy=false
    FP.db.settings.disenchantPauseSingles=true
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.tick()
    local check=FP.scanner.purchaseJob
    assert(check and check.wheelPreparation==s.identity and not f.pause)
    s.respond();assert(check.completed and f.pause and f.buyOne:IsVisible())
    local cursor=s.background.cursor
    s.tick(.4);assert(s.background.cursor>cursor);near(#s.counts,1)
    Click(f.buyOne);assert(s.popup:IsShown());near(#s.buys,0)
    s.popup:Hide();s.tick()
    assert(not FP.DealBuyBusy() and not f.pause);near(#s.buys,0)
    s.finishScan();s.cleanup()
end)

test('the displayed top can be checked and bought with one scroll while the equipment scan advances',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',false,true)
    s.listings[2].buyoutAmount=200
    FP.db.settings.disenchantDealMaxUnitPrice=200
    FP.db.settings.disenchantWheelBuy=true
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.tick()
    local check=FP.scanner.purchaseJob
    assert(check and check.wheelCheck and s.background.phase=='materials')
    local checked=s.background.cursor
    s.respond();near(#s.counts,1);near(#s.buys,0)
    assert(check.completed and s.background.cursor>checked and f.buyTop.enabled)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1)
    near(#s.buys,1);near(s.buys[1].id,101);near(s.buys[1].price,200)
    checked=s.background.cursor;s.tick();assert(s.background.cursor>checked and FP.scanner.job==s.background)
    s.ack(101);near(FP.dealBuy.done,1)
    s.tick();near(#s.counts,1);assert(not FP.DisenchantWheelWaiting() and f.buyTop.enabled)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1)
    near(#s.buys,2);near(s.buys[2].id,102);near(s.buys[2].price,200)
    s.ack(102)
    s.cleanup();FP.db.settings.disenchantWheelBuy=false;FP.db.settings.disenchantDealMaxUnitPrice=nil
end)

test('an unfinished check of a better preview leaves the highest verified deal ready to scroll buy',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',false,true)
    FACTS[90002]={name='Unverified better armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    s.rows[2401]={id=90002,buyout=130}
    FP.db.settings.disenchantDealMaxUnitPrice=200
    FP.db.settings.disenchantWheelBuy=true
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.tick();s.respond()
    for _=1,18 do if FP.scanner.purchaseJob then break end;s.tick(.5) end
    local check=FP.scanner.purchaseJob
    assert(check and check.wheelPreparation==FP.KeyString(key(90002,20)))
    assert(f.rows[1].data.itemID==90001 and f.buyTop.enabled and f.buyTop:GetText()=='Ready: scroll to buy')
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1)
    near(#s.buys,1);near(s.buys[1].id,101)
    assert(FP.scanner.job==s.background and FP.scanner.purchaseJob~=check)
    s.ack(101);s.cleanup();FP.db.settings.disenchantWheelBuy=false;FP.db.settings.disenchantDealMaxUnitPrice=nil
end)

test('partial material prices can schedule a check but never flash as a wheel deal',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',true,true)
    local settings=FP.db.settings
    local minimum=settings.disenchantDealMinUnitProfit
    settings.disenchantDealMinUnitProfit=300
    settings.disenchantWheelBuy=true
    s.rows[1].buyout=100000
    s.rows[1801]={id=10940,quantity=100,buyout=10000}
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.tick()
    local preview=FP.DisenchantDealRows('',300,true,nil,true)[1]
    assert(preview and preview.averageProfit>300 and FP.DisenchantWheelMaterialPreview(preview))
    assert(f.wheelArea.mouseWheel and not f.rows[1].data and not f.topDeal)
    local scroll=f.wheelArea:GetScript('OnMouseWheel')
    for _=1,5 do scroll(f.wheelArea,-1) end
    near(#s.buys,0)
    s.respond();assert(s.background.phase=='materials')
    assert(not f.rows[1].data and not f.topDeal)
    scroll(f.wheelArea,-1);near(#s.buys,0)
    s.cleanup();settings.disenchantWheelBuy=false;settings.disenchantDealMinUnitProfit=minimum
end)

test('complete material quotes beat partial snapshot prices and scroll works over a blank part of the table',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',false,true)
    FP.db.settings.disenchantWheelBuy=true
    s.rows[1].buyout=100000
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.tick()
    assert(s.background.phase=='materials' and f.rows[1].data.cachedMaterials)
    near(f.rows[1].data.averageProfit,139.625)
    s.respond();near(#s.counts,1);near(#s.buys,0)
    assert(f.buyTop:GetText()=='Ready: scroll to buy' and f.wheelArea.mouseWheel and not f.rows[2].data)
    local scroll=f.wheelArea:GetScript('OnMouseWheel')
    s.ready=false
    scroll(f.wheelArea,-1);near(#s.buys,0);near(#s.counts,1)
    s.ready=true
    FP.DealBuyTick();near(#s.buys,0)
    for _=1,5 do scroll(f.wheelArea,-1) end
    near(#s.buys,1);near(s.buys[1].id,101);near(s.buys[1].price,200)
    s.ack(101);assert(FP.dealBuy.phase=='complete')
    s.cleanup();FP.db.settings.disenchantWheelBuy=false
end)

test('a better deal found later is verified before the first scroll while the scan keeps reading',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',false,true)
    FACTS[90002]={name='Better armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    s.rows[2401]={id=90002,buyout=130}
    s.otherListings={{itemKey=key(90002,20),itemLink='item:90002',auctionID=201,quantity=1,
        buyoutAmount=130,containsOwnerItem=false,containsAccountItem=false}}
    FP.db.settings.disenchantDealMaxUnitPrice=200
    FP.db.settings.disenchantWheelBuy=true
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    s.begin();s.tick();s.respond()
    near(#s.counts,1);near(s.counts[1],90001)
    for _=1,18 do if FP.scanner.purchaseJob then break end;s.tick(.5) end
    local check=FP.scanner.purchaseJob
    assert(check and check.wheelCheck and check.targets[1].itemID==90002)
    local cursor=s.background.cursor
    s.respond();near(#s.counts,2);near(s.counts[2],90002);near(#s.buys,0)
    assert(check.completed and s.background.cursor>cursor and f.topDeal.itemID==90002 and f.buyTop.enabled)
    s.tick(2);near(#s.counts,2)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1)
    near(#s.buys,1);near(s.buys[1].id,201);near(s.buys[1].price,130)
    s.cleanup();FP.db.settings.disenchantWheelBuy=false;FP.db.settings.disenchantDealMaxUnitPrice=nil
end)

test('failed top-deal prechecks release the search lane and keep the snapshot running',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant',true,true)
    FP.db.settings.disenchantDealMaxUnitPrice=200
    FP.db.settings.disenchantWheelBuy=true
    FP.Navigate('deals','disenchant')
    s.begin();s.tick()
    local check=FP.scanner.purchaseJob
    assert(check and check.wheelCheck and #check.targets==4)
    local cursor=s.background.cursor
    local send=C_AuctionHouse.SendSearchQuery
    C_AuctionHouse.SendSearchQuery=function() error('mock server rejection') end
    FP.ScanRequestError()
    for _=1,14 do if not FP.scanner.purchaseJob then break end;s.tick(2) end
    C_AuctionHouse.SendSearchQuery=send;FP.lastError=nil
    assert(check.failures==3 and not FP.scanner.purchaseJob and FP.scanner.job==s.background)
    s.tick(2);assert(not FP.scanner.purchaseJob and s.background.cursor>cursor)
    near(#s.buys,0)
    s.cleanup();FP.db.settings.disenchantWheelBuy=false;FP.db.settings.disenchantDealMaxUnitPrice=nil
end)

test('a wheel price check can take priority over a background recheck without replacing it',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant')
    -- Make the cached 300c gear deal qualify at the default 25% return floor.
    save(10940,200);FP.DisenchantDealsTick()
    FP.db.settings.disenchantWheelBuy=false;FP.lastBuySearch=nil;FP.recentDisenchantQuotes={}
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(FP.RecheckDisenchantDeals(s.identity));local background=FP.scanner.job
    f.wheel:SetChecked(true);Click(f.wheel)
    local check=FP.scanner.purchaseJob
    assert(check and check.wheelCheck and FP.scanner.job==background)
    s.respond();assert(check.completed and FP.scanner.job==background)
    near(#s.buys,0)
    s.tick(2);assert(background.current and background.sent)
    FP.SearchEvent(s.key,false);s.tick()
    assert(f.pause and not background.completed)
    Click(f.skip);s.tick();assert(background.completed)
    s.cleanup();FP.db.settings.disenchantWheelBuy=false
end)

test('automatic missing gear recovery restores exact variants and yields to a wheel buy',function()
    NewAH();FP.ahAttached=nil
    local s=ConcurrentDealBuyFixture('disenchant')
    local missing={[90001]={unit=100,rows=3},[90002]={unit=300,rows=1}}
    FP.market.disenchantDeals.missingEquipment=missing
    FP.db.settings.disenchantWheelBuy=false;FP.lastBuySearch=nil;FP.recentDisenchantQuotes={}
    local lookup, count, sell, sample=C_AuctionHouse.GetItemSearchResultInfo,C_AuctionHouse.GetNumItemSearchResults,
        C_AuctionHouse.SendSellSearchQuery,C_AuctionHouse.GetItemKeySampleLink
    local exact=key(90001,20,3)
    local second={itemKey=exact,auctionID=221,buyoutAmount=225,quantity=1,containsOwnerItem=false,containsAccountItem=false}
    local third={itemKey=key(90001),itemLink='item:90001:0:0:0:0:0:7',auctionID=223,buyoutAmount=230,
        quantity=1,containsOwnerItem=false,containsAccountItem=false}
    local own={itemKey=s.key,auctionID=222,buyoutAmount=1,quantity=1,containsOwnerItem=true,containsAccountItem=true}
    local broad={s.listings[1],s.listings[1],second,own,third}
    C_AuctionHouse.GetItemSearchResultInfo=function(k,i) if (k.itemLevel or 0)==0 then return broad[i] end;return lookup(k,i) end
    C_AuctionHouse.GetNumItemSearchResults=function(k) if (k.itemLevel or 0)==0 then return #broad end;return count(k) end
    C_AuctionHouse.GetItemKeySampleLink=function(k) if k.itemSuffix==3 then return 'item:90001:0:0:0:0:0:3' end end
    local requested
    C_AuctionHouse.SendSellSearchQuery=function(k,_,separate) assert(separate);requested=k end
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(not f.recover)
    FP.scanner.recoverGear=FP.market.disenchantDeals;s.tick()
    local background=FP.scanner.job
    assert(background and background.purpose=='gearRecovery' and requested.itemID==90001 and requested.itemLevel==0)
    s.full=false;FP.SearchEvent(requested,false)
    assert(background.more=='item' and missing[90001] and not FP.market.disenchantDeals.rows[FP.KeyString(exact)])
    s.full=true;FP.SearchEvent(requested,false);FP.DisenchantDealsTick();FP.RefreshVendorDealsUI()
    local db=FP.market.disenchantDeals
    assert(not missing[90001] and missing[90002] and not FP.lastBuySearch)
    near(db.gearRecovery[90001].at,NOW);near(db.gearRecovery[90001].unit,1)
    near(db.rows[s.identity].unit,200);near(db.rows[s.identity].unitAvailable,1)
    near(db.rows[FP.KeyString(exact)].unit,225)
    near(db.rows[FP.KeyString(key(90001,20,7))].unit,230)
    assert(FP.BeginDisenchantSearch(exact).recovered)
    near(#s.buys,0)
    f.wheel:SetChecked(true);Click(f.wheel)
    local purchase=FP.scanner.purchaseJob
    assert(purchase and purchase.wheelCheck and FP.scanner.job==background)
    s.respond();assert(purchase.completed and f.buyTop.enabled)
    f.buyTop:GetScript('OnMouseWheel')(f.buyTop,-1)
    near(#s.buys,1);near(s.buys[1].id,101);s.ack(101)
    assert(FP.scanner.job==background)
    s.cleanup();FP.db.settings.disenchantWheelBuy=false
    C_AuctionHouse.GetItemSearchResultInfo,C_AuctionHouse.GetNumItemSearchResults=lookup,count
    C_AuctionHouse.SendSellSearchQuery,C_AuctionHouse.GetItemKeySampleLink=sell,sample
end)

test('closing a live purchase price check cancels only its search and keeps the snapshot',function()
    local s=ConcurrentDealBuyFixture('disenchant',true);s.begin()
    assert(FP.StartDealBuy(s.identity,2));local purchase=FP.scanner.purchaseJob
    assert(purchase and not purchase.completed);FP.dealBuyFrame:Hide()
    assert(not FP.scanner.purchaseJob and FP.scanner.job==s.background and not FP.DealBuyBusy())
    local cursor=s.background.cursor;s.tick();assert(s.background.cursor>cursor);near(#s.buys,0)
    s.cleanup()
end)

test('declining a live buyout or closing its helper never cancels the background scan',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();local buy=s.startLive()
    Click(FP.dealBuyFrame.buy);s.popup:Hide();s.tick()
    assert(buy.phase=='ready' and FP.scanner.job==s.background);near(#s.buys,0)
    FP.dealBuyFrame:Hide();s.tick();assert(FP.scanner.job==s.background);s.cleanup()
end)

test('a full scan can finish during a purchase price check without losing its search callbacks',function()
    local s=ConcurrentDealBuyFixture('disenchant',true);s.begin()
    assert(FP.StartDealBuy(s.identity,1));local search=FP.scanner.purchaseJob
    s.finishScan();assert(FP.scanner.purchaseJob==search and not search.completed)
    s.respond();assert(FP.dealBuy.phase=='ready' and search.completed)
    s.buy();s.ack(101);near(FP.dealBuy.done,1);s.cleanup()
end)

test('a full scan can finish while a native purchase is awaiting confirmation',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();local buy=s.startLive()
    Click(FP.dealBuyFrame.buy);local popup=s.popup;s.finishScan()
    assert(popup:IsShown() and buy.phase=='confirming');s.accept();s.ack(101)
    near(buy.done,1);near(#s.buys,1);s.cleanup()
end)

test('a delayed full reply is preserved while a purchase search uses the AH channel',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin(false)
    CLOCK=CLOCK+31;FP.ScanTick();assert(FP.scanner.lateFull==s.background and not FP.scanner.job)
    assert(FP.StartDealBuy(s.identity,1,'vendor'));assert(FP.scanner.purchaseJob)
    assert(FP.scanner.lateFull==s.background)
    FP.ReplicateEvent();assert(FP.scanner.job==s.background)
    s.respond();assert(FP.dealBuy.phase=='ready');s.buy();s.ack(101)
    assert(FP.scanner.job==s.background);near(s.requests,2);s.cleanup()
end)

test('live purchase prices must be complete and fresh before any buyout is enabled',function()
    local s=ConcurrentDealBuyFixture('vendor',true);s.begin();s.full=false
    assert(FP.StartDealBuy(s.identity,1,'vendor'));s.respond()
    assert(not FP.dealBuyFrame.buy.enabled and #s.buys==0 and s.more>0)
    assert(FP.scanner.job==s.background);s.full=true;s.respond()
    assert(FP.dealBuy.phase=='ready' and FP.dealBuyFrame.buy.enabled);s.cleanup()
end)

test('cached purchase searches refresh owner-separated item and commodity results',function()
    for _,mode in ipairs({'vendor','commodity'}) do
        local s=ConcurrentDealBuyFixture(mode,true);s.begin();local refreshes,queries=0,0
        C_AuctionHouse.HasSearchResults=function() return true end
        C_AuctionHouse.SendSearchQuery=function(k,_,separate)
            assert(separate);queries=queries+1
            FP.SearchEvent(mode=='commodity' and k.itemID or k,mode=='commodity')
        end
        C_AuctionHouse.RefreshItemSearchResults=function(k) refreshes=refreshes+1;FP.SearchEvent(k,false) end
        C_AuctionHouse.RefreshCommoditySearchResults=function(id) refreshes=refreshes+1;FP.SearchEvent(id,true) end
        assert(FP.StartDealBuy(s.identity,1,'vendor'))
        assert(not FP.dealBuy.rows)
        for _=1,5 do s.tick() end
        assert(FP.dealBuy.phase=='ready');near(queries,1);near(refreshes,1);near(#s.buys,0)
        assert(FP.scanner.job==s.background);s.cleanup()
    end
end)

test('purchase server errors fail the price check without discarding full-scan progress',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin()
    assert(FP.StartDealBuy(s.identity,1,'vendor'));s.tick()
    FP.ScanRequestError();s.tick();FP.DealBuyTick()
    assert(FP.dealBuy.phase=='paused' and not FP.scanner.purchaseJob)
    assert(FP.scanner.job==s.background and not s.background.attempt.reason)
    assert(FP.RefreshDealBuy());s.respond();assert(FP.dealBuy.phase=='ready');s.cleanup()
end)

test('a purchase timeout releases its own queue while the full scan keeps progressing',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();s.ready=false
    assert(FP.StartDealBuy(s.identity,1,'vendor'));local cursor=s.background.cursor
    s.tick(31);s.tick();assert(FP.dealBuy.phase=='paused' and not FP.scanner.purchaseJob)
    assert(FP.scanner.job==s.background and s.background.cursor>cursor)
    s.ready=true;assert(FP.RefreshDealBuy());s.respond();assert(FP.dealBuy.phase=='ready');s.cleanup()
end)

test('a blocked native buyout leaves the background scan usable and can be retried',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();local buy=s.startLive();s.blocked=true
    s.buy();s.tick();assert(buy.phase=='paused' and not buy.pending and FP.scanner.job==s.background)
    near(buy.done,0);s.blocked=false;assert(FP.RefreshDealBuy());s.respond();s.buy();s.ack(101)
    near(buy.done,1);assert(FP.scanner.job==s.background);s.cleanup()
end)

test('unprofitable or changed live quotes require review instead of spending against preview prices',function()
    local s=ConcurrentDealBuyFixture('vendor',true);s.begin();s.listings[1].buyoutAmount=500
    local buy=s.startLive();near(buy.plan.items[1].auctionID,102)
    s.listings[2].buyoutAmount=275;Click(FP.dealBuyFrame.buy);near(#s.buys,0)
    assert(buy.message:find('changed',1,true) and FP.scanner.job==s.background);s.cleanup()
    s=ConcurrentDealBuyFixture('disenchant',true);s.begin()
    s.materialPrices={[10940]=1,[10939]=1,[10978]=1}
    assert(FP.StartDealBuy(s.identity,1));s.respond();assert(FP.dealBuy.phase=='paused')
    near(#s.buys,0);assert(FP.scanner.job==s.background);s.cleanup()
end)

test('commodity price changes during live buying close the quote without harming the scan',function()
    local s=ConcurrentDealBuyFixture('commodity');s.begin();local buy=s.startLive(5)
    Click(FP.dealBuyFrame.buy);s.quote(200,1000)
    assert(buy.phase=='paused' and not buy.pending and not s.commodityPopup:IsShown())
    assert(FP.scanner.job==s.background);near(#s.buys,0);s.cleanup()
end)

test('purchases invalidate snapshot quantities including matching listings read later',function()
    local s=ConcurrentDealBuyFixture('vendor',true);s.begin();local buy=s.startLive()
    s.rows[19000]={id=90001,buyout=200}
    s.buy();s.ack(101);assert(s.background.purchasedItems[90001])
    local quote=FP.SharedObservation(s.identity);assert(quote and not quote.complete)
    local live=FP.LiveDealDatabase('vendorDeals').rows[s.identity];assert(live.needsRecheck)
    s.finishScan();local row=FP.VendorDealRows()[1]
    assert(row.needsRecheck and not FP.SharedObservation(s.identity).complete)
    near(buy.done,1);s.cleanup()
end)

test('fresh purchase searches stay visible as newer DE deals while replication continues',function()
    local s=ConcurrentDealBuyFixture('disenchant',true);s.begin();s.startLive()
    local row=FP.DisenchantDealRows()[1]
    assert(row and not row.liveScan and row.sequence>s.background.disenchantDeals.sequence)
    near(row.unit,200);s.buy();s.ack(101);row=FP.DisenchantDealRows()[1]
    assert(row.needsRecheck);s.finishScan();assert(FP.DisenchantDealRows()[1].needsRecheck);s.cleanup()
end)

test('recheck queues yield only the shared search channel and automatically resume the unfinished item',function()
    local s=ConcurrentDealBuyFixture('disenchant')
    assert(FP.RecheckDisenchantDeals());local background=FP.scanner.job;s.tick()
    local index,done=background.index,background.done
    assert(FP.StartDealBuy(s.identity,1));s.respond();local buy=FP.dealBuy
    assert(background==FP.scanner.job and background.purchaseHold and buy.phase=='ready')
    near(background.index,index);near(background.done,done)
    local count=#s.counts;Click(FP.dealBuyFrame.buy);s.tick(110)
    near(#s.counts,count);assert(FP.scanner.job==background and s.popup:IsShown())
    s.accept();s.ack(101);s.tick()
    assert(FP.scanner.job==background and not background.purchaseHold and background.sent)
    near(background.index,index);near(background.done,done);s.cleanup()
end)

test('closing a buyer resumes its retained vendor recheck without another full scan',function()
    local s=ConcurrentDealBuyFixture('vendor');assert(FP.RecheckVendorDeals());local background=FP.scanner.job
    assert(FP.StartDealBuy(s.identity,1,'vendor'));assert(FP.scanner.purchaseJob)
    FP.dealBuyFrame:Hide();s.tick()
    assert(FP.scanner.job==background and not FP.scanner.purchaseJob and not background.purchaseHold)
    near(s.requests,1);s.cleanup()
end)

test('grouped item purchases refresh remaining auctions without replacing the full scan',function()
    local s=ConcurrentDealBuyFixture('vendor',true);FACTS[90001].stackSize=1
    s.listings={{auctionID=101,buyoutAmount=100,quantity=3,itemKey=s.key,itemLink='item:90001',containsOwnerItem=false,containsAccountItem=false}}
    s.begin();local buy=s.startLive(2);s.buy();s.ack(101)
    assert(buy.refreshAfterPurchase)
    s.listings={{auctionID=102,buyoutAmount=100,quantity=2,itemKey=s.key,itemLink='item:90001',containsOwnerItem=false,containsAccountItem=false}}
    s.tick();s.respond();assert(buy.phase=='ready' and FP.scanner.job==s.background)
    s.buy();s.ack(102);near(buy.done,2);near(buy.spent,200);s.cleanup()
end)

test('unrelated native searches stop only the buyer while the full scan continues',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();s.startLive()
    FP.scanner.hooked=nil;FP.ScannerHooks();C_AuctionHouse.SendSearchQuery(key(80001),{},false)
    assert(FP.dealBuy.phase=='stopped' and FP.scanner.job==s.background)
    local cursor=s.background.cursor;s.tick();assert(s.background.cursor>cursor);near(#s.buys,0);s.cleanup()
end)

test('AH closure cancels both jobs and a late response cannot restart either purchase or scan',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();assert(FP.StartDealBuy(s.identity,1,'vendor'))
    events.dispatch(nil,'AUCTION_HOUSE_CLOSED');assert(not FP.scanner.job and not FP.scanner.purchaseJob and not FP.scanner.lateFull)
    assert(FP.dealBuy.phase=='stopped');FP.ReplicateEvent();FP.SearchEvent(s.key,false)
    assert(not FP.scanner.job and not FP.scanner.purchaseJob);near(#s.buys,0);s.cleanup()
end)

test('live purchase readiness waits for AH throttling without buying from timers',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();s.startLive();s.ready=false
    s.tick();assert(not FP.dealBuyFrame.buy.enabled);near(#s.buys,0)
    local cursor=s.background.cursor;s.tick();assert(s.background.cursor>cursor)
    s.ready=true;s.tick();assert(FP.dealBuyFrame.buy.enabled);near(#s.buys,0)
    s.buy();near(#s.buys,1);s.ack(101);s.cleanup()
end)

test('unexpected paging yields only the purchase search and cannot strand the full scan',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();assert(FP.StartDealBuy(s.identity,1,'vendor'));s.tick()
    local scan=FP.scanner.purchaseJob
    FP.YieldScanToSearch('RequestMoreItemSearchResults',s.key);assert(scan.external)
    FP.SearchEvent(s.key,false);s.tick();assert(not scan.external and FP.scanner.job==s.background)
    s.respond();assert(FP.dealBuy.phase=='ready');s.cleanup()
end)

test('a stalled external search during a purchase check fails only the buyer',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin();assert(FP.StartDealBuy(s.identity,1,'vendor'));s.tick()
    FP.YieldScanToSearch('RequestMoreItemSearchResults',s.key);s.ready=false
    s.tick(51);assert(not FP.scanner.purchaseJob and FP.scanner.job==s.background)
    assert(FP.dealBuy.phase=='paused');s.ready=true;assert(FP.RefreshDealBuy());s.respond()
    assert(FP.dealBuy.phase=='ready');s.cleanup()
end)

test('purchase errors while waiting for replication cannot revoke its pending server response',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin(false);s.startLive();s.syncError=true
    s.buy();assert(FP.dealBuy.phase=='paused' and FP.scanner.job==s.background)
    assert(s.background.phase=='waiting');FP.ReplicateEvent();s.tick()
    assert(s.background.phase=='reading' and s.background.cursor>0);s.cleanup()
end)

test('live vendor buying learns the listing type from fresh results when snapshot metadata was missing',function()
    local s=ConcurrentDealBuyFixture('commodity',true);s.begin()
    local row=FP.VendorDealRows()[1];row.commodity=false
    local buy=s.startLive(5);assert(buy.commodity)
    Click(FP.dealBuyFrame.buy);assert(s.commodityPopup:IsShown());near(s.commodityPopup.quantity,5)
    s.acceptCommodity();s.ackCommodity();near(buy.done,5);s.cleanup()
end)

test('a cached level-bearing vendor key is canonicalized before accepting commodity purchase results',function()
    local s=ConcurrentDealBuyFixture('commodity');local oldKey=key(90001,20);local oldID=FP.KeyString(oldKey)
    local scan=FP.NewVendorDealScan();FP.CollectVendorDeal(scan,oldKey,'item:90001',1,100,false)
    FP.CommitVendorDeals(scan,oldID);s.begin()
    assert(FP.StartDealBuy(oldID,2,'vendor'));s.respond()
    local buy=FP.dealBuy;assert(buy.phase=='ready' and buy.commodity and buy.identity==FP.KeyString(key(90001)))
    Click(FP.dealBuyFrame.buy);near(s.commodityPopup.quantity,2);s.cleanup()
end)

test('finishing a purchase check does not report a still-delayed full scan as complete',function()
    local s=ConcurrentDealBuyFixture('vendor');s.begin(false)
    CLOCK=CLOCK+31;FP.ScanTick();local message=FP.scanner.message
    s.startLive();assert(FP.scanner.lateFull==s.background and FP.scanner.message==message)
    assert(FP.dealBuyFrame.message:GetText():find('scan continues',1,true));s.cleanup()
end)

C_AuctionHouse,C_TooltipInfo,debugprofilestop=originalAPI,originalTooltip,originalProfile
GetMoney,InCombatLockdown,StaticPopup_FindVisible,StaticPopup_Show=originalMoney,originalCombat,originalFind,originalShow
FP.dealBuy=nil;FP.CancelScan();FP.scanner.hooked=nil;FP.ScannerHooks();if FP.frame then FP.frame:Hide() end
