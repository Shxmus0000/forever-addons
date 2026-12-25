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
    assert(TextOnly(auction) == 'AH total  24s 80c'); near(FP.BagValues().old, 17); near(reads, 3)
    save(101, 25, 12)
    near(FP.BagValues().ah, 2300); near(FP.BagValues().old, 5); near(reads, 3)
    local observation = FP.SharedObservation(FP.KeyString(key(100, 20)))
    observation.complete, observation.invalidatedAt = false, NOW
    local planning = FP.AccountPlanning(); planning.priceRevision = planning.priceRevision + 1
    near(FP.BagValues().ahKnown, 12); near(FP.BagValues().ah, 300); near(reads, 3)
    local _, subtotal = FP.BagValueLabels()
    assert(TextOnly(subtotal) == 'AH total  3s 0c')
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
    assert(TextOnly(vendor) == 'Vendor total  0s 0c')
    assert(TextOnly(auction) == 'AH total  --')
    FACTS[950].loading = false
    FP.InvalidateBagValues(101); near(FP.BagValues().vendorKnown, 3); near(reads, 2)
    FP.InvalidateBagValues(950); near(FP.BagValues().vendorKnown, 5); near(FP.BagValues().vendor, 160)
    SALE_BAGS = {}; FP.InvalidateBagValues()
    vendor, auction = FP.BagValueLabels()
    assert(TextOnly(auction) == 'AH total  0s 0c')
    C_Container.GetContainerNumSlots = function() return nil end
    FP.InvalidateBagValues()
    vendor, auction = FP.BagValueLabels()
    assert(TextOnly(vendor) == 'Vendor total  --')
end)

local function bagWindow(combined)
    local bag = CreateFrame('Frame', combined and 'ContainerFrameCombinedBags' or 'ContainerFrame1', UIParent)
    bag:Hide(); bag:SetPoint('BOTTOMRIGHT', UIParent, 'BOTTOMRIGHT', -10, 80)
    bag.CalculateWidth = function() return combined and 404 or 178 end
    bag.MoneyFrame = CreateFrame('Frame', nil, bag)
    bag.MoneyFrame:SetPoint('BOTTOMRIGHT', bag, 'BOTTOMRIGHT', -8, 8); bag.MoneyFrame:SetSize(160, 13)
    bag.grid = CreateFrame('Frame', nil, bag)
    local anchor = combined and NATIVE_COMBINED_ANCHOR or NATIVE_BACKPACK_ANCHOR
    bag.grid:SetPoint(unpack(anchor(bag))); bag.grid:SetSize(bag:CalculateWidth() - 16, 196)
    bag.CalculateHeight = function(self)
        local gamepad = not combined and InputUtil and InputUtil.IsGamepadUIEnabled()
        return self.grid:GetHeight() + (gamepad and 57 or 87) + self.MoneyFrame:GetHeight() + (self.tokenHeight or 0)
    end
    bag.UpdateFrameSize = NATIVE_BAG_SIZE
    bag:UpdateFrameSize()
    local createLabel = bag.CreateFontString
    function bag:CreateFontString(...)
        assert(not self.testTotals, 'duplicate bag summary')
        self.testTotals = createLabel(self, ...)
        return self.testTotals
    end
    return bag
end

local function checkBagFit(bag)
    local label = bag.testTotals
    assert(label:GetParent() == bag and label:IsVisible())
    local frame, text, slots, money = FP.FrameBounds(bag), FP.FrameBounds(label), FP.FrameBounds(bag.grid), FP.FrameBounds(bag.MoneyFrame)
    local scale = bag:GetEffectiveScale() / UIParent:GetEffectiveScale()
    assert(text.y >= frame.y + 60 * scale) -- Search and Sort extend down to 60.
    assert(text.x >= frame.x and text.x + text.w <= frame.x + frame.w)
    assert(text.y + label:GetStringHeight() * scale <= slots.y)
    assert(slots.y + slots.h <= money.y and money.y + money.h <= frame.y + frame.h)
end

local function titleBar(frame)
    local bar = CreateFrame('Frame', nil, frame)
    bar:SetPoint('TOPLEFT', frame, 'TOPLEFT', 35, -1); bar:SetSize(178 - 35 - 24, 20)
    bar.TitleText = bar:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
    frame.TitleContainer = bar
    frame.GetBagID, frame.UpdateName = NATIVE_BAG_ID, NATIVE_BAG_NAME
    function frame:SetTitle(text) self.TitleContainer.TitleText:SetText(text) end
    C_Container.GetBagName = function(id) return 'Bag ' .. id end
    return bar.TitleText
end

local function openBag(frame, id)
    frame:SetID(id); frame:Show(); frame:UpdateName()
end

test('separate bag titles follow the displayed bag, share one read and keep whole-inventory totals', function()
    fixture()
    local previousIndex = Enum.BagIndex
    Enum.BagIndex = {ReagentBag = 5}
    local stacks = {[0] = 4, [1] = 23, [3] = 6, [5] = 12}
    local reads = 0
    C_Container.GetContainerNumSlots = function(id) return stacks[id] and 1 or 0 end
    C_Container.GetContainerItemInfo = function(id)
        reads = reads + 1
        return {itemID=101, stackCount=stacks[id], hyperlink='item:101', isLocked=true, isBound=true}
    end
    C_AuctionHouse.GetItemKeyFromItem = function() return key(101) end
    local backpack, combined = bagWindow(false), bagWindow(true)
    local first = CreateFrame('Frame', 'ContainerFrame2', UIParent)
    local second = CreateFrame('Frame', 'ContainerFrame3', UIParent)
    first:Hide(); second:Hide()
    local packTitle, combinedTitle = titleBar(backpack), titleBar(combined)
    local left, right = titleBar(first), titleBar(second)
    openBag(first, 3) -- Opening order differs from equipped slot order.
    FP.AttachBagValues(); FP.AttachBagValues()
    openBag(backpack, 0); openBag(second, 1)
    FP.RefreshBagValues()
    assert(TextOnly(packTitle:GetText())=='0s 40c' and TextOnly(left:GetText())=='0s 60c')
    assert(TextOnly(right:GetText())=='2s 30c')
    assert(not backpack.testTotals)
    near(reads, 4)
    stacks[1],stacks[3]=18,11
    events.dispatch(nil, 'BAG_UPDATE_DELAYED')
    assert(TextOnly(left:GetText())=='1s 10c' and TextOnly(right:GetText())=='1s 80c')
    first:Hide(); openBag(first, 5); assert(TextOnly(left:GetText())=='1s 20c')
    first:Hide(); openBag(first, 2); assert(TextOnly(left:GetText())=='0s 0c')
    first:Hide(); openBag(first, -1); assert(left:GetText()=='Bag -1')
    first:Hide(); second:Hide(); backpack:Hide()
    combinedTitle:SetText('Combined Bags'); combined:Show(); FP.RefreshBagValues()
    assert(combinedTitle:GetText()=='Combined Bags')
    assert(TextOnly(combined.testTotals:GetText())=='Vendor total  4s 50c\nAH total  18s 0c')
    combined:Hide(); Enum.BagIndex=previousIndex
    ContainerFrame1,ContainerFrame2,ContainerFrame3,ContainerFrameCombinedBags=nil,nil,nil,nil
end)

test('a bag title waits for missing vendor data and never resizes or moves the bag', function()
    fixture()
    local frame = CreateFrame('Frame', 'ContainerFrame2', UIParent)
    frame:Hide(); frame:SetSize(178, 210); frame:SetScale(.75)
    local title = titleBar(frame)
    local combat = InCombatLockdown
    local function noLayout() error('A title update must not change the bag layout') end
    frame.SetHeight, frame.SetWidth, frame.SetPoint, frame.SetSize, frame.SetScale = noLayout,noLayout,noLayout,noLayout,noLayout
    C_Container.GetContainerNumSlots = function(id) return id==2 and 3 or 0 end
    C_Container.GetContainerItemInfo = function(_, slot)
        if slot==1 then return {itemID=100,stackCount=2,hasNoValue=true} end
        if slot==2 then return {itemID=101,stackCount=2} end
        return {itemID=950,stackCount=1,hyperlink='item:950'}
    end
    FACTS[950]={sell=1234567899979,loading=true}
    FP.AttachBagValues()
    InCombatLockdown=function() return true end
    openBag(frame,2); assert(TextOnly(title:GetText())=='--')
    FACTS[950].loading=false;FP.InvalidateBagValues(950);FP.RefreshBagValues()
    assert(TextOnly(title:GetText())=='123456789g 99s 99c')
    assert(title:GetStringWidth()<=frame.TitleContainer:GetWidth())
    frame.IsForbidden=function() return true end
    title:SetText('Private');FP.RefreshBagValues();assert(title:GetText()=='Private')
    InCombatLockdown=combat
    frame:Hide();ContainerFrame2=nil
end)

test('the Backpack keeps its vendor title and native height without totals below Search', function()
    fixture()
    local backpack, previousInput = bagWindow(false), InputUtil
    local title = titleBar(backpack)
    local resize = backpack.UpdateFrameSize
    openBag(backpack, 0)
    FP.AttachBagValues(); FP.AttachBagValues()
    assert(TextOnly(title:GetText()) == '10s 70c' and not backpack.testTotals)
    assert(backpack.UpdateFrameSize == resize, 'Backpack sizing should stay under Blizzard control')
    near(backpack:GetHeight(), backpack:CalculateHeight())
    backpack:Hide()
    InputUtil = {IsGamepadUIEnabled = function() return true end}
    backpack.tokenHeight = 19
    backpack.grid:SetHeight(236)
    openBag(backpack, 0); backpack:UpdateFrameSize()
    events.dispatch(nil, 'BAG_UPDATE_DELAYED')
    near(backpack:GetHeight(), backpack:CalculateHeight())
    assert(TextOnly(title:GetText()) == '10s 70c' and not backpack.testTotals)
    InputUtil = previousInput
    backpack:Hide(); ContainerFrame1 = nil
end)

test('combined bags still show totals under Search and above the slots', function()
    fixture()
    local combined = bagWindow(true)
    local reflow = UpdateContainerFrameAnchors
    UpdateContainerFrameAnchors = function() error('only Blizzard should stack the bags') end
    combined:Show() -- Also attach when the bag is already open.
    FP.AttachBagValues(); FP.AttachBagValues()
    checkBagFit(combined)
    local plain = TextOnly(combined.testTotals:GetText())
    assert(plain == 'Vendor total  10s 70c\nAH total  24s 80c')
    local height = combined:GetHeight()
    combined:UpdateFrameSize(); FP.RefreshBagValues(); near(combined:GetHeight(), height)
    combined:Hide(); assert(not combined.testTotals:IsVisible())
    UpdateContainerFrameAnchors = reflow
    ContainerFrameCombinedBags = nil
end)

test('combined totals fit after a narrow resize, tracked currency and UI scaling', function()
    fixture()
    local combined = bagWindow(true)
    combined:SetScale(.75)
    FP.AttachBagValues(); combined:Show()
    local firstHeight = combined:GetHeight()
    local labels = FP.BagValueLabels
    FP.BagValueLabels = function() return 'Vendor total  123456789g 99s 99c', 'AH total  987654321g 12s 34c' end
    combined.CalculateWidth = function() return 178 end
    combined.grid:SetWidth(162)
    combined:UpdateFrameSize(); checkBagFit(combined); assert(combined:GetHeight() > firstHeight)
    combined.tokenHeight = 19
    combined.MoneyFrame:ClearAllPoints()
    combined.MoneyFrame:SetPoint('BOTTOMRIGHT', combined, 'BOTTOMRIGHT', -8, 8 + combined.tokenHeight + 3)
    combined.grid:SetHeight(236)
    combined:UpdateFrameSize(); checkBagFit(combined)
    FP.BagValueLabels = labels
    combined:UpdateFrameSize(); near(combined:GetHeight(), firstHeight + 40 + combined.tokenHeight)
    combined:Hide(); ContainerFrameCombinedBags = nil
end)

test('protected combined bags defer resizing in combat and recover when combat ends', function()
    fixture()
    local combined, combat = bagWindow(true), InCombatLockdown
    FP.AttachBagValues()
    InCombatLockdown = function() return true end
    combined.IsProtected = function() return true end
    combined:Show(); combined:UpdateFrameSize()
    near(combined:GetHeight(), combined:CalculateHeight()); assert(not combined.testTotals:IsShown())
    InCombatLockdown = combat
    events.dispatch(nil, 'PLAYER_REGEN_ENABLED')
    checkBagFit(combined)
    combined:Hide(); ContainerFrameCombinedBags = nil
end)

test('bag totals respect combat, forbidden frames and size changes from other addons', function()
    fixture()
    local backpack, combined, combat = bagWindow(false), bagWindow(true), InCombatLockdown
    backpack.IsProtected = function() return false end
    combined.IsForbidden = function() return true end
    FP.AttachBagValues(); assert(not combined.testTotals)
    InCombatLockdown = function() return true end
    combined.IsForbidden = function() return false end
    backpack:Show(); backpack:UpdateFrameSize(); combined:Show()
    FP.AttachBagValues(); FP.RefreshBagValues()
    near(backpack:GetHeight(), backpack:CalculateHeight())
    assert(not backpack.testTotals and not combined.testTotals)
    InCombatLockdown = combat
    events.dispatch(nil, 'PLAYER_REGEN_ENABLED')
    assert(not backpack.testTotals); checkBagFit(combined)
    near(backpack:GetHeight(), backpack:CalculateHeight())
    local resized = combined:GetHeight() + 10
    combined:SetHeight(resized); FP.RefreshBagValues()
    near(combined:GetHeight(), resized)
    combined:UpdateFrameSize(); checkBagFit(combined)
    backpack:Hide(); combined:Hide()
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
