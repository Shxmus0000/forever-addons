local previousKeyInfo = C_AuctionHouse.GetItemKeyInfo
local function fixture()
    SellingFixture()
    FP.InvalidateBagValues()
    C_AuctionHouse.GetItemKeyInfo = function(k) return {isCommodity = k.itemID == 101} end
end

test('bag totals count carried stacks including bound, locked, ignored and reagent bag items', function()
    fixture()
    SALE_BAGS[1].bound, SALE_BAGS[2].locked = true, true
    FP.db.sellIgnored[FP.KeyString(key(100, 20))] = true
    local oldReagent = Enum.BagIndex
    Enum.BagIndex = {ReagentBag = 5}
    local getInfo = C_Container.GetContainerItemInfo
    C_Container.GetContainerNumSlots = function(bag)
        if bag == 0 then return 3 end
        if bag == 5 or bag == -1 then return 1 end
        return 0
    end
    C_Container.GetContainerItemInfo = function(bag, slot)
        if bag == 5 then return {itemID = 101, stackCount = 4, hyperlink = 'item:101'} end
        assert(bag == 0, 'bank must not contribute'); return getInfo(bag, slot)
    end
    local nativeKey = C_AuctionHouse.GetItemKeyFromItem
    C_AuctionHouse.GetItemKeyFromItem = function(loc)
        if loc.bag == 5 then return key(101, 10) end
        return nativeKey(loc)
    end
    local bags = FP.BagValues()
    near(bags.count, 21); near(bags.vendor, 1110); near(bags.ah, 2640); near(bags.ahKnown, 21)
    SALE_BAGS[2].suffix = 7
    FP.InvalidateBagValues()
    bags = FP.BagValues()
    near(bags.ahKnown, 18); near(bags.ah, 1440); near(bags.vendorKnown, 21)
    Enum.BagIndex = oldReagent
end)

test('changing AH quotes refreshes totals and age without visiting bag slots or using overrides', function()
    fixture()
    local read, reads = C_Container.GetContainerItemInfo, 0
    C_Container.GetContainerItemInfo = function(...) reads = reads + 1; return read(...) end
    local now, maxAge = NOW, FP.db.settings.maxAge
    FP.db.settings.maxAge = 10
    FP.market.overrides[101] = {unit = 9900, at = NOW}
    near(FP.BagValues().ah, 2480); near(reads, 3)
    NOW = now + 11
    local _, auction = FP.BagValueLabels()
    assert(auction:find('17 old', 1, true)); near(reads, 3)
    save(101, 25, 12)
    near(FP.BagValues().ah, 2300); near(FP.BagValues().old, 5); near(reads, 3)
    local observation = FP.SharedObservation(FP.KeyString(key(100, 20)))
    observation.complete, observation.invalidatedAt = false, NOW
    local planning = FP.AccountPlanning(); planning.priceRevision = planning.priceRevision + 1
    near(FP.BagValues().ahKnown, 12); near(FP.BagValues().ah, 300); near(reads, 3)
    SALE_BAGS[3].count = 2
    FP.InvalidateBagValues()
    near(FP.BagValues().ah, 50); near(FP.BagValues().count, 7); near(reads, 6)
    NOW, FP.db.settings.maxAge = now, maxAge
end)

test('missing vendor metadata, known zero, unknown AH prices and empty bags stay distinct', function()
    fixture()
    SALE_BAGS = {{id = 950, count = 2}, {id = 951, count = 3}}
    FACTS[950], FACTS[951] = {sell = 80, loading = true}, {sell = 200}
    local read, reads = C_Container.GetContainerItemInfo, 0
    C_Container.GetContainerItemInfo = function(...)
        reads = reads + 1
        local info = read(...); info.hasNoValue = info.itemID == 951
        return info
    end
    local vendor, auction = FP.BagValueLabels()
    assert(TextOnly(vendor):find('0s 0c (3/5)', 1, true))
    assert(TextOnly(auction):find('-- (0/5)', 1, true))
    FACTS[950].loading = false
    FP.InvalidateBagValues(101); near(FP.BagValues().vendorKnown, 3); near(reads, 2)
    FP.InvalidateBagValues(950); near(FP.BagValues().vendorKnown, 5); near(FP.BagValues().vendor, 160)
    SALE_BAGS = {}; FP.InvalidateBagValues()
    vendor, auction = FP.BagValueLabels()
    assert(TextOnly(auction):find('0s 0c (0/0)', 1, true))
    C_Container.GetContainerNumSlots = function() return nil end
    FP.InvalidateBagValues()
    vendor, auction = FP.BagValueLabels()
    assert(TextOnly(vendor):find('-- (0/0+)', 1, true))
end)

test('native split and combined bag windows show one panel and bank-only windows hide it', function()
    fixture()
    local backpack = CreateFrame('Frame', 'ContainerFrame1', UIParent)
    backpack:SetID(0); backpack:SetPoint('BOTTOMRIGHT', UIParent, 'BOTTOMRIGHT', -10, 80)
    backpack:SetSize(240, 400); backpack:Hide()
    local combined = CreateFrame('Frame', 'ContainerFrameCombinedBags', UIParent)
    combined:SetPoint('BOTTOMRIGHT', UIParent, 'BOTTOMRIGHT', -10, 80); combined:SetSize(500, 600); combined:Hide()
    FP.AttachBagValues(); backpack:Show()
    local panel = ForeverProfitBagValues
    assert(panel:IsVisible()); assert(not FP.LayoutOverlaps(FP.FrameBounds(backpack), FP.FrameBounds(panel)))
    assert(TextOnly(panel.vendor:GetText()):find('10s 70c', 1, true))
    assert(TextOnly(panel.auction:GetText()):find('24s 80c (17/17)', 1, true))
    backpack:Hide(); assert(not panel:IsShown()); combined:Show(); assert(panel:IsShown())
    assert(not FP.LayoutOverlaps(FP.FrameBounds(combined), FP.FrameBounds(panel)))
    combined:Hide(); backpack:SetID(-1); backpack:Show(); assert(not panel:IsShown())
    backpack:Hide()
    ContainerFrame1, ContainerFrameCombinedBags = nil, nil
end)

test('the selling sidebar shows whole-bag totals through filters and hides them for listings', function()
    local side, ah = SellingSideFixture()
    FP.InvalidateBagValues(); FP.RefreshSellingUI()
    local vendor, auction = FP.BagValueLabels()
    Click(side.filters); Click(side.filterMenu.buttons[3])
    assert(side.vendorValue:GetText() == vendor and side.auctionValue:GetText() == auction)
    assert(side.auctionValue:IsShown())
    ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Auctions)
    assert(not side.vendorValue:IsShown() and not side.auctionValue:IsShown())
    FP.ShowSellingTools('inventory')
    local summary = ah.ForeverProfitSelling.summary:GetText()
    assert(summary:find(vendor, 1, true) and summary:find(auction, 1, true))
end)

C_AuctionHouse.GetItemKeyInfo = previousKeyInfo
