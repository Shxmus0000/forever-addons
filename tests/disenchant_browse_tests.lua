local function browseItem(itemID, price, suffix)
    return {itemKey=key(itemID,20,suffix),minPrice=price,totalQuantity=5}
end

local function quickFixture()
    NewAH();FP.ahAttached=nil
    local s=DealBuyFixture()
    local api=C_AuctionHouse
    local send,read,has,page=api.SendBrowseQuery,api.GetBrowseResults,api.HasFullBrowseResults,api.RequestMoreBrowseResults
    s.pages,s.browseRequests,s.browseRows,s.browseFull=0,0,{},false
    api.SendBrowseQuery=function(query) s.browseRequests=s.browseRequests+1;s.query=query end
    api.GetBrowseResults=function() return s.browseRows end
    api.HasFullBrowseResults=function() return s.browseFull end
    api.RequestMoreBrowseResults=function() s.pages=s.pages+1 end
    FP.db.settings.disenchantWheelBuy=false;FP.db.settings.disenchantDealMaxUnitPrice=230
    function s.cleanup()
        FP.CancelScan()
        FP.scanner.autoGearVisit,FP.scanner.nativeBrowseUsed,FP.scanner.nativeBrowseOwner=nil,nil,nil
        FP.market.disenchantBrowseLeads=nil
        api.SendBrowseQuery,api.GetBrowseResults,api.HasFullBrowseResults,api.RequestMoreBrowseResults=send,read,has,page
        FP.db.settings.disenchantDealMaxUnitPrice=nil
    end
    return s
end

local function single(id, price)
    local row=browseItem(id,price)
    row.totalQuantity=1
    return row
end

local function singleFixture(wheel)
    local s=quickFixture()
    FP.db.settings.disenchantWheelBuy=wheel==true
    FP.db.settings.disenchantPauseSingles=true
    FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(f.quickScan.enabled and f.pauseSingles:GetChecked())
    Click(f.quickScan);s.tick()
    return s,f
end

test('first page singles reach the native confirmation before page two and resume only after a matching receipt',function()
    local s,f=singleFixture()
    s.browseRows={single(90001,200)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    near(#s.counts,1);near(s.counts[1],90001);near(s.pages,0)
    s.full=false;FP.SearchEvent(s.key,false);assert(not f.pause and not s.popup)
    s.full=true;FP.SearchEvent(s.key,false)
    assert(f.pause and f.pause.auctionID==101 and f.buyOne:IsVisible() and f.skip:IsVisible())
    assert(f.current==f.rows[1].data and f.current.unitAvailable==1 and f.status:GetText():find('Only one'))
    s.ready=false;Click(f.buyOne);assert(not s.popup and not FP.DealBuyBusy())
    s.ready=true;s.tick(1);assert(f.pause and not s.popup);near(s.pages,0)
    Click(f.buyOne);assert(s.popup:IsShown() and s.popup.data.auctionID==101 and not f.pause)
    near(#s.buys,0);s.tick(5);near(s.pages,0);near(#s.buys,0)
    s.accept();near(#s.buys,1)
    events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',999);s.tick()
    near(s.pages,0);near(FP.IncomingPurchase(90001),0)
    s.ack(101);s.ack(101);s.tick();s.tick()
    near(FP.IncomingPurchase(90001),1);near(#s.buys,1);near(s.pages,1)
    assert(not f.rows[1].data and FP.HasDisenchantRecheck())
    s.browseFull=true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_ADDED',{single(90001,200)})
    s.tick();assert(not FP.scanner.job);near(#s.counts,1);near(s.browseRequests,1)
    s.cleanup()
end)

test('skip and timeout free the next search without buying or checking the same single twice',function()
    local s,f=singleFixture()
    FACTS[90002]={name='Second armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    s.otherListings={{auctionID=201,itemKey=key(90002,20),itemLink='item:90002',quantity=1,buyoutAmount=150,
        containsOwnerItem=false,containsAccountItem=false}}
    s.browseRows={single(90001,200),single(90002,150)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    near(s.counts[1],90002);FP.SearchEvent(key(90002,20),false)
    local previous=f.pause
    assert(previous and previous.seconds==4)
    s.tick(1);near(#s.counts,1);near(f.pause.seconds,3)
    Click(f.skip);s.tick();near(#s.counts,2);near(s.counts[2],90001)
    FP.SearchEvent(s.key,false)
    assert(f.pause and f.current.itemID==90001 and f.rows[1].data.itemID==90001)
    assert(not FP.ReviewDisenchantSingle(previous))
    s.tick(3.9);near(s.pages,0);s.tick(.2);s.tick()
    assert(not f.pause and f.quickScan:IsVisible() and not f.buyOne:IsShown())
    near(s.pages,1);near(#s.buys,0);assert(not s.popup)
    s.browseFull=true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_ADDED',s.browseRows);s.tick()
    assert(not FP.scanner.job);near(#s.counts,2)
    s.cleanup()
end)

test('a single at the cheapest price takes priority over a more profitable cached row for a fresh scroll',function()
    local s,f=singleFixture(true)
    FACTS[90002]={name='Second armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    local cached=FP.NewDisenchantDealScan()
    FP.CollectDisenchantDeal(cached,key(90002,20),'item:90002',1,100,false)
    FP.CommitDisenchantDeals(cached,FP.KeyString(key(90002,20)));FP.DisenchantDealsTick()
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    s.browseRows,s.browseFull={browseItem(90001,200)},true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    FP.SearchEvent(s.key,false)
    assert(f.pause and f.topDeal.itemID==90001 and f.rows[2].data.itemID==90002)
    assert(not f.buyOne:IsShown() and f.buyTop.enabled)
    local scroll=f.wheelArea:GetScript('OnMouseWheel')
    s.ready=false;scroll(f.wheelArea,-1);s.ready=true;s.tick(1.2)
    near(#s.buys,0);assert(f.pause)
    scroll(f.wheelArea,-1);scroll(f.wheelArea,-1)
    near(#s.buys,1);near(s.buys[1].id,101)
    s.ack(101);s.tick();near(#s.counts,1);near(#s.buys,1)
    FP.db.settings.disenchantWheelBuy=false;s.cleanup()
end)

test('a paused offer cannot silently change auction ID, cost, ownership, material quote or available gold',function()
    for _,change in ipairs({
        function(s) s.listings[1].auctionID=555 end,
        function(s) s.listings[1].buyoutAmount=205 end,
        function(s) s.listings[1].containsAccountItem=true end,
        function(s) s.listings[1].itemKey=key(90001,20,8) end,
        function(s) s.full=false end,
        function(s) s.balance=199 end,
        function() FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-601 end,
        function() FP.db.settings.disenchantDealMinUnitProfit=200 end,
    }) do
        local s,f=singleFixture()
        s.browseRows,s.browseFull={single(90001,200)},true
        FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
        FP.SearchEvent(s.key,false);assert(f.pause)
        change(s);Click(f.buyOne)
        assert(not f.pause and not s.popup and not FP.DealBuyBusy());near(#s.buys,0)
        s.cleanup()
    end
end)

test('multiple cheap copies, missing ownership, filters and combat never start a one-item pause',function()
    for _,change in ipairs({
        function(s) s.listings[2].buyoutAmount=200 end,
        function(s) s.listings[1].containsOwnerItem=nil end,
        function(s) s.listings[1].containsAccountItem=true end,
        function(s) s.listings[1].buyoutAmount=235 end,
        function(s) s.balance=150 end,
        function(s,f) f.search:SetText('no matches') end,
        function() InCombatLockdown=function() return true end end,
    }) do
        local s,f=singleFixture()
        s.browseRows,s.browseFull={single(90001,200)},true
        FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
        change(s,f);FP.SearchEvent(s.key,false)
        assert(not FP.scanner.singlePause and not f.pause and not s.popup);near(#s.buys,0)
        InCombatLockdown=function() return false end
        s.cleanup()
    end
end)

test('a single with a missing material gets just that price and an exact check ahead of further pages',function()
    local s,f=singleFixture()
    FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-601
    s.browseRows={single(90001,200)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    near(s.counts[1],10940);near(s.pages,0);assert(not f.pause)
    FP.SearchEvent(10940,true);s.tick();s.tick()
    near(s.counts[2],90001);near(s.pages,0)
    FP.SearchEvent(s.key,false);assert(f.pause)
    f.pauseSingles:SetChecked(false);Click(f.pauseSingles)
    s.tick();s.tick();near(s.pages,1);assert(not f.pause and not FP.db.settings.disenchantPauseSingles)
    FP.db.settings.disenchantPauseSingles=true;s.cleanup()
end)

test('losing a single to another buyer releases the scan without buying its expensive replacement',function()
    local s,f=singleFixture()
    local errors=Enum.AuctionHouseError
    Enum.AuctionHouseError={ItemNotFound=99}
    s.browseRows={single(90001,200)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    FP.SearchEvent(s.key,false);Click(f.buyOne);s.accept()
    table.remove(s.listings,1)
    events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',99)
    s.tick();s.tick();s.tick()
    assert(not s.popup:IsShown() and not FP.DealBuyBusy() and not f.pause)
    near(#s.buys,1);near(s.pages,1);near(FP.IncomingPurchase(90001),0)
    assert(not f.rows[1].data and FP.HasDisenchantRecheck())
    Enum.AuctionHouseError=errors;s.cleanup()
end)

test('a native browse taking over an early price check cannot mix its pages into Quick scan',function()
    local s,f=singleFixture()
    s.browseRows={single(90001,200)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    FP.SearchEvent(s.key,false);assert(f.pause)
    FP.YieldScanToSearch('SendBrowseQuery')
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED',{single(90002,5)})
    FP.ScanForegroundEvent('browse');s.tick(2);s.tick();s.tick()
    assert(not FP.scanner.job and not FP.scanner.singlePause)
    near(s.browseRequests,1);near(s.pages,0);near(#s.counts,1);near(#s.buys,0)
    s.cleanup()
end)

test('early checks and final ranking share a strict total budget with no duplicate queries',function()
    local s=quickFixture()
    assert(FP.StartDisenchantBrowse());s.tick()
    for page=1,8 do
        local rows={}
        for i=1,4 do
            local id=91000+page*10+i
            FACTS[id]={name='Armor '..id,class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
            rows[i]=single(id,100+i)
        end
        FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_ADDED',rows)
        for _=1,26 do
            s.tick()
            local scan=FP.scanner.job
            if not scan or scan.phase=='waitingPage' then break end
            if scan.sent then FP.SearchEvent(scan.current.key,false) end
        end
        if page==4 then near(#s.counts,8) end
    end
    local seen={}
    for _,id in ipairs(s.counts) do assert(not seen[id]);seen[id]=true end
    near(#s.counts,16);near(s.pages,7);near(#s.buys,0)
    assert(not FP.scanner.job);s.cleanup()
end)

test('pause relinquishes the AH after a receipt timeout without retrying and accounts for a later receipt once',function()
    local s,f=singleFixture()
    s.browseRows={single(90001,200)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    FP.SearchEvent(s.key,false);Click(f.buyOne);s.accept()
    s.tick(13);s.tick();s.tick();s.tick()
    assert(not FP.DealBuyBusy() and not f.pause)
    near(#s.buys,1);near(s.pages,1);near(FP.IncomingPurchase(90001),0)
    s.ack(101);s.ack(101)
    near(FP.IncomingPurchase(90001),1);near(#s.buys,1)
    s.cleanup()
end)

test('Stop during a pending offer clears the decision timer and ignores a late result',function()
    local s,f=singleFixture()
    s.browseRows={single(90001,200)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    FP.SearchEvent(s.key,false);local old=f.pause;assert(old)
    Click(f.stop);FP.SearchEvent(s.key,false);s.tick(5)
    assert(not FP.scanner.singlePause and not f.pause and not FP.ReviewDisenchantSingle(old))
    near(s.pages,0);near(#s.buys,0)
    s.cleanup()
end)

test('leaving the deals tab releases the offer and preserves the last completed check',function()
    local s,f=singleFixture()
    s.browseRows,s.browseFull={single(90001,200)},true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    FP.SearchEvent(s.key,false);local old=f.pause;assert(old)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy);s.tick(1)
    assert(not FP.scanner.singlePause and not FP.ReviewDisenchantSingle(old))
    near(#s.buys,0);near(FP.market.disenchantDeals.rows[s.identity].unit,200)
    s.cleanup()
end)

test('Quick scan works on full cooldown and only displays buyouts verified by exact item searches',function()
    local s=quickFixture()
    assert(FP.FullScanWait()>0)
    FACTS[90002]={name='Second armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    for i, listing in ipairs(s.listings) do listing.buyoutAmount=270+i end
    s.otherListings={{auctionID=201,itemKey=key(90002,20),itemLink='item:90002',quantity=1,buyoutAmount=190,
        containsOwnerItem=false,containsAccountItem=false}}
    local dust=FP.SharedObservation(FP.KeyString(key(10940)))
    dust.at,dust.unit=NOW-601,1
    FP.BeginFullScanVisit()
    FP.Navigate('deals','disenchant')
    local pane=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(pane.quickScan.enabled and not pane.scan.enabled)
    s.tick()
    assert(s.query and s.query.itemClassFilters[1].classID==2 and s.query.itemClassFilters[2].classID==4)
    s.browseRows={browseItem(90001,150)}
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick();near(s.pages,1)
    s.browseFull=true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_ADDED',{browseItem(90001,90),browseItem(90002,200),browseItem(90002,250)})
    near(FP.scanner.job.rows[1].minPrice,90)
    s.tick()
    local scan=FP.scanner.job
    near(#scan.targets,1);near(scan.targets[1].itemID,10940);near(#s.buys,0)
    assert(not FP.SharedObservation(FP.KeyString(key(90002,20))))
    assert(not pane.rows[1].data)
    s.responses();FP.RefreshVendorDealsUI()
    near(#s.counts,3);near(s.counts[2],90001);near(s.counts[3],90002)
    near(#s.buys,0);assert(scan.completed and pane.rows[1].data.itemID==90002 and pane.buy.enabled)
    near(pane.rows[1].data.unit,190)
    s.tick(3);near(s.browseRequests,1)
    s.cleanup()
end)

test('Quick scan keeps stale material values out of the shortlist after a refresh times out',function()
    local s=quickFixture()
    FACTS[90002]={name='Rare armor',class=4,quality=3,level=21,equip='INVTYPE_CHEST',gear=true}
    local dust=FP.SharedObservation(FP.KeyString(key(10940)))
    dust.at,dust.unit=NOW-601,5000
    assert(FP.StartDisenchantBrowse());s.tick()
    s.browseRows={browseItem(90001,80),{itemKey=key(90002,21),minPrice=110,totalQuantity=1}}
    s.browseFull=true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    -- The ready rare single need not wait for the other item's stale dust.
    near(#s.counts,1);near(s.counts[1],90002)
    FP.SearchEvent(key(90002,21),false);s.tick();s.tick()
    local materials=FP.scanner.job
    near(#materials.targets,1);near(materials.targets[1].itemID,10940)
    s.tick(21);s.tick(2);s.tick(21);s.tick();s.tick()
    assert(materials.completed and materials.failures==1)
    assert(not FP.scanner.job)
    for _,itemID in ipairs(s.counts) do assert(itemID~=90001) end
    s.cleanup()
end)

test('Quick scan spends its exact searches on gear that meets the wheel return floor',function()
    local s=quickFixture()
    FP.db.settings.disenchantWheelBuy=true
    FP.db.settings.disenchantDealMaxUnitPrice=nil
    FP.SetDisenchantWheelMinReturn(25)
    FACTS[90002]={name='Second armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    assert(FP.StartDisenchantBrowse());s.tick()
    s.browseRows,s.browseFull={browseItem(90001,300),browseItem(90002,200)},true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    local targets=FP.scanner.job.targets
    near(#targets,1);near(targets[1].itemID,90002)
    FP.db.settings.disenchantWheelBuy=false;s.cleanup()
end)

test('with pauses disabled Quick scan keeps the highest-profit row above a lower-profit confirmed deal',function()
    local s=quickFixture()
    FP.db.settings.disenchantPauseSingles=false
    FP.db.settings.disenchantWheelBuy=true
    FACTS[90002]={name='Lower profit armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    s.otherListings={{auctionID=201,itemKey=key(90002,20),itemLink='item:90002',quantity=1,buyoutAmount=225,
        containsOwnerItem=false,containsAccountItem=false}}
    local cached=FP.NewDisenchantDealScan()
    FP.CollectDisenchantDeal(cached,s.key,'item:90001',1,100,false)
    FP.CommitDisenchantDeals(cached,s.identity);FP.DisenchantDealsTick()
    FP.Navigate('deals','disenchant')
    local pane=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(FP.StartDisenchantBrowse());s.tick()
    s.browseRows,s.browseFull={browseItem(90002,225)},true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    local scan=FP.scanner.job
    assert(scan.quickGear and scan.sent)
    FP.SearchEvent(key(90002,20),false)
    near(pane.rows[1].data.itemID,90001);near(pane.rows[2].data.itemID,90002)
    assert(pane.buyTop:GetText()=='Scroll to check price')
    pane.wheelArea:GetScript('OnMouseWheel')(pane.wheelArea,-1)
    local priority=FP.scanner.purchaseJob
    assert(priority and priority.wheelCheck and priority.targets[1].itemID==90001)
    assert(FP.scanner.job==scan);near(#s.buys,0)
    FP.db.settings.disenchantPauseSingles=true
    FP.db.settings.disenchantWheelBuy=false;s.cleanup()
end)

test('a verified Quick Scan deal gets the next server opening for a scroll and the scan resumes after the receipt',function()
    local s=quickFixture()
    FP.db.settings.disenchantWheelBuy=true
    s.listings[2].buyoutAmount=200
    FACTS[90002]={name='More armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    local show=StaticPopup_Show
    StaticPopup_Show=function(...)
        local popup=show(...)
        popup.GetButton1=function(self) return self.button1 end
        popup.button1.Click=function() s.accept() end
        return popup
    end
    FP.Navigate('deals','disenchant')
    local pane=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(FP.StartDisenchantBrowse());s.tick()
    s.browseRows,s.browseFull={browseItem(90001,200),browseItem(90002,225)},true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    local scan=FP.scanner.job
    near(#s.counts,1);near(s.counts[1],90001)
    s.ready=false
    FP.SearchEvent(s.key,false)
    assert(pane.buyTop:GetText()=='Ready: scroll to buy' and scan.wheelPriorityUntil>CLOCK)
    local scroll=pane.wheelArea:GetScript('OnMouseWheel')
    scroll(pane.wheelArea,-1);near(#s.buys,0)
    s.ready=true;s.tick(.7)
    near(#s.counts,1);near(#s.buys,0);assert(FP.scanner.job==scan)
    scroll(pane.wheelArea,-1);near(#s.buys,1);near(s.buys[1].id,101)
    s.tick(1.1);near(#s.counts,1);assert(FP.scanner.job==scan)
    s.ack(101);s.tick(1)
    near(#s.counts,2);near(s.counts[2],90002);assert(FP.scanner.job==scan)
    FP.db.settings.disenchantWheelBuy=false;s.cleanup()
end)

test('Quick scan retries cold item metadata before deciding which materials to price',function()
    local s=quickFixture()
    local facts=FACTS[90001]
    facts.loading=true
    FP.SharedObservation(FP.KeyString(key(10940))).at=NOW-601
    assert(FP.StartDisenchantBrowse());s.tick()
    s.browseRows,s.browseFull={browseItem(90001,80)},true
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick()
    assert(FP.scanner.job.rankAgainAt and #s.counts==0)
    s.tick(1.1);assert(FP.scanner.job.rankAgainAt and #s.counts==0)
    facts.loading=nil
    s.tick(1.1)
    local materialJob=FP.scanner.job
    near(#materialJob.targets,1);near(materialJob.targets[1].itemID,10940)
    s.responses()
    assert(materialJob.completed);near(#s.counts,2);near(s.counts[2],90001)
    s.cleanup()
end)

test('Automatic disenchant checks save visible native offers and confirm buyouts when returning to Disenchanting',function()
    local s=quickFixture()
    FACTS[90002]={name='Second armor',class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
    for i, listing in ipairs(s.listings) do listing.buyoutAmount=270+i end
    s.otherListings={{auctionID=201,itemKey=key(90002,20),itemLink='item:90002',quantity=1,buyoutAmount=190,
        containsOwnerItem=false,containsAccountItem=false}}
    local visible={browseItem(90001,91),browseItem(90002,100),browseItem(90002,70,8)}
    local function entry(index) return visible[index] end
    local other=FP.KeyString(visible[2].itemKey)
    FP.BeginFullScanVisit()
    FP.Navigate('deals','disenchant');s.tick();near(s.browseRequests,1)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    s.tick();assert(not FP.scanner.job)
    FP.CaptureVisibleDisenchantGear(entry,1,2)
    assert(not FP.market.disenchantBrowseLeads)
    FP.scanner.nativeBrowseUsed,FP.scanner.nativeBrowseOwner=true,true
    FP.CaptureVisibleDisenchantGear(entry,1,2)
    local saved=FP.market.disenchantBrowseLeads
    assert(saved[s.identity] and saved[other] and not saved[FP.KeyString(visible[3].itemKey)])
    assert(not FP.SharedObservation(other));s.tick(5);near(#s.counts,0)
    -- A cached lead survives closing and reopening the AH in the same market.
    FP.BeginFullScanVisit()
    FP.Navigate('deals','disenchant');s.tick()
    FP.HoldScanForPurchase();FP.ReleasePurchaseScanHold();s.tick()
    assert(FP.scanner.job.targets[1].browseLead==saved[s.identity])
    s.responses();FP.RefreshVendorDealsUI()
    local row=AuctionHouseFrame.ForeverProfitDeals.disenchant.rows[1].data
    assert(row.itemID==90002 and row.source=='Seen on AH')
    near(row.unit,190);near(#s.buys,0);near(#s.counts,2)
    assert(saved[other].checkedAt and saved[s.identity].checkedAt)
    s.cleanup()
end)

test('Native equipment detail adds its exact buyout without a follow-up search and Stop prevents a restart',function()
    local s=quickFixture()
    FP.BeginFullScanVisit()
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    FP.scanner.nativeBrowseUsed,FP.scanner.nativeBrowseOwner=true,true
    FP.CaptureVisibleDisenchantGear(function() return browseItem(90001,20) end,1,1)
    AuctionHouseFrame.selection=browseItem(90001,20)
    AuctionHouseFrame.ItemBuyFrame:SetItemKey(s.key)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemBuy)
    s.full=false;FP.SearchEvent(s.key,false)
    assert(not FP.market.disenchantBrowseLeads[s.identity].checkedAt)
    s.full=true;FP.SearchEvent(s.key,false)
    assert(FP.market.disenchantBrowseLeads[s.identity].checkedAt)
    FP.Navigate('deals','disenchant');s.tick()
    local pane=AuctionHouseFrame.ForeverProfitDeals.disenchant
    assert(pane.rows[1].data.source=='Seen on AH')
    near(pane.rows[1].data.unit,200);near(#s.counts,0);near(s.browseRequests,0)
    FP.BeginFullScanVisit();s.tick(3)
    assert(pane.stop.enabled);Click(pane.stop);s.tick(5)
    assert(not FP.scanner.job);near(s.browseRequests,1);near(#s.buys,0)
    s.cleanup()
end)

test('Quick scan ignores native browse results, deduplicates variants and caps its search work',function()
    local s=quickFixture()
    assert(FP.StartDisenchantBrowse());s.tick()
    local job=FP.scanner.job
    FP.YieldScanToSearch('SendBrowseQuery')
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_ADDED',{browseItem(90001,50)})
    near(#job.rows,0)
    FP.ScanForegroundEvent('browse');s.tick(2);near(s.browseRequests,2)
    for page=1,8 do
        local rows={browseItem(90001,80,1),browseItem(90001,90,2),browseItem(90001,100,3)}
        for i=1,3 do
            local id=90100+page*3+i
            FACTS[id]={name='Armor '..id,class=4,quality=2,level=20,equip='INVTYPE_CHEST',gear=true}
            rows[#rows+1]=browseItem(id,110+i)
        end
        FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_ADDED',rows)
        s.tick()
    end
    local scan=FP.scanner.job
    near(s.pages,7);near(#scan.targets,16)
    near(scan.targets[1].key.itemSuffix,1);near(scan.targets[2].key.itemSuffix,2)
    assert(scan.targets[3].itemID~=90001 and #s.buys==0)
    s.cleanup()
end)
