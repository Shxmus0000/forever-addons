local normalCombat = InCombatLockdown
function LayoutFixture(width, height)
    WorkflowFixture()
    for _,p in ipairs(FP.layout.panels) do p.frame:Hide();if p.button then p.button:Hide() end end
    for _,f in ipairs(FP.layout.dialogs) do f:Hide() end
    if FP.frame then FP.frame:Hide() end
    if FP.workflowFrame then FP.workflowFrame:Hide() end
    FP.layout.panels,FP.layout.native={}, {}
    FP.layout.dialog,FP.layout.expanded,FP.layout.dragging=nil,nil,nil
    FP.layout.active=false;FP.workflowFrame=nil;FP.db.layoutPositions=nil;FP.db.workflowPosition=nil
    FP.db.settings.automaticLayout=true;FP.db.settings.workflowVisible=true
    UIParent:SetSize(width or 1920,height or 1080);UIParent:SetScale(1)
    local ah=NewAH();ah:SetPoint('TOPLEFT',UIParent,'TOPLEFT',20,-30);FP.ahAttached=nil;FP.AttachAuctionUI()
    local profession=NewProfessionUI({{recipeID=1001,name='Handstitched Leather Boots',learned=true}})
    profession:SetSize(750,594);profession:SetPoint('TOPLEFT',UIParent,'TOPLEFT',60,-30)
    FP.nativeProfessionPage=nil;FP.AttachProfessionUI();FP.RefreshProfessionPrices()
    FP.ShowWindow('recipes');FP.ShowWorkflow();FP.RequestLayout();FP.LayoutTick()
    return ah,profession,profession.CraftingPage.ForeverProfitDetails,FP.workflowFrame
end
local function tick() FP.RequestLayout();FP.LayoutTick() end
local function inside(f)
    local r=FP.FrameBounds(f)
    assert(r and r.x>=0 and r.y>=0 and r.x+r.w<=UIParent:GetWidth()+.01 and r.y+r.h<=UIParent:GetHeight()+.01)
end
local function separate(a,b) assert(not FP.LayoutOverlaps(FP.FrameBounds(a),FP.FrameBounds(b))) end

test('AH and profession windows pack together without overlap at desktop and laptop sizes',function()
    for _,size in ipairs({{1920,1080},{1366,768},{1280,720}}) do
        local ah,panel,details,guide=LayoutFixture(unpack(size))
        inside(ah);inside(panel);separate(ah,panel)
        for _,f in ipairs({details,guide}) do if f:IsVisible() then inside(f);separate(ah,f);separate(panel,f) end end
        if details:IsVisible() and guide:IsVisible() then separate(details,guide) end
    end
end)

test('profession details shorten their scroll area while keeping controls inside the panel',function()
    local _,_,f=LayoutFixture();local p=f.fpLayoutPanel;p.resize(400)
    near(f.scroll:GetHeight(),164);near(f:GetHeight(),400)
    local _,x,y=f.add:GetPoint(1);near(x,131);near(y,-269)
    local _,_,statusY=f.status:GetPoint(1);near(statusY,-343)
    p.resize(570);near(f.scroll:GetHeight(),334)
end)

test('crowded secondary panels fold, remain folded after refresh and open on demand',function()
    local _,_,f=LayoutFixture(1280,720);local p=f.fpLayoutPanel
    assert(f.fpLayoutFolded and not f:IsVisible() and p.button:IsVisible())
    FP.RefreshProfessionPrices();assert(not f:IsVisible())
    Click(p.button);tick();assert(f:IsVisible());inside(f)
    Click(p.button);tick();assert(not f:IsVisible())
    UIParent:SetSize(1920,1080);tick();assert(f:IsVisible() and not p.button:IsVisible())
end)

test('closing either primary restores its original scale and anchors',function()
    local ah,p=LayoutFixture(1366,768);assert(ah:GetScale()<1)
    p:Hide();tick();near(ah:GetScale(),1);local r=FP.FrameBounds(ah);near(r.x,20);near(r.y,30)
    p:Show();tick();assert(ah:GetScale()<1)
    ah:Hide();tick();near(p:GetScale(),1);r=FP.FrameBounds(p);near(r.x,60);near(r.y,30)
end)

test('bag and mailbox rectangles are avoided when there is room',function()
    local ah,p,details,guide=LayoutFixture()
    MailFrame=CreateFrame('Frame',nil,UIParent);MailFrame:SetSize(280,350);MailFrame:SetPoint('BOTTOMRIGHT',UIParent,'BOTTOMRIGHT',-20,105)
    ContainerFrameCombinedBags=CreateFrame('Frame',nil,UIParent);ContainerFrameCombinedBags:SetSize(280,360)
    ContainerFrameCombinedBags:SetPoint('TOPRIGHT',UIParent,'TOPRIGHT',-20,-28)
    tick()
    for _,f in ipairs({ah,p,details,guide}) do if f:IsVisible() then separate(f,MailFrame);separate(f,ContainerFrameCombinedBags) end end
    MailFrame:Hide();ContainerFrameCombinedBags:Hide();MailFrame=nil;ContainerFrameCombinedBags=nil
end)

test('effective UI and inherited native frame scales do not double-scale side panels',function()
    local ah,p,details=LayoutFixture(1366,768);UIParent:SetScale(.75);tick()
    separate(ah,p);inside(ah);inside(p)
    p:Hide();tick();near(ah:GetScale(),1);p:Show();UIParent:SetSize(1920,1080);tick()
    assert(details:IsVisible());assert(details:GetEffectiveScale()/UIParent:GetEffectiveScale()>=.8)
end)

test('layout changes defer in combat and while the user is dragging',function()
    local ah=LayoutFixture();local original=FP.FrameBounds(ah)
    InCombatLockdown=function() return true end;UIParent:SetSize(1366,768);tick();near(ah:GetScale(),1)
    InCombatLockdown=normalCombat;FP.layout.dragging=ah;tick();near(ah:GetScale(),1)
    FP.layout.dragging=nil;tick();assert(ah:GetScale()<1)
end)

test('manual layout mode restores native placement and unfolds addon details',function()
    local ah,p,details=LayoutFixture(1366,768);FP.db.settings.automaticLayout=false;tick()
    near(ah:GetScale(),1);near(p:GetScale(),1);assert(details:IsVisible() and not details.fpLayoutFolded)
    assert(not details.fpLayoutPanel.button:IsVisible())
    FP.db.settings.automaticLayout=true;tick();separate(ah,p)
end)

test('drag preferences persist and reset positions clears them',function()
    local _,_,details,guide=LayoutFixture();guide:GetScript('OnDragStart')(guide)
    guide:ClearAllPoints();guide:SetPoint('TOPLEFT',UIParent,'TOPLEFT',100,-700)
    guide:GetScript('OnDragStop')(guide);tick();near(FP.db.layoutPositions.workflow.x,100)
    near(FP.FrameBounds(guide).x,100)
    FP.ResetLayout();assert(not FP.db.layoutPositions and not FP.db.workflowPosition);tick();inside(details);inside(guide)
end)

test('dialogs fit the screen and only the current addon dialog remains visible',function()
    LayoutFixture(1366,768);FP.ShowSettings();local a=FP.settingsFrame
    FP.ShowTools('stock');local b=FP.toolsFrame;tick();assert(not a:IsVisible() and b:IsVisible());inside(b)
    FP.ShowSettings();tick();assert(a:IsVisible() and not b:IsVisible());inside(a)
    a:Hide()
end)

test('closing the guide while folded removes its reopen button and preserves the plan',function()
    local _,_,_,guide=LayoutFixture(1280,720);local p=guide.fpLayoutPanel;local plan=FP.db.plan
    assert(guide.fpLayoutFolded);FP.db.settings.workflowVisible=false;FP.RefreshWorkflowUI();tick()
    assert(not p.button:IsVisible() and not guide:IsVisible());assert(FP.db.plan==plan)
end)

test('Next step buttons reopen a guide that was folded for lack of space',function()
    local _,_,_,guide=LayoutFixture(1280,720);assert(guide.fpLayoutFolded)
    FP.ShowWorkflow();tick();assert(guide:IsVisible());inside(guide)
end)

test('switching away from the native crafting page hides its folded details button',function()
    local _,p,details=LayoutFixture(1280,720);assert(details.fpLayoutPanel.button:IsVisible())
    p.CraftingPage:Hide();tick();assert(not details.fpLayoutPanel.button:IsVisible())
    p.CraftingPage:Show();tick();assert(details.fpLayoutPanel.button:IsVisible())
end)

InCombatLockdown=normalCombat;UIParent:SetScale(1);UIParent:SetSize(1920,1080)
FP.db.settings.automaticLayout=true
