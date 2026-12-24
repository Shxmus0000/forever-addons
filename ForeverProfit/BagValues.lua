local _, FP = ...
local contents

function FP.InvalidateBagValues(itemID)
    if not itemID or (contents and contents.pending[itemID]) then contents = nil end
end

local function readStack(bags, bag, slot, info)
    local id, count = info.itemID, info.stackCount
    if not FP.Positive(id) or not FP.Positive(count) then bags.partial = true; return end
    bags.count = bags.count + count
    local location = ItemLocation and FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    local link = info.hyperlink or FP.Call(C_Container.GetContainerItemLink, bag, slot) or
        (location and FP.Call(C_Item and C_Item.GetItemLink, location))
    local species = type(link) == "string" and tonumber(link:match("battlepet:(%d+)"))
    if not species and (type(link) ~= "string" or tonumber(link:match("item:(%d+)")) ~= id) then link = nil end
    local facts = FP.ItemFacts(link or id)
    local unit = info.hasNoValue and 0 or facts.sellPrice
    if FP.Finite(unit) and unit >= 0 then
        bags.vendor = bags.vendor + count * unit
        bags.vendorKnown = bags.vendorKnown + count
    else bags.pending[id] = true end

    local key = location and FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyFromItem, location)
    if key and key.itemID ~= id then key = nil end
    if species and not (key and key.battlePetSpeciesID == species) then key = {itemID = id, battlePetSpeciesID = species} end
    if id == 82800 and not (key and FP.Positive(key.battlePetSpeciesID)) then bags.pending[id] = true; return end
    if not key and not link and (facts.classID == 2 or facts.classID == 4) then
        bags.pending[id] = true
        return
    end
    local identity = FP.KeyString(key) or link or id
    local group = bags.groups[identity]
    if group then group.count = group.count + count
    else bags.groups[identity] = {id = id, link = link, key = key, count = count} end
    if not key and not facts.name then bags.pending[id] = true end
end

local function readBags()
    local bags = {market = FP.market, groups = {}, pending = {}, count = 0, vendor = 0, vendorKnown = 0}
    for _, bag in ipairs(FP.CarriedBagIDs()) do
        local slots = FP.Call(C_Container and C_Container.GetContainerNumSlots, bag)
        if not FP.Finite(slots) or slots < 0 or not C_Container.GetContainerItemInfo then bags.partial = true
        else
            for slot = 1, slots do
                local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if not ok then bags.partial = true
                elseif type(info) == "table" then readStack(bags, bag, slot, info)
                elseif info ~= nil then bags.partial = true end
            end
        end
    end
    if bags.partial or next(bags.pending) then bags.retryAt = GetTime() + 5 end
    return bags
end

function FP.BagValues()
    if not contents or contents.market ~= FP.market or (contents.retryAt and GetTime() >= contents.retryAt) then
        contents = readBags()
    end
    local bags, now = contents, time()
    local revision, maxAge = FP.AccountPlanning().priceRevision, FP.db.settings.maxAge
    if bags.revision == revision and bags.maxAge == maxAge and now >= bags.at and now < bags.expires then return bags end
    bags.ah, bags.ahKnown, bags.old = 0, 0, 0
    bags.at, bags.expires, bags.revision, bags.maxAge = now, math.huge, revision, maxAge
    for _, group in pairs(bags.groups) do
        local key = group.key or FP.ItemKey(group.id, group.link, FP.ItemFacts(group.link or group.id))
        local price = key and FP.GetAuctionPrice(group.id, group.link, key)
        if price and not price.incomplete then
            if price.age >= 0 then
                bags.ah = bags.ah + group.count * price.unit
                bags.ahKnown = bags.ahKnown + group.count
                if price.stale then bags.old = bags.old + group.count
                else bags.expires = math.min(bags.expires, now - price.age + maxAge + 1) end
            else bags.expires = math.min(bags.expires, now - price.age) end
        end
    end
    return bags
end

function FP.BagValueLabels()
    local bags = FP.BagValues()
    local empty = bags.count == 0 and not bags.partial
    local vendor = (empty or bags.vendorKnown > 0) and bags.vendor or nil
    local auction = (empty or bags.ahKnown > 0) and bags.ah or nil
    return "Vendor total  " .. FP.MoneyText(vendor, "vendor"), "AH total  " .. FP.MoneyText(auction, "price")
end

local summaries = setmetatable({}, {__mode = "k"})

local function renderBagSummary(bag)
    local label = summaries[bag]
    if not label or FP.Call(bag.IsForbidden, bag) or not bag:IsVisible() then return end
    local vendor, auction = FP.BagValueLabels()
    label:SetText(vendor .. "\n" .. auction)
    label:SetWidth(math.max(1, bag:GetWidth() - 24))

    -- The native item grid grows up from the coin row. Extending the bag at
    -- the top leaves the grid, locked slots and tracked currencies together.
    local extra = math.ceil(label:GetStringHeight()) + 4
    if InputUtil and InputUtil.IsGamepadUIEnabled() and bag == ContainerFrame1 then
        extra = extra + 30 -- The native gamepad backpack omits the search-box padding.
    end
    local height = label.nativeHeight + extra
    if math.abs(bag:GetHeight() - height) > 0.5 then
        -- Item buttons can be protected even when their bag isn't. Leave the
        -- whole layout alone until PLAYER_REGEN_ENABLED in either case.
        if InCombatLockdown() then label:Hide(); return end
        -- Leave other addons' intervening size changes intact until Blizzard
        -- provides a fresh base height.
        if label.lastHeight and math.abs(bag:GetHeight() - label.lastHeight) > 0.5 then
            label:Hide(); return
        end
        bag:SetHeight(height)
        label.lastHeight = bag:GetHeight()
    end
    label:Show()
end

function FP.RefreshBagValues()
    -- Blizzard stacks bags after UpdateFrameSize. Calling its global anchor
    -- pass here can populate the native visible-bag cache from addon code.
    renderBagSummary(ContainerFrame1)
    renderBagSummary(ContainerFrameCombinedBags)
end

local function attachBagSummary(bag)
    if not bag or summaries[bag] or FP.Call(bag.IsForbidden, bag) or not bag.UpdateFrameSize or not bag.MoneyFrame then return end
    local label = bag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", bag, "TOPLEFT", 12, -64) -- Below native Search and Sort.
    label:SetJustifyH("LEFT"); label:SetWordWrap(true); label:Hide()
    label.nativeHeight = bag:GetHeight()
    summaries[bag] = label
    -- Blizzard recalculates the unmodified height on every native resize,
    -- including currency tracking and bag-mode changes. Never add padding twice.
    hooksecurefunc(bag, "UpdateFrameSize", function(self)
        if FP.Call(self.IsForbidden, self) then return end
        label.nativeHeight, label.lastHeight = self:GetHeight(), nil
        renderBagSummary(self)
    end)
    bag:HookScript("OnShow", renderBagSummary)
    renderBagSummary(bag)
end

function FP.AttachBagValues()
    if InCombatLockdown() then return end
    attachBagSummary(ContainerFrame1)
    attachBagSummary(ContainerFrameCombinedBags)
end
