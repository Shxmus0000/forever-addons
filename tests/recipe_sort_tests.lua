local oldTooltip,oldSpellBook=C_TooltipInfo,C_SpellBook

local function fixture()
    local de=RecipeDisenchantFixture();FP.db.settings.recipeSort='best';FP.recipeDisplayCache=nil
    FACTS[102]={name='Vendor craft',sell=250};save(102,100)
    local sale={id=2,name='Vendor craft',outputID=102,outputCount=1,reagents={{itemID=101,quantity=2}}}
    TestRecipes({[1]=de,[2]=sale})
    return de,sale
end

test('recipe sort switches between crafting sales and expected DE profit per craft',function()
    fixture();local rows=FP.RankedRecipes();near(rows[1].recipe.id,1)
    FP.db.settings.recipeSort='craft';rows=FP.RankedRecipes()
    near(rows[1].recipe.id,2);near(FP.RecipeRankingProfit(rows[1],'craft'),50)
    near(FP.RecipeRankingProfit(rows[2],'craft'),-57.5)
    FP.db.settings.recipeSort='disenchant';rows=FP.RankedRecipes()
    near(rows[1].recipe.id,1);near(FP.RecipeRankingProfit(rows[1],'disenchant'),139.625)
    assert(FP.RecipeRankingProfit(rows[2],'disenchant')==nil)
    FP.db.settings.batch=5;rows=FP.RankedRecipes()
    near(FP.RecipeRankingProfit(rows[1],'disenchant'),139.625) -- Never rank by the selected batch's total.
end)

test('Profitable follows the selected crafting or disenchant route instead of mixing them',function()
    fixture();FP.onlyProfitable=true;near(#FP.RankedRecipes(),2)
    FP.db.settings.recipeSort='craft';local rows=FP.RankedRecipes();near(#rows,1);near(rows[1].recipe.id,2)
    FP.db.settings.recipeSort='disenchant';rows=FP.RankedRecipes();near(#rows,1);near(rows[1].recipe.id,1)
    save(10940,nil);near(#FP.RankedRecipes(),0)
    FP.db.settings.recipeSort='craft';near(#FP.RankedRecipes(),1)
end)

test('unpriced and nondisenchantable recipes sort after known DE losses and ties stay deterministic',function()
    local de,sale=fixture();save(101,400);FP.db.settings.recipeSort='disenchant'
    local twin=FP.Copy(de);twin.id=3
    TestRecipes({[1]=de,[2]=sale,[3]=twin})
    local rows=FP.RankedRecipes();near(rows[1].recipe.id,1);near(rows[2].recipe.id,3);near(rows[3].recipe.id,2)
    assert(FP.RecipeRankingProfit(rows[1],'disenchant')<0)
    local quote=FP.market.quotes[FP.KeyString(key(10940))];quote.at=NOW-FP.db.settings.maxAge-1
    rows=FP.RankedRecipes();for _,r in ipairs(rows) do assert(FP.RecipeRankingProfit(r,'disenchant')==nil) end
end)

test('passive recipe redraws invalidate cached rankings when sort or filters change',function()
    fixture();local rows=FP.DisplayRecipeResults();FP.passiveRefresh=true
    assert(FP.DisplayRecipeResults()==rows)
    FP.db.settings.recipeSort='craft';local changed=FP.DisplayRecipeResults()
    assert(changed~=rows);near(changed[1].recipe.id,2)
    FP.onlyProfitable=true;near(#FP.DisplayRecipeResults(),1)
    FP.search='disenchant';near(#FP.DisplayRecipeResults(),0)
    FP.passiveRefresh=nil
end)

test('recipe sort persists across initialization and invalid saved choices recover safely',function()
    fixture();FP.db.settings.recipeSort='disenchant';FP.Init();assert(FP.RecipeSortMode()=='disenchant')
    FP.db.settings.recipeSort='craft';FP.Init();assert(FP.RecipeSortMode()=='craft')
    FP.db.settings.recipeSort='broken';FP.Init();assert(FP.RecipeSortMode()=='best')
end)

test('both recipe hosts share saved sorting and the DE column shows the ranked value',function()
    fixture();local standalone=FP.CreateRecipePanel(UIParent,true);local auction=FP.CreateRecipePanel(UIParent,false)
    FP.RenderRecipePanel(standalone);FP.RenderRecipePanel(auction)
    FP.selectedID=1;standalone.page=2;auction.page=2
    Click(standalone.sort);assert(FP.RecipeSortMode()=='craft');near(standalone.page,1);near(auction.page,1)
    Click(auction.sort);FP.RenderRecipePanel(standalone);FP.RenderRecipePanel(auction)
    assert(FP.RecipeSortMode()=='disenchant' and auction.sort:GetText()=='Sort: Disenchant profit')
    near(FP.selectedID,1);assert(TextOnly(standalone.rows[1].profit:GetText()):find('DE ~ +1s 40c',1,true))
    assert(TextOnly(auction.rows[1].profitBasis:GetText()):find('Sale -0s 58c',1,true))
    Click(standalone.sort);assert(FP.RecipeSortMode()=='best')
    standalone:Hide();auction:Hide()
end)

FP.onlyProfitable,FP.search,FP.professionFilter,FP.passiveRefresh=nil,nil,nil,nil
FP.db.settings.recipeSort='best';FP.db.settings.batch=1;FP.db.settings.buyOrCraft=true
C_TooltipInfo,C_SpellBook=oldTooltip,oldSpellBook
