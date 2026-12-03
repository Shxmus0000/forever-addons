local recipe, prices, settings, sales
local function setup()
    resetMarket()
    recipe={id=1,name='Shoulders',outputID=10,outputCount=1,reagents={{itemID=20,quantity=1}}}
    prices={[20]={unit=1000,quantity=100,source='AH search'},[10]={unit=2000,quantity=100,source='AH search'}}
    settings={batch=1,cut=.05,overhead=0,failedListings=1,duration=2,maxAge=21600}
    sales={vendorUnit=1900,auctionable=true,deposit={total=100,perCraft=100,source='AH quote'}}
end
local function calc()
    return FP.Calculate(recipe,function(id) return prices[id] end,settings,nil,function() return sales end)
end
test('shoulders example chooses vendor with 9 silver profit',function()
    setup();local r=calc();assert(r.route=='Vendor' and r.recommendation=='Sell to vendor')
    near(r.cost,1000);near(r.vendorProfit,900);near(r.ahFirstProfit,900);near(r.ahRiskProfit,800)
    near(r.profit,900);near(r.failedThenVendorProfit,800);near(r.ahToBeatVendor,2106)
end)
test('a tied first-listing return favours vendor even if the deposit is unknown',function()
    setup();sales.deposit=nil;local r=calc();assert(r.route=='Vendor' and r.recommendation=='Sell to vendor');near(r.profit,900)
end)
test('refunded deposit is not deducted from a successful first listing',function()
    setup();prices[10].unit=3000;local r=calc();near(r.ahFirstProfit,1850);near(r.ahRiskProfit,1750)
    assert(r.route=='AH');near(r.profit,1750)
end)
test('one failure can make vendor better despite a higher first-listing AH profit',function()
    setup();prices[10].unit=2100;local r=calc();near(r.ahFirstProfit,995);near(r.ahRiskProfit,895)
    assert(r.route=='Vendor');near(r.profit,900)
end)
test('zero failed-listing budget compares first-listing proceeds',function()
    setup();prices[10].unit=2100;settings.failedListings=0;sales.deposit=nil
    local r=calc();assert(r.route=='AH');near(r.profit,995)
end)
test('price needed to beat vendor respects a whole-silver auction price step',function()
    setup();sales.priceStep=100;near(calc().ahToBeatVendor,2200)
    settings.failedListings=0;near(calc().ahToBeatVendor,2100)
end)
test('vendor sale is never charged auction cut or additional AH loss',function()
    setup();settings.cut=.15;settings.overhead=200;near(calc().vendorProfit,900);near(calc().profit,900)
end)
test('batch and multiple outputs use total deposit per craft only once',function()
    setup();settings.batch=4;recipe.outputCount=2;prices[10].unit=3000
    sales.deposit={total=800,perCraft=200};local r=calc()
    near(r.ahFirstProfit,4700);near(r.ahRiskProfit,4500);near(r.batchProfit,18000);near(r.vendorProfit,2800)
end)
test('missing AH quote still permits a priced vendor sale',function()
    setup();prices[10]=nil;local r=calc();assert(r.complete and r.actionable and r.recommendation=='Vendor available');near(r.profit,900)
end)
test('unloaded vendor value cannot become zero or a confident AH recommendation',function()
    setup();sales.vendorUnit=nil;local r=calc();assert(r.recommendation=='Check vendor value' and not r.actionable)
end)
test('unknown deposit cannot inflate a confident AH recommendation',function()
    setup();prices[10].unit=3000;sales.deposit=nil;local r=calc()
    assert(r.recommendation=='Check AH deposit' and r.route=='AH' and r.firstListingOnly)
    near(r.profit,1850);near(r.vendorProfit,900);assert(not r.ahRiskProfit and not r.depositLoss and not r.actionable)
end)
test('unknown deposit with no vendor alternative leaves risk profit unknown',function()
    setup();sales.vendorUnit=0;sales.deposit=nil;local r=calc()
    assert(r.complete and r.firstListingOnly and not r.actionable and not r.ahRiskProfit);near(r.profit,900)
end)

test('Guardian Belt screenshot uses the positive first-sale estimate while deposit is pending',function()
    setup();prices[20].unit=3498;prices[10].unit=4900;sales.vendorUnit=1592;sales.deposit=nil;settings.batch=5
    local r=calc();near(r.cost,3498);near(r.vendorProfit,-1906);near(r.ahFirstProfit,1157)
    near(r.profit,1157);near(r.batchProfit,5785);assert(r.firstListingOnly and not r.ahRiskProfit)
    assert(FP.ProfitBasis(r)=='AH first sale' and FP.IsPositiveEstimate(r) and not r.actionable)
end)

test('provisional profit still accounts for all outputs, auction cut and other loss allowance',function()
    setup();recipe.outputCount=2;prices[10].unit=3000;settings.batch=4;settings.overhead=200;sales.deposit=nil
    local r=calc();near(r.profit,4500);near(r.batchProfit,18000);assert(r.firstListingOnly)
end)

test('first-sale estimates with missing, stale or insufficient materials cannot pass the profit filter',function()
    setup();prices[10].unit=3000;sales.deposit=nil;prices[20].stale=true
    assert(not FP.IsPositiveEstimate(calc()))
    prices[20].stale=false;prices[20].quantity=0;assert(not FP.IsPositiveEstimate(calc()))
    prices[20]=nil;assert(not FP.IsPositiveEstimate(calc()))
end)

test('a negative first-sale estimate is never promoted by the profitable filter',function()
    setup();prices[20].unit=4000;prices[10].unit=3000;sales.deposit=nil
    local r=calc();near(r.profit,-1150);assert(r.firstListingOnly and not FP.IsPositiveEstimate(r))
end)
test('stale deposit is not accepted for the risk comparison',function()
    setup();prices[10].unit=3000;sales.deposit.stale=true;local r=calc();assert(r.recommendation=='Check AH deposit' and not r.ahRiskProfit)
end)
test('stale AH price does not invalidate fresh vendor profitability',function()
    setup();prices[10].unit=3000;prices[10].stale=true;local r=calc()
    assert(r.route=='Vendor' and r.actionable and not r.stale and r.recommendation=='Vendor available')
end)
test('stale or insufficient materials still block profitable vendor ranking',function()
    setup();prices[20].stale=true;assert(not calc().actionable)
    prices[20].stale=false;prices[20].quantity=0;assert(not calc().actionable)
end)
test('missing material price cannot produce a vendor crafting profit',function()
    setup();prices[20]=nil;local r=calc();assert(not r.complete and not r.profit and not r.vendorProfit)
end)
test('vendor loss remains negative instead of being promoted as profitable',function()
    setup();prices[20].unit=2200;near(calc().profit,-300)
end)
test('bound item can be costed for vendor sale while remaining ineligible for AH',function()
    setup();FACTS[10]={bind=1,sell=1900}
    local r=FP.NormalizeRecipe(1,{},{quantityMin=1,quantityMax=1,outputItemID=10,
        reagentSlotSchematics={{required=true,quantityRequired=1,reagents={{itemID=20}}}}},nil,FP.ItemFacts)
    local result=FP.Calculate(r,function(id) return prices[id] end,settings)
    assert(result.route=='Vendor' and not result.ahNet);near(result.profit,900)
end)
test('commodity quote uses complete batch quantity and chosen duration',function()
    setup();settings.batch=3;recipe.outputCount=2;FACTS[10]={sell=1900};local count=0
    C_AuctionHouse.CalculateCommodityDeposit=function(id,duration,quantity)
        near(id,10);near(duration,2);near(quantity,6);count=count+1;return 100
    end
    local info=FP.GetSaleInfo(recipe,settings);near(info.deposit.total,100);near(info.deposit.perCraft,100/3)
    FP.GetSaleInfo(recipe,settings);near(count,1)
end)
test('real zero deposit remains a valid client quote',function()
    setup();local info=FP.GetSaleInfo(recipe,settings);assert(info.deposit and not info.deposit.stale);near(info.deposit.total,0)
end)
test('native deposit display rounding is applied to a commodity listing once',function()
    setup();settings.batch=5;C_AuctionHouse.CalculateCommodityDeposit=function() return 1 end
    C_AuctionHouse.SupportsCopperValues=function() return false end
    local info=FP.GetSaleInfo(recipe,settings);near(info.deposit.total,100);near(info.deposit.perCraft,20)
end)
test('equipment quote requires a matching bag item and rounds each separate listing',function()
    setup();settings.batch=3;FACTS[10]={class=4,level=25,sell=1900}
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end}
    C_Container={GetContainerNumSlots=function(bag) return bag==0 and 1 or 0 end,
        GetContainerItemInfo=function() return {itemID=10} end}
    C_AuctionHouse.GetItemKeyFromItem=function() return key(10,25) end
    C_AuctionHouse.CalculateItemDeposit=function(location,duration,quantity)
        near(location.bag,0);near(location.slot,1);near(duration,2);near(quantity,1);return 25
    end
    C_AuctionHouse.SupportsCopperValues=function() return false end
    local info=FP.GetSaleInfo(recipe,settings);near(info.deposit.total,300);near(info.deposit.perCraft,100)
    C_AuctionHouse.GetItemKeyFromItem=function() return key(10,30) end
    FP.InvalidateDeposits();FP.market.deposits={};FP.market.itemDeposits={};assert(not FP.GetSaleInfo(recipe,settings).deposit)
    C_Container=nil;ItemLocation=nil
end)
test('uncrafted equipment has no invented deposit formula',function()
    setup();FACTS[10]={class=4,level=25,sell=1900};assert(not FP.GetSaleInfo(recipe,settings).deposit)
end)
test('deposit cache distinguishes quantities and durations and expires in one hour',function()
    setup();C_AuctionHouse.CalculateCommodityDeposit=function() return 100 end
    near(FP.GetSaleInfo(recipe,settings).deposit.total,100);FP.ahOpen=false
    settings.batch=2;assert(not FP.GetSaleInfo(recipe,settings).deposit);settings.batch=1
    settings.duration=3;assert(not FP.GetSaleInfo(recipe,settings).deposit);settings.duration=2
    local identity=FP.DepositIdentity(recipe,settings);FP.market.deposits[identity].at=NOW-3601
    assert(FP.GetSaleInfo(recipe,settings).deposit.stale)
end)
test('manual deposit is scoped to the exact batch and can be cleared',function()
    setup();assert(FP.SetDepositOverride(recipe,settings,125));near(FP.GetSaleInfo(recipe,settings).deposit.total,125)
    settings.batch=2;assert(FP.GetSaleInfo(recipe,settings).deposit.source~='Manual');settings.batch=1
    FP.SetDepositOverride(recipe,settings,nil);near(FP.GetSaleInfo(recipe,settings).deposit.total,0)
    assert(not FP.SetDepositOverride(recipe,settings,-1));assert(not FP.SetDepositOverride(recipe,settings,0/0))
end)
test('manual zero deposit is explicit rather than an unknown default',function()
    setup();assert(FP.SetDepositOverride(recipe,settings,0));local d=FP.GetSaleInfo(recipe,settings).deposit
    assert(d.source=='Manual');near(d.total,0)
end)
test('vendor profitable crafts can pass the UI filter without an AH output quote',function()
    setup();FACTS[10]={sell=1900};save(20,1000);TestRecipes({[1]=recipe});FP.onlyProfitable=true
    local rows=FP.RankedRecipes();near(#rows,1);assert(rows[1].route=='Vendor');near(rows[1].profit,900)
    FP.onlyProfitable=false
end)
resetMarket()
