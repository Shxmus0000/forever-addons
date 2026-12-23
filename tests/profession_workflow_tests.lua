resetMarket();FP.db.plan={};FP.db.settings.batch=9
local recipe={id=71,name='Test Leatherworking Craft',outputID=710,outputCount=1,reagents={{itemID=720,quantity=5},{itemID=730,quantity=2}}}
TestRecipes({[71]=recipe,[72]={id=72,name='Test Cooking Craft',professionID=185,outputID=740,outputCount=1,reagents={{itemID=720,quantity=1}}}})
FACTS[710]={sell=200};FACTS[720]={name='Leather',sell=2};FACTS[730]={name='Thread',sell=1}
save(710,2000,100);save(720,100,100);save(730,25,100);FP.market.vendors[730]={unit=10,at=NOW}
BAGS={[720]=5};C_Item.GetItemCount=function(id) return BAGS[id] or 0 end
local info={recipeID=71,name=recipe.name,learned=true}
local frame=NewProfessionUI({info});FP.AttachProfessionUI();local page=frame.CraftingPage;local panel=page.ForeverProfitDetails

test('profession materials show auction vendor buy and vendor sell separately',function()
    local data=FP.ProfessionPriceData(info,2);local rows=FP.ProfessionMaterialData(data)
    near(rows[1].needed,10);near(rows[1].missing,5);near(rows[1].ah.unit,100);near(rows[1].vendorSell,2)
    near(rows[2].ah.unit,25);near(rows[2].vendorBuy,10);near(rows[2].vendorSell,1);assert(rows[2].chosen.source=='Vendor')
    assert(not rows[1].vendorBuy)
    Click(panel.tabs[2]);assert(panel.mode=='materials')
    local text='';for _,label in ipairs(panel.textPool) do if label:IsShown() then text=TextOnly(text..label:GetText()) end end
    assert(text:find('Vendor sells to you: 0s 10c',1,true));assert(text:find('Vendor pays you: 0s 1c',1,true))
end)

test('native quantity and add button update shared shopping without changing AH batch',function()
    panel.quantity:SetText('2');Click(panel.add);near(FP.db.plan[71],2);near(FP.db.settings.batch,9);assert(panel.mode=='shopping')
    local list=FP.BuildShoppingList();near(list.rows[1].needed,10);near(list.rows[1].missing,5)
    Click(FindButton(panel.content,'+'));near(FP.db.plan[71],3)
    Click(FindButton(panel.content,'-'));near(FP.db.plan[71],2)
end)

test('profession shopping Find uses current shared quantity at click time',function()
    local old=FP.FindOnAH;local id,quantity
    FP.FindOnAH=function(i,q) id,quantity=i,q;return true end
    BAGS[720]=6;FP.Refresh();local find=FindButton(panel.content,'Find missing');Click(find)
    near(id,720);near(quantity,4);FP.FindOnAH=old
end)

test('profession shopping edits the chosen browser request independently of the learned plan',function()
    assert(ForeverProfitPlansAPI.AddShoppingRecipe({id=71,name=recipe.name,outputID=710},1,{[720]=5,[730]=2}))
    local controls={}
    for _, button in ipairs(panel.buttonPool) do
        if button:IsShown() then controls[button:GetText()]=button end
    end
    local detail=''
    for _, label in ipairs(panel.textPool) do
        if label:IsShown() then detail=detail..label:GetText() end
    end
    assert(detail:find('Recipe Browser',1,true) and detail:find('5x Leather',1,true))
    Click(controls['+']);near(FP.BuildShoppingList().byID[720].needed,20)
    Click(controls['-']);near(FP.BuildShoppingList().byID[720].needed,15)
    Click(controls.Remove);near(FP.BuildShoppingList().byID[720].needed,10)
    near(FP.db.plan[71],2);assert(not next(FP.db.browserRecipes))
end)

test('profession profit checks filter this profession and add planned crafts in place',function()
    Click(panel.tabs[4]);assert(panel.mode=='checks')
    local text='';for _,label in ipairs(panel.textPool) do if label:IsShown() then text=TextOnly(text..label:GetText()) end end
    assert(text:find(recipe.name,1,true));assert(not text:find('Test Cooking Craft',1,true))
    Click(FindButton(panel.content,'Profitable only: off'));assert(panel.profitableOnly)
    Click(FindButton(panel.content,'Add to shopping'));near(FP.db.plan[71],4)
end)

test('profit checks select a recipe through the native crafting page',function()
    Click(panel.tabs[4]);local previous=C_TradeSkillUI.GetRecipeInfo
    C_TradeSkillUI.GetRecipeInfo=function(id) if id==71 then return info end end
    Click(FindButton(panel.content,'Select recipe'));near(page.selectedRecipeID,71);assert(panel.mode=='profit')
    C_TradeSkillUI.GetRecipeInfo=previous
end)

test('profession refreshes recycle controls and missing selection disables actions',function()
    Click(panel.tabs[2]);Click(panel.tabs[3]);Click(panel.tabs[4]);local count=#FRAMES
    for i=1,15 do FP.Refresh();Click(panel.tabs[(i%4)+1]) end
    assert(#FRAMES==count,'refresh allocated more UI controls')
    page.SchematicForm:Init(nil);assert(not panel.add.enabled and not panel.prices.enabled and not panel.scan.enabled)
    page.SchematicForm:Init(info)
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end;FP.Refresh();assert(not panel:IsShown())
    C_TradeSkillUI.IsTradeSkillLinked=function() return false end
end)

FP.db.settings.batch=1;frame:Hide();FP.db.plan={}
