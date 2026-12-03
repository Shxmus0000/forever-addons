local savedRefresh = FP.Refresh

function PlanningFixture()
    if FP.plannerFrame then FP.plannerFrame:Hide() end
    ROSTER={1};PROFESSION_ROWS={[1]={id=165,name='Leatherworking',rank=140,max=225}}
    local final, intermediate = EconomyFixture()
    FP.db.catalog, FP.db.learningCosts = {}, {}
    FP.db.settings.useAltCrafting=true;FP.db.settings.batch=1;FP.db.settings.cut=.05
    FP.db.settings.failedListings=1;FP.db.settings.overhead=0;FP.db.settings.maxAge=21600
    FP.plannerJob,FP.plannerResults,FP.plannerMessage,FP.gatherLoot,FP.gatherClock=nil,nil,nil,nil,nil
    FP.chartTracked,FP.chartRecipeQueue=nil,nil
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

test('gathering timer excludes paused time and does not resume across logins',function()
    PlanningFixture();local s=FP.StartGathering();CLOCK=CLOCK+60;FP.GatheringTick();near(s.elapsed,60)
    FP.PauseGathering();CLOCK=CLOCK+120;FP.GatheringTick();near(s.elapsed,60)
    FP.PauseGathering();CLOCK=CLOCK+30;FP.GatheringEvent('PLAYER_LOGOUT');near(s.elapsed,90)
    CLOCK=CLOCK+999;FP.GatheringEvent('PLAYER_LOGIN');FP.GatheringTick();near(s.elapsed,90);assert(not s.running)
end)

local function lootFixture()
    PlanningFixture();local session=FP.StartGathering()
    GetNumLootItems=function() return 1 end;GetLootSlotLink=function() return 'item:30' end
    GetLootSlotInfo=function() return 1,'Light hide',5 end
    FP.GatheringEvent('LOOT_READY');FP.GatheringEvent('LOOT_OPENED')
    return session
end

test('gathering requires a confirmed loot slot plus a matching bag gain',function()
    local session=lootFixture();FP.GatheringEvent('LOOT_SLOT_CLEARED',1);assert(not session.items[30])
    TEST_INV[0]={{itemID=30,stackCount=3}};FP.GatheringEvent('BAG_UPDATE_DELAYED')
    near(session.items[30].quantity,3);FP.GatheringEvent('BAG_UPDATE_DELAYED');near(session.items[30].quantity,3)
    TEST_INV[0][1].stackCount=5;FP.GatheringEvent('BAG_UPDATE_DELAYED');near(session.items[30].quantity,5)
    FP.CaptureBags();FP.LedgerReconcile();near(#FP.LedgerDB().lots[30],1)
    FP.GatheringEvent('LOOT_CLOSED');CLOCK=CLOCK+3;FP.GatheringTick();FP.LedgerReconcile()
    near(FP.LedgerDB().lots[30][1].quantity,5)
end)

test('mail and purchases outside a loot receipt do not inflate gathering',function()
    local session=lootFixture();FP.GatheringEvent('MAIL_SHOW')
    TEST_INV[0]={{itemID=30,stackCount=9}};FP.GatheringEvent('LOOT_SLOT_CLEARED',1);FP.GatheringEvent('BAG_UPDATE_DELAYED')
    assert(not session.items[30])
end)

test('estimated gathering value stays separate from actual sale proceeds',function()
    PlanningFixture();local s=FP.StartGathering();FP.RecordGathered(30,5);CLOCK=CLOCK+60;FP.GatheringTick()
    local estimate=FP.GatheringValue(s);near(estimate.value,47.5);near(estimate.perHour,2850);near(s.netSales,0)
    FP.RecordSale(30,2,60,3,FP.LedgerTake(30,2),'AH sale invoice')
    near(s.netSales,57);near(s.items[30].sold,2);near(FP.GatheringValue(s).value,47.5)
end)

test('older inventory sold first does not become gathering earnings',function()
    PlanningFixture();TEST_INV[0]={{itemID=30,stackCount=2}};FP.CaptureBags();FP.RecordPurchase(30,2,10,'old')
    local s=FP.StartGathering();FP.RecordGathered(30,3)
    FP.RecordSale(30,3,30,0,FP.LedgerTake(30,3),'Vendor sale')
    near(s.netSales,10);near(s.items[30].sold,1)
end)

test('partial commodity invoices retain gathered provenance for remaining failed listings',function()
    PlanningFixture();local s=FP.StartGathering();FP.RecordGathered(30,5)
    FP.RecordAuction(55,{itemID=30,quantity=5,buyout=500,deposit=10,commodity=true})
    FP.ObserveInvoices({{kind='seller',name='Light hide',subject='Sold hide',player='Buyer',cod=0,bid=200,cut=10,
        deposit=4,count=2,expires=NOW+86400,items={}}})
    near(s.netSales,190);near(s.items[30].sold,2)
    FP.RecordAuctionFailure(55,'Expired');near(s.fees,6);near(s.netSales,190)
end)

test('charts retain observed material costs rather than recalculating history',function()
    local final=PlanningFixture();FP.RecordRecipeChart(final)
    local first=FP.ChartPoints(final)[1];near(first.cost,40);near(first.profit,910)
    NOW=NOW+1801;save(30,20);FP.RecordRecipeChart(final)
    local points=FP.ChartPoints(final);near(#points,2);near(points[1].cost,40);near(points[2].cost,80)
end)

test('missing and stale price observations create gaps and bounded charts',function()
    PlanningFixture();FP.WatchChartItem(30)
    for i=1,200 do NOW=NOW+1801;save(30,i) end
    local points=FP.ChartPoints(nil,30,30);near(#points,192)
    NOW=NOW+1801;save(30,nil);points=FP.ChartPoints(nil,30,30);assert(points[#points].unit==nil)
end)

test('budget reserves deposits before adding a profitable craft',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    C_AuctionHouse.CalculateCommodityDeposit=function() return 100 end;FP.InvalidateDeposits()
    local low=FP.GenerateBudgetPlan({budget=450,slowPercent=100});near(#low.additions,0)
    local enough=FP.GenerateBudgetPlan({budget=500,slowPercent=100});near(#enough.additions,1)
    near(enough.economics.cash,300);near(enough.economics.reserve,200);near(enough.economics.spend,500)
end)

test('budget uses rising price bands and respects gold kept aside',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    local o=FP.NewObservation(key(20));FP.AddListing(o,10,3);FP.AddListing(o,100,30);FP.SaveObservation(FP.FinishObservation(o))
    FP.RecordSale(200,10,10000,500,{},'AH sale invoice');TEST_MONEY=400
    local result=FP.GenerateBudgetPlan({budget=1000,keep=100,maxCrafts=3,slowPercent=100})
    near(result.limit,300);near(result.additions[1].crafts,1);near(result.economics.cash,30)
end)

test('unproven sellers cannot consume more than their allowed budget share',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    local limited=FP.GenerateBudgetPlan({budget=1000,slowPercent=25});near(#limited.additions,0)
    local allowed=FP.GenerateBudgetPlan({budget=1000,slowPercent=50,maxCrafts=10});near(allowed.additions[1].crafts,1)
    near(allowed.slowSpend,300)
end)

test('budget excludes unknown deposits and stale material costs',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    C_AuctionHouse.CalculateCommodityDeposit=function() return nil end;FP.InvalidateDeposits()
    near(#FP.GenerateBudgetPlan({budget=1000,slowPercent=100}).additions,0)
    C_AuctionHouse.CalculateCommodityDeposit=function() return 0 end;FP.InvalidateDeposits()
    save(20,100).at=NOW-50000
    near(#FP.GenerateBudgetPlan({budget=1000,slowPercent=100}).additions,0)
end)

test('budget acceptance rechecks changes and cannot add the same plan twice',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    local result=FP.GenerateBudgetPlan({budget=1000,slowPercent=100})
    save(20,110);assert(not FP.AcceptBudgetPlan(result));assert(not next(FP.db.plan))
    result=FP.GenerateBudgetPlan({budget=1000,slowPercent=100});assert(FP.AcceptBudgetPlan(result))
    assert(not FP.AcceptBudgetPlan(result));near(FP.db.plan[1001],1)
end)

test('levelling compares learned recipes and labels projected chances',function()
    local final,intermediate=PlanningFixture()
    final.difficulty,final.maxTrivialLevel,final.numSkillUps,final.skillUp=0,155,1,true
    intermediate.difficulty,intermediate.maxTrivialLevel,intermediate.numSkillUps,intermediate.skillUp=1,150,1,true
    local result=FP.GenerateLevelPlan({professionID=165,target=143,medium=.75,easy=.25})
    near(result.reached,143);assert(#result.steps>0);assert(#result.steps[1].alternatives==2)
    assert(result.steps[2].chance<result.steps[1].chance);assert(result.steps[1].projected)
    assert(FP.AcceptLevelPlan(result,false));assert(not FP.AcceptLevelPlan(result,true))
end)

test('unknown grey thresholds stop levelling after the currently observed step',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});final.difficulty=0;final.skillUp=true
    local result=FP.GenerateLevelPlan({professionID=165,target=145})
    near(result.reached,141);near(#result.steps,1);assert(result.message:find('stops',1,true))
end)

test('levelling refuses targets above trained maximum and stale projections after a skill change',function()
    local final=PlanningFixture();final.difficulty=0;final.maxTrivialLevel=160;final.skillUp=true
    near(#FP.GenerateLevelPlan({professionID=165,target=300}).steps,0)
    local result=FP.GenerateLevelPlan({professionID=165,target=142})
    FP.ownedProfessions[165].skill=141;assert(not FP.AcceptLevelPlan(result,true))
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

test('learning payback stays unknown until a fresh acquisition cost is known',function()
    local recipe=PlanningFixture();recipe=FP.Copy(recipe);recipe.id=555;recipe.learned=false;FP.db.catalog[555]=recipe
    local row=FP.RecipeOpportunity(recipe);assert(not row.recoveryCrafts)
    assert(FP.SetLearningCost(555,2000));row=FP.RecipeOpportunity(recipe);near(row.recoveryCrafts,3)
    FP.db.learningCosts[555].at=NOW-50000;assert(not FP.RecipeOpportunity(recipe).recoveryCrafts)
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

test('planning UI exposes all six tools without buying or crafting',function()
    local final=PlanningFixture();final.difficulty=0;final.maxTrivialLevel=160;final.skillUp=true
    for _,mode in ipairs({'gather','alts','budget','charts','level','learn'}) do
        FP.ShowPlanner(mode);assert(FP.plannerFrame:IsShown());assert(FP.plannerFrame.controls[mode]:IsShown())
    end
    assert(not next(FP.db.plan))
    FP.ShowPlanner('alts');Click(FP.plannerFrame.rows[1]);Click(FP.plannerFrame.controls.alts.add)
    assert(next(FP.db.plan));FP.ShowTools('queue');assert(FP.frame.tabs.planning:IsVisible())
end)

test('planner jobs yield, finish in the UI and can be cancelled',function()
    PlanningFixture();FP.ShowPlanner('budget');Click(FP.plannerFrame.controls.budget.generate)
    assert(FP.plannerJob);for i=1,300 do FP.PlannerTick();if not FP.plannerJob then break end end
    assert(not FP.plannerJob and FP.plannerResults.budget)
    Click(FP.plannerFrame.controls.budget.generate);FP.RefreshPlannerUI();Click(FP.plannerFrame.cancel);assert(not FP.plannerJob)
end)

test('chart UI draws negative profits and leaves missing observations disconnected',function()
    local final=PlanningFixture();local db=FP.ChartDB()
    db.recipes[FP.CharacterKey()..':'..final.id]={{at=NOW-7200,gross=100,cost=200,profit=-100,basis='a'},
        {at=NOW-5400,basis='a'},{at=NOW-3600,gross=200,cost=200,profit=0,basis='a'},
        {at=NOW-1800,gross=300,cost=200,profit=100,basis='a'}}
    FP.ShowPlanner('charts',final);local f=FP.plannerFrame
    assert(f.chartLow:GetText():find('-',1,true));assert(#f.chart.lines>=3);assert(#f.chart.dots>=9)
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

test('an empty early loot event can be filled when the loot window opens',function()
    PlanningFixture();local session=FP.StartGathering();GetNumLootItems=function() return 0 end
    FP.GatheringEvent('LOOT_READY');assert(not FP.gatherLoot)
    GetNumLootItems=function() return 1 end;GetLootSlotLink=function() return 'item:30' end
    GetLootSlotInfo=function() return 1,'Light hide',2 end
    FP.GatheringEvent('LOOT_OPENED');TEST_INV[0]={{itemID=30,stackCount=2}}
    FP.GatheringEvent('LOOT_SLOT_CLEARED',1);near(session.items[30].quantity,2)
end)

test('bound gathering drops use vendor value even when an AH price exists',function()
    PlanningFixture();FACTS[30].bind=1;FACTS[30].sell=2
    local session=FP.StartGathering();FP.RecordGathered(30,5);near(FP.GatheringValue(session).value,10)
end)

test('existing unproven commitments count toward the budget exposure limit',function()
    local final=PlanningFixture();FP.AddToPlan(final.id,1)
    local result=FP.GenerateBudgetPlan({budget=200,slowPercent=25})
    near(result.economics.cash,40);near(result.slowSpend,40);near(#result.additions,0)
end)

test('budget revalidation detects new output stock even when material costs stay unchanged',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    local result=FP.GenerateBudgetPlan({budget=1000,slowPercent=100})
    TEST_INV[0]={{itemID=200,stackCount=1}};FP.CaptureBags()
    assert(not FP.AcceptBudgetPlan(result));assert(FP.plannerMessage:find('stock',1,true))
end)

test('levelling cannot silently truncate crafts beyond the existing queue limit',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});final.difficulty=1;final.skillUp=true
    local result=FP.GenerateLevelPlan({professionID=165,target=141,medium=.75})
    near(result.steps[1].crafts,2);FP.db.plan[1001]=999
    assert(not FP.AcceptLevelPlan(result,true));near(FP.db.plan[1001],999)
end)

test('recipe unlearning removes cached knowledge and the assigned current goal',function()
    local final=PlanningFixture();FP.AddToPlan(final.id,2)
    C_TradeSkillUI.GetRecipeInfo=function() return {name=final.name,learned=false} end
    C_TradeSkillUI.GetRecipeSchematic=function() return {outputItemID=200,quantityMin=1,quantityMax=1,reagentSlotSchematics={
        {required=true,quantityRequired=3,reagents={{itemID=20}}}}} end
    assert(not FP.ReadRecipe(final.id,165));assert(not FP.db.recipes[final.id]);assert(not FP.db.plan[final.id])
    assert(not FP.AccountPlanning().characters[FP.CharacterKey()].recipes[final.id]);assert(FP.db.catalog[final.id])
end)

test('gathering provenance survives a returned failed auction without counting the deposit twice',function()
    PlanningFixture();local session=FP.StartGathering();FP.RecordGathered(30,2)
    FP.RecordAuction(91,{itemID=30,quantity=2,buyout=100,deposit=4})
    AUCTION_EXPIRED_MAIL_SUBJECT='Auction expired: %s'
    local mail={name='Light hide',subject='Auction expired: Light hide',canReply=false,cod=0,expires=NOW+86400,
        items={{itemID=30,quantity=2}}}
    FP.ObserveInvoices({mail});FP.ObserveInvoices({mail});near(session.fees,4)
    FP.RecordSale(30,2,20,0,FP.LedgerTake(30,2),'Vendor sale')
    near(session.netSales,20);near(session.items[30].sold,2);near(session.fees,4)
end)

FP.Refresh=savedRefresh
if FP.plannerFrame then FP.plannerFrame:Hide() end
