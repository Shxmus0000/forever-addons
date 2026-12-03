function SellingFixture()
    resetMarket(); FP.db.plan={}; TestRecipes({}); ForeverProfitAccountDB=nil
    FP.db.settings.cut=.05; FP.db.settings.duration=2; FP.db.settings.failedListings=1
    FP.db.sellSettings={noCompetitionMargin=30,holdPercent=70,skipCheapCount=3,skipGapPercent=20,
        itemWarn=2,itemHigh=3,commodityWarn=2,commodityHigh=5,autoPrice=true,autoListed=true}
    SALE_BAGS={{id=100,count=2,level=20},{id=100,count=3,level=20},{id=101,count=12,level=0}}
    FACTS[100]={name='Crafted Belt',sell=190,level=20,class=4};FACTS[101]={name='Light Leather',sell=10}
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot,IsValid=function(self) return SALE_BAGS[self.slot]~=nil end} end}
    C_Container={GetContainerNumSlots=function(bag) return bag==0 and #SALE_BAGS or 0 end,
        GetContainerItemInfo=function(_,slot) local r=SALE_BAGS[slot]; if r then return {itemID=r.id,stackCount=r.count,isLocked=r.locked} end end}
    C_Item.GetItemLink=function(loc) local r=SALE_BAGS[loc.slot]; return r and ('item:'..r.id) end
    C_Item.GetItemGUID=function(loc) return 'Item-'..loc.slot..'-'..SALE_BAGS[loc.slot].id end
    C_Item.GetItemCount=function(id) local n=0;for _,r in ipairs(SALE_BAGS) do if r.id==id then n=n+r.count end end;return n end
    C_AuctionHouse.GetItemKeyFromItem=function(loc) local r=SALE_BAGS[loc.slot];return r and key(r.id,r.level,r.suffix) end
    C_AuctionHouse.IsSellItemValid=function(loc) return SALE_BAGS[loc.slot] and not SALE_BAGS[loc.slot].bound end
    C_AuctionHouse.CalculateItemDeposit=function() return 20 end
    C_AuctionHouse.CalculateCommodityDeposit=function(_,_,q) return 2*q end
    C_AuctionHouse.SupportsCopperValues=function() return true end
    OWNED={};C_AuctionHouse.GetOwnedAuctions=function() return OWNED end
    Enum.AuctionStatus={Active=0,Sold=1}
    UnitGUID=function(unit) return unit=='npc' and 'auctioneer-test' or 'player-test' end
    save(100,400,10,20); save(101,40,100)
end

test('selling bags combine stacks but keep level and suffix variants apart',function()
    SellingFixture();local rows=FP.CarriedSaleItems();near(#rows,2);near(rows[1].count,5)
    SALE_BAGS[2].suffix=7;near(#FP.CarriedSaleItems(),3)
    SALE_BAGS[2].locked=true;near(#FP.CarriedSaleItems(),2)
    SALE_BAGS[1].bound=true;near(#FP.CarriedSaleItems(),1)
end)

test('ignored variants stay out of scans and can be shown and restored',function()
    SellingFixture();FP.db.sellIgnored[FP.KeyString(key(100,20))]=true
    near(#FP.CarriedSaleItems(),1);near(#FP.CarriedSaleItems(true),2)
    FP.db.sellSettings.showIgnored=true
    local rows=FP.SellingInventory();assert(rows[#rows].advice=='Ignored' and not rows[#rows].value)
    FP.StartSellingScan();near(#FP.scanner.job.targets,1);near(FP.scanner.job.targets[1].itemID,101)
end)

test('posting price skips only small unusually cheap quantities',function()
    SellingFixture();local k=key(100,20);local o=FP.NewObservation(k)
    FP.AddListing(o,100,2);FP.AddListing(o,110,1);FP.AddListing(o,400,10);FP.FinishObservation(o)
    near(FP.SuggestListingPrice(o,k),400)
    o.levels[1].quantity=4;near(FP.SuggestListingPrice(o,k),100)
    o.levels={{unit=100,quantity=1},{unit=120,quantity=4}};near(FP.SuggestListingPrice(o,k),100)
    o.at=NOW-601;assert(not FP.SuggestListingPrice(o,k))
end)

test('empty completed search uses history markup and never invents a baseline',function()
    SellingFixture();local k=key(100,20);local o=FP.FinishObservation(FP.NewObservation(k))
    near(FP.SuggestListingPrice(o,k),520)
    FP.market.saleHistory={};assert(not FP.SuggestListingPrice(o,k))
    o.complete=false;assert(not FP.SuggestListingPrice(o,k))
end)

test('selling value includes exact deposits across quantity and failed listings',function()
    SellingFixture();local row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{})
    near(row.count,5);near(row.deposit,100);near(row.firstNet,1900);near(row.net,1800);near(row.vendorTotal,950);assert(row.advice=='Auction')
    FP.db.settings.failedListings=10;row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{})
    near(row.net,900);assert(row.advice=='Vendor')
    C_AuctionHouse.CalculateItemDeposit=nil;row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{})
    assert(row.net==nil and row.advice=='Check fees')
end)

test('silver rounding is per gear listing and missing vendor value stays unresolved',function()
    SellingFixture();C_AuctionHouse.SupportsCopperValues=function() return false end
    local row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{});near(row.deposit,500)
    FACTS[100].loading=true;row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{});assert(row.advice=='Check fees')
end)

test('shopping plan protects reagents and valuable learned crafts have keep advice',function()
    SellingFixture();TestRecipes({[1]={name='Crafted Belt',outputID=100,outputCount=1,reagents={{itemID=101,quantity=2}}}})
    FP.db.plan[1]=2;local keep=FP.ReagentKeepReasons();assert(keep[101]:find('shopping plan',1,true))
    assert(FP.AssessSaleItem(FP.CarriedSaleItems()[2],keep).advice=='Keep')
    FP.db.plan={};keep=FP.ReagentKeepReasons();assert(keep[101]:find('Profitable craft',1,true))
end)

test('hold advice uses prior observations and ignores future or expired history',function()
    SellingFixture();local id=FP.KeyString(key(100,20))
    FP.market.saleHistory[id]={{unit=1000,at=NOW-3600},{unit=1000,at=NOW-1800}}
    assert(FP.AssessSaleItem(FP.CarriedSaleItems()[1],{}).advice=='Hold')
    FP.market.saleHistory[id]={{unit=1000,at=NOW+1},{unit=1000,at=NOW-8*86400}}
    assert(FP.SaleBaseline(key(100,20))==nil)
end)

test('repeated search events do not inflate history and history stays bounded',function()
    SellingFixture();local id=FP.KeyString(key(100,20));save(100,400,10,20);near(#FP.market.saleHistory[id],1)
    local now=NOW
    for i=1,55 do NOW=now+i*1800;save(100,400+i,10,20) end
    near(#FP.market.saleHistory[id],48);NOW=now
end)

test('preparing sale revalidates current bag contents and never posts an auction',function()
    SellingFixture();NewAH();local calls=0
    AuctionHouseFrame.SetPostItem=function(_,loc) calls=calls+1;near(SALE_BAGS[loc.slot].id,100) end
    C_AuctionHouse.PostItem=function() error('Posting must stay native and explicit') end
    assert(FP.OpenSaleItem(FP.KeyString(key(100,20))));near(calls,1)
    SALE_BAGS={};assert(not FP.OpenSaleItem(FP.KeyString(key(100,20))));near(calls,1)
end)

test('automatic suggestions preserve typed prices explicit row selections and bids',function()
    SellingFixture();local amount=100
    local frame={GetItem=function() return ItemLocation:CreateFromBagAndSlot(0,1) end,
        PriceInput={GetAmount=function() return amount end,SetAmount=function(_,n) amount=n end},
        GetDefaultPrice=function() return 100 end,GetSearchResultPrice=function() return 100 end}
    assert(FP.ApplySaleSuggestion(frame));near(amount,400)
    amount=987;assert(not FP.ApplySaleSuggestion(frame));near(amount,987)
    amount=100;frame.fpPriceEdited=true;assert(not FP.ApplySaleSuggestion(frame));near(amount,100)
    frame.fpPriceEdited=nil;frame.SecondaryPriceInput={IsShown=function() return true end,GetAmount=function() return 20 end}
    assert(not FP.ApplySaleSuggestion(frame));near(amount,100)
    frame.SecondaryPriceInput=nil;FP.db.sellSettings.autoPrice=false;assert(not FP.ApplySaleSuggestion(frame))
end)

test('undercut checks distinguish cheaper equal own and other variants',function()
    SellingFixture();local k=key(100,20);local own={auctionID=10,itemKey=k,buyoutAmount=2000,quantity=5,status=0}
    OWNED={own};local results={{itemKey=k,auctionID=10,buyoutAmount=2000,quantity=5,containsOwnerItem=true},
        {itemKey=k,auctionID=11,buyoutAmount=350,quantity=1},{itemKey=k,auctionID=12,buyoutAmount=400,quantity=1},
        {itemKey=key(100,25),auctionID=13,buyoutAmount=1,quantity=1},{itemKey=k,auctionID=14,buyoutAmount=20,quantity=1,containsAccountItem=true}}
    C_AuctionHouse.HasFullItemSearchResults=function() return true end;C_AuctionHouse.GetNumItemSearchResults=function() return #results end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return results[i] end
    FP.ReadSearchResults(k,false);local s=FP.AuctionCompetition(own)
    near(s.unit,400);near(s.cheaper,1);near(s.equal,1);near(s.lowest,350);assert(s.status:find('Undercut',1,true))
    results[2].buyoutAmount=300;FP.ReadSearchResults(k,false);s=FP.AuctionCompetition(own);assert(s.newLower)
    results[2].buyoutAmount=400;FP.ReadSearchResults(k,false);s=FP.AuctionCompetition(own);near(s.cheaper,0);assert(s.status:find('same-price',1,true))
end)

test('commodity ownership resolves unit and total prices without false undercuts',function()
    SellingFixture();local k=key(101);local own={auctionID=20,itemKey=k,buyoutAmount=400,quantity=10,status=0}
    local rows={{unit=40,quantity=10,own=true,auctionID=20,competitorQuantity=0},
        {unit=35,quantity=2,competitorQuantity=2},{unit=40,quantity=8,competitorQuantity=8}}
    FP.RecordCompetition(k,true,rows);local s=FP.AuctionCompetition(own);near(s.unit,40);near(s.cheaper,2);near(s.percent,10)
    own.buyoutAmount=40;s=FP.AuctionCompetition(own);near(s.unit,40);near(s.cheaper,2)
    own.auctionID=21;near(FP.AuctionCompetition(own).unit,40)
    rows[#rows+1]={unit=4,quantity=10,own=true,auctionID=22,competitorQuantity=0}
    FP.RecordCompetition(k,true,rows);assert(FP.AuctionCompetition(own).unit==nil)
end)

test('undercut check expires and changes venue without treating unknown as safe',function()
    SellingFixture();local own={auctionID=10,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0}
    FP.RecordCompetition(own.itemKey,false,{});assert(FP.AuctionCompetition(own).status=='No cheaper listings')
    local snapshot=FP.listed.snapshots[FP.KeyString(own.itemKey)];snapshot.at=NOW-601
    assert(FP.AuctionCompetition(own).status=='Old check / rescan')
    snapshot.at=NOW;FP.depositVenue='different';assert(FP.AuctionCompetition(own).status=='Scan needed')
    own.status=1;assert(FP.AuctionCompetition(own).status=='Sold')
    own.status=0;own.buyoutAmount=nil;assert(FP.AuctionCompetition(own).status=='Bid only')
end)

test('partial or missing search rows cannot replace the last complete check',function()
    SellingFixture();local k=key(100,20);FP.RecordCompetition(k,false,{{unit=350,quantity=1,competitorQuantity=1}})
    local previous=FP.listed.snapshots[FP.KeyString(k)]
    C_AuctionHouse.HasFullItemSearchResults=function() return false end
    assert(not FP.ReadSearchResults(k,false));assert(FP.listed.snapshots[FP.KeyString(k)]==previous)
    C_AuctionHouse.HasFullItemSearchResults=function() return true end;C_AuctionHouse.GetNumItemSearchResults=function() return 1 end
    C_AuctionHouse.GetItemSearchResultInfo=function() return nil end
    assert(not FP.ReadSearchResults(k,false));assert(FP.listed.snapshots[FP.KeyString(k)]==previous)
end)

test('listed scan deduplicates variants skips sold and bid-only and respects throttle',function()
    SellingFixture();OWNED={{auctionID=1,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0},
        {auctionID=2,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0},
        {auctionID=3,itemKey=key(100,25),buyoutAmount=500,quantity=1,status=0},
        {auctionID=4,itemKey=key(101),buyoutAmount=50,quantity=1,status=1},
        {auctionID=5,itemKey=key(102),quantity=1,status=0}}
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    C_AuctionHouse.SendSearchQuery=function() error('must wait') end
    assert(FP.StartListedScan(false));near(#FP.scanner.job.targets,2);assert(not FP.scanner.job.sent)
    FP.CancelScan();assert(FP.listed.paused)
end)

test('cancellation rechecks ownership and uses only the native confirmation',function()
    SellingFixture();OWNED={{auctionID=10,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0}}
    local dialogs=0;C_AuctionHouse.CanCancelAuction=function(id) return id==10 end
    C_AuctionHouse.CancelAuction=function() error('must confirm in native UI') end
    StaticPopup_Show=function(which,_,_,data) assert(which=='CANCEL_AUCTION');near(data.auctionID,10);dialogs=dialogs+1 end
    assert(FP.CancelOwnedAuction(10));near(dialogs,1);assert(not FP.CancelOwnedAuction(11))
    OWNED[1].status=1;assert(not FP.CancelOwnedAuction(10));FP.ahOpen=false;assert(not FP.CancelOwnedAuction(10));StaticPopup_Show=nil
end)

test('native selling tools display inventory and listed status with action controls',function()
    SellingFixture();NewAH();FP.ahAttached=nil;FP.AttachAuctionUI();assert(FP.ShowSellingTools('inventory'))
    local panel=AuctionHouseFrame.ForeverProfitSelling
    assert(panel:IsShown());assert(panel.details:GetText():find('Suggested price',1,true));Click(panel.secondary)
    assert(FP.db.sellIgnored[FP.KeyString(key(100,20))])
    OWNED={{auctionID=7,itemKey=key(101),quantity=10,buyoutAmount=400,status=0}}
    FP.RecordCompetition(key(101),true,{{unit=40,quantity=10,own=true,auctionID=7,competitorQuantity=0},{unit=30,quantity=5,competitorQuantity=5}})
    FP.ShowSellingTools('listed');assert(panel.summary:GetText():find('1 undercut',1,true));assert(panel.details:GetText():find('0s 30c',1,true))
    assert(panel.primary:GetText()=='Cancel auction' and panel.secondary:GetText()=='View competitors')
end)

test('selling settings validation persists independent pricing and undercut options',function()
    SellingFixture();FP.ShowSellSettings();local f=FP.sellSettingsFrame
    f.inputs.itemWarn:SetText('10');f.inputs.itemHigh:SetText('2');Click(FindButton(f,'Save'));assert(f:IsShown())
    f.inputs.itemHigh:SetText('20');f.inputs.noCompetitionMargin:SetText('45');f.autoPrice:SetChecked(false);Click(FindButton(f,'Save'))
    assert(not f:IsShown());near(FP.db.sellSettings.noCompetitionMargin,45);assert(not FP.db.sellSettings.autoPrice)
end)

test('disenchant values need no samples while sale advice requires access and fresh prices',function()
    SellingFixture();FACTS[100].quality=2;local k=key(100,20)
    save(10940,1000,100);save(10939,1000,100);save(10978,1000,100)
    local value=FP.DisenchantEstimate(k);near(value.net,2113.75);near(value.samples,0);assert(not value.canDisenchant)
    assert(FP.AssessSaleItem(FP.CarriedSaleItems()[1],{}).advice~='Disenchant')
    C_SpellBook={ContainsAnyDisenchantSpell=function() return true end};FP.UpdateDisenchanter()
    local row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{});assert(row.advice=='Disenchant')
    FP.market.quotes[FP.KeyString(key(10940))].at=NOW-FP.db.settings.maxAge-1
    assert(not FP.DisenchantEstimate(k).net);assert(FP.AssessSaleItem(FP.CarriedSaleItems()[1],{}).advice~='Disenchant');C_SpellBook=nil
end)

test('disenchant recorder attributes only a successful cast and received loot',function()
    SellingFixture();C_SpellBook={ContainsAnyDisenchantSpell=function() return true end};FP.UpdateDisenchanter()
    GetNumLootItems=function() return 1 end;GetLootSlotLink=function() return 'item:101' end;GetLootSlotInfo=function() return 0,'Leather',2 end
    FP.DisenchantEvent('UNIT_SPELLCAST_START','player','cast1',13262)
    FP.DisenchantEvent('UNIT_SPELLCAST_SUCCEEDED','player','cast1',13262)
    FP.DisenchantEvent('LOOT_READY');SALE_BAGS[1].count=1;SALE_BAGS[3].count=14;FP.DisenchantEvent('LOOT_CLOSED')
    local sample=ForeverProfitAccountDB.markets[FP.marketKey].outcomes[FP.KeyString(key(100,20))]
    near(sample.count,1);near(sample.materials[101],2)
    FP.DisenchantEvent('BAG_UPDATE_DELAYED');near(sample.count,1)
    FP.DisenchantEvent('UNIT_SPELLCAST_START','player','cast2',13262);FP.DisenchantEvent('UNIT_SPELLCAST_INTERRUPTED','player','cast2',13262)
    FP.DisenchantEvent('LOOT_OPENED');FP.DisenchantEvent('LOOT_CLOSED');near(sample.count,1)
    C_SpellBook=nil
end)

test('real native Sell price selection accepts advice and protects typed matching prices',function()
    SellingFixture();NewAH();local ah=AuctionHouseFrame;local frame=ah.ItemSellFrame
    local amount=100;local location=ItemLocation:CreateFromBagAndSlot(0,1)
    frame.PriceInput={GetAmount=function() return amount end,SetAmount=function(_,v) amount=v end,
        MoneyInputFrame={GoldBox=CreateFrame('EditBox',nil,frame)}}
    frame.SecondaryPriceInput={IsShown=function() return false end}
    frame.GetItem=function() return location end;frame.SetItem=function(_,loc) location=loc end
    frame.GetDefaultPrice=function() return 100 end
    frame.GetSearchResultPrice=function(self) return self.searchResultPrice end
    frame.ClearSearchResultPrice=function(self) self.searchResultPrice=nil end
    frame.listDisplayedItemKey=key(100,20)
    local results={{itemKey=key(100,20),buyoutAmount=10,quantity=1},{itemKey=key(100,20),buyoutAmount=400,quantity=1}}
    frame.GetBestEntry=function() return results[1] end
    frame.GetItemSellList=function() return {SetSelectedEntry=function(_,r) if r then amount=r.buyoutAmount;frame.searchResultPrice=amount end end} end
    frame.UpdatePriceSelection=REAL_ITEM_PRICE_SELECTION
    C_AuctionHouse.ShouldAutoPopulatePrice=function() return true end
    C_AuctionHouse.HasFullItemSearchResults=function() return true end
    C_AuctionHouse.GetNumItemSearchResults=function() return #results end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return results[i] end
    FP.ahAttached=nil;FP.AttachAuctionUI();frame:UpdatePriceSelection();near(amount,400)
    amount=100;local input=frame.PriceInput.MoneyInputFrame.GoldBox;input:GetScript('OnTextChanged')(input,true)
    frame:UpdatePriceSelection()
    near(amount,100);assert(frame.fpPriceEdited)
    amount=777;input:GetScript('OnTextChanged')(input,true);frame:UpdatePriceSelection();near(amount,777)
    location=ItemLocation:CreateFromBagAndSlot(0,2);amount=100;frame:UpdatePriceSelection()
    near(amount,400);assert(not frame.fpPriceEdited)
end)

test('listed automatic checks wait for completion then a minute and stop when hidden',function()
    SellingFixture();NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    OWNED={{auctionID=1,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0}}
    local requests=0;C_AuctionHouse.SendSearchQuery=function() requests=requests+1 end
    C_AuctionHouse.HasFullItemSearchResults=function() return true end
    C_AuctionHouse.GetNumItemSearchResults=function() return 0 end
    FP.ShowSellingTools('listed');FP.ListedTick();near(requests,1)
    FP.SearchEvent(key(100,20),false);FP.ScanTick();assert(not FP.scanner.job)
    local before=CLOCK;CLOCK=before+59;FP.ListedTick();near(requests,1)
    CLOCK=before+61;FP.ListedTick();near(requests,2)
    FP.CancelScan();CLOCK=CLOCK+61;FP.ListedTick();near(requests,2)
    FP.listed.paused=false;AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy);FP.ListedTick();near(requests,2);CLOCK=before
end)

test('competitor shortcut prefills only cheaper quantities and never purchases',function()
    SellingFixture();NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    assert(FP.FindCompetition(key(101),40,true))
    ReceiveCommodityResults({{unitPrice=30,quantity=7,numOwnerItems=2},{unitPrice=40,quantity=12,numOwnerItems=0}})
    FP.ApplyCompetitionQuantity(101);near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),5)
    AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged,2)
    FP.ApplyCompetitionQuantity(101);near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),2)
    assert(not C_AuctionHouse.StartCommoditiesPurchase)
end)

test('uncertain account ownership never reports a clear market',function()
    SellingFixture();local k=key(101);local own={itemKey=k,auctionID=5,buyoutAmount=400,quantity=10,status=0}
    FP.RecordCompetition(k,true,{{unit=40,quantity=10,own=true,auctionID=5,competitorQuantity=0},
        {unit=30,quantity=20,ownershipUncertain=true,competitorQuantity=0}})
    local s=FP.AuctionCompetition(own);assert(s.status=='Ownership incomplete / rescan' and s.severity==-1)
end)

test('opening listed tools refreshes its independent owned buffer without replacing recipe scans',function()
    SellingFixture();NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    local queries=0;C_AuctionHouse.QueryOwnedAuctions=function() queries=queries+1 end
    local job={kind='targets',automatic=true,purpose=nil,targets={}};FP.scanner.job=job
    FP.ShowSellingTools('listed');assert(FP.scanner.job==job);near(queries,1);assert(FP.listed.awaitOwned)
    local sent=0;C_AuctionHouse.SendSearchQuery=function() sent=sent+1 end
    FP.ListedTick();near(sent,0)
    FP.scanner.job=nil;FP.ListedTick();near(queries,1);assert(FP.listed.awaitOwned)
    OWNED={{auctionID=1,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0}}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');FP.ListedTick();near(sent,1)
    FP.CancelScan();FP.RefreshOwnedAuctions();near(queries,1)
end)

test('a timed-out owned refresh cannot certify stale cached auctions as current',function()
    SellingFixture();NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    OWNED={{auctionID=1,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0}}
    C_AuctionHouse.QueryOwnedAuctions=function() end
    FP.ShowSellingTools('listed');assert(FP.AuctionCompetition(OWNED[1]).status=='Refreshing owned auctions')
    local before=CLOCK;CLOCK=CLOCK+11;FP.ListedTick();assert(FP.listed.paused and not FP.listed.awaitOwned)
    assert(FP.AuctionCompetition(OWNED[1]).status=='Refresh listed auctions');assert(not FP.StartListedScan(false))
    CLOCK=before
end)

SellingFixture();FP.ahOpen=false;AuctionHouseFrame:Hide()
