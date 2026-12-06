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
    assert(not pane.quickScan and not pane.scan.enabled)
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
    FP.DisenchantBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');s.tick();s.tick()
    local materials=FP.scanner.job
    near(#materials.targets,1);near(materials.targets[1].itemID,10940)
    s.tick(21);s.tick(2);s.tick(21);s.tick();s.tick()
    assert(materials.completed and materials.failures==1)
    local targets=FP.scanner.job.targets
    near(#targets,1);near(targets[1].itemID,90002)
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

test('Quick scan keeps the highest-profit row first when a lower-profit confirmed deal arrives',function()
    local s=quickFixture()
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
