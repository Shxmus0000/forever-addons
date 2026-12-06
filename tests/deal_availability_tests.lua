local originalInfo=C_Item.GetItemInfo

test('vendor counts sum only the cheapest price band and reset when a lower offer arrives',function()
    FACTS[80001]={name='Vendor material',sell=100,class=7}
    local s=VendorDealsFixture({{id=80001,quantity=10,buyout=900},{id=80001,quantity=3,buyout=150},
        {id=80001,quantity=2,buyout=100},{id=80001,quantity=8,buyout=400,owner='Tester'}})
    s.full();local row=FP.VendorDealRows()[1]
    near(row.unitAvailable,5);near(row.quantity,15);near(row.unit,50);near(row.unitProfit,50)
    s.commodities(80001,{{unitPrice=40,quantity=7,containsOwnerItem=false,containsAccountItem=false},
        {unitPrice=50,quantity=20,containsOwnerItem=false,containsAccountItem=false}})
    row=FP.VendorDealRows()[1];near(row.unitAvailable,7);near(row.unit,40);near(row.unitProfit,60)
end)

test('legacy vendor counts are recovered only when the stored offers all share one price',function()
    FACTS[80001]={name='Vendor material',sell=100,class=7}
    local s=VendorDealsFixture({{id=80001,quantity=5,buyout=250},{id=80001,buyout=80}});s.full()
    local row=FP.VendorDealRows()[1];row.unitAvailable=nil
    assert(FP.VendorDealRows()[1].unitAvailable==nil)
    s.commodities(80001,{{unitPrice=50,quantity=17,containsOwnerItem=false,containsAccountItem=false}})
    row=FP.VendorDealRows()[1];row.unitAvailable=nil
    near(FP.VendorDealRows()[1].unitAvailable,17)
end)

test('DE counts combine same-price whole auctions without including dearer prices or own items',function()
    local s=DisenchantDealsFixture({{id=90001,quantity=2,buyout=400},{id=90001,quantity=3,buyout=600},
        {id=90001,quantity=20,buyout=6000},{id=90001,buyout=200,owner='Tester'}})
    s.finish();local row=FP.DisenchantDealRows()[1]
    near(row.unitAvailable,5);near(row.quantity,25);near(row.averageProfit,139.625);near(row.profit100,13962.5)
    s.items(row.key,{{itemKey=row.key,itemLink='item:90001',buyoutAmount=250,quantity=1,containsOwnerItem=false,containsAccountItem=false}})
    FP.DisenchantDealsTick();row=FP.DisenchantDealRows()[1]
    near(row.unitAvailable,1);near(row.unit,250);near(row.averageProfit,89.625)
end)

test('both deal panels show counts under unit prices without multiplying profit or requested buys',function()
    for _,mode in ipairs({'vendor','disenchant'}) do
        NewAH();FP.ahAttached=nil
        local s=DisenchantDealsFixture({{id=90001,quantity=5,buyout=200},{id=90001,buyout=80}})
        FACTS[90001].sell=100;s.finish(FP.StartVendorDealScan);FP.Navigate('deals',mode)
        local f=AuctionHouseFrame.ForeverProfitDeals[mode];local row=f.rows[1]
        assert(row.available:GetText()=='At price: '..FP.ColorText(5,'price'))
        local cost,profit,projection=row.cost:GetText(),row.profit:GetText(),row.profit100 and row.profit100:GetText()
        f.buyQuantity:SetText('5');FP.RefreshVendorDealsUI()
        assert(row.cost:GetText()==cost and row.profit:GetText()==profit)
        if projection then assert(row.profit100:GetText()==projection) end
        FP.ConfirmShoppingPurchase(90001,1);FP.RefreshVendorDealsUI()
        assert(row.available:GetText()=='At price: '..FP.ColorText('--','warning'))
        assert(row.cost:GetText()==cost and row.profit:GetText()==profit)
    end
end)

C_Item.GetItemInfo=originalInfo
if FP.frame then FP.frame:Hide() end
