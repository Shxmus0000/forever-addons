local originalMoney, originalCombat = GetMoney, InCombatLockdown
local originalPopup, originalShow = StaticPopup_FindVisible, StaticPopup_Show
local originalAPI = FP.Copy(C_AuctionHouse)
local originalInstant, originalDetailed, originalProfile = C_Item.GetItemInfoInstant, C_Item.GetDetailedItemLevelInfo, debugprofilestop

local function observation(k, prices)
    local quote = FP.NewObservation(k, NOW, 'Full AH scan')
    for _, band in ipairs(prices) do FP.AddListing(quote, band[1], band[2] or 1) end
    return FP.FinishObservation(quote)
end

local function item(s, id, price)
    return {auctionID=id,itemKey=s.key,quantity=1,buyoutAmount=price,containsOwnerItem=false,containsAccountItem=false}
end

local function itemFixture()
    FP.StopFlipBatch()
    local s=AuctionBuyFixture()
    FP.db.settings.cut=0.05
    s.listings={item(s,101,600),item(s,102,600),item(s,103,2200),item(s,104,2500)}
    s.offer=FP.FlipEstimate(observation(s.key,{{600,2},{2200},{2500}}))
    return s
end

local function prepareItem(s,budget)
    assert(FP.StartFlipBatch({s.offer},budget))
    FP.FlipBatchTick(); s.responses(); FP.FlipBatchTick()
    local popup=s.popup
    assert(popup and popup:IsShown())
    popup.GetButton1=function(self) return self.button1 end
    popup.button1.Click=function(self) s.accept() end
    FP.RefreshFlipWheel()
    return FP.flipWheel.buy
end

test('a full market scan discovers and ranks unrelated flips without a wishlist',function()
    FACTS[80001]={name='Copper trinket',class=7,bind=0,sell=2}
    FACTS[80002]={name='Heavy powder',class=7,bind=0,sell=2}
    local s=VendorDealsFixture({{id=80001,buyout=600},{id=80001,buyout=2200},{id=80001,buyout=2500},
        {id=80002,buyout=300},{id=80002,buyout=1200}})
    FP.db.wishlist={}; FP.db.settings.cut=0.05
    assert(TestSendFullScan(FP.StartFullScan)); FP.ReplicateEvent()
    for _=1,20 do if not FP.scanner.job then break end; s.tick() end
    SlashCmdList.FOREVERPROFIT('flips')
    local f=FP.flipFrame
    assert(f:IsVisible() and #f.rows==1 and f.rows[1].key.itemID==80001)
    near(f.rows[1].profit,1490); assert(f.lines[1].review:IsEnabled() and f.arm:IsEnabled())
    assert(not FP.flipBatch and not FP.dealBuy)
end)

test('flip candidates appear before the full read and update when a later price band invalidates them',function()
    local rows={{id=80001,buyout=600},{id=80001,buyout=2200},{id=80001,buyout=2500}}
    for index=4,420 do rows[index]={id=80002,buyout=0} end
    rows[201]={id=80001,buyout=700}
    rows[420]={id=80002,buyout=100,missingQuantity=true}
    local s=FullMetadataFixture(rows)
    FP.db.settings.cut=.05
    FP.Navigate('flips',nil,true)
    assert(TestSendFullScan()); FP.ReplicateEvent()
    s.tick(); FP.FlipPreviewTick()
    local job, f=FP.scanner.job,FP.flipFrame
    assert(job.phase=='reading' and job.cursor<job.count and not FP.market.lastFullScan)
    near(#f.rows,1); near(f.rows[1].profit,1490); assert(f.lines[1].review:IsEnabled())
    assert(f.pages:GetText():find('preliminary',1,true))
    s.tick(); FP.FlipPreviewTick()
    assert(FP.scanner.job==job and job.phase=='reading'); near(#f.rows,0)
    FP.CancelScan(); assert(not FP.ActiveFlipPreview() and not FP.flipBatch)
end)

test('a partial snapshot retains resolved flip candidates during metadata loading and after finalization',function()
    local s=FullMetadataFixture({{id=80001,buyout=600},{id=80001,buyout=2200},{id=80001,buyout=2500},
        {id=80002,buyout=300},{id=80002,buyout=2400},{id=80002,buyout=2500},{id=80002,buyout=200,missingQuantity=true},
        {buyout=10,missingLink=true}})
    FP.db.settings.cut=.05
    FP.Navigate('flips',nil,true); s.begin(); FP.FlipPreviewTick()
    local f=FP.flipFrame
    assert(FP.scanner.job.phase=='loading'); near(#f.rows,2)
    near(FP.scanner.job.attempt.responseEvents,1); assert(not FP.flipBatch and not FP.dealBuy)
    CLOCK=CLOCK+16; NOW=NOW+16; FP.ScanTick()
    assert(not FP.scanner.job and FP.market.lastPartialScan)
    assert(not FP.SharedObservation(FP.KeyString(key(80001))))
    near(#f.rows,1); near(f.rows[1].key.itemID,80001); assert(f.lines[1].review:IsEnabled())
    FP.NoteScanPurchase(80001); FP.RefreshFlipUI(); near(#f.rows,0)
end)

test('old quotes, inadequate comparisons and a lower history estimate cannot promote flips',function()
    SellingFixture(); FP.db.settings.cut=0.05
    local k=key(100,20,7); local id=FP.KeyString(k)
    assert(not FP.FlipEstimate(observation(k,{{600},{2200}})))
    assert(not FP.FlipEstimate(observation(k,{{1000},{1100},{3000}})))
    local quote=observation(k,{{600},{2200},{2500}})
    FP.market.saleHistory[id]={{unit=650,at=NOW-3600},{unit=660,at=NOW-7200},{unit=670,at=NOW-10800}}
    assert(not FP.FlipEstimate(quote))
    FP.market.saleHistory[id]=nil; FP.market.quotes[id]=quote
    near(#FP.FlipRows(NOW),1); NOW=NOW+901; near(#FP.FlipRows(quote.at),0)
end)

test('the flip wheel submits one prepared auction and respects the session budget',function()
    local s=itemFixture(); local buy=prepareItem(s,600)
    local wheel=buy:GetScript('OnMouseWheel')
    assert(buy:IsEnabled()); near(#s.buys,0)
    wheel(buy,1); near(#s.buys,0)
    wheel(buy,-1); wheel(buy,-1); near(#s.buys,1); near(s.buys[1].id,101)
    FP.FlipBatchTick(); assert(FP.flipBatch and FP.flipBatch.index==1 and not buy:IsEnabled())
    s.ack(101); s.tick(); FP.FlipBatchTick(); FP.FlipBatchTick()
    assert(not FP.flipBatch and not FP.flipWheel:IsShown()); near(#s.buys,1)
end)

test('the flip queue rechecks resale depth instead of buying from the snapshot alone',function()
    local s=itemFixture(); table.remove(s.listings,4)
    assert(FP.StartFlipBatch({s.offer},2000)); FP.FlipBatchTick(); s.responses()
    assert(FP.dealBuy.phase=='paused'); FP.FlipBatchTick(); FP.FlipBatchTick()
    assert(not s.popup and not FP.flipBatch); near(#s.buys,0)
end)

test('the flip queue advances across variants only after receipts and rejects a replaced popup',function()
    local s=itemFixture(); s.offer.quantity=1
    local nextKey=key(s.key.itemID,s.key.itemLevel,7)
    local second=FP.FlipEstimate(observation(nextKey,{{600},{2100},{2400}}))
    assert(FP.StartFlipBatch({s.offer,second},1200)); FP.FlipBatchTick(); s.responses(); FP.FlipBatchTick()
    local popup=s.popup
    popup.GetButton1=function(self) return self.button1 end
    popup.button1.Click=function() s.accept() end
    assert(FP.BuyFlipWithWheel()); FP.FlipBatchTick(); near(FP.flipBatch.index,1); near(#s.buys,1)
    s.ack(101); s.tick(); FP.FlipBatchTick()
    s.listings={item(s,105,600),item(s,106,2100),item(s,107,2400)}
    for _,row in ipairs(s.listings) do row.itemKey=nextKey end
    FP.FlipBatchTick(); s.responses(); FP.FlipBatchTick()
    assert(FP.KeyString(FP.dealBuy.key)==FP.KeyString(nextKey)); near(FP.flipBatch.spent,600)
    popup=s.popup; popup.GetButton1=function(self) return self.button1 end
    popup.button1.Click=function() s.accept() end
    local data=popup.data
    popup.data={auctionID=999,buyout=1}
    assert(not FP.BuyFlipWithWheel()); near(#s.buys,1)
    popup.data=data; assert(FP.BuyFlipWithWheel()); near(#s.buys,2); near(s.buys[2].id,105)
    s.ack(105); s.tick(); FP.FlipBatchTick(); FP.FlipBatchTick()
    assert(not FP.flipBatch); near(s.buys[1].price+s.buys[2].price,1200)
end)

test('restricted native buttons stop the flip wheel and leave the matching purchase available',function()
    local s=itemFixture(); local buy=prepareItem(s,2000)
    s.popup.button1.HasAccessConstraints=function() return true end
    buy:GetScript('OnMouseWheel')(buy,-1)
    assert(not FP.flipBatch and s.popup:IsShown()); near(#s.buys,0)
    FP.StopDealBuy(); FP.dealBuyFrame:Hide()
end)

test('the flip wheel can submit the verified commodity batch in one input',function()
    FP.StopFlipBatch()
    local s=VendorBuyFixture(true,{{unitPrice=100,quantity=10,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=400,quantity=20,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=600,quantity=20,containsOwnerItem=false,containsAccountItem=false}})
    local popup=s.commodityPopup
    popup.BuyNowButton=CreateFrame('Button',nil,popup)
    popup.BuyNowButton.Click=function() s.acceptCommodity() end
    FP.db.settings.cut=0.05
    local offer=FP.FlipEstimate(observation(s.key,{{100,10},{400,20},{600,20}}))
    assert(FP.StartFlipBatch({offer},700)); FP.FlipBatchTick(); s.responses(); FP.FlipBatchTick()
    local buy=FP.flipWheel.buy; assert(buy:IsEnabled()); near(#s.buys,0)
    buy:GetScript('OnMouseWheel')(buy,-1); near(#s.buys,1); near(s.buys[1].quantity,7); near(s.buys[1].price,700)
    s.ackCommodity(); s.tick(); FP.FlipBatchTick(); FP.FlipBatchTick()
    assert(not FP.flipBatch); near(#s.buys,1)
end)

FP.StopFlipBatch(); FP.flipBatchMessage=nil; FP.dealBuy=nil; FP.lastBuySearch=nil; FP.partialFlipPreview=nil
if FP.frame then FP.frame:Hide() end
GetMoney,InCombatLockdown=originalMoney,originalCombat
StaticPopup_FindVisible,StaticPopup_Show=originalPopup,originalShow
C_AuctionHouse=originalAPI; FP.ScannerHooks()
C_Item.GetItemInfoInstant,C_Item.GetDetailedItemLevelInfo,debugprofilestop=originalInstant,originalDetailed,originalProfile
