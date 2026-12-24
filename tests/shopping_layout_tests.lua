function ShoppingLayoutFixture()
    local recipe = ShoppingFlowFixture()
    NewAH(); FP.ahAttached=nil; FP.ahOpen=true
    recipe.reagents={{itemID=20,quantity=3},{itemID=30,quantity=2},{itemID=40,quantity=1}}
    FACTS[20]={name='Vendor thread'};FACTS[30]={name='Auction leather'};FACTS[40]={name='Auction dye'}
    save(40,20,100); FP.market.vendors[20]={unit=2,at=NOW}
    FP.ShowWindow('shopping')
    return AuctionHouseFrame.ForeverProfitShopping,recipe
end

test('browser ingredients share stock with planned crafts and clear independently',function()
    local f=ShoppingLayoutFixture()
    local before=FP.BuildShoppingList().byID[30].needed
    TEST_INV[0]={{itemID=30,stackCount=before+1}}
    assert(ForeverProfitPlansAPI.AddShoppingMaterials({[30]=4}))
    assert(not ForeverProfitPlansAPI.AddShoppingMaterials({[30]=8,[40]=-1}))
    assert(ForeverProfitPlansAPI.AddShoppingMaterials({[30]=2}))
    local list=FP.BuildShoppingList()
    near(list.byID[30].needed,before+6);near(list.byID[30].missing,5)
    near(list.byID[30].browserMissing,5);near(#list.steps,1)
    FP.RenderShoppingPanel(f)
    for _,row in ipairs(f.rows) do if row.data.itemID==30 then Click(row) end end
    assert(f.clearBrowser:IsShown())
    Click(f.clearBrowser)
    near(FP.BuildShoppingList().byID[30].needed,before)
    assert(not f.clearBrowser:IsShown())
end)

test('browser rows combine matching crafts and remove only their share of materials',function()
    local f, learned = ShoppingLayoutFixture()
    local add = ForeverProfitPlansAPI.AddShoppingRecipe
    local recipe = {id=learned.id, name=learned.name, outputID=learned.outputID}
    local totals = {[30]=4,[40]=2}
    TEST_INV[0]={{itemID=30,stackCount=6}}
    assert(add(recipe,2,totals))
    totals[30]=90
    assert(add(recipe,1,{[40]=1,[30]=2}))
    assert(add({id=9000,name='Wrist enchant',icon=777},1,{[30]=3}))
    assert(not add(recipe,2,{[30]=4,[40]=3}))
    assert(not add(recipe,1000,{[30]=2000,[40]=1000}))
    near(#f.planRows,3);near(#f.list.steps,1)
    near(f.list.byID[30].needed,13);near(f.list.byID[30].missing,7)
    local row=f.planRows[2]
    Click(row)
    assert(row.state:IsShown() and row.name:GetText()==learned.name)
    assert(f.detailText:GetText():find('6x Auction leather',1,true))
    near(row.data.crafts,3)
    Click(row.plus);near(f.list.byID[30].needed,15);near(f.list.byID[40].needed,6)
    Click(row.minus);near(f.list.byID[30].needed,13)
    Click(row.remove)
    near(FP.db.plan[learned.id],2);near(f.list.byID[30].needed,7);near(f.list.byID[30].missing,1)
    near(f.list.byID[40].needed,2)
    Click(f.planRows[2])
    assert(f.detailTitle:GetText()=='Wrist enchant' and f.detailIcon.texture==777)
    assert(f.find:GetText()=='Remove recipe')
    Click(f.find)
    near(#f.planRows,1);near(f.list.byID[30].needed,4);near(f.list.byID[30].missing,0)
    assert(not next(FP.db.browserRecipes))
end)

test('AH removals of learned and Browser recipes update both open shopping lists',function()
    local ah, learned = ShoppingLayoutFixture()
    assert(FP.Navigate("shopping", nil, true))
    local workspace = FP.frame.shopping
    assert(ForeverProfitPlansAPI.AddShoppingRecipe(learned, 1, {[30]=2}))
    for _, panel in ipairs({ah, workspace}) do
        assert(panel:IsVisible() and #panel.planRows == 2)
        near(panel.list.byID[30].needed, 6)
    end
    Click(ah.planRows[1].remove)
    for _, panel in ipairs({ah, workspace}) do
        assert(#panel.planRows == 1 and panel.planRows[1].data.browserKey)
        near(panel.list.byID[30].needed, 2)
    end
    Click(ah.planRows[1].remove)
    assert(ah.empty:IsVisible() and workspace.empty:IsVisible())
    FP.frame:Hide()
end)

test('alternative reagents and older loose requests remain independently editable after reload',function()
    local f=ShoppingLayoutFixture()
    FP.db.plan={}
    local recipe={id=5000,name='Choice of thread',outputID=66}
    assert(ForeverProfitPlansAPI.AddShoppingMaterials({[30]=8}))
    assert(ForeverProfitPlansAPI.AddShoppingRecipe(recipe,1,{[30]=2,[20]=1}))
    assert(ForeverProfitPlansAPI.AddShoppingRecipe(recipe,1,{[30]=2,[40]=1}))
    FP.db.browserRecipes=FP.Copy(FP.db.browserRecipes)
    FP.Init()
    FP.RenderShoppingPanel(f)
    near(#f.planRows,2);near(#f.list.steps,0);assert(not f.craft.enabled)
    near(f.list.byID[30].needed,12)
    for _, row in ipairs(f.rows) do if row.data.itemID==30 then Click(row) end end
    assert(f.clearBrowser:IsShown());Click(f.clearBrowser)
    near(f.list.byID[30].needed,4);assert(not f.clearBrowser:IsShown())
    Click(f.planRows[1].minus)
    near(#f.planRows,1);near(f.list.byID[30].needed,2)
    assert(not f.list.byID[20] and f.list.byID[40].needed==1)
    Click(f.planRows[1].remove)
    assert(f.empty:IsShown() and not next(f.list.byID))
end)

test('grouped shopping keeps AH materials before vendor supplies and shows both unit prices',function()
    local f=ShoppingLayoutFixture()
    local needed=f.groups[3].rows
    near(#needed,3);near(needed[1].itemID,30);near(needed[2].itemID,40);near(needed[3].itemID,20)
    local vendor
    for _,row in ipairs(f.rows) do if row.data.itemID==20 then vendor=row end end
    assert(vendor and vendor.state:GetText():find('Vendor ',1,true) and vendor.state:GetText():find('Auction ',1,true))
    near(f.list.total,92); assert(f.searchNext:GetText()=='Search next')
end)

test('Search next rechecks bags and moves to vendor directions only after AH materials are covered',function()
    local f=ShoppingLayoutFixture()
    TEST_INV[0]={{itemID=30,stackCount=4}} -- The first displayed AH material was just collected.
    Click(f.searchNext);near(AuctionHouseFrame.selection.itemKey.itemID,40)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),2)
    TEST_INV[0][2]={itemID=40,stackCount=2};FP.ShowWindow('shopping')
    assert(f.searchNext:GetText()=='Find vendor')
    local find,show=FP.FindMaterialVendor,FP.ShowVendorOnMap
    local called,selection=false,AuctionHouseFrame.selection
    FP.FindMaterialVendor=function() return {name='Supplies merchant',zone='Test town',key='test',mapID=1,x=.5,y=.5,
        items={{itemID=20,quantity=6,at=NOW}}} end
    FP.ShowVendorOnMap=function(vendor) called=vendor.name;return true end
    Click(f.searchNext);assert(called=='Supplies merchant' and selection==AuctionHouseFrame.selection)
    FP.ShowVendorOnMap=function() return false,'Map marker unavailable here.' end
    Click(f.searchNext);assert(FP.shoppingMessage:find('(50.0, 50.0)',1,true) and FP.shoppingMessage:find('Map marker unavailable',1,true))
    FP.FindMaterialVendor,FP.ShowVendorOnMap=find,show
end)

test('intermediate products stay separate from purchase needs without dropping any ingredients',function()
    local recipe=PlanningFixture();FP.db.plan={[recipe.id]=3}
    NewAH();FP.ahAttached=nil;FP.ShowWindow('shopping')
    local f=AuctionHouseFrame.ForeverProfitShopping
    near(#f.groups[2].rows,1);near(f.groups[2].rows[1].itemID,20);near(f.groups[2].rows[1].make,10)
    near(#f.groups[3].rows,1);near(f.groups[3].rows[1].itemID,30);near(f.groups[3].rows[1].missing,10)
    local before=f.list.total
    Click(f.rowPool[1]);assert(f.collapsed.recipes);near(f.list.total,before)
    Click(f.rowPool[1]);assert(not f.collapsed.recipes)
    Click(f.planRows[1].plus);near(FP.db.plan[recipe.id],4)
    Click(f.planRows[1].minus);near(FP.db.plan[recipe.id],3)
    Click(f.planRows[1].remove);assert(not FP.db.plan[recipe.id] and f.empty:IsShown())
end)

test('shopping scrolling reuses row frames and cached plans while actions follow the selected row',function()
    local f,recipe=ShoppingLayoutFixture();recipe.reagents={}
    for i=1,45 do local id=10000+i;recipe.reagents[#recipe.reagents+1]={itemID=id,quantity=1};save(id,10,100) end
    FP.Refresh();local frames=#FRAMES
    local build,calls=FP.BuildShoppingList,0
    FP.BuildShoppingList=function(...) calls=calls+1;return build(...) end
    f.scroll:SetVerticalScroll(850);assert(#f.rows>0)
    local row=f.rows[1];local id=row.data.itemID;Click(row)
    near(calls,0);near(#FRAMES,frames);assert(f.selection.data.itemID==id)
    FP.BuildShoppingList=build
    Click(f.find);near(AuctionHouseFrame.selection.itemKey.itemID,id)
    recipe.reagents={{itemID=20,quantity=1}};FP.ShowWindow('shopping')
    near(f.scroll:GetVerticalScroll(),0)
    for _,pooled in ipairs(f.rowPool) do if not pooled:IsShown() then assert(not pooled.data and not pooled.entry) end end
end)

test('already owned materials move to Ready and enable crafting only when the bags are ready',function()
    local f=ShoppingLayoutFixture()
    TEST_INV[0]={{itemID=20,stackCount=6},{itemID=30,stackCount=4},{itemID=40,stackCount=2}}
    FP.Refresh()
    near(#f.groups[3].rows,0);near(#f.groups[4].rows,3)
    assert(not f.searchNext.enabled and f.craft.enabled)
    for _,row in ipairs(f.rows) do assert(row.check:GetChecked() and row.check:IsShown()) end
    near(f.list.total,0)
end)

test('saved sets appear in Shopping without needing a recipe and use the named suffix at the AH',function()
    local f=ShoppingLayoutFixture()
    FP.db.plan={}
    local item={key="item:900of the Bear",id=900,title="Sword of the Bear",variant=" of the Bear",
        quantity=2,remaining=2,sets={"PvP"},detail="Player trade"}
    ForeverSetBuilderShopping={Rows=function() return {item} end,Mark=function(key,v)
        assert(key==item.key); item.remaining=v and 0 or 2; FP.Refresh()
    end}
    FP.RenderShoppingPanel(f)
    assert(not f.empty:IsShown() and f.selection.kind=="sets" and f.detailTitle:GetText()==item.title)
    assert(f.prices:GetText()=="Mark bought" and f.searchNext:IsEnabled())
    Click(f.prices); assert(item.remaining==0 and not f.find:IsEnabled() and f.prices:GetText()=="Undo bought")
    Click(f.prices)
    local query,searched
    AuctionHouseFrame.SetSearchText=function(_,value) query=value; return true end
    AuctionHouseFrame.SearchBar={StartSearch=function() searched=true end}
    Click(f.find)
    assert(searched and query=="Sword of the Bear")
    ForeverSetBuilderShopping=nil
    FP.RenderShoppingPanel(f); assert(f.empty:IsShown())
end)
