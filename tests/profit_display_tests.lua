-- Reproduce the user's Guardian Belt screenshot through the actual AH controls.
local previous={market={},settings=FP.db.settings,recipes=FP.db.recipes,plan=FP.db.plan,
    facts=FACTS,bags=BAGS,session=FP.recipeSession,selected=FP.selectedID}
for k,v in pairs(FP.market) do previous.market[k]=v end
FP.db.settings={};for k,v in pairs(previous.settings) do FP.db.settings[k]=v end
resetMarket();FP.db.settings.batch=5;FP.db.settings.failedListings=1;FP.db.settings.cut=.05;FP.db.settings.overhead=0
local guardian={id=9002,name='Guardian Belt',outputID=9002,outputCount=1,reagents={{itemID=9003,quantity=1}}}
local loss={id=9004,name='Known vendor loss',outputID=9004,outputCount=1,reagents={{itemID=9003,quantity=1}}}
TestRecipes({[9002]=guardian,[9004]=loss})
FACTS[9002]={name='Guardian Belt',sell=1592,class=4,level=34}
FACTS[9003]={name='Example materials'};FACTS[9004]={sell=500}
save(9002,4900,10,34);save(9003,3498,100);save(9004,200,100)
FP.db.plan={};FP.selectedID=9002;FP.onlyProfitable=false;FP.search=nil;FP.professionFilter=nil
FP.ShowWindow('recipes')
local panel=AuctionHouseFrame.ForeverProfitRecipes

test('AH row, details and five-craft batch agree on the screenshot first-sale profit',function()
    local row=panel.rows[1];near(row.result.recipe.id,9002)
    assert(row.profit:GetText():find('11s 57c',1,true) and row.profit:GetText():find('*',1,true))
    assert(row.profitBasis:GetText()=='AH first sale' and row.state:GetText()=='AH / Deposit pending')
    local text=TextOnly(panel.details:GetText())
    assert(text:find('Shown estimate: AH first sale',1,true));assert(text:find('57s 85c',1,true))
    assert(text:find('-19s 6c',1,true));assert(text:find('AH profit after 1 failed listing: --',1,true))
    assert(not text:find('Shown route: Vendor',1,true) and not text:find('-95s 30c',1,true))
end)

test('deposit-pending positive estimates stay visible in the Profitable filter',function()
    -- Explicitly set checked state as the native CheckButton would.
    panel.filter:SetChecked(true);Click(panel.filter)
    local results=FP.RankedRecipes();near(#results,1);near(results[1].recipe.id,9002)
    assert(not results[1].actionable and results[1].firstListingOnly)
    assert(panel.rows[1].profitBasis:GetText()=='AH first sale')
end)

test('a newly quoted deposit updates the failure scenario without replacing first-sale profit',function()
    assert(FP.SetDepositOverride(guardian,FP.db.settings,500)) -- 100 copper / craft.
    local row=panel.rows[1];near(row.result.profit,1057);near(row.result.batchProfit,5285)
    assert(row.result.actionable and not row.result.firstListingOnly)
    assert(row.profit:GetText():find('11s 57c',1,true) and not row.profit:GetText():find('*',1,true))
    assert(row.profitBasis:GetText()=='AH first sale')
    assert(panel.details:GetText():find('57s 85c',1,true))
    assert(panel.details:GetText():find('10s 57c',1,true))
end)

test('known failed-listing costs can still make vendor the better route',function()
    FP.SetDepositOverride(guardian,FP.db.settings,20000)
    near(#FP.RankedRecipes(),1) -- First sale is positive even when both failure-adjusted routes lose.
    FP.onlyProfitable=false;FP.selectedID=9002;FP.Refresh()
    local row
    for _,candidate in ipairs(panel.rows) do if candidate.result and candidate.result.recipe.id==9002 then row=candidate end end
    assert(row and row.result.route=='Vendor' and not row.result.firstListingOnly)
    near(row.result.profit,-1906);assert(row.profitBasis:GetText()=='AH first sale')
    assert(row.profit:GetText():find('11s 57c',1,true))
    assert(row.state:GetText():find('Vendor advised',1,true))
    assert(not FP.IsPositiveEstimate(row.result) and FP.IsPositiveRecipeEstimate(row.result))
end)

test('expired deposit returns to an explicitly provisional first-sale estimate',function()
    local identity=FP.DepositIdentity(guardian,FP.db.settings)
    FP.market.depositOverrides[identity].at=NOW-3601;FP.Refresh()
    local row=panel.rows[1];near(row.result.recipe.id,9002);near(row.result.profit,1157)
    assert(row.result.firstListingOnly and not row.result.ahRiskProfit)
end)

test('profession tooltip also exposes first-sale profit when failed-listing profit is unknown',function()
    local info={recipeID=9002,name='Guardian Belt',learned=true}
    local data=FP.ProfessionPriceData(info)
    local text=TextOnly(FP.ProfessionPriceDetails(data,info,true))
    assert(text:find('AH profit, first sale: +11s 57c',1,true))
    assert(text:find('AH profit after fees / failures: --',1,true))
end)

test('an automatic deposit preserves the first-sale headline and updates failure comparisons',function()
    local oldGUID, oldQuote=UnitGUID,C_AuctionHouse.CalculateCommodityDeposit
    UnitGUID=function() return 'ui-calibration-auctioneer' end
    FACTS[3371]={sell=1};FACTS[2320]={sell=2};FACTS[2589]={sell=13}
    C_AuctionHouse.CalculateCommodityDeposit=function(id,duration,quantity)
        return math.max(1,math.floor((FACTS[id] and FACTS[id].sell or 0)*quantity*({.05,.2,.6})[duration]))
    end
    FP.BeginDepositVisit()
    for _=1,100 do
        FP.DepositCalibrationTick()
        if not FP.depositCalibration.tasks and FP.depositCalibration.nextRun>GetTime() then break end
    end
    local row=panel.rows[1];near(row.result.recipe.id,9002);near(row.result.profit,839);near(row.result.batchProfit,4195)
    assert(row.state:GetText()=='AH / Calculated deposit' and not row.result.firstListingOnly)
    assert(row.profit:GetText():find('11s 57c',1,true) and row.profitBasis:GetText()=='AH first sale')
    assert(panel.details:GetText():find('57s 85c',1,true))
    assert(panel.details:GetText():find('Calculated estimate',1,true))
    FP.ShowSelling(9002);assert(FP.sellingFrame.details:GetText():find('Calculated estimate',1,true));FP.sellingFrame:Hide()
    local info={recipeID=9002,name='Guardian Belt',learned=true}
    local text=TextOnly(FP.ProfessionPriceDetails(FP.ProfessionPriceData(info),info))
    assert(text:find('Deposit / craft: 3s 18c / Calculated estimate',1,true))
    UnitGUID=oldGUID;C_AuctionHouse.CalculateCommodityDeposit=oldQuote
    FP.depositCalibration=nil;FP.depositVenue=nil
end)

FP.market=previous.market;FP.db.markets[FP.marketKey]=previous.market
FP.db.settings=previous.settings;FP.db.recipes=previous.recipes;FP.db.plan=previous.plan
FACTS=previous.facts;BAGS=previous.bags;FP.recipeSession=previous.session;FP.selectedID=previous.selected
FP.onlyProfitable=false;FP.InvalidateDeposits();FP.Refresh()
