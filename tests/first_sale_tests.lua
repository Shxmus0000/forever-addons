local oldTooltip,oldProcessor,oldTooltipInfo,oldShift=GameTooltip,TooltipDataProcessor,C_TooltipInfo,IsShiftKeyDown

-- Illustrative average AH quote reproduces the reported copper totals, including
-- a 5% AH cut and a returned 547c deposit on a successful first listing.
function FirstSaleFixture()
    local recipe,tip=BagTooltipFixture()
    recipe.name,recipe.professionID,recipe.professionName='Barbaric Harness',165,'Leatherworking'
    recipe.reagents={{itemID=20,quantity=1}}
    TestRecipes({[recipe.id]=recipe})
    FACTS[200].name,FACTS[200].sell=recipe.name,2738
    save(200,3776/.95,50,25);save(20,3438,100)
    FP.db.settings.cut=.05;FP.db.settings.overhead=0;FP.db.settings.failedListings=1;FP.db.settings.batch=2
    FP.db.settings.professionProfitableOnly=false
    C_AuctionHouse.CalculateItemDeposit=function() return 547 end
    FP.InvalidateDeposits()
    FP.selectedID=recipe.id;FP.search=nil;FP.professionFilter=nil;FP.onlyProfitable=false
    if ProfessionsFrame then ProfessionsFrame:Hide() end
    AuctionHouseFrame:Show();FP.ShowWindow('recipes')
    return recipe,tip,AuctionHouseFrame.ForeverProfitRecipes
end

local function has(text,part)
    local shown=part:find('|c',1,true) and text or TextOnly(text)
    assert(shown:find(part,1,true),part..' missing from '..text)
end
local function value(rows,label)
    for _,row in ipairs(rows) do if row.label==label then return row.value end end
    error('Missing tooltip row: '..label)
end

test('Barbaric Harness shows +3s38c first sale and -2s9c only as a separate failure scenario',function()
    local recipe,_,panel=FirstSaleFixture();local row=panel.rows[1];local r=row.result
    near(r.recipe.id,recipe.id);near(r.cost,3438);near(r.ahFirstProfit,338);near(r.ahRiskProfit,-209)
    near(r.profit,-209);near(r.batchProfit,-418);near(r.vendorProfit,-700)
    has(row.state:GetText(),'AH first sale');has(row.profitBasis:GetText(),'DE ~');has(row.profit:GetText(),'|cff8cdaa0')
    has(row.profit:GetText(),'3s 38c');assert(not row.profit:GetText():find('-',1,true))
    has(panel.details:GetText(),'Batch profit, first sale: |cff8cdaa0+6s 76c')
    has(panel.details:GetText(),'AH profit after 1 failed listing: |cfff09589-2s 9c')
    assert(FP.IsPositiveRecipeEstimate(r) and not FP.IsPositiveEstimate(r))
end)

test('AH profitable filter retains a first-sale opportunity with a known negative failure estimate',function()
    local recipe,_,panel=FirstSaleFixture()
    panel.filter:SetChecked(true);Click(panel.filter)
    near(#FP.RankedRecipes(),1);near(panel.rows[1].result.recipe.id,recipe.id)
    FP.db.settings.failedListings=3;FP.Refresh()
    near(#FP.RankedRecipes(),1);has(panel.rows[1].profit:GetText(),'3s 38c')
    assert(panel.rows[1].result.route=='Vendor');has(panel.rows[1].state:GetText(),'Vendor advised')
    has(panel.details:GetText(),'Vendor wins or ties after your failed-listing allowance.')
end)

test('AH ranking follows the displayed first-sale profit instead of the failure allowance',function()
    local recipe=FirstSaleFixture()
    local vendor={id=1002,name='Safer vendor craft',professionID=165,outputID=201,outputCount=1,reagents={{itemID=20,quantity=1}}}
    FACTS[201]={sell=3650};save(201,3700,10)
    TestRecipes({[recipe.id]=recipe,[vendor.id]=vendor})
    local rows=FP.RankedRecipes();near(#rows,2);near(rows[1].recipe.id,recipe.id);near(rows[2].profit,212)
    assert(rows[1].profit<rows[2].profit);assert(FP.FirstSaleEstimate(rows[1]).profit>FP.FirstSaleEstimate(rows[2]).profit)
end)

test('native profession filter, details and profit checks agree with the AH first-sale display',function()
    local recipe=FirstSaleFixture()
    local info={recipeID=recipe.id,name=recipe.name,learned=true,professionID=165,categoryID=101,difficulty=1,maxTrivialLevel=100}
    local frame=NewFilterProfessionUI({info});local page=frame.CraftingPage;local panel=page.ForeverProfitDetails
    FP.SetProfessionProfitable(true);near(page.SchematicForm:GetRecipeInfo().recipeID,recipe.id)
    panel.quantity:SetText('2');panel.quantity:GetScript('OnEnterPressed')(panel.quantity)
    local text=panel.details:GetText()
    has(text,'Profit / craft (AH first sale): +3s 38c');has(text,'Batch of 2 crafts (AH first sale): +6s 76c')
    has(text,'AH profit after 1 failed listing(s): -2s 9c')
    Click(panel.tabs[4]);Click(FindButton(panel.content,'Profitable only: off'))
    text='';for _,label in ipairs(panel.textPool) do if label:IsShown() then text=text..label:GetText() end end
    has(text,'Barbaric Harness');has(text,'Profit / craft: +3s 38c / batch: +6s 76c');has(text,'AH first sale')
    FP.SetProfessionProfitable(false);frame:Hide()
end)

test('bag coin profit, percent and stack total use the first sale while Shift keeps the loss scenario',function()
    local _,tip=FirstSaleFixture();TEST_INV[0][1].stackCount=2;tip:SetBagItem(0,1)
    has(value(tip.lines,'Profit / AH first sale'),'+3s 38c (+9.8%)')
    for _,line in ipairs(tip.lines) do assert(line.label~='Profit after 1 failed listing(s)') end
    SHIFT=true;tip:SetBagItem(0,1)
    has(value(tip.lines,'Craft profit / AH first sale'),'+3s 38c (+9.8%)')
    has(value(tip.lines,'Profit after 1 failed listing(s)'),'-2s 9c (-6.1%)')
    has(value(tip.lines,'Stack profit / AH first sale'),'+6s 76c (+9.8%)')
end)

test('first-sale filtering still rejects losses and missing, stale or insufficient material prices',function()
    local recipe=FirstSaleFixture()
    local settings=FP.db.settings
    local prices={[200]={unit=3776/.95},[20]={unit=3438,quantity=100}}
    local function calc() return FP.Calculate(recipe,function(id) return prices[id] end,settings) end
    assert(FP.IsPositiveRecipeEstimate(calc()))
    prices[20].unit=4000;assert(not FP.IsPositiveRecipeEstimate(calc()))
    prices[20].unit=3438;prices[20].stale=true;assert(not FP.IsPositiveRecipeEstimate(calc()))
    prices[20].stale=false;prices[20].quantity=1;assert(not FP.IsPositiveRecipeEstimate(calc()))
    prices[20]=nil;local r=calc();assert(not FP.IsPositiveRecipeEstimate(r) and not FP.FirstSaleEstimate(r).profit)
end)

test('first-sale comparisons preserve vendor ties, bound items and fresh vendor value when AH data is stale',function()
    local recipe=FirstSaleFixture()
    local prices={[200]={unit=4000,stale=true},[20]={unit=1000,quantity=100}}
    local sales={vendorUnit=1900,auctionable=true,deposit={perCraft=100,total=200}}
    local function calc() return FP.Calculate(recipe,function(id) return prices[id] end,FP.db.settings,nil,function() return sales end) end
    local r=calc();local view=FP.FirstSaleEstimate(r)
    assert(view.route=='Vendor' and FP.IsPositiveRecipeEstimate(r));near(view.profit,900)
    prices[200]={unit=2000};r=calc();view=FP.FirstSaleEstimate(r)
    assert(view.route=='Vendor' and r.recommendation=='Sell to vendor');near(view.profit,900)
    prices[200].unit=4000;sales.auctionable=false;r=calc()
    assert(FP.FirstSaleEstimate(r).route=='Vendor' and not r.ahFirstProfit)
    sales.auctionable=true;sales.vendorUnit=nil;r=calc()
    assert(FP.FirstSaleEstimate(r).route=='AH' and not FP.IsPositiveRecipeEstimate(r))
    prices[200].stale=true;sales.vendorUnit=0;r=calc()
    assert(FP.FirstSaleEstimate(r).stale and not FP.IsPositiveRecipeEstimate(r))
end)

test('first-sale multi-output batches include overhead and AH cuts without subtracting returned deposits',function()
    local recipe=FirstSaleFixture();recipe.outputCount=2
    FP.db.settings.overhead=100;FP.db.settings.batch=3
    local r=FP.Calculate(recipe,FP.GetPrice,FP.db.settings);local estimate=FP.FirstSaleEstimate(r)
    near(estimate.profit,4014);near(estimate.batchProfit,12042);near(r.ahRiskProfit,2920)
    near(estimate.craftVsRaw,4185.9)
    FP.db.settings.failedListings=0;r=FP.Calculate(recipe,FP.GetPrice,FP.db.settings)
    near(FP.FirstSaleEstimate(r).profit,r.profit);near(r.profit,4014)
end)

GameTooltip,TooltipDataProcessor,C_TooltipInfo,IsShiftKeyDown=oldTooltip,oldProcessor,oldTooltipInfo,oldShift
FP.bagTooltipProcessor,FP.tooltipRefreshDue=nil,nil
FP.onlyProfitable=false
