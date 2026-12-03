local previousTrade, previousProfessionInfo = C_TradeSkillUI, Professions.GetProfessionInfo
local previousIcon = C_Item.GetItemIconByID
local previousRoster, previousRows = ROSTER, PROFESSION_ROWS

function InlineProfessionFixture()
    resetMarket();FP.db.settings.buyOrCraft=false;FP.db.settings.professionProfitableOnly=false;FP.db.settings.cut=.05
    FP.db.settings.failedListings=1;FP.db.settings.overhead=0
    FP.AccountMarket().inventory=nil
    ROSTER={1,2};PROFESSION_ROWS={[1]={id=165,name='Leatherworking',rank=140,max=225},[2]={id=185,name='Cooking',rank=140,max=225}}
    for _,frame in ipairs(FRAMES) do if frame:GetParent()==UIParent then frame:Hide() end end
    C_TradeSkillUI={IsTradeSkillLinked=function() return false end,IsDataSourceChanging=function() return false end}
    Professions.GetProfessionInfo=function() return {professionID=165,sourceCounter=1,professionName='Leatherworking'} end
    C_Item.GetItemIconByID=function(id) return id==10 and 132722 or id==50 and 133979 or nil end
    local vest={id=1,name='Handstitched Leather Vest',outputID=10,outputCount=1,
        reagents={{itemID=20,quantity=6},{itemID=30,quantity=2}}}
    local food={id=3,name='Example Cooked Food',professionID=185,professionName='Cooking',outputID=50,outputCount=2,reagents={{itemID=20,quantity=1}}}
    TestRecipes({[1]=vest,[3]=food});FP.db.plan={}
    FACTS[10]={name=vest.name,sell=1900};FACTS[20]={name='Light Leather'};FACTS[30]={name='Coarse Thread'}
    FACTS[50]={name=food.name,sell=80}
    save(10,2100,50);save(20,100,100);save(50,120,100);FP.market.vendors[30]={unit=10,at=NOW}
    local infos={{recipeID=1,name=vest.name,learned=true},{recipeID=3,name=food.name,learned=true}}
    local frame=NewProfessionUI(infos);frame:SetPoint('TOPLEFT',UIParent,'TOPLEFT',100,-100)
    local page=frame.CraftingPage
    page.CreateButton=FP.Button(page,'Create',0,0,110,function() end)
    page.CreateButton:ClearAllPoints();page.CreateButton:SetPoint('BOTTOMRIGHT',page,'BOTTOMRIGHT',-9,13)
    FP.professionOpen=true;FP.AttachProfessionUI();FP.RefreshProfessionPrices()
    return page,infos
end

test('selected recipe costs and shopping controls fit inside the native profession window',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline;assert(f and f:IsVisible() and f.body:IsVisible())
    assert(not page.ForeverProfitDetails:IsVisible());near(f.icon.texture,132722)
    local p,b,c=FP.FrameBounds(page),FP.FrameBounds(f.body),FP.FrameBounds(page.CreateButton)
    assert(b.x>=p.x and b.x+b.w<=p.x+p.w and b.y>=p.y and b.y+b.h<=c.y-5)
    local form=FP.FrameBounds(page.SchematicForm);assert(form.y+form.h<=c.y-5)
    assert(TextOnly(f.details:GetText()):find('6x Light Leather',1,true));assert(TextOnly(f.details:GetText()):find('Each (avg): 1s 0c / total: 6s 0c',1,true))
    assert(TextOnly(f.details:GetText()):find('2x Coarse Thread',1,true));assert(TextOnly(f.details:GetText()):find('Total materials: 6s 20c',1,true))
end)

test('inline quantity recalculates batch material totals and adds exactly that many crafts',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline
    f.quantity:SetText('3');f.quantity:GetScript('OnTextChanged')()
    near(page.ForeverProfitDetails.crafts,3);assert(TextOnly(f.details:GetText()):find('18x Light Leather',1,true))
    assert(TextOnly(f.details:GetText()):find('total: 18s 0c',1,true));assert(TextOnly(f.details:GetText()):find('Total materials: 18s 60c',1,true))
    Click(f.add);near(FP.db.plan[1],3);assert(TextOnly(f.message:GetText()):find('Added 3 crafts',1,true))
end)

test('inline quantity rejects invalid amounts without adding or changing the batch',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline
    for _,n in ipairs({'0','-1','1.5','nan','inf','1001',''}) do
        f.quantity:SetText(n);Click(f.add);assert(not FP.db.plan[1]);near(page.ForeverProfitDetails.crafts,1)
        assert(TextOnly(f.message:GetText()):find('Enter 1 to 1000',1,true))
    end
end)

test('inline selection switches the output icon and shopping destination to the current recipe',function()
    local page,infos=InlineProfessionFixture();local f=page.ForeverProfitInline
    Click(f.native);assert(not f.body:IsVisible());page.SchematicForm:Init(infos[2])
    assert(f.body:IsVisible());near(f.icon.texture,133979);assert(TextOnly(f.details:GetText()):find('2 output item(s)',1,true))
    f.quantity:SetText('4');Click(f.add);near(FP.db.plan[3],4);assert(not FP.db.plan[1])
    assert(TextOnly(f.details:GetText()):find('8 output item(s)',1,true))
end)

test('inline prices distinguish AH first sale vendor profit and failed listing risk',function()
    local page=InlineProfessionFixture();local text=TextOnly(page.ForeverProfitInline.details:GetText())
    assert(text:find('AH sale / item: 21s 0c',1,true));assert(text:find('Vendor sale / item: 19s 0c',1,true))
    assert(text:find('AH profit / craft, first sale: +13s 75c',1,true));assert(text:find('Vendor profit / craft: +12s 80c',1,true))
    assert(text:find('Profit / craft: +13s 75c (+221.8%)',1,true));assert(text:find('AH profit after failures:',1,true))
end)

test('inline material unit costs average the requested auction depth and missing data stays unknown',function()
    local page=InlineProfessionFixture();local observation=FP.NewObservation(key(20))
    FP.AddListing(observation,100,6);FP.AddListing(observation,200,30);FP.SaveObservation(FP.FinishObservation(observation))
    local f=page.ForeverProfitInline;f.quantity:SetText('2');f.quantity:GetScript('OnTextChanged')()
    assert(TextOnly(f.details:GetText()):find('Each (avg): 1s 50c / total: 18s 0c',1,true))
    save(20,nil);FP.RefreshProfessionPrices();assert(TextOnly(f.details:GetText()):find('Total materials: --',1,true))
    assert(TextOnly(f.details:GetText()):find('Profit / craft: --',1,true))
end)

test('inline controls reuse their frames preserve the crafting tab and do not repeatedly shift anchors',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline;local count=#FRAMES
    local before=FP.FrameBounds(page.SchematicForm);Click(f.native)
    for _=1,5 do FP.RefreshProfessionPrices() end
    local after=FP.FrameBounds(page.SchematicForm);near(after.y,before.y);near(after.h,before.h);near(#FRAMES,count)
    assert(f.view=='native' and not f.body:IsVisible());Click(f.costs);assert(f.body:IsVisible())
    Click(f.tools);assert(page.ForeverProfitDetails:IsVisible());Click(f.tools);assert(not page.ForeverProfitDetails:IsVisible())
end)

test('linked professions restore the native layout and block inline shopping',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end;FP.RefreshProfessionPrices()
    assert(not f:IsVisible());near(page.SchematicForm:GetHeight(),430)
    local p={page.SchematicForm:GetPoint(1)};near(p[5],0);f.quantity:SetText('2');Click(f.add);assert(not FP.db.plan[1])
end)

test('closing and reopening restores then reapplies the profession inset once',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline
    page:Hide();assert(not f:IsVisible());near(page.SchematicForm:GetHeight(),430)
    local p={page.SchematicForm:GetPoint(1)};near(p[5],0)
    page:Show();assert(f:IsVisible());p={page.SchematicForm:GetPoint(1)};near(p[5],-30)
end)

test('client width and anchor changes are adopted without accumulating offsets',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline;local form=page.SchematicForm
    form:ClearAllPoints();form:SetPoint('TOPLEFT',page,'TOPLEFT',4,-72);form:SetWidth(390);FP.RefreshProfessionPrices()
    near(f:GetWidth(),390);local p={form:GetPoint(1)};near(p[5],-102)
    FP.RefreshProfessionPrices();p={form:GetPoint(1)};near(p[5],-102)
    page:Hide();p={form:GetPoint(1)};near(p[5],-72);near(p[4],4)
end)

test('unlearned selections cannot be added from the profession inset',function()
    local page=InlineProfessionFixture();page.SchematicForm:Init({recipeID=99,name='Unlearned recipe',learned=false})
    assert(not page.ForeverProfitInline.add.enabled and not page.ForeverProfitInline.scan.enabled)
end)

test('native recipe icons update when rows are reused and disappear on category rows',function()
    local page,infos=InlineProfessionFixture();local scroll=page.RecipeList.ScrollBox;local row=scroll.rows[1]
    near(row.ForeverProfitIcon.texture,132722)
    row.node=RecipeNode(infos[2]);scroll:FullUpdate();near(row.ForeverProfitIcon.texture,133979)
    row.node={GetData=function() return {categoryInfo={name='Category'}} end};scroll:FullUpdate();assert(not row.ForeverProfitIcon:IsShown())
end)

test('AH recipe rows display the crafted item icon with a recipe or question mark fallback',function()
    InlineProfessionFixture();FP.Navigate('recipes',nil,true);local f=FP.frame.recipes
    local visible=0
    for _,row in ipairs(f.rows) do if row:IsShown() then assert(row.icon.texture==132722 or row.icon.texture==133979);visible=visible+1 end end
    near(visible,2);near(FP.RecipeIcon({icon=134939}),134939);near(FP.RecipeIcon(nil),134400)
end)

test('editing inline quantity avoids recalculating every recipe row',function()
    local page=InlineProfessionFixture();local f=page.ForeverProfitInline
    local calculate=FP.Calculate;local calls=0;FP.Calculate=function(...) calls=calls+1;return calculate(...) end
    f.quantity:SetText('5');f.quantity:GetScript('OnTextChanged')();near(calls,1);FP.Calculate=calculate
end)

C_TradeSkillUI,Professions.GetProfessionInfo=previousTrade,previousProfessionInfo
C_Item.GetItemIconByID=previousIcon
ROSTER,PROFESSION_ROWS=previousRoster or {1},previousRows
if ProfessionsFrame then ProfessionsFrame:Hide() end
if FP.frame then FP.frame:Hide() end
