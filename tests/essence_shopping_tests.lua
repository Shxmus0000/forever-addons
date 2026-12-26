local L, G = 10938, 10939
local function fixture(id, count)
    local recipe = ShoppingFlowFixture()
    FP.db.browserRecipes, FP.db.skillPlans, FP.db.browserMaterials = {}, {}, {}
    FACTS[L] = {name="Lesser Magic Essence", class=7, level=0, bind=0}
    FACTS[G] = {name="Greater Magic Essence", class=7, level=0, bind=0}
    recipe.reagents = {{itemID=id, quantity=1}}
    FP.db.plan = {[recipe.id]=count}
    save(L,100); save(G,225)
    return recipe
end

local function shoppingPanel(id, count)
    fixture(id, count)
    NewAH(); FP.ahAttached=nil; FP.ShowWindow("shopping")
    local f = AuctionHouseFrame.ForeverProfitShopping
    Click(f.rows[1])
    return f
end

test("three crafts prompt for a greater with real quantities and a direct AH choice",function()
    local f = shoppingPanel(L,3)
    assert(f.rows[1].state:GetText():find("Split 1 Greater",1,true))
    assert(f.detailText:GetText():find("Greater Magic Essence",1,true))
    assert(f.total:GetText():find(FP.Money(225),1,true))
    local selection=AuctionHouseFrame.selection
    Click(f.find)
    local dialog=FP.essenceChoice
    assert(dialog:IsVisible() and AuctionHouseFrame.selection==selection)
    assert(dialog.detail:GetText():find("Save "..FP.Money(75),1,true))
    assert(dialog.suggested:GetText()=="Find 1 Greater" and dialog.direct:GetText()=="Find 3 Lesser")
    Click(dialog.suggested)
    near(AuctionHouseFrame.selection.itemKey.itemID,G)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),1)
    near(FP.IncomingPurchase(G),0);near(FP.BuildShoppingList().byID[L].missing,3)
    FP.ShowWindow("shopping");Click(f.searchNext);Click(dialog.direct)
    near(AuctionHouseFrame.selection.itemKey.itemID,L)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),3)
end)

test("combine three lesser per greater using spare stock and full price tiers",function()
    local f = shoppingPanel(G,2)
    TEST_INV[0]={{itemID=L,stackCount=2}}
    local o=FP.NewObservation(key(L));FP.AddListing(o,20,2);FP.AddListing(o,80,2)
    FP.SaveObservation(FP.FinishObservation(o))
    FP.Refresh()
    local c=f.list.byID[G].conversion
    assert(not c.split);near(c.quantity,6);near(c.use,2);near(c.buy,4);near(c.savings,250)
    Click(f.searchNext);Click(FP.essenceChoice.suggested)
    near(AuctionHouseFrame.selection.itemKey.itemID,L)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),4)
end)

test("shopping shares essence demand across learned, catalogue, skill plan and loose requests",function()
    fixture(L,1)
    local api=ForeverProfitPlansAPI
    local pattern={id=9001,name="Enchant"}
    assert(api.AddShoppingRecipe(pattern,2,{[L]=2}))
    assert(api.AddShoppingPlan("Enchanting",{{recipe=pattern,crafts=2,totals={[L]=2}}},{}))
    assert(api.AddShoppingMaterials({[L]=2}))
    TEST_INV[0]={{itemID=L,stackCount=1}}
    local list=FP.BuildShoppingList()
    near(list.byID[L].needed,7);near(list.byID[L].missing,6)
    near(list.byID[L].conversion.buy,2);near(list.conversionSavings,150)
    near(#list.steps,1);near(list.steps[1].recipe.reagents[1].itemID,L)
    local seen={}
    for _,t in ipairs(FP.ScanTargets("shopping")) do seen[t.itemID]=(seen[t.itemID] or 0)+1 end
    near(seen[L],1);near(seen[G],1)
    FP.db.browserRecipes, FP.db.skillPlans, FP.db.browserMaterials = {}, {}, {}
end)

test("a mixed basket beats all direct or all converted and never credits leftovers",function()
    fixture(L,7)
    local o=FP.NewObservation(key(G));FP.AddListing(o,150,1);FP.AddListing(o,400,2)
    FP.SaveObservation(FP.FinishObservation(o))
    local c=FP.BuildShoppingList().byID[L].conversion
    near(c.buy,1);near(c.remaining,4);near(c.cost,550);near(c.savings,150)
    save(G,90,3)
    c=FP.BuildShoppingList().byID[L].conversion
    near(c.buy,3);near(c.surplus,2);near(c.cost,270);near(c.savings,430)
    save(G,100,3)
    c=FP.BuildShoppingList().byID[L].conversion
    near(c.buy,2);near(c.remaining,1);near(c.cost,300)
end)

test("opposite requirements reserve both stock and the cheapest price tiers only once",function()
    local recipe=fixture(L,3)
    recipe.reagents[2]={itemID=G,quantity=1}
    TEST_INV[0]={{itemID=G,stackCount=2}}
    local o=FP.NewObservation(key(G));FP.AddListing(o,50,1);FP.AddListing(o,310,3)
    FP.SaveObservation(FP.FinishObservation(o))
    local list=FP.BuildShoppingList()
    assert(not list.byID[L].conversion and not list.byID[G].conversion)
    near(list.total,350)
    save(G,200,2);list=FP.BuildShoppingList()
    near(list.byID[L].conversion.buy,1);near(list.conversionSavings,100)
    assert(not list.byID[G].conversion)
end)

test("a confirmed purchase consumes a cheap band until a new quote replaces it",function()
    local f=shoppingPanel(L,7)
    local o=FP.NewObservation(key(G));FP.AddListing(o,125,1);FP.AddListing(o,500,5)
    FP.SaveObservation(FP.FinishObservation(o))
    near(FP.BuildShoppingList().byID[L].conversion.buy,1)
    assert(FP.ConfirmShoppingPurchase(G,1));FP.Refresh()
    local c=f.list.byID[L].conversion
    near(c.buy,0);near(c.use,1);near(c.remaining,4);near(c.cost,400)
    Click(f.searchNext);Click(FP.essenceChoice.suggested)
    near(AuctionHouseFrame.selection.itemKey.itemID,L)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),4)
    save(G,125,1)
    near(FP.BuildShoppingList().byID[L].conversion.buy,1)
end)

test("all five pairs scan and convert both ways without treating dust or shards as essences",function()
    local recipe=fixture(L,3)
    for _,pair in ipairs({{10938,10939},{10998,11082},{11134,11135},{11174,11175},{16202,16203}}) do
        local lesser,greater=pair[1],pair[2]
        recipe.reagents[1].itemID=lesser
        FP.db.plan[recipe.id]=3
        save(lesser,100);save(greater,250)
        local list=FP.BuildShoppingList()
        near(list.byID[lesser].conversion.buy,1)
        local targets=FP.ScanTargets("shopping")
        near(#targets,3);near(targets[2].itemID,lesser);near(targets[3].itemID,greater)
        recipe.reagents[1].itemID=greater
        FP.db.plan[recipe.id]=1;save(greater,400)
        near(FP.BuildShoppingList().byID[greater].conversion.buy,3)
    end
    recipe.reagents={{itemID=10940,quantity=3},{itemID=10978,quantity=1}}
    near(#FP.ScanTargets("shopping"),3)
    assert(not FP.BuildShoppingList().conversionSavings)
end)

test("incomplete stale manual equal and insufficient prices never claim cheaper purchases",function()
    fixture(L,3)
    local function noAdvice() assert(not FP.BuildShoppingList().byID[L].conversion) end
    save(G,300);noAdvice()
    save(G,1).complete=false;noAdvice()
    save(G,1).at=NOW-FP.db.settings.maxAge-1;noAdvice()
    save(G,nil);noAdvice()
    save(G,1).commodity=false;noAdvice()
    save(G,200);save(L,100,2);noAdvice()
    save(L,100,3);FP.market.overrides[L]={unit=1000,at=NOW};noAdvice()
    FP.market.overrides[L]=nil;FP.market.overrides[G]={unit=1,at=NOW};noAdvice()
    FP.market.overrides[G]=nil
    FP.db.plan[1001]=2;noAdvice()
    save(G,190);near(FP.BuildShoppingList().byID[L].conversion.surplus,1)
end)

test("confirmed alternate purchases prompt manual conversion without another buy or early crafting",function()
    local f=shoppingPanel(L,3)
    assert(FP.ConfirmShoppingPurchase(G,1));FP.Refresh()
    local list=f.list
    assert(list.byID[L].conversion.stockOnly and list.byID[L].conversion.collect==1)
    assert(not FP.ShoppingComplete(list) and not f.craft.enabled and not f.searchNext.enabled)
    assert(FP.WorkflowState().action=="shopping" and FP.ReagentKeepReasons()[G])
    local selection=AuctionHouseFrame.selection
    assert(not FP.SearchNextShoppingItem() and AuctionHouseFrame.selection==selection)
    local _,character=FP.InventoryDB();character.purchases={}
    TEST_INV[0]={{itemID=G,stackCount=1}}
    assert(not FP.ShoppingCraftState().enabled and FP.BuildShoppingList().byID[L].conversion.collect==0)
    TEST_INV[0]={{itemID=L,stackCount=3}}
    assert(FP.ShoppingComplete(FP.BuildShoppingList()) and FP.ShoppingCraftState().enabled)
end)

test("changed price or quantity invalidates an open suggestion, closing the AH dismisses it",function()
    local f=shoppingPanel(L,3)
    local selection=AuctionHouseFrame.selection
    local state=FP.WorkflowState()
    assert(state.label=="Compare essences" and FP.WorkflowAction(state))
    local dialog=FP.essenceChoice
    save(G,240);Click(dialog.suggested)
    assert(AuctionHouseFrame.selection==selection and not dialog:IsShown())
    Click(f.find);TEST_INV[0]={{itemID=L,stackCount=1}};Click(dialog.direct)
    assert(AuctionHouseFrame.selection==selection)
    TEST_INV[0]={};Click(f.find)
    events.dispatch(nil,"AUCTION_HOUSE_CLOSED")
    assert(not dialog:IsShown() and AuctionHouseFrame.selection==selection)
end)
