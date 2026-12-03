local originalGUID, originalLink, originalRequest = UnitGUID, C_Item.GetItemLink, C_Item.RequestLoadItemDataByID
local originalSettings = FP.db.settings
local recipe, settings, rates, minimum, requests
local function setup(floorValue)
    resetMarket();C_Container=nil;ItemLocation=nil;C_Item.GetItemLink=originalLink;C_Item.RequestLoadItemDataByID=originalRequest
    UnitGUID=function() return 'auctioneer-A' end
    FP.db.settings={};for k,v in pairs(originalSettings) do FP.db.settings[k]=v end
    settings=FP.db.settings;settings.batch=5;settings.duration=2;settings.failedListings=1;settings.cut=.05;settings.overhead=0
    recipe={id=9002,name='Guardian Belt',outputID=9002,outputCount=1,reagents={{itemID=9003,quantity=1}}}
    TestRecipes({[9002]=recipe})
    FACTS[3371]={sell=1};FACTS[2320]={sell=2};FACTS[2589]={sell=13}
    FACTS[9002]={name='Guardian Belt',sell=1592,class=4,level=34};FACTS[9003]={name='Materials'}
    save(9002,4900,10,34);save(9003,3498,100)
    rates={.05,.20,.60};minimum=floorValue or 100;requests=0
    C_AuctionHouse.SupportsCopperValues=function() return true end
    C_AuctionHouse.CalculateCommodityDeposit=function(id,duration,quantity)
        requests=requests+1
        assert(id~=9002,'must not pretend gear is a commodity')
        return math.max(minimum,math.floor((FACTS[id] and FACTS[id].sell or 0)*quantity*rates[duration]))
    end
    FP.BeginDepositVisit()
end
local function finish()
    for _=1,150 do
        FP.DepositCalibrationTick()
        if not FP.depositCalibration.tasks and FP.depositCalibration.nextRun>GetTime() then return end
    end
    error('calibration did not finish')
end
local function quote() return FP.GetSaleInfo(recipe,settings).deposit end
local function bagItem(id,value,deposit)
    FACTS[id]={sell=value,class=4,level=34}
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end}
    C_Container={GetContainerNumSlots=function(bag) return bag==0 and 1 or 0 end,
        GetContainerItemInfo=function() return {itemID=id} end}
    C_Item.GetItemLink=function() return 'item:'..id end
    C_AuctionHouse.GetItemKeyFromItem=function() return key(id,34) end
    C_AuctionHouse.IsSellItemValid=function() return true end
    C_AuctionHouse.CalculateItemDeposit=function(_,duration) return deposit or math.max(minimum,math.floor(value*rates[duration])) end
    FP.InvalidateDeposits()
end

test('automatic deposits for uncrafted gear need no inventory item or auction search',function()
    setup();assert(not quote());finish()
    local d=quote();assert(d.estimated and d.source=='Calculated estimate');near(d.perCraft,318);near(d.total,1590)
    assert(not C_Container and not C_AuctionHouse.SendSearchQuery and not C_AuctionHouse.PostItem)
    assert(not FP.market.deposits[FP.DepositIdentity(recipe,settings)],'estimates must not enter the measured quote cache')
end)

test('Guardian Belt profit now includes the calculated failed-listing deposit',function()
    setup();finish();local r=FP.Calculate(recipe,FP.GetPrice,settings,FP.BagCount)
    near(r.ahFirstProfit,1157);near(r.ahRiskProfit,839);near(r.profit,839);near(r.batchProfit,4195)
    assert(r.route=='AH' and r.depositEstimated and not r.firstListingOnly and FP.Status(r)=='Calculated deposit')
end)

test('all three durations are measured independently and changes recompute automatically',function()
    setup();finish();settings.duration=1;near(quote().perCraft,100)
    settings.duration=2;near(quote().perCraft,318)
    settings.duration=3;near(quote().perCraft,955)
    rates={.07,.22,.65};CLOCK=CLOCK+61;finish()
    near(quote().perCraft,1034)
end)

test('minimum deposit changes are learned from the client instead of hardcoded',function()
    setup();finish();FACTS[9002].sell=5
    near(quote().perCraft,100)
    minimum=1;CLOCK=CLOCK+61;finish();near(quote().perCraft,1)
end)

test('separate item listings round before multiplying crafts and output quantities',function()
    setup();C_AuctionHouse.SupportsCopperValues=function() return false end;finish()
    recipe.outputCount=2;local d=quote();near(d.perCraft,800);near(d.total,4000)
    settings.batch=7;near(quote().total,5600)
end)

test('a faction or auctioneer switch cannot reuse another venues calibration or exact quote',function()
    setup();finish();FP.SetDepositOverride(recipe,settings,500)
    UnitGUID=function() return 'auctioneer-B' end;rates={.25,1,3};FP.BeginDepositVisit()
    assert(not quote());finish();near(quote().perCraft,1592);assert(quote().estimated)
    settings.duration=3;near(quote().perCraft,4776)
end)

test('fresh manual and direct item quotes take priority over calculations',function()
    setup();finish();FP.SetDepositOverride(recipe,settings,1235);assert(quote().source=='Manual');near(quote().total,1235)
    FP.SetDepositOverride(recipe,settings,nil);bagItem(9002,1592,321)
    local d=quote();assert(not d.estimated);near(d.perCraft,321)
    C_Container.GetContainerNumSlots=function() return 0 end;FP.InvalidateDeposits();settings.batch=8
    near(quote().total,2568);assert(not quote().estimated)
end)

test('an expired manual quote falls back to a fresh calculated deposit',function()
    setup();finish();FP.SetDepositOverride(recipe,settings,500)
    FP.market.depositOverrides[FP.DepositIdentity(recipe,settings)].at=NOW-3601
    assert(quote().estimated);near(quote().perCraft,318)
end)

test('calculated fees work away from the AH without renewing their measurement time',function()
    setup();finish();FP.ahOpen=false;local before=NOW;NOW=NOW+120
    C_AuctionHouse.GetItemKeyInfo=function() return nil end -- Native AH metadata may be unavailable away from the AH.
    local d=quote();near(d.age,120);near(d.total,1590)
    NOW=NOW+3601;assert(not quote());NOW=before
    FP.market.depositModel.at=NOW+1;assert(not quote())
end)

test('calibration is bounded per tick and stops when the auction house closes',function()
    setup();FP.DepositCalibrationTick();near(requests,2)
    FP.ahOpen=false;FP.DepositCalibrationTick();near(requests,2)
    FP.ahOpen=true;finish();local count=requests
    for _=1,10 do FP.DepositCalibrationTick() end;near(requests,count)
end)

test('metadata arriving after the first attempt automatically enables calibration',function()
    setup();for _,id in ipairs({3371,2320,2589}) do FACTS[id].loading=true end
    local loads=0;C_Item.RequestLoadItemDataByID=function() loads=loads+1 end
    finish();assert(not quote() and loads>=3)
    for _,id in ipairs({3371,2320,2589}) do FACTS[id].loading=nil end
    CLOCK=CLOCK+6;finish();near(quote().perCraft,318)
end)

test('nonlinear or inconsistent commodity fees do not create a gear estimate',function()
    setup();local normal=C_AuctionHouse.CalculateCommodityDeposit
    C_AuctionHouse.CalculateCommodityDeposit=function(id,duration,quantity)
        return normal(id,duration,quantity)+(id==2589 and quantity==1000 and 300 or 0)
    end
    finish();assert(not quote())
end)

test('a contradictory real gear quote invalidates the inferred general rule',function()
    setup();bagItem(9005,2000,777);finish();assert(not quote())
end)

test('matching gear quotes validate the same rule without requiring the crafted product',function()
    setup();bagItem(9005,2000);finish();near(quote().perCraft,318);assert(quote().estimated)
end)

test('minimum-only samples or a single item cannot establish a general rate',function()
    assert(not FP.FitDepositModel({{itemID=1,value=1,deposit=100},{itemID=2,value=2,deposit=100},{itemID=2,value=20,deposit=100}}))
    assert(not FP.FitDepositModel({{itemID=1,value=1,deposit=100},{itemID=1,value=1000,deposit=200},{itemID=1,value=10000,deposit=2000}}))
end)

test('calculated bounds contain the true fee across rates, minimums and item values',function()
    for _,rate in ipairs({.05,.20,.60,.25,1,3}) do
        for _,floorValue in ipairs({1,100}) do
            local samples={}
            for id,value in ipairs({1,2,13}) do
                for _,quantity in ipairs({1,100,1000}) do
                    samples[#samples+1]={itemID=id,value=value*quantity,deposit=math.max(floorValue,math.floor(value*quantity*rate))}
                end
            end
            local model=assert(FP.FitDepositModel(samples))
            for _,value in ipairs({0,1,5,79,100,461,1592,2500,10000,50000}) do
                local low,high=FP.DepositBounds(model,value)
                local exact=math.max(floorValue,math.floor(rate*value));assert(low<=exact and high>=exact)
            end
        end
    end
end)

test('uncertain rounding that changes the winner is disclosed',function()
    setup();local price=function(id) return {unit=id==9002 and 2000 or 1000,quantity=100,source='AH search'} end
    local result=FP.Calculate(recipe,price,settings,nil,function()
        return {vendorUnit=1800,auctionable=true,deposit={estimated=true,perCraft=100,minimumPerCraft=99}}
    end)
    assert(result.recommendation=='Check deposit estimate');assert(result.saleReason:find('range',1,true))
end)

test('missing vendor data and zero-value, bound or pet outputs do not receive invented estimates',function()
    setup();finish();FACTS[9002].loading=true;assert(not quote());FACTS[9002].loading=nil
    FACTS[9002].sell=0;assert(not quote());FACTS[9002].sell=1592;FACTS[9002].bind=1;assert(not quote())
    FACTS[9002].bind=0;C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=false,isPet=true} end
    assert(not quote())
end)

UnitGUID=originalGUID;C_Item.GetItemLink=originalLink;C_Item.RequestLoadItemDataByID=originalRequest
C_Container=nil;ItemLocation=nil;FP.db.settings=originalSettings;resetMarket()
