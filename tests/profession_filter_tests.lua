function ProfitFilterFixture()
    resetMarket();FP.db.plan={};FP.db.settings.professionProfitableOnly=false
    FP.db.settings.cut=.05;FP.db.settings.batch=9;FP.db.settings.failedListings=1;FP.db.settings.overhead=0
    C_Item.GetItemCount=function() return 0 end
    ROSTER={1,2};PROFESSION_ROWS={[1]={id=165,name='Leatherworking',rank=140,max=225},[2]={id=185,name='Cooking',rank=140,max=225}}
    local names={'AH Profit','Loss','Vendor Profit','Break Even','Missing Price','Old Price','Low Supply','Unlearned','Unsupported','Deposit Pending','Cooking Profit'}
    local records,infos={},{}
    for id,name in ipairs(names) do
        local output,reagent=1000+id,2000+id
        local skill=id==11 and 185 or 165
        records[id]={id=id,name=name,professionID=skill,outputID=output,outputCount=1,reagents={{itemID=reagent,quantity=id==7 and 2 or 1}}}
        FACTS[output]={name=name,sell=id==3 and 150 or id==4 and 100 or 20};FACTS[reagent]={name=name..' Material',sell=1}
        if id==10 then FACTS[output].class=4;FACTS[output].level=20 end
        save(output,id==2 and 80 or id==3 and 50 or id==4 and 100 or id==7 and 1000 or 200,100,id==10 and 20 or 0)
        if id~=5 then save(reagent,100,id==7 and 1 or 1000) end
        if id==6 then FP.market.quotes[FP.KeyString(key(reagent))].at=NOW-FP.db.settings.maxAge-1 end
        infos[#infos+1]={recipeID=id,name=name,learned=id~=8,professionID=skill,categoryID=100+id,
            favorite=id==1,difficulty=1,maxTrivialLevel=100,itemLevel=20,skillUp=id==1 or id==2,makeable=id==3}
    end
    records[9].costUnsupported='Unsupported recipe inputs'
    TestRecipes(records)
    local frame=NewFilterProfessionUI(infos)
    return frame,frame.CraftingPage,infos
end

local function recipeIDs(page)
    local set,ids={},{}
    for _,node in page.RecipeList.ScrollBox:GetDataProvider():EnumerateEntireRange() do
        local info=node:GetData().recipeInfo
        if info and not set[info.recipeID] then set[info.recipeID]=true;ids[#ids+1]=info.recipeID end
    end
    table.sort(ids);return table.concat(ids,',')
end

local function scanIDs()
    local ids={};for _,t in ipairs(FP.ScanTargets('recipes')) do ids[#ids+1]=t.identity end
    return table.concat(ids,',')
end

test('native Profitable checkbox shows positive AH vendor and labelled first-sale estimates',function()
    local _,page=ProfitFilterFixture();local check=page.RecipeList.ForeverProfitFilter
    assert(check and check:IsShown() and not check:GetChecked());near(page.RecipeList.ScrollBox.points[1][3],-61)
    check:SetChecked(true);Click(check)
    assert(recipeIDs(page)=='1,3,10',recipeIDs(page));near(FP.db.settings.batch,9)
    assert(FP.ProfessionPriceData(FILTER_INFOS[10]).result.firstListingOnly)
    assert(FP.ProfessionPriceData(FILTER_INFOS[3]).result.route=='Vendor')
end)

test('native filter menu contains Profitable alongside existing choices and resets all filters',function()
    local _,page=ProfitFilterFixture();local dropdown=page.RecipeList.FilterDropdown
    local menu=dropdown:GenerateMenu();assert(menu.entries.Profitable and menu.entries['Has skill up'] and menu.entries['Have materials'] and menu.entries.Slot)
    menu.entries.Profitable.callback();assert(menu.entries.Profitable.checked());assert(page.RecipeList.ForeverProfitFilter:GetChecked())
    assert(not dropdown.isDefaultCallback());NATIVE_SKILL_UP=true
    dropdown.defaultCallback();assert(not FP.db.settings.professionProfitableOnly and not NATIVE_SKILL_UP)
    assert(dropdown.isDefaultCallback());assert(recipeIDs(page):find('2',1,true))
end)

test('profit filter intersects native search and skill-up filters without changing them',function()
    local _,page=ProfitFilterFixture();FP.SetProfessionProfitable(true)
    NATIVE_SEARCH='Vendor';page:Init(page.professionInfo);assert(recipeIDs(page)=='3')
    NATIVE_SEARCH='';NATIVE_SKILL_UP=true;page:Init(page.professionInfo);assert(recipeIDs(page)=='1')
    FP.SetProfessionProfitable(false);assert(NATIVE_SKILL_UP);assert(recipeIDs(page)=='1,2')
end)

test('turning off profitable restores the native list without changing discovery or AH scan targets',function()
    local _,page=ProfitFilterFixture();local before=recipeIDs(page);local targets=scanIDs()
    local api=C_TradeSkillUI.GetFilteredRecipeIDs;local recipes=FP.db.recipes
    FP.SetProfessionProfitable(true);assert(recipeIDs(page)~=before);assert(scanIDs()==targets)
    assert(FP.db.recipes==recipes and FP.db.recipes[2] and FP.recipeSession[2]);assert(C_TradeSkillUI.GetFilteredRecipeIDs==api)
    FP.SetProfessionProfitable(false);assert(recipeIDs(page)==before)
end)

test('native categories are pruned including collapsed losses while profitable collapsed groups survive',function()
    local _,page=ProfitFilterFixture();page.collapses={[102]=true,[103]=true};FP.SetProfessionProfitable(true)
    local provider=page.RecipeList.ScrollBox:GetDataProvider()
    local function category(id) return provider:FindElementDataByPredicate(function(n) local c=n:GetData().categoryInfo;return c and c.categoryID==id end,false) end
    assert(not category(102));assert(category(103):IsCollapsed());assert(recipeIDs(page)=='1,3,10')
    assert(not provider:FindElementDataByPredicate(function(n) return n:GetData().isDivider end,false))
end)

test('price changes add and remove native recipes without rebuilding when membership is unchanged',function()
    local _,page=ProfitFilterFixture();FP.SetProfessionProfitable(true)
    local calls=page.initCalls;save(1002,300,100);FP.RefreshProfessionPrices()
    assert(recipeIDs(page)=='1,2,3,10');near(page.initCalls,calls+1)
    calls=page.initCalls;save(1002,400,100);FP.RefreshProfessionPrices();near(page.initCalls,calls)
    FP.market.quotes[FP.KeyString(key(2001))].at=NOW-FP.db.settings.maxAge-1;FP.RefreshProfessionPrices()
    assert(recipeIDs(page)=='2,3,10');near(page.initCalls,calls+1)
    save(2001,100,1000);FP.RefreshProfessionPrices();assert(recipeIDs(page)=='1,2,3,10')
end)

test('lost deposits do not hide a profitable first sale but AH fees still affect the native filter',function()
    local _,page=ProfitFilterFixture();FP.db.settings.failedListings=0;FP.SetProfessionProfitable(true)
    local settings={batch=1,duration=FP.db.settings.duration};assert(FP.SetDepositOverride(FP.db.recipes[1],settings,100))
    assert(recipeIDs(page):find('1,',1,true));FP.db.settings.failedListings=1;FP.RefreshProfessionPrices()
    assert(recipeIDs(page)=='1,3,10',recipeIDs(page))
    FP.db.settings.overhead=100;FP.RefreshProfessionPrices()
    assert(recipeIDs(page)=='3',recipeIDs(page))
end)

test('no matches clears the selected recipe and gives a recoverable empty-state message',function()
    local _,page=ProfitFilterFixture();NATIVE_SEARCH='Loss';page:Init(page.professionInfo)
    page:SelectRecipe(FILTER_INFOS[2]);FP.SetProfessionProfitable(true)
    assert(recipeIDs(page)=='');assert(page.RecipeList.NoResultsText:IsShown())
    assert(page.RecipeList.NoResultsText:GetText():find('Scan prices',1,true));assert(not page.SchematicForm:GetRecipeInfo() and not page.canCraft)
    FP.SetProfessionProfitable(false);assert(recipeIDs(page)=='2');assert(page.SchematicForm:GetRecipeInfo().recipeID==2)
end)

test('selected loss switches to a matching recipe while selected profit remains selected',function()
    local _,page=ProfitFilterFixture();page:SelectRecipe(FILTER_INFOS[2]);FP.SetProfessionProfitable(true)
    assert(page.SchematicForm:GetRecipeInfo().recipeID~=2)
    page:SelectRecipe(FILTER_INFOS[3]);FP.SetProfessionProfitable(false);FP.SetProfessionProfitable(true)
    near(page.SchematicForm:GetRecipeInfo().recipeID,3)
end)

test('linked and NPC professions bypass the personal filter and restore native list spacing',function()
    local _,page=ProfitFilterFixture();local before=recipeIDs(page);FP.SetProfessionProfitable(true)
    for _,method in ipairs({'IsTradeSkillLinked','IsNPCCrafting'}) do
        C_TradeSkillUI[method]=function() return true end;FP.RefreshProfessionPrices()
        assert(not page.RecipeList.ForeverProfitFilter:IsShown());near(page.RecipeList.ScrollBox.points[1][3],-35)
        assert(recipeIDs(page):find('2',1,true));assert(not page.RecipeList.FilterDropdown:GenerateMenu().entries.Profitable)
        C_TradeSkillUI[method]=function() return false end;FP.RefreshProfessionPrices()
        assert(page.RecipeList.ForeverProfitFilter:IsShown());near(page.RecipeList.ScrollBox.points[1][3],-61)
        assert(recipeIDs(page)=='1,3,10')
    end
end)

test('switching professions keeps the filter and selects a profitable recipe in the new profession',function()
    local _,page=ProfitFilterFixture();FILTER_INFOS[1].favorite=false;FP.SetProfessionProfitable(true)
    page:Init({professionID=185});assert(recipeIDs(page)=='11');near(page.SchematicForm:GetRecipeInfo().recipeID,11)
    assert(page.RecipeList.ForeverProfitFilter:GetChecked())
    page:Init({professionID=165});assert(recipeIDs(page)=='1,3,10')
end)

test('unverified recipe knowledge is excluded until it has been rediscovered',function()
    local _,page=ProfitFilterFixture();FP.SetProfessionProfitable(true)
    FP.recipeSession[1]=nil;FP.RefreshProfessionPrices();assert(recipeIDs(page)=='3,10')
    FP.recipeSession[1]=true;FP.RefreshProfessionPrices();assert(recipeIDs(page)=='1,3,10')
end)

test('reopening the profession UI retains the saved filter and does not duplicate controls',function()
    local frame,page,infos=ProfitFilterFixture();FP.SetProfessionProfitable(true);frame:Hide()
    local reopened=NewFilterProfessionUI(infos);page=reopened.CraftingPage
    assert(page.RecipeList.ForeverProfitFilter:GetChecked());assert(recipeIDs(page)=='1,3,10')
    local count=#FRAMES;local calls=page.initCalls
    for _=1,5 do FP.AttachProfessionUI();FP.RefreshProfessionPrices() end
    near(#FRAMES,count);near(page.initCalls,calls)
end)

test('ranked native recipes use the highest learned recipe when deciding profitability',function()
    local _,page=ProfitFilterFixture();local highest=Professions.GetHighestLearnedRecipe
    Professions.GetHighestLearnedRecipe=function(info) if info.recipeID==2 then return FILTER_INFOS[1] end;return info end
    FP.SetProfessionProfitable(true);assert(recipeIDs(page)=='1,2,3,10')
    Professions.GetHighestLearnedRecipe=highest
end)

test('closed profession windows and unrelated profession data providers are not filtered',function()
    local frame,page=ProfitFilterFixture();FP.SetProfessionProfitable(true)
    local signature=page.fpProfitSignature
    Professions.GenerateCraftingDataProvider(185,false);assert(page.fpProfitSignature==signature)
    frame:Hide();local provider=Professions.GenerateCraftingDataProvider(165,false)
    assert(provider:FindElementDataByPredicate(function(node) local r=node:GetData().recipeInfo;return r and r.recipeID==2 end,false))
    frame:Show();FP.RefreshProfessionPrices();assert(recipeIDs(page)=='1,3,10')
end)

FP.SetProfessionProfitable(false);FP.db.settings.batch=1;FP.db.settings.failedListings=1
ProfessionsFrame:Hide()
