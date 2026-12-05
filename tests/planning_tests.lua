function PlanningFixture()
    ROSTER={1};PROFESSION_ROWS={[1]={id=165,name='Leatherworking',rank=140,max=225}}
    local final, intermediate = EconomyFixture()
    FP.db.catalog, FP.db.learningCosts = {}, {}
    FP.db.settings.useAltCrafting=true;FP.db.settings.batch=1;FP.db.settings.cut=.05
    FP.db.settings.failedListings=1;FP.db.settings.overhead=0;FP.db.settings.maxAge=21600
    TEST_MONEY=100000
    FACTS[200]={name='Test shoulders',sell=50};FACTS[20]={name='Cured leather',sell=5};FACTS[30]={name='Light hide',sell=1}
    for _, recipe in pairs(FP.db.recipes) do recipe.at=NOW;FP.ArchiveRecipe(recipe,true) end
    return final,intermediate
end

local function altRecipe(recipe, owner)
    owner=owner or 'CrafterAlt'
    local db=FP.AccountPlanning()
    db.characters[owner]={name='Alt Crafter',at=NOW-300,professions={[165]={active=true,name='Leatherworking'}},recipes={[recipe.id]=FP.Copy(recipe)}}
    db.revision=db.revision+1
    FP.db.recipes[recipe.id]=nil;FP.recipeSession[recipe.id]=nil;FP.sourceIndex=nil
    return owner
end

test('completed prices are shared across characters but stay in the same market',function()
    PlanningFixture();save(30,17);local oldMarket=FP.market
    FP.market={quotes={},overrides={},vendors={}}
    near(FP.GetPrice(30,nil,'output').unit,17)
    local oldKey=FP.marketKey;FP.marketKey='different:realm:faction';assert(not FP.GetPrice(30,nil,'output'))
    FP.marketKey=oldKey;FP.market=oldMarket
end)

test('partial observations never replace a complete shared quote',function()
    PlanningFixture();save(30,17);local partial=FP.NewObservation(key(30),NOW+5);FP.AddListing(partial,1,10)
    FP.ShareObservation(partial);near(FP.AccountPlanning().quotes[FP.KeyString(key(30))].unit,17)
end)

test('cheaper alt prerequisites include the crafter and material transfers',function()
    local final, intermediate=PlanningFixture();local owner=altRecipe(intermediate)
    FP.AddToPlan(final.id,1);local plan=FP.BuildShoppingList();near(plan.total,40)
    near(#plan.steps,2);assert(plan.steps[1].owner==owner and plan.steps[1].cached)
    local inputs,outputs=0,0
    for _,row in pairs(plan.transfers) do
        if row.itemID==30 and row.to==owner then inputs=inputs+row.quantity end
        if row.itemID==20 and row.from==owner then outputs=outputs+row.quantity end
    end
    near(inputs,4);near(outputs,3)
end)

test('bound alt outputs cannot become prerequisites for another character',function()
    local final,intermediate=PlanningFixture();altRecipe(intermediate);FACTS[20].bind=1
    local plan=FP.PlanSources({{recipe=final,crafts=1}},true)
    near(#plan.steps,1);near(plan.total,300)
end)

test('bound stock can be used by its owning alt without being transferred',function()
    local final,intermediate=PlanningFixture();local owner=altRecipe(intermediate)
    local db=FP.InventoryDB();db.characters[owner]={name='Alt',sources={bags={items={[30]=4},transferable={},at=NOW,complete=true}}}
    FACTS[30].bind=1
    FP.AddToPlan(final.id,1);local plan=FP.BuildShoppingList();near(plan.total,0);near(plan.value,40)
    for _,row in pairs(plan.transfers) do assert(row.itemID~=30) end
end)

test('bound vendor supplies cannot be bought here and transferred to an alt',function()
    local final,intermediate=PlanningFixture();altRecipe(intermediate);FACTS[30].bind=1
    FP.market.vendors[30]={unit=1,at=NOW}
    local plan=FP.PlanSources({{recipe=final,crafts=1}},true);near(plan.total,300);near(#plan.steps,1)
end)

test('alt plans preserve owner when the same recipe is requested on two characters',function()
    local final=PlanningFixture();local owner='Second'
    FP.AccountPlanning().characters[owner]={name='Second',professions={[165]={active=true}},recipes={[final.id]=FP.Copy(final)}}
    FP.AddAssignedPlan(final,owner,2);FP.AddToPlan(final.id,1)
    near(#FP.RequestedCrafts(),2);FP.ChangeAssignedPlan(owner,final.id,-1)
    near(FP.PlanTable(owner)[final.id],1);near(FP.db.plan[final.id],1)
    FP.PlanCraftCompleted(final.id,1,false);assert(not FP.db.plan[final.id]);near(FP.PlanTable(owner)[final.id],1)
end)

test('abandoned alt professions and disabled alt planning exclude cached recipes',function()
    local final,intermediate=PlanningFixture();local owner=altRecipe(intermediate)
    FP.AccountPlanning().characters[owner].professions={}
    near(#FP.KnownCrafters(),1)
    FP.AccountPlanning().characters[owner].professions={[165]={active=true}}
    FP.db.settings.useAltCrafting=false;FP.sourceIndex=nil
    near(FP.PlanSources({{recipe=final,crafts=1}},true).total,300)
end)

test('the craft queue can include cached alt recipes and restore the saved sourcing preference',function()
    local final,intermediate=PlanningFixture();altRecipe(intermediate)
    FP.AddToPlan(final.id,1);FP.ShowTools('queue')
    local toggle=FP.toolsFrame.altCrafting
    assert(toggle:IsVisible());Click(toggle)
    assert(not FP.db.settings.useAltCrafting);near(FP.BuildShoppingList().total,300)
    Click(toggle);assert(FP.db.settings.useAltCrafting);near(FP.BuildShoppingList().total,40)
end)

test('unlearned catalog never becomes a known craft or an alt prerequisite',function()
    PlanningFixture()
    C_TradeSkillUI.GetRecipeInfo=function() return {name='Unknown belt',learned=false,relativeDifficulty=0,maxTrivialLevel=180} end
    C_TradeSkillUI.GetRecipeSchematic=function() return {outputItemID=201,quantityMin=1,quantityMax=1,reagentSlotSchematics={
        {required=true,quantityRequired=1,reagents={{itemID=30}}}}} end
    C_TradeSkillUI.GetRecipeSourceText=function() return 'Requires Leatherworking 150. Learn from a trainer.' end
    assert(not FP.ReadRecipe(555,165));local recipe=FP.db.catalog[555];assert(recipe and not recipe.learned)
    assert(not FP.db.recipes[555]);assert(not FP.AccountPlanning().characters[FP.CharacterKey()].recipes[555])
    assert(not FP.AddToPlan(555,1));near(recipe.maxTrivialLevel,180)
    C_TradeSkillUI.GetRecipeInfo=function() return {name='Unknown belt',learned=true,relativeDifficulty=0} end
    assert(FP.ReadRecipe(555,165));assert(not FP.db.catalog[555]);assert(FP.CanPlan(FP.db.recipes[555]))
end)

test('trainer costs match only an unambiguous recipe and profession',function()
    local recipe=PlanningFixture();recipe=FP.Copy(recipe);recipe.id=555;recipe.learned=false;FP.db.catalog[555]=recipe
    GetNumTrainerServices=function() return 1 end;GetTrainerServiceInfo=function() return recipe.name,'available',nil,20 end
    GetTrainerServiceSkillLine=function() return 'Leatherworking' end;GetTrainerServiceCost=function() return 1234 end
    GetTrainerServiceSkillReq=function() return 'Leatherworking',150,false end
    FP.ObserveTrainer();near(FP.db.learningCosts[555].cost,1234);near(FP.db.learningCosts[555].requiredRank,150)
    FP.db.learningCosts={};local other=FP.Copy(recipe);other.id=556;FP.db.catalog[556]=other
    FP.ObserveTrainer();assert(not next(FP.db.learningCosts))
    GetNumTrainerServices=nil;GetTrainerServiceInfo=nil;GetTrainerServiceSkillLine=nil;GetTrainerServiceCost=nil;GetTrainerServiceSkillReq=nil
end)

test('account plan migration preserves each market without copying goals between them',function()
    local recipe=PlanningFixture();FP.InitAccountPlanning();FP.AddToPlan(recipe.id,3)
    local keyA,marketA=FP.marketKey,FP.market
    FP.marketKey='second-market';FP.market={quotes={}};FP.InitAccountPlanning();assert(not next(FP.db.plan))
    FP.db.plan[900]=4
    FP.marketKey,FP.market=keyA,marketA;FP.InitAccountPlanning();near(FP.db.plan[recipe.id],3);assert(not FP.db.plan[900])
end)

test('all recipe scanning includes cached alt ingredients and excludes unlearned catalog',function()
    local final,intermediate=PlanningFixture();intermediate.reagents={{itemID=40,quantity=2}};altRecipe(intermediate)
    FP.db.catalog[555]={id=555,outputID=999,reagents={{itemID=998,quantity=1}}}
    local ids={};for _,target in ipairs(FP.ScanTargets('recipes')) do ids[target.itemID]=true end
    assert(ids[40] and ids[20] and ids[200]);assert(not ids[998] and not ids[999])
end)

test('recipe unlearning removes cached knowledge and the assigned current goal',function()
    local final=PlanningFixture();FP.AddToPlan(final.id,2)
    C_TradeSkillUI.GetRecipeInfo=function() return {name=final.name,learned=false} end
    C_TradeSkillUI.GetRecipeSchematic=function() return {outputItemID=200,quantityMin=1,quantityMax=1,reagentSlotSchematics={
        {required=true,quantityRequired=3,reagents={{itemID=20}}}}} end
    assert(not FP.ReadRecipe(final.id,165,true));assert(not FP.db.recipes[final.id]);assert(not FP.db.plan[final.id])
    assert(not FP.AccountPlanning().characters[FP.CharacterKey()].recipes[final.id]);assert(FP.db.catalog[final.id])
end)
