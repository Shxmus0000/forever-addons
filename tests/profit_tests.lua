events.dispatch(nil,'ADDON_LOADED','ForeverProfit')
local recipe={id=1,name='Leather vest',outputID=10,outputCount=1,reagents={{itemID=20,quantity=6},{itemID=30,quantity=2}}}
local settings,prices
local function reset()
    resetMarket(); settings={cut=.05,overhead=0,batch=1}
    prices={[10]={unit=2000,source='AH search',quantity=5},[20]={unit=100,source='AH search',quantity=100},[30]={unit=10,source='Vendor'}}
end
local function calc(owned) return FP.Calculate(recipe,function(id) return prices[id] end,settings,owned) end
test('addon loads with no external addon',function() assert(not AuctionMaster and FP.db and SlashCmdList.FOREVERPROFIT) end)
test('profit includes ingredients and auction cut',function() reset(); local r=calc(); near(r.cost,620);near(r.profit,1280);near(r.breakEven,620/.95) end)
test('gathered leather is never free',function() reset(); local r=calc(function() return 100 end);near(r.profit,1280);near(r.shoppingCost,0);near(r.ownedCrafts,16) end)
test('raw-material comparison uses net leather value and bought thread',function() reset();near(calc().craftVsRaw,1310) end)
test('batch shopping counts owned material once',function() reset();settings.batch=3;local r=calc(function(id) return id==20 and 10 or 1 end);near(r.shoppingCost,850);near(r.batchProfit,3840) end)
test('multiple outputs and break-even per item',function() reset();recipe.outputCount=3;near(calc().profit,5080);near(calc().breakEven,620/2.85);recipe.outputCount=1 end)
test('missing reagent blocks calculation',function() reset();prices[20]=nil;assert(not calc().complete and not calc().profit) end)
test('missing output blocks calculation',function() reset();prices[10]=nil;assert(not calc().complete) end)
test('zero is not free input',function() reset();prices[20].unit=0;assert(not calc().complete) end)
test('stale estimate excluded from actionable ranking',function() reset();prices[20].stale=true;assert(calc().complete and not calc().actionable) end)
test('known supply shortage is flagged',function() reset();settings.batch=20;assert(calc().thin) end)
test('unknown supply is disclosed',function() reset();prices[20].quantity=nil;assert(FP.Status(calc())=='Supply unknown') end)
test('loss allowance applies per craft',function() reset();settings.overhead=100;settings.batch=3;near(calc().profit,1180);near(calc().batchProfit,3540) end)
test('negative margin stays negative',function() reset();prices[10].unit=100;assert(calc().profit<0) end)
test('price depth increases costs beyond cheapest listing',function()
    reset();prices[20].levels={{unit=100,quantity=2},{unit=150,quantity=100}}
    near(calc().cost,820);near(calc().profit,1080)
end)
test('insufficient depth never ranks as profitable',function()
    reset();prices[20].levels={{unit=100,quantity=2}};assert(not calc().actionable)
end)
test('empty quote replaces a previously priced item',function()
    resetMarket();save(20,100);assert(FP.GetPrice(20,nil,'output'));save(20,nil);assert(not FP.GetPrice(20,nil,'output'))
end)
test('equipment level and suffix are isolated',function()
    resetMarket();FACTS[10]={class=4,level=25};save(10,900,3,25);save(10,200,2,30)
    near(FP.GetPrice(10,nil,'output').unit,900)
    local k=FP.ItemKey(10,'item:10:0:0:0:0:0:-12:0:60');near(k.itemSuffix,-12)
    assert(not FP.GetPrice(10,'item:10:0:0:0:0:0:-12:0:60','output'))
end)
test('missing item metadata is not guessed',function() resetMarket();FACTS[10]={loading=true};assert(not FP.ItemKey(10)) end)
test('observations expire',function() resetMarket();local o=save(20,100);o.at=NOW-22000;assert(FP.GetPrice(20,nil,'output').stale) end)
test('manual override takes priority and clears',function()
    resetMarket();save(20,100);assert(FP.SetOverride(20,77));near(FP.GetPrice(20,nil,'output').unit,77)
    FP.SetOverride(20,nil);near(FP.GetPrice(20,nil,'output').unit,100);assert(not FP.SetOverride(20,-1))
end)
test('merchant packs converted to units; restricted stock rejected',function()
    resetMarket();GetMerchantNumItems=function() return 3 end;GetMerchantItemLink=function(i) return 'item:'..(100+i) end
    C_MerchantFrame={GetItemInfo=function(i) return {price=50,stackCount=5,numAvailable=i==2 and 1 or -1,isPurchasable=true,hasExtendedCost=i==3} end}
    FP.ObserveMerchant();near(FP.market.vendors[101].unit,10);assert(not FP.market.vendors[102] and not FP.market.vendors[103])
end)
test('vendor ingredients never become auction output prices',function()
    save(101,100);near(FP.GetPrice(101,nil,'reagent').unit,10);near(FP.GetPrice(101,nil,'output').unit,100)
end)
test('vendor wins when buying several AH price bands would cost more',function()
    resetMarket();local o=FP.NewObservation(key(20));FP.AddListing(o,5,1);FP.AddListing(o,30,100);FP.SaveObservation(FP.FinishObservation(o))
    FP.market.vendors[20]={unit=10,at=NOW};assert(FP.GetPrice(20,nil,'reagent',20).source=='Vendor')
end)
test('old vendor loses to fresh auction price',function() FP.market.vendors[20].at=0;assert(FP.GetPrice(20,nil,'reagent',20).source=='AH search') end)

local schematic={outputItemID=10,quantityMin=1,quantityMax=1,reagentSlotSchematics={
    {reagentType=0,quantityRequired=3,reagents={{itemID=20}}},
    {required=true,quantityRequired=3,reagents={{itemID=20}}},
    {reagentType=1,required=false,quantityRequired=1,reagents={{itemID=99}}}}}
test('required reagents merge and optional slots are excluded',function()
    resetMarket();local r=FP.NormalizeRecipe(1,{name='Vest'},schematic,nil,FP.ItemFacts);assert(not r.unsupported);near(#r.reagents,1);near(r.reagents[1].quantity,6)
end)
test('bound, variable, and alternative-output recipes are excluded',function()
    FACTS[10]={bind=1};assert(FP.NormalizeRecipe(1,{},schematic,nil,FP.ItemFacts).unsupported);FACTS[10]=nil
    schematic.quantityMax=2;assert(FP.NormalizeRecipe(1,{},schematic,nil,FP.ItemFacts).unsupported);schematic.quantityMax=1
    schematic.reagentSlotSchematics[1].reagents[2]={itemID=21};assert(FP.NormalizeRecipe(1,{},schematic,nil,FP.ItemFacts).unsupported)
    schematic.reagentSlotSchematics[1].reagents[2]=nil
end)
test('filtered recipe scan preserves recipes outside the visible list',function()
    FP.db.recipes={[2]={id=2,name='Previously seen',professionID=165}}
    C_TradeSkillUI={GetBaseProfessionInfo=function() return {professionID=165,professionName='Leatherworking',skillLevel=140} end,
        GetFilteredRecipeIDs=function() return {1,3} end,GetRecipeInfo=function(id) return {name='Vest',learned=id~=3} end,
        GetRecipeSchematic=function() return schematic end,GetRecipeOutputItemData=function() return {itemID=10} end}
    FP.ScanRecipes();assert(FP.db.recipes[1] and FP.db.recipes[2] and not FP.db.recipes[3]);near(FP.db.professions[165].skill,140)
end)
test('linked profession cannot overwrite own recipes',function()
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end;FP.db.recipes[1]=nil;FP.ScanRecipes();assert(not FP.db.recipes[1]);C_TradeSkillUI.IsTradeSkillLinked=nil
end)
test('shopping plan merges shared ingredients before subtracting bags',function()
    resetMarket();TestRecipes({[1]=recipe,[2]={id=2,name='Boots',outputID=11,outputCount=1,reagents={{itemID=20,quantity=4}}}});FP.db.plan={}
    FP.AddToPlan(1,2);FP.AddToPlan(2,3);BAGS[20]=10;save(20,100,100);FP.market.vendors[30]={unit=10,at=NOW}
    local list=FP.BuildShoppingList();near(list.rows[1].needed,24);near(list.rows[1].missing,14);near(list.total,1440)
    assert(list.complete and list.fresh)
end)
test('unknown shopping cost is a subtotal rather than zero-cost stock',function()
    FP.market.quotes={};FP.AccountPlanning().quotes={};local list=FP.BuildShoppingList();assert(not list.complete);near(list.total,40)
end)
test('plan quantities can be reduced and removed',function() FP.ChangePlan(1,-2);assert(not FP.db.plan[1]);FP.ChangePlan(2,2);near(FP.db.plan[2],5) end)
test('market scope separates factions',function()
    local previous=FP.market;UnitFactionGroup=function() return 'Horde' end;FP.Init();assert(FP.market~=previous)
    UnitFactionGroup=function() return 'Alliance' end;FP.Init()
end)
