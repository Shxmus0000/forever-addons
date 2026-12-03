local function fixture()
    PlanningFixture();NewAH();FP.ahAttached=nil;FP.ahOpen=false
    FP.db.settings.autoScan=false
    FP.Navigate('recipes',nil,true)
    return FP.frame
end

test('branded workspace stays opaque and usable at desktop and laptop sizes',function()
    local host=fixture()
    for _,size in ipairs({{1920,1080},{1366,768},{1280,720}}) do
        UIParent:SetSize(unpack(size))
        for _,section in ipairs({'recipes','planning','history','wishlist','professions','settings'}) do
            FP.Navigate(section,nil,true)
            local r=FP.FrameBounds(host)
            assert(r.w<=size[1] and r.h<=size[2])
            near(host.backdropColor[4],1);near(host.fpOpaqueBackground.color[4],1)
            local view=host.activeView
            assert(view.fpHeaderArt and view.fpHeaderArt.drawLayer=='BORDER') -- Above the opaque native backdrop center.
            assert(host.logo.texture==FP.Icons.logo and not host.guide)
            assert(host.tabs[section].selected)
        end
    end
    UIParent:SetSize(1920,1080)
end)

test('tab icons yield space to narrow captions without duplicate labels or broken clicks',function()
    local host=fixture();local tab=host.tabs.professions
    for _,width in ipairs({160,133,118,115,95,160}) do
        tab:SetWidth(width);tab:GetScript('OnSizeChanged')(tab,width,26)
        local t,c=FP.FrameBounds(tab),FP.FrameBounds(tab.caption)
        assert(c.x>=t.x and c.x+c.w<=t.x+t.w)
        if tab.fpTabIcon:IsShown() then
            local icon=FP.FrameBounds(tab.fpTabIcon);assert(icon.x+icon.w<c.x)
        end
        local labels=0
        for _,child in ipairs(tab.children) do if child.kind=='FontString' then labels=labels+1 end end
        near(labels,1);assert(not tab.normalTexture)
    end
    tab:SetWidth(133);FP.LayoutTab(tab);Click(tab)
    assert(host.section=='professions' and host.activeView==FP.professionsFrame)
end)

test('refreshing and changing recipe selection reuses themed regions and clears old highlights',function()
    local host=fixture();local panel=host.recipes
    FP.Refresh();local first,second=panel.rows[1],panel.rows[2]
    assert(first:IsShown() and second:IsShown())
    Click(first);assert(first.fpSelection:IsShown() and not second.fpSelection:IsShown())
    local frames=#FRAMES
    for i=1,20 do Click(i%2==0 and first or second);FP.Refresh() end
    near(#FRAMES,frames)
    assert(first.fpSelection:IsShown() and not second.fpSelection:IsShown())
    assert(first.fpRowState=='selected' and second.fpRowState=='stripe')
    assert(not first:GetScript('OnUpdate') and not host:GetScript('OnUpdate'))
end)

test('profession detail decoration follows compact panel size above its action controls',function()
    local _,_,panel=LayoutFixture()
    for _,height in ipairs({570,400,480,570}) do
        panel.fpLayoutPanel.resize(height)
        local _,_,top=panel.detailSurface:GetPoint(1)
        local _,_,buttonTop=panel.quantity:GetPoint(1)
        assert(-top+panel.detailSurface:GetHeight() < -buttonTop)
        assert(-top+panel.detailSurface:GetHeight() < height)
    end
end)

test('enchanting narrow profession tabs keep target actions and captions separate',function()
    local s=EnchantQueueFixture();FP.nativeProfessionPage=nil;FP.AttachProfessionUI();FP.RefreshProfessionPrices()
    local inline=ProfessionsFrame.CraftingPage.ForeverProfitInline
    assert(not inline.costs.fpTabIcon:IsShown())
    local caption,button=FP.FrameBounds(inline.costs.caption),FP.FrameBounds(inline.enchant)
    assert(caption.x+caption.w<button.x)
    s.open(3);s.select('bag-bracers');s.click();near(#s.calls,1)
    FP.CloseEnchantQueue()
end)
