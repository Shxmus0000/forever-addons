resetMarket();FP.db.settings.batch=7;FP.db.settings.failedListings=1;FP.db.settings.cut=.05
local vest={id=1,name='Handstitched Leather Vest',outputID=10,outputCount=1,
    reagents={{itemID=20,quantity=6},{itemID=30,quantity=2}}}
local food={id=3,name='Example Cooked Food',professionID=185,professionName='Cooking',outputID=50,outputCount=2,
    reagents={{itemID=20,quantity=1}}}
TestRecipes({[1]=vest,[3]=food})
FACTS[10]={name='Handstitched Leather Vest',sell=1900};FACTS[20]={name='Light Leather'};FACTS[30]={name='Coarse Thread'}
FACTS[50]={name='Example Cooked Food',sell=80}
save(10,2000,10);save(20,100,100);save(50,120,20);FP.market.vendors[30]={unit=10,at=NOW}
local vestInfo={recipeID=1,name=vest.name,learned=true}
local foodInfo={recipeID=3,name=food.name,learned=true}
local frame=NewProfessionUI({vestInfo,foodInfo})
local page=frame.CraftingPage;local scroll=page.RecipeList.ScrollBox

test('native profession attaches once and keeps recipe rows separate',function()
    assert(FP.AttachProfessionUI());local panel=page.ForeverProfitDetails
    assert(FP.AttachProfessionUI());assert(panel==page.ForeverProfitDetails)
    near(scroll.rows[1]:GetHeight(),20);near(scroll.rows[2].points[1][3],-21)
    assert(scroll.rows[1].ForeverProfitCost:IsShown())
end)

test('native recipe rows show only craft cost and keep sale values in the recipe page',function()
    assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText())=='6s 20c')
    assert(not scroll.rows[1].ForeverProfitPrices)
    local data=FP.ProfessionPriceData(vestInfo);near(data.cost,620);near(data.output.unit,2000);near(data.vendor,1900)
    assert(TextOnly(page.ForeverProfitDetails.details:GetText()):find('Sell to vendor',1,true))
    assert(TextOnly(page.ForeverProfitDetails.details:GetText()):find('Vendor profit / craft: +12s 80c',1,true))
end)

test('native profession estimates ignore AH batch, search and profession filters',function()
    FP.professionFilter=165;FP.search='absent';FP.onlyProfitable=true
    local data=FP.ProfessionPriceData(foodInfo);near(data.settings.batch,1);near(FP.db.settings.batch,7)
    near(data.cost,100);near(data.output.unit,120);near(data.vendor,80);near(data.result.vendorNet,160)
    local details=TextOnly(FP.ProfessionPriceDetails(data,foodInfo));assert(details:find('Craft cost / output item: 0s 50c',1,true))
    FP.professionFilter=nil;FP.search=nil;FP.onlyProfitable=false
end)

test('selecting a native recipe updates the attached detailed pricing panel',function()
    page.SchematicForm:Init(foodInfo)
    local text=TextOnly(page.ForeverProfitDetails.details:GetText())
    assert(text:find(food.name,1,true));assert(text:find('AH sale / item: 1s 20c',1,true))
    assert(text:find('AH profit, first sale:',1,true));assert(text:find('AH cut: 5.0%',1,true))
end)

test('market updates refresh native rows and selection while away from the AH',function()
    FP.ahOpen=false;save(50,250,20);FP.Refresh()
    assert(TextOnly(scroll.rows[2].ForeverProfitCost:GetText())=='1s')
    assert(TextOnly(page.ForeverProfitDetails.details:GetText()):find('AH sale / item: 2s 50c',1,true))
end)

test('missing materials do not display a zero crafting cost or profit',function()
    local old=FP.market.quotes[FP.KeyString(FP.ItemKey(20))];FP.market.quotes[FP.KeyString(FP.ItemKey(20))]=nil
    FP.AccountPlanning().quotes[FP.KeyString(FP.ItemKey(20))]=nil
    FP.Refresh();assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText())=='--')
    local data=FP.ProfessionPriceData(vestInfo);assert(not data.cost);near(data.output.unit,2000);near(data.vendor,1900)
    assert(not data.result.vendorProfit)
    FP.market.quotes[FP.KeyString(FP.ItemKey(20))]=old
end)

test('stale and manual prices are marked even when vendor is the chosen route',function()
    FP.market.quotes[FP.KeyString(FP.ItemKey(20))].at=NOW-FP.db.settings.maxAge-1
    FP.Refresh();assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText()):find('*',1,true))
    FP.SetOverride(20,110);FP.Refresh();assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText()):find('~',1,true))
    FP.SetOverride(20,nil);save(20,100,100)
end)

test('limited material stock is marked on native cost estimates',function()
    save(20,100,1);FP.Refresh()
    assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText()):find('!',1,true))
    assert(FP.ProfessionPriceDetails(FP.ProfessionPriceData(vestInfo),vestInfo):find('supply incomplete',1,true))
    save(20,100,100)
end)

test('recycled native rows show the new recipe and clear unlearned or category prices',function()
    local row=scroll.rows[1];row.node=RecipeNode(foodInfo)
    scroll:TriggerEvent(ScrollBoxListMixin.Event.OnInitializedFrame,row,row.node)
    assert(TextOnly(row.ForeverProfitCost:GetText())=='1s')
    row.node=RecipeNode({recipeID=999,name='Unlearned',learned=false});scroll:FullUpdate()
    assert(row.ForeverProfitCost:IsShown() and TextOnly(row.ForeverProfitCost:GetText())=='--');near(row:GetHeight(),20)
    row.node={GetData=function() return {categoryInfo={name='Category'}} end};scroll:FullUpdate()
    near(row:GetHeight(),25);assert(not row.ForeverProfitCost:IsShown())
    row.node=RecipeNode(vestInfo);scroll:FullUpdate();near(row:GetHeight(),20)
end)

test('linked profession hides personal prices and restores ordinary row sizes',function()
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end;FP.Refresh()
    assert(not page.ForeverProfitDetails:IsShown());assert(not scroll.rows[1].ForeverProfitCost:IsShown())
    near(scroll.rows[1]:GetHeight(),20)
    C_TradeSkillUI.IsTradeSkillLinked=function() return false end;FP.Refresh()
    assert(page.ForeverProfitDetails:IsShown());near(scroll.rows[1]:GetHeight(),20)
end)

test('cleared or unverified native selections never retain the previous price details',function()
    page.SchematicForm:Init(nil);assert(TextOnly(page.ForeverProfitDetails.details:GetText()):find('Select a recipe',1,true))
    page.SchematicForm:Init({recipeID=999,name='Unlearned',learned=false})
    assert(TextOnly(page.ForeverProfitDetails.details:GetText()):find('not learned',1,true))
    FP.recipeSession[1]=nil;page.SchematicForm:Init(vestInfo)
    assert(TextOnly(page.ForeverProfitDetails.details:GetText()):find('not been verified',1,true))
    assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText())=='--')
    FP.recipeSession[1]=true;page.SchematicForm:Init(vestInfo)
end)

test('bound output shows vendor pricing and no auction sale value',function()
    vest.cannotAuction=true;vest.unsupported='Bound output';vest.vendorEligible=true
    FP.Refresh();assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText())=='6s 20c')
    local data=FP.ProfessionPriceData(vestInfo);assert(data.recipe.cannotAuction);near(data.vendor,1900)
    vest.cannotAuction=nil;vest.unsupported=nil;vest.vendorEligible=nil
end)

test('unknown vendor data remains unknown instead of appearing unsellable',function()
    FACTS[10].loading=true;FP.Refresh()
    assert(FP.ProfessionPriceData(vestInfo).vendor==nil);assert(TextOnly(scroll.rows[1].ForeverProfitCost:GetText())=='6s 20c')
    FACTS[10].loading=nil
end)

test('native pricing hides with the crafting page and resumes on show',function()
    page:Hide();assert(not page.ForeverProfitDetails:IsShown())
    page:Show();assert(page.ForeverProfitDetails:IsShown())
end)

test('native item prices button opens the selected output and materials editor',function()
    page.SchematicForm:Init(vestInfo);Click(page.ForeverProfitDetails.prices)
    assert(FP.priceFrame:IsShown());FP.priceFrame:Hide()
end)
FP.db.settings.batch=1;FP.ahOpen=true;FP.Refresh();frame:Hide()
