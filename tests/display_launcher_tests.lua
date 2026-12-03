test('display roles preserve signs, distinguish zero from unknown and leave raw money unchanged',function()
    assert(FP.CostText(620)=='|cfff0cc806s 20c|r')
    assert(FP.MoneyText(2100)=='|cff8dccf021s 0c|r')
    assert(FP.ProfitText(1375,620)=='|cff8cdaa0+13s 75c (+221.8%)|r')
    assert(FP.ProfitText(-209,3438)=='|cfff09589-2s 9c (-6.1%)|r')
    assert(FP.ProfitText(0,100)=='|cffdce1e50s 0c (0.0%)|r')
    assert(FP.ProfitPercent(25)=='|cff8cdaa0+25.0%|r')
    assert(FP.ProfitPercent(-25)=='|cfff09589-25.0%|r')
    assert(FP.ProfitText(100,0)=='|cff8cdaa0+1s 0c|r')
    for _,invalid in ipairs({false,'',0/0,math.huge,-math.huge}) do
        assert(FP.ProfitText(invalid)=='|cfff0bd70--|r')
        assert(FP.CostText(invalid)=='|cfff0bd70--|r')
    end
    assert(FP.ProfitText(nil)=='|cfff0bd70--|r')
    assert(FP.Money(620)=='6s 20c')
end)

test('native recipe details colour unit costs, sale values and profit without hiding missing inputs',function()
    local page=InlineProfessionFixture();local text=page.ForeverProfitInline.details:GetText()
    assert(text:find('Each (avg): |cfff0cc801s 0c|r / total: |cfff0cc806s 0c|r',1,true))
    assert(text:find('AH sale / item: |cff8dccf021s 0c|r',1,true))
    assert(text:find('Profit / craft: |cff8cdaa0+13s 75c (+221.8%)|r',1,true))
    save(20,nil);FP.RefreshProfessionPrices();text=page.ForeverProfitInline.details:GetText()
    assert(text:find('Total materials: |cfff0bd70--|r',1,true))
    assert(text:find('Profit / craft: |cfff0bd70--|r',1,true))
end)

test('AH and profession comparisons share profit colours and keep first sale separate from failures',function()
    local recipe,_,panel=FirstSaleFixture();local text=panel.details:GetText()
    assert(text:find('Materials / craft: |cfff0cc8034s 38c|r',1,true))
    assert(text:find('AH profit, first listing sells: |cff8cdaa0+3s 38c|r',1,true))
    assert(text:find('AH profit after 1 failed listing: |cfff09589-2s 9c|r',1,true))
    local info={recipeID=recipe.id,name=recipe.name,learned=true}
    text=FP.ProfessionPriceDetails(FP.ProfessionPriceData(info),info)
    assert(text:find('AH profit, first sale: |cff8cdaa0+3s 38c|r',1,true))
    assert(text:find('AH profit after 1 failed listing(s): |cfff09589-2s 9c|r',1,true))
end)

local original={cursor=GetCursorPosition,navigate=FP.Navigate,clock=CLOCK,
    scale=Minimap:GetScale(),width=Minimap:GetWidth(),height=Minimap:GetHeight(),points=FP.Copy(Minimap.points),
    settings=FP.db.settings,x=FP.db.settings.minimapX,y=FP.db.settings.minimapY}
local cursorX,cursorY,navigated
local function minimapFixture(scale)
    FP.db.settings=original.settings
    FP.db.settings.minimapX,FP.db.settings.minimapY=nil,nil
    Minimap:ClearAllPoints();Minimap:SetPoint('TOPRIGHT',UIParent,'TOPRIGHT',-30,-30)
    Minimap:SetSize(140,140);Minimap:SetScale(scale or 1)
    if FP.frame then FP.frame:Hide() end
    FP.CreateLauncher();FP.launcher:Show();FP.launcher.dragging=nil;FP.launcher.ignoreClickUntil=nil
    FP.launcher:SetScript('OnUpdate',nil);FP.PositionLauncher();navigated={}
    FP.Navigate=function(section) navigated[#navigated+1]=section end
    GetCursorPosition=function() return cursorX,cursorY end
    return FP.launcher
end
local function cursorAt(x,y)
    local cx,cy=Minimap:GetCenter();local scale=Minimap:GetEffectiveScale()
    cursorX,cursorY=(cx+x)*scale,(cy+y)*scale
end
local function offset()
    local point,relative,anchor,x,y=FP.launcher:GetPoint(1)
    assert(point=='CENTER' and relative==Minimap and anchor=='CENTER');return x,y
end

test('minimap drag follows the rim at normal and scaled UI sizes and saves the direction',function()
    for _,scale in ipairs({1,.65,1.4}) do
        local b=minimapFixture(scale);cursorAt(200,0);b:GetScript('OnDragStart')(b)
        local x,y=offset();near(x,76);near(y,0)
        assert(b.dragging and b:GetScript('OnUpdate'))
        cursorAt(0,-200);b:GetScript('OnUpdate')(b)
        x,y=offset();near(x,0);near(y,-76)
        near(FP.db.settings.minimapX,0);near(FP.db.settings.minimapY,-1)
        b:GetScript('OnDragStop')(b);assert(not b:GetScript('OnUpdate') and not b.dragging)
    end
end)

test('minimap release cannot open a window and ordinary left and right clicks still navigate',function()
    local b=minimapFixture();cursorAt(100,100);b:GetScript('OnDragStart')(b)
    b:GetScript('OnClick')(b,'LeftButton');near(#navigated,0)
    b:GetScript('OnDragStop')(b);b:GetScript('OnClick')(b,'LeftButton');near(#navigated,0)
    CLOCK=CLOCK+.2;b:GetScript('OnClick')(b,'LeftButton');b:GetScript('OnClick')(b,'RightButton')
    assert(navigated[1]=='recipes' and navigated[2]=='shopping')
end)

test('saved minimap position restores and tracks resizing without an idle update loop',function()
    local b=minimapFixture();cursorAt(-100,-100);b:GetScript('OnDragStart')(b);b:GetScript('OnDragStop')(b)
    local saved=FP.Copy(FP.db.settings);b:ClearAllPoints();FP.db.settings=saved;FP.PositionLauncher()
    local x,y=offset();near(x,-76/math.sqrt(2));near(y,-76/math.sqrt(2))
    Minimap:SetSize(200,160);Minimap:GetScript('OnSizeChanged')(Minimap,200,160)
    x,y=offset();near(x,-106/math.sqrt(2));near(y,-86/math.sqrt(2))
    assert(not b:GetScript('OnUpdate'))
    local count=#FRAMES;local hook=Minimap:GetScript('OnSizeChanged');FP.CreateLauncher()
    near(#FRAMES,count);assert(hook==Minimap:GetScript('OnSizeChanged'))
end)

test('hiding a dragged minimap launcher stops work and invalid saved positions recover',function()
    local b=minimapFixture();cursorAt(100,0);b:GetScript('OnDragStart')(b);b:Hide()
    assert(not b:GetScript('OnUpdate') and not b.dragging)
    for _,point in ipairs({{0,0},{2,1},{0/0,1},{math.huge,1},{'bad',1}}) do
        FP.db.settings.minimapX,FP.db.settings.minimapY=point[1],point[2];FP.PositionLauncher()
        local x,y=offset();near(x,-76/math.sqrt(2));near(y,76/math.sqrt(2))
    end
end)

GetCursorPosition,FP.Navigate,CLOCK=original.cursor,original.navigate,original.clock
FP.db.settings=original.settings;FP.db.settings.minimapX,FP.db.settings.minimapY=original.x,original.y
Minimap.points=original.points;Minimap:SetScale(original.scale);Minimap:SetSize(original.width,original.height)
FP.launcher.ignoreClickUntil=nil;FP.launcher:Show();FP.PositionLauncher()
