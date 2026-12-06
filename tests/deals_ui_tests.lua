local originalIcon = C_Item.GetItemIconByID
local function icons() C_Item.GetItemIconByID = function(id) return 500000 + id end end
local function auction()
    local ah = NewAH(); FP.ahAttached = nil; FP.ahOpen = true; return ah
end

test('dedicated deal tabs and action links reuse the AH host without a duplicate main tab', function()
    local ah = auction(); DisenchantDealsFixture().finish(); FP.AttachAuctionUI()
    assert(not ah.ForeverProfitDeals.vendor and not ah.ForeverProfitDeals.disenchant)
    local tab = ah.Tabs[7]; assert(tab.displayMode == FP.vendorDealsMode and tab:GetText() == 'Vendor')
    -- Native tab OnClick forwards its displayMode to the ancestor AH.
    ah:SetDisplayMode(tab.displayMode)
    local host = ah.ForeverProfitDeals
    assert(host.vendor:IsVisible() and not ah.ForeverProfitRecipes:IsShown())
    ah:SetDisplayMode(FP.disenchantDealsMode)
    assert(host.disenchant:IsVisible() and not host.vendor:IsVisible())
    local frames = #FRAMES
    FP.Navigate('recipes', nil, true); assert(FP.frame:IsVisible())
    assert(not FP.frame.tabs.deals); FP.ShowWindow('deals')
    assert(not FP.frame:IsShown() and host.disenchant:IsVisible())
    ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy); assert(not host:IsVisible())
    ah:SetDisplayMode(tab.displayMode); assert(host.vendor:IsVisible())
    near(#FRAMES, frames)
end)

test('dedicated deal tab switching preserves a full scan and Stop cancels its pending response', function()
    auction(); FACTS[80001] = {name='Cheap material', sell=100, class=7}
    VendorDealsFixture({{id=80001,buyout=50}}); FP.Navigate('deals','vendor')
    assert(TestSendFullScan(FP.StartVendorDealScan)); local job = FP.scanner.job
    local host = AuctionHouseFrame.ForeverProfitDeals
    AuctionHouseFrame:SetDisplayMode(FP.disenchantDealsMode); assert(FP.scanner.job == job)
    assert(host.disenchant.stop.enabled and not host.disenchant.scan.enabled)
    AuctionHouseFrame:SetDisplayMode(FP.vendorDealsMode); assert(FP.scanner.job == job)
    Click(host.vendor.stop); assert(not FP.FullScanActive() and not host.vendor.stop.enabled)
end)

test('embedded pagination rebinds item icons and actions to the visible deal', function()
    auction(); icons(); local listings = {}
    for i=1,9 do
        local id=81000+i; FACTS[id]={name='Vendor deal '..i,sell=100+i,class=7}
        listings[#listings+1]={id=id,buyout=25}
    end
    VendorDealsFixture(listings).full(); FP.Navigate('deals','vendor')
    local panel=AuctionHouseFrame.ForeverProfitDeals.vendor
    near(#panel.rows,4); assert(panel.next.enabled)
    Click(panel.next); Click(panel.rows[3])
    local selected=panel.current; assert(selected == panel.rows[3].data)
    near(panel.rows[3].icon.texture,500000+selected.itemID)
    local find, found = FP.FindOnAH
    FP.FindOnAH=function(id,_,key) found={id=id,key=key}; return true end
    Click(panel.find); near(found.id,selected.itemID); assert(found.key == selected.key)
    FP.FindOnAH=find
    Click(panel.next); assert(panel.rows[1]:IsShown() and not panel.rows[2]:IsShown())
    near(panel.rows[1].icon.texture,500000+panel.rows[1].data.itemID)
    C_Item.GetItemIconByID=originalIcon
end)

test('vendor and DE purchases retain quantity and native confirmation from the embedded Deals page', function()
    for _,mode in ipairs({'vendor','disenchant'}) do
        auction(); icons()
        local s=mode=='vendor' and VendorBuyFixture(false) or DealBuyFixture()
        FP.Navigate('deals',mode); local panel=AuctionHouseFrame.ForeverProfitDeals[mode]
        panel.buyQuantity:SetText('2'); Click(panel.buy); s.responses()
        assert(FP.dealBuy.mode==mode and FP.dealBuy.identity==s.identity); near(FP.dealBuy.requested,2)
        near(FP.dealBuyFrame.icon.texture,590001)
        Click(FP.dealBuyFrame.buy); assert(s.popup:IsShown() and FP.dealBuy.phase=='confirming')
        near(#s.buys,0); assert(panel:IsVisible() and not FP.frame:IsShown())
        FP.StopDealBuy(); FP.dealBuyFrame:Hide(); s.popup:Hide()
    end
    C_Item.GetItemIconByID=originalIcon
end)

test('vendor embedded and standalone rows display buyout vendor and profit for one item', function()
    auction();FACTS[80001]={name='Vendor tunic',sell=100,class=4,level=20,gear=true}
    VendorDealsFixture({{id=80001,quantity=5,buyout=200},{id=80001,buyout=80}}).full()
    for _,standalone in ipairs({false,true}) do
        FP.Navigate('deals','vendor',standalone)
        local f=standalone and FP.frame.deals or AuctionHouseFrame.ForeverProfitDeals.vendor
        f.search:SetText('');FP.RefreshVendorDealsUI();local row=f.rows[1]
        assert(row.cost:GetText()==FP.CostText(40) and row.vendor:GetText()==FP.MoneyText(100,'price'))
        assert(row.profit:GetText()==FP.ProfitText(60) and not row.profit100)
        assert(not row.name:GetText():find('x6',1,true) and f.summary:GetText():find('per item',1,true))
        assert(f.details:GetText():find('150.0%',1,true) and f.details:GetText():find('stack of 5',1,true))
        f.buyQuantity:SetText('5');FP.RefreshVendorDealsUI()
        assert(row.profit:GetText()==FP.ProfitText(60) and row.cost:GetText()==FP.CostText(40))
    end
end)

test('vendor sort controls persist separately from disenchanting and rebind paged purchase actions', function()
    auction();icons();local listings={}
    for i=1,7 do
        FACTS[81000+i]={name=i==2 and 'Aardvark item' or 'Vendor item '..i,sell=100+i*10,class=7}
        listings[#listings+1]={id=81000+i,buyout=25}
    end
    local s=VendorDealsFixture(listings);s.full();FP.Navigate('deals','vendor')
    local f=AuctionHouseFrame.ForeverProfitDeals.vendor
    FP.db.settings.disenchantDealSort='cost'
    near(f.current.itemID,81007);assert(f.sort:GetText():find('Profit / item (highest)',1,true))
    Click(f.next);near(f.page,2);local frames,queries=#FRAMES,s.searches
    Click(f.sort);near(f.page,1);assert(FP.db.settings.vendorDealSort=='cost')
    Click(f.sort);near(f.current.itemID,81002);near(f.rows[1].icon.texture,581002)
    assert(FP.db.settings.vendorDealSort=='name' and FP.db.settings.disenchantDealSort=='cost')
    local start,requested=FP.StartDealBuy
    FP.StartDealBuy=function(id,quantity,mode) requested={id=id,quantity=quantity,mode=mode} end
    f.buyQuantity:SetText('2');Click(f.buy)
    assert(requested.id==f.current.identity and requested.quantity=='2' and requested.mode=='vendor')
    FP.StartDealBuy=start;near(#FRAMES,frames);near(s.searches,queries)
    FP.Navigate('deals','vendor',true)
    assert(FP.frame.deals.sort:GetText():find('Item name',1,true));near(FP.frame.deals.rows[1].data.itemID,81002)
    Click(FP.frame.deals.sort);near(FP.frame.deals.current.itemID,81007)
    FP.Navigate('deals','vendor');near(f.rows[1].data.itemID,81007)
    assert(f.sort:GetText():find('Profit / item (highest)',1,true))
    C_Item.GetItemIconByID=originalIcon
end)

test('DE embedded rows and details show one-item profit and hundred projection without batch totals', function()
    auction();DisenchantDealsFixture({{id=90001,quantity=3,buyout=600},{id=90001,buyout=300}}).finish()
    FP.Navigate('deals','disenchant');local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    local row=f.rows[1]
    assert(row.cost:GetText()==FP.CostText(200));assert(row.vendor:GetText()==FP.MoneyText(339.625,'estimate'))
    assert(row.profit:GetText()==FP.ProfitText(139.625));assert(row.profit100:GetText()==FP.ProfitText(13962.5))
    assert(not row.name:GetText():find('x4',1,true));assert(f.summary:GetText():find('per item',1,true))
    assert(f.details:GetText():find('stack of 3',1,true));assert(f.details:GetText():find('same unit prices',1,true))
    assert(f.details:GetText():find('69.8%',1,true));assert(f.sort:GetText():find('Avg profit (highest)',1,true))
    f.buyQuantity:SetText('5');FP.RefreshVendorDealsUI()
    assert(row.cost:GetText()==FP.CostText(200) and row.profit100:GetText()==FP.ProfitText(13962.5))
end)

test('DE sort selection resets pagination rebinds actions and persists across both hosts', function()
    auction();icons();local listings={}
    for i=1,7 do listings[#listings+1]={id=90000+i,buyout=100+i*10} end
    local s=DisenchantDealsFixture(listings)
    for i=2,7 do FACTS[90000+i]={name='Aardvark '..i,quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true} end
    s.finish();FP.Navigate('deals','disenchant');local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    near(f.current.itemID,90001);Click(f.next);near(f.page,2);f.buyQuantity:SetText('5')
    local count,queries=#FRAMES,s.searches
    Click(f.sort);near(f.page,1);assert(FP.db.settings.disenchantDealSort=='cost')
    Click(f.sort);assert(FP.db.settings.disenchantDealSort=='name');near(f.current.itemID,90002)
    near(f.rows[1].icon.texture,590002);assert(f.buyQuantity:GetText()=='1')
    local start,requested=FP.StartDealBuy
    FP.StartDealBuy=function(id,quantity,mode) requested={id=id,quantity=quantity,mode=mode} end
    f.buyQuantity:SetText('2');Click(f.buy)
    assert(requested.id==f.current.identity and requested.quantity=='2' and requested.mode=='disenchant')
    FP.StartDealBuy=start;near(#FRAMES,count);near(s.searches,queries)
    FP.Navigate('deals','disenchant',true);local standalone=FP.frame.disenchantDeals
    assert(standalone.sort:GetText():find('Item name',1,true));near(standalone.rows[1].data.itemID,90002)
    Click(standalone.sort);assert(FP.db.settings.disenchantDealSort=='profit');near(standalone.current.itemID,90001)
    FP.Navigate('deals','disenchant');assert(f.sort:GetText():find('Avg profit',1,true));near(f.rows[1].data.itemID,90001)
    C_Item.GetItemIconByID=originalIcon
end)

test('DE committed filters follow the active host without erasing an unfinished edit', function()
    auction();DisenchantDealsFixture().finish();FP.Navigate('deals','disenchant',true)
    local standalone=FP.frame.disenchantDeals
    FP.Navigate('deals','disenchant');local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    f.minimum:SetText('0.003');f.minimum:GetScript('OnEnterPressed')(f.minimum)
    f.affordable:SetChecked(true);Click(f.affordable)
    FP.Navigate('deals','disenchant',true)
    assert(standalone.minimum:GetText()=='0.003' and standalone.affordable:GetChecked())
    standalone.minimum:SetText('0.004');FP.RefreshVendorDealsUI()
    assert(standalone.minimum:GetText()=='0.004' and standalone.current)
    standalone.minimum:GetScript('OnEnterPressed')(standalone.minimum);assert(not standalone.current)
    FP.Navigate('deals','disenchant')
    assert(f.minimum:GetText()=='0.004' and not f.current)
end)

test('the DE maximum gold cost persists across hosts and can be cleared', function()
    auction(); DisenchantDealsFixture().finish(); FP.Navigate('deals','disenchant')
    local f=AuctionHouseFrame.ForeverProfitDeals.disenchant
    f.cap:SetText('0.02'); f.cap:GetScript('OnEnterPressed')(f.cap)
    near(FP.db.settings.disenchantDealMaxUnitPrice,200); assert(not f.current and f.recheck:GetText()=='Recheck matches')
    f.cap:SetText('2s'); f.cap:GetScript('OnEnterPressed')(f.cap)
    near(FP.db.settings.disenchantDealMaxUnitPrice,200); assert(f.capError and not f.buy.enabled)
    FP.Navigate('deals','disenchant',true); local standalone=FP.frame.disenchantDeals
    assert(standalone.cap:GetText()=='0.02' and not standalone.current)
    standalone.cap:SetText(''); standalone.cap:GetScript('OnEnterPressed')(standalone.cap)
    assert(not FP.db.settings.disenchantDealMaxUnitPrice and standalone.current)
    FP.frame:Hide()
end)

test('recipe buying rows show the pattern icon', function()
    icons(); RecipeMarketFixture(); FP.ShowRecipeMarket(165)
    local panel=AuctionHouseFrame.ForeverProfitRecipeMarket.panel
    near(panel.rows[1].icon.texture,500900) -- The book, not its crafted output (200).
    C_Item.GetItemIconByID=originalIcon
end)

test('stock and item history icons clear when switching to non-item summaries', function()
    icons(); EconomyFixture(); TEST_INV[0]={{itemID=30,stackCount=2}}; FP.CaptureBags()
    FP.RecordPurchase(30,2,100,'Test purchase'); FP.ShowTools('stock')
    local panel=FP.toolsFrame; panel.search:SetText(''); FP.RefreshToolsUI(); assert(panel.rows[1].icon:IsShown())
    assert(panel.rows[1].data and panel.rows[1].data.itemID==30,
        'Stock row missing: '..tostring(FP.lastError)..' / search '..panel.search:GetText())
    near(panel.rows[1].icon.texture,500030)
    FP.ShowTools('profit'); Click(panel.groups[1]); near(panel.rows[1].icon.texture,500030)
    Click(panel.groups[2]); assert(not panel.rows[1].icon:IsShown()); near(panel.rows[1].name:GetWidth(),265)
    Click(panel.groups[1]); assert(panel.rows[1].icon:IsShown()); near(panel.rows[1].name:GetWidth(),239)
    C_Item.GetItemIconByID=originalIcon
end)

test('price editor refreshes late item icons and hides unused recycled rows', function()
    EconomyFixture(); FACTS[30]={name='Light hide'}; FACTS[20]={name='Cured hide'}
    C_Item.GetItemIconByID=function() return 0 end
    FP.ShowPriceEditor({30,20}); near(FP.priceFrame.rows[1].icon.texture,134400)
    icons(); FP.ShowPriceEditor({20})
    near(FP.priceFrame.rows[1].icon.texture,500020); assert(not FP.priceFrame.rows[2].icon:IsShown())
    assert(FP.ItemName(20)=='Cured hide' and not FP.priceFrame.rows[1].title:GetText():find('|T',1,true))
    C_Item.GetItemIconByID=originalIcon
end)
