function EssenceSellingFixture(itemID, quantity, lesserPrice, greaterPrice)
    SellingFixture();FP.db.settings.failedListings=0;FP.listed.ownedReady=true
    FACTS[10938]={name='Lesser Magic Essence',sell=10,class=7,level=0}
    FACTS[10939]={name='Greater Magic Essence',sell=30,class=7,level=0}
    SALE_BAGS={{id=itemID or 10938,count=quantity or 5,level=0}}
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=true} end
    save(10938,lesserPrice or 100,100);save(10939,greaterPrice or 400,100)
end

test('all Classic lesser greater pairs are bidirectional and unrelated materials are not convertible',function()
    EssenceSellingFixture()
    for _,pair in ipairs({{10938,10939},{10998,11082},{11134,11135},{11174,11175},{16202,16203}}) do
        near(FP.EssenceCounterpart(pair[1]),pair[2]);near(FP.EssenceCounterpart(pair[2]),pair[1])
    end
    assert(not FP.EssenceCounterpart(10940));assert(not FP.EssenceSaleComparison(10940,100))
end)

test('combining lesser essences compares equal material and preserves incomplete groups',function()
    EssenceSellingFixture(10938,5,100,400)
    local r=FP.EssenceSaleComparison(10938,5)
    near(r.lesserNet,285);near(r.greaterNet,380);near(r.best,10939);assert(r.convert)
    near(r.groups,1);near(r.outputCount,1);near(r.leftover,2)
    near(r.currentNet,475);near(r.convertedNet,570);near(r.gain,95)
end)

test('splitting greater essences compares all output units after the configured auction cut',function()
    EssenceSellingFixture(10939,4,200,400);FP.db.settings.cut=.15
    local r=FP.EssenceSaleComparison(10939,4)
    near(r.best,10938);near(r.outputCount,12);near(r.leftover,0)
    near(r.currentNet,1360);near(r.convertedNet,2040);near(r.gain,680)
end)

test('fewer than three lesser essences show the better form without claiming a possible conversion',function()
    EssenceSellingFixture(10938,2);local r=FP.EssenceSaleComparison(10938,2)
    near(r.best,10939);assert(not r.convert);near(r.outputCount,0);near(r.gain,0)
    assert(FP.EssenceSaleDetails(r):find('at least 3 lesser',1,true))
end)

test('ties and already preferable forms do not suggest losing value through conversion',function()
    EssenceSellingFixture(10938,6,100,300);local r=FP.EssenceSaleComparison(10938,6)
    assert(not r.best and not r.convert);near(r.gain,0)
    save(10939,200,100);r=FP.EssenceSaleComparison(10938,6)
    near(r.best,10938);assert(not r.convert);assert(r.gain<0)
    assert(FP.EssenceSaleDetails(r):find('current form',1,true))
end)

test('stale incomplete missing and history-only essence quotes cannot produce conversion advice',function()
    EssenceSellingFixture();local quote=save(10939,400,100);quote.at=NOW-601
    assert(not FP.EssenceSaleComparison(10938,5).complete)
    quote.at=NOW+1;assert(not FP.EssenceSaleComparison(10938,5).complete)
    quote.at=NOW;quote.complete=false;assert(not FP.EssenceSaleComparison(10938,5).complete)
    save(10939,nil);FP.market.overrides[10939]=999999;assert(not FP.EssenceSaleComparison(10938,5).complete)
    FP.FinishObservation(FP.NewObservation(key(10939)));assert(not FP.EssenceSaleComparison(10938,5).complete)
end)

test('essence advice uses the same suggested competitor prices and currency precision as selling',function()
    EssenceSellingFixture(10938,3,101,400);C_AuctionHouse.SupportsCopperValues=function()return false end
    local r=FP.EssenceSaleComparison(10938,3);near(r.lesserPrice,200);near(r.greaterPrice,400);near(r.best,10938)
    C_AuctionHouse.SupportsCopperValues=function()return true end
    local o=FP.NewObservation(key(10939));FP.AddListing(o,50,1);FP.AddListing(o,400,20);FP.FinishObservation(o);FP.SaveObservation(o)
    near(FP.EssenceSaleComparison(10938,3).greaterPrice,400)
end)

test('selling scans request the missing counterpart exactly once even when both forms are carried',function()
    EssenceSellingFixture();assert(FP.StartSellingScan());near(#FP.scanner.job.targets,2)
    local ids={};for _,target in ipairs(FP.scanner.job.targets)do ids[target.itemID]=true end
    assert(ids[10938] and ids[10939]);FP.CancelScan()
    SALE_BAGS[#SALE_BAGS+1]={id=10939,count=2,level=0};assert(FP.StartSellingScan());near(#FP.scanner.job.targets,2);FP.CancelScan()
end)

test('undercut scans include both essence forms without duplicate targets or scanning sold listings',function()
    EssenceSellingFixture();OWNED={{auctionID=1001,itemKey=key(10938),quantity=5,buyoutAmount=500,status=0},
        {auctionID=1002,itemKey=key(10939),quantity=2,buyoutAmount=800,status=0},
        {auctionID=1003,itemKey=key(10998),quantity=1,buyoutAmount=100,status=1}}
    assert(FP.StartListedScan());near(#FP.scanner.job.targets,2);FP.CancelScan()
end)

test('conversion advice respects Keep Hold and Ignored without inflating the current inventory value',function()
    EssenceSellingFixture();local row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{})
    assert(row.advice=='Auction' and row.essenceAdvice=='Sell as greater');near(row.value,475)
    row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{[10938]='Needed for your plan'})
    assert(row.advice=='Keep' and not row.essenceAdvice)
    FP.market.saleHistory[FP.KeyString(key(10938))]={{at=NOW-3600,unit=1000},{at=NOW-1800,unit=1000}}
    row=FP.AssessSaleItem(FP.CarriedSaleItems()[1],{});assert(row.advice=='Hold' and not row.essenceAdvice)
    row.ignored=true;FP.AssessSaleItem(row,{});assert(row.advice=='Ignored' and not row.essenceAdvice and row.value==nil)
end)

test('selling details and bag tooltips explain the conversion with prices icons and quantity gain',function()
    local f=PayoutFixture();EssenceSellingFixture();FP.ShowSellingTools('inventory');FP.RefreshSellingUI()
    local text=TextOnly(f.details:GetText());assert(text:find('3 lesser = 1 greater',1,true))
    assert(text:find('Lesser Magic Essence',1,true) and text:find('Greater Magic Essence',1,true) and text:find('2 lesser remain',1,true))
    local data=FP.BagItemDetails(10938,'item:10938',5)
    local found=false;for _,line in ipairs(FP.BagTooltipLines(data,false))do if line.label=='Better sale form' then found=true end end
    assert(found);assert(FP.EssenceSaleDetails(data.essence):find('|T',1,true))
end)

FP.scanner.job=nil
