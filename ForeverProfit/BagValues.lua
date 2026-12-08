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
    local function line(label, role, amount, known, coverage)
        local count = bags.count .. (bags.partial and "+" or "")
        local money = (known > 0 or (bags.count == 0 and not bags.partial)) and amount or nil
        local text = label .. "  " .. FP.MoneyText(money, role)
        if coverage or known < bags.count or bags.partial then text = text .. " (" .. known .. "/" .. count .. ")" end
        return text
    end
    local vendor = line("Vendor total", "vendor", bags.vendor, bags.vendorKnown)
    local auction = line("AH total", "price", bags.ah, bags.ahKnown, true)
    if bags.old > 0 then auction = auction .. FP.ColorText(" · " .. bags.old .. " old", "warning") end
    return vendor, auction
end

local function renderBagSummary(bag)
    local label = bag and bag.fpBagSummary
    if not label or not bag:IsVisible() then return end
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
        if InCombatLockdown() and bag:IsProtected() then label:Hide(); return end
        bag:SetHeight(height)
        label:Show()
        return true
    end
    label:Show()
end

local restackPending
function FP.RefreshBagValues()
    local backpackResized = renderBagSummary(ContainerFrame1)
    local combinedResized = renderBagSummary(ContainerFrameCombinedBags)
    if backpackResized or combinedResized then restackPending = true end
    if restackPending and not InCombatLockdown() and UpdateContainerFrameAnchors then
        restackPending = nil
        UpdateContainerFrameAnchors()
    end
end

local function attachBagSummary(bag)
    if not bag or bag.fpBagSummary or not bag.UpdateFrameSize or not bag.MoneyFrame then return end
    local label = bag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", bag, "TOPLEFT", 12, -64) -- Below native Search and Sort.
    label:SetJustifyH("LEFT"); label:SetWordWrap(true); label:Hide()
    label.nativeHeight = bag:GetHeight()
    bag.fpBagSummary = label
    -- Blizzard recalculates the unmodified height on every native resize,
    -- including currency tracking and bag-mode changes. Never add padding twice.
    hooksecurefunc(bag, "UpdateFrameSize", function(self)
        label.nativeHeight = self:GetHeight()
        renderBagSummary(self)
    end)
    bag:HookScript("OnShow", FP.RefreshBagValues)
    if bag:IsVisible() then FP.RefreshBagValues() end
end

function FP.AttachBagValues()
    attachBagSummary(ContainerFrame1)
    attachBagSummary(ContainerFrameCombinedBags)
end
