function SellingSideFixture()
    SellingFixture();FP.dealBuy=nil
    if FP.frame then FP.frame:Hide() end
    for i=1,23 do
        local id=200+i;FACTS[id]={name='Bag item '..i,sell=10,quality=i%3+1}
        SALE_BAGS[#SALE_BAGS+1]={id=id,count=i+1,level=0};save(id,70+i,100)
    end
    FACTS[201].sell=500
    FP.db.sellIgnored[FP.KeyString(key(202))]=true
    local ah=NewAH();ah:SetPoint('TOPLEFT',UIParent,'TOPLEFT',20,-30)
    ah.ItemSellFrame.GetItem=function() return ah.prepared or {bag=0,slot=1} end
    ah.SetPostItem=function(self,location) self.prepared=location end
    FP.ahAttached=nil;FP.AttachAuctionUI();ah:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell)
    FP.RefreshSellingUI()
    return ah.ForeverProfitSellSide,ah
end

test('selling side scrolling and filters reuse prices and prepare the visible item',function()
    local side,ah=SellingSideFixture();assert(#side.filtered>side.visibleRows)
    local original,calls=FP.SellingInventory,0
    FP.SellingInventory=function(...) calls=calls+1;return original(...) end
    side.scrollbar:SetValue(9);local selected=side.rows[1].data
    Click(side.rows[1]);near(SALE_BAGS[ah.prepared.slot].id,selected.itemID)
    Click(side.filters);Click(side.filterMenu.buttons[3])
    assert(side.filter=='Vendor' and #side.filtered==1);near(side.rows[1].data.itemID,201)
    Click(side.rows[1]);near(SALE_BAGS[ah.prepared.slot].id,201)
    Click(side.filters);Click(side.filterMenu.buttons[8])
    assert(#side.filtered==1 and side.rows[1].data.ignored);near(side.rows[1].data.itemID,202)
    near(calls,0);FP.SellingInventory=original
end)

test('selling side resize and inventory changes clamp the scroll offset and clear recycled rows',function()
    local side=SellingSideFixture();side.scrollbar:SetValue(999)
    side.fpLayoutPanel.resize(356);assert(side.visibleRows>=2);assert(side.scrollbar:IsShown())
    SALE_BAGS={SALE_BAGS[1]};FP.RefreshSellingUI();near(side.offset,0)
    near(#side.filtered,1);assert(not side.scrollbar:IsShown());assert(side.rows[1].data)
    for i=2,#side.rows do assert(not side.rows[i]:IsShown() and not side.rows[i].data) end
end)

test('selling side aligns with the AH top and retains compact layout support',function()
    local ah,profession=LayoutFixture(1920,1080)
    ah.ItemSellFrame.GetItem=function() return {} end
    profession:Hide();if FP.frame then FP.frame:Hide() end
    for _,p in ipairs(FP.layout.panels) do if p.id~='selling' then FP.LayoutSetShown(p.frame,false) end end
    ah:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI();FP.RequestLayout();FP.LayoutTick()
    local side=ah.ForeverProfitSellSide;assert(side:IsVisible())
    local a,b=FP.FrameBounds(ah),FP.FrameBounds(side)
    near(a.y,b.y);assert(b.x>=a.x+a.w);assert(not FP.LayoutOverlaps(a,b));near(side:GetHeight(),ah:GetHeight())
end)
