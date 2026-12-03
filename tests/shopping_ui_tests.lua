test('Find button prefills five missing leather after subtracting bags at click time',function()
    FP.db.plan={[1]=3};BAGS[20]=0;BAGS[30]=6
    FP.ShowWindow('shopping');local panel=AuctionHouseFrame.ForeverProfitShopping
    local row=panel.rows[1];near(row.data.itemID,20);near(row.data.missing,18)
    BAGS[20]=13 -- Bag change arrives before the UI redraw.
    Click(row); Click(panel.find)
    local buy=AuctionHouseFrame.CommoditiesBuyFrame
    near(buy.BuyDisplay:GetQuantitySelected(),5);near(buy.ItemList.quantitySelected,5)
    assert(AuctionHouseFrame.displayMode==AuctionHouseFrameDisplayMode.CommoditiesBuy)
    assert(not C_AuctionHouse.StartCommoditiesPurchase and not C_AuctionHouse.PlaceBid)
end)

test('native asynchronous commodity results keep the requested quantity and calculate total',function()
    ReceiveCommodityResults({{unitPrice=100,quantity=3,numOwnerItems=0},{unitPrice=200,quantity=20,numOwnerItems=0}})
    local buy=AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay
    near(buy:GetQuantitySelected(),5);near(buy.totalPrice,700)
end)

test('user quantity edits are not overwritten by a delayed addon callback',function()
    AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged,2)
    ReceiveCommodityResults(COMMODITY_RESULTS);FP.Refresh()
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),2)
end)

test('native quantity clamps the shopping request to available stock excluding own auctions',function()
    FP.ShowWindow('shopping');assert(FP.FindShoppingItem(20))
    ReceiveCommodityResults({{unitPrice=100,quantity=5,numOwnerItems=2}})
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),3)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay.totalPrice,300)
end)

test('empty AH results use zero quantity and do not initiate a purchase',function()
    FP.ShowWindow('shopping');assert(FP.FindShoppingItem(20));ReceiveCommodityResults({})
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),0)
end)

test('shared ingredients across plans are combined for the native buy quantity',function()
    local other={id=2,name='Another craft',outputID=10,outputCount=1,reagents={{itemID=20,quantity=4}}}
    TestRecipes({[1]=FP.db.recipes[1],[2]=other});FP.db.plan[2]=2;BAGS[20]=21
    FP.ShowWindow('shopping');assert(FP.FindShoppingItem(20))
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),5)
end)

test('covered or removed shopping items cannot open a stale purchase request',function()
    FP.ShowWindow('shopping');local selection=AuctionHouseFrame.selection
    BAGS[20]=26;assert(not FP.FindShoppingItem(20));assert(selection==AuctionHouseFrame.selection)
    FP.db.plan={};BAGS[20]=0;assert(not FP.FindShoppingItem(20));assert(selection==AuctionHouseFrame.selection)
end)

test('noncommodity Find preserves native individual auction selection',function()
    FACTS[40]={class=4,level=12};assert(FP.FindOnAH(40,5))
    assert(AuctionHouseFrame.displayMode==AuctionHouseFrameDisplayMode.ItemBuy)
    assert(not C_AuctionHouse.PlaceBid)
end)

test('Find opens native search while throttled but still waits for unloaded item identities',function()
    local ready=C_AuctionHouse.IsThrottledMessageSystemReady
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    local requests=AuctionHouseFrame.searchRequests
    assert(FP.FindOnAH(20,5));near(AuctionHouseFrame.selection.itemKey.itemID,20)
    near(AuctionHouseFrame.searchRequests,requests+1)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),5)
    C_AuctionHouse.IsThrottledMessageSystemReady=ready
    local selection=AuctionHouseFrame.selection
    local info=C_AuctionHouse.GetItemKeyInfo;C_AuctionHouse.GetItemKeyInfo=function() return nil end
    assert(not FP.FindOnAH(20,5));assert(selection==AuctionHouseFrame.selection)
    C_AuctionHouse.GetItemKeyInfo=info
end)
FP.db.plan={[1]=3};BAGS={};FP.ShowWindow('recipes')
