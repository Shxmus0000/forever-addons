local oldTrade, oldProfession = C_TradeSkillUI, Professions.GetProfessionInfo
local oldRoster, oldRows, oldMoney = ROSTER, PROFESSION_ROWS, GetMoneyString

function CompactProfessionFixture()
    resetMarket();FP.db.settings.professionProfitableOnly=false;FP.db.settings.buyOrCraft=false
    FP.db.settings.cut=.05;FP.db.settings.overhead=0;FP.db.settings.batch=7;FP.db.plan={}
    FP.AccountMarket().inventory=nil;FP.db.catalog={}
    for _,frame in ipairs(FRAMES) do if frame:GetParent()==UIParent then frame:Hide() end end
    C_TradeSkillUI={IsDataSourceChanging=function() return false end}
    Professions.GetProfessionInfo=function() return {professionID=197,sourceCounter=1,professionName='Tailoring'} end
    ROSTER={1};PROFESSION_ROWS={[1]={id=197,name='Tailoring',rank=140,max=225}}
    local names={'Crimson Silk Pantaloons','Crimson Silk Vest','Small Silk Pack','Green Silk Pack','Bolt of Silk Cloth','Red Linen Bag'}
    local costs={4302,3582,3106,6000,800,100}
    local records,infos={},{}
    for id,name in ipairs(names) do
        records[id]={name=name,professionID=197,professionName='Tailoring',outputID=50000+id,outputCount=1,
            reagents={{itemID=60000+id,quantity=2}}}
        FACTS[50000+id]={name=name,sell=100};FACTS[60000+id]={name='Material '..id}
        save(50000+id,10000,100);save(60000+id,costs[id]/2,100)
        infos[#infos+1]={recipeID=id,name=name,learned=true,professionID=197,categoryID=id==5 and 102 or id<3 and 101 or 103,
            relativeDifficulty=id==1 and 0 or id==2 and 1 or 2,difficulty=1,maxTrivialLevel=200,itemLevel=20,
            canSkillUp=id<=4,skillUp=id<=4,numSkillUps=1,makeable=id==3,favorite=id==1}
    end
    TestRecipes(records)
    local frame=NewFilterProfessionUI(infos,197,function(f,page)
        f:SetPoint('TOPLEFT',UIParent,'TOPLEFT',100,-100)
        page.CreateButton=FP.Button(page,'Create',0,0,110,function() end)
        page.CreateButton:ClearAllPoints();page.CreateButton:SetPoint('BOTTOMRIGHT',page,'BOTTOMRIGHT',-9,13)
        C_TradeSkillUI.GetCategoryInfo=function(id)
            return {categoryID=id,parentCategoryID=id~=99 and 99 or nil,uiOrder=id,name=({[99]='Tailoring',[101]='Cloth Armor',[102]='Reagents',[103]='Bags'})[id] or 'Category'}
        end
    end)
    FP.RefreshProfessionPrices()
    return frame.CraftingPage,infos
end

local function recommendationNode(page)
    for _,node in ipairs(page.RecipeList.ScrollBox:GetDataProvider():GetRootNode():GetNodes()) do
        if node:GetData().fpSkillRecommendations then return node end
    end
end
local function ids(node)
    local out={};for _,child in ipairs(node and node:GetNodes() or {}) do
        local info=child:GetData().recipeInfo;if info then out[#out+1]=info.recipeID end
    end
    return table.concat(out,',')
end

test('skill recommendations lead the native categories and retain ordinary recipe entries',function()
    local page=CompactProfessionFixture();local provider=page.RecipeList.ScrollBox:GetDataProvider()
    local first=provider:GetRootNode():GetNodes()[1]
    assert(first:GetData().categoryInfo.name=='Skill recommendations');assert(ids(first)=='1,2,3')
    local count={};for _,node in provider:EnumerateEntireRange() do
        local info=node:GetData().recipeInfo;if info then count[info.recipeID]=(count[info.recipeID] or 0)+1 end
    end
    near(count[1],3);near(count[2],2);near(count[4],1);near(count[5],1)
    near(FP.db.settings.batch,7)
end)

test('recommendations rank expected material cost per point including difficulty and multiple skill-ups',function()
    local page,infos=CompactProfessionFixture();local top=page.fpSkillRecommendations
    near(top[1].perPoint,4302);near(top[2].perPoint,3582/.75);near(top[3].perPoint,3106/.25)
    infos[4].numSkillUps=3;page:Init(page.professionInfo)
    assert(ids(recommendationNode(page))=='1,2,4')
    assert(page.fpSkillRecommendations[4].perPoint==8000)
end)

test('unknown old thin grey disabled and unlearned recipes are never recommended',function()
    local page,infos=CompactProfessionFixture()
    save(60001,nil);save(60002,100,1)
    FP.market.quotes[FP.KeyString(key(60003))].at=NOW-FP.db.settings.maxAge-1
    infos[4].disabled=true;infos[5].canSkillUp=true;infos[5].relativeDifficulty=3
    infos[6].learned=false;infos[6].canSkillUp=true;infos[6].relativeDifficulty=0
    page:Init(page.professionInfo);assert(not recommendationNode(page))
    assert(page.RecipeList.ScrollBox:GetDataProvider():GetSize(TreeDataProviderConstants.IncludeCollapsed)>0)
end)

test('recommendations intersect search and Profitable without hiding normal matching recipes',function()
    local page=CompactProfessionFixture();NATIVE_SEARCH='Pack';page:Init(page.professionInfo)
    assert(ids(recommendationNode(page))=='3,4')
    save(50003,1,100);FP.SetProfessionProfitable(true)
    assert(ids(recommendationNode(page))=='4')
    FP.SetProfessionProfitable(false);assert(ids(recommendationNode(page))=='3,4')
end)

test('price updates reorder recommendations only when the ranked recipe order changes',function()
    local page=CompactProfessionFixture();local calls=page.initCalls
    save(60001,2200,100);FP.RefreshProfessionPrices();near(page.initCalls,calls)
    save(60004,100,100);FP.RefreshProfessionPrices();near(page.initCalls,calls+1)
    assert(ids(recommendationNode(page))=='4,1,2')
end)

test('collapsed recommendations survive rebuilds and cap-level professions have none',function()
    local page=CompactProfessionFixture();local node=recommendationNode(page)
    page.collapses[node:GetData().categoryInfo.categoryID]=true;page:Init(page.professionInfo)
    assert(recommendationNode(page):IsCollapsed())
    FP.ownedProfessions[197].skill=225;FP.RefreshProfessionPrices();assert(not recommendationNode(page))
end)

test('all recipe rows have one inline cost with no multi-line sale or profit widgets',function()
    local page=CompactProfessionFixture()
    for _,row in ipairs(page.RecipeList.ScrollBox.rows) do
        local info=row.node:GetData().recipeInfo
        if info then
            near(row:GetHeight(),20);assert(row.ForeverProfitCost:IsShown());assert(not row.ForeverProfitPrices)
            assert(not row:GetScript('OnEnter'));assert(row.Label.wordWrap==false)
            assert(TextOnly(row.ForeverProfitCost:GetText())~='--')
        elseif row.ForeverProfitCost then assert(not row.ForeverProfitCost:IsShown()) end
    end
    assert(page.RecipeList.ForeverProfitCostHeader:IsVisible())
end)

test('the recipe page retains material and sale details and explains recommendation assumptions',function()
    local page,infos=CompactProfessionFixture();page:SelectRecipe(infos[2])
    local text=TextOnly(page.ForeverProfitInline.details:GetText())
    assert(text:find('Skill recommendation',1,true));assert(text:find('yellow 75%',1,true))
    assert(text:find('Estimated material cost / skill point:',1,true))
    assert(text:find('Each (avg):',1,true));assert(text:find('AH sale / item:',1,true));assert(text:find('Vendor profit / craft:',1,true))
    near(page.SchematicForm:GetRecipeInfo().recipeID,2)
end)

test('unlearned recipe costs use available catalog data without enabling shopping',function()
    local page,infos=CompactProfessionFixture();infos[6].learned=false
    FP.db.catalog[6]=FP.Copy(FP.db.recipes[6]);FP.db.catalog[6].learned=false
    page:Init(page.professionInfo);local shown
    for _,row in ipairs(page.RecipeList.ScrollBox.rows) do
        local info=row.node:GetData().recipeInfo
        if info and info.recipeID==6 then shown=TextOnly(row.ForeverProfitCost:GetText()) end
    end
    assert(shown=='1s');page:SelectRecipe(infos[6]);assert(not page.ForeverProfitInline.add.enabled)
end)

test('native currency formatting is right aligned and row costs match depth-aware recipe totals',function()
    local page,infos=CompactProfessionFixture()
    GetMoneyString=function(value) return value..' coins' end
    local q=FP.NewObservation(key(60001));FP.AddListing(q,100,1);FP.AddListing(q,200,10);FP.SaveObservation(FP.FinishObservation(q))
    FP.RefreshProfessionPrices();local data=FP.ProfessionRowCost(infos[1]);near(data.cost,300)
    assert(TextOnly(FP.ProfessionRowCostText(data))=='300 coins');near(FP.ProfessionPriceData(infos[1]).cost,300)
    GetMoneyString=oldMoney
end)

test('linked professions remove recommendations costs and extra overlays while preserving personal recipes',function()
    local page=CompactProfessionFixture();local recipes=FP.db.recipes
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end;FP.RefreshProfessionPrices()
    assert(not recommendationNode(page));assert(not page.RecipeList.ForeverProfitCostHeader:IsVisible())
    for _,row in ipairs(page.RecipeList.ScrollBox.rows) do if row.ForeverProfitCost then assert(not row.ForeverProfitCost:IsShown()) end end
    assert(FP.db.recipes==recipes)
    C_TradeSkillUI.IsTradeSkillLinked=function() return false end;FP.RefreshProfessionPrices();assert(recommendationNode(page))
end)

test('cost-only row refreshes avoid sale and deposit calculations and reuse cached material totals',function()
    local page,infos=CompactProfessionFixture();FP.ResetProfessionRowCosts()
    local sale,calculate=FP.GetSaleInfo,FP.CalculateMaterials;local calls=0
    FP.GetSaleInfo=function() error('Row attempted sale/deposit calculation') end
    FP.CalculateMaterials=function(...) calls=calls+1;return calculate(...) end
    for _=1,5 do FP.ProfessionRowCost(infos[1]) end;near(calls,1)
    FP.GetSaleInfo,FP.CalculateMaterials=sale,calculate
    page:Hide();calculate=FP.CalculateMaterials;FP.CalculateMaterials=function() error('Hidden profession calculated material cost') end
    FP.RefreshProfessionPrices();FP.CalculateMaterials=calculate
end)

test('native craft count opacity and name anchors restore when a recipe row becomes a category',function()
    local page=CompactProfessionFixture();local row
    for _,entry in ipairs(page.RecipeList.ScrollBox.rows) do if entry.node:GetData().recipeInfo then row=entry;break end end
    row.node={GetData=function() return {categoryInfo={name='Category'}} end};FP.UpdateProfessionPriceRow(row,row.node)
    row.Count=FP.Label(row,'[12]',0,0,30);row.Count:SetAlpha(.8)
    local width,point=row.Label:GetWidth(),{row.Label:GetPoint(1)}
    row.node=RecipeNode(FILTER_INFOS[1]);FP.UpdateProfessionPriceRow(row,row.node);near(row.Count:GetAlpha(),0)
    row.node={GetData=function() return {categoryInfo={name='Category'}} end};FP.UpdateProfessionPriceRow(row,row.node)
    near(row.Count:GetAlpha(),.8);near(row.Label:GetWidth(),width)
    local restored={row.Label:GetPoint(1)};assert(restored[1]==point[1] and restored[2]==point[2])
end)

C_TradeSkillUI,Professions.GetProfessionInfo=oldTrade,oldProfession
ROSTER,PROFESSION_ROWS,GetMoneyString=oldRoster,oldRows,oldMoney
if ProfessionsFrame then ProfessionsFrame:Hide() end
