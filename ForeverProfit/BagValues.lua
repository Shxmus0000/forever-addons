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

local panel, hooked, anchorsHooked, layoutQueued = nil, {}, false, false
local width, height = 280, 47

function FP.RefreshBagValues()
    if panel and panel:IsVisible() then
        local vendor, auction = FP.BagValueLabels()
        panel.vendor:SetText(vendor); panel.auction:SetText(auction)
    end
end

local function placePanel()
    layoutQueued = false
    local obstacles, carried, anchor = {}, {}
    for _, id in ipairs(FP.CarriedBagIDs()) do carried[id] = true end
    for frame in pairs(hooked) do
        if frame:IsVisible() then
            local rect = FP.FrameBounds(frame)
            if rect then
                obstacles[#obstacles + 1] = rect
                local id = FP.Call(frame.GetBagID or frame.GetID, frame)
                if (frame == ContainerFrameCombinedBags or carried[id]) and
                    (not anchor or rect.y < anchor.y or (rect.y == anchor.y and rect.x > anchor.x)) then anchor = rect end
            end
        end
    end
    local area = {x = 0, y = 0, w = UIParent:GetWidth(), h = UIParent:GetHeight()}
    local rect = anchor and FP.LayoutSpace(width, height, obstacles, area,
        {x = anchor.x + anchor.w - width, y = anchor.y - height - 10})
    if not rect then if panel then panel:Hide() end; return end
    if not panel then
        panel = CreateFrame("Frame", "ForeverProfitBagValues", UIParent, "BackdropTemplate")
        panel:SetSize(width, height); panel:SetFrameStrata("HIGH"); FP.Background(panel)
        panel.vendor = FP.Label(panel, "", 10, -8, width - 20)
        panel.auction = FP.Label(panel, "", 10, -26, width - 20)
    end
    panel:ClearAllPoints(); panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", rect.x, -rect.y)
    panel:Show(); FP.RefreshBagValues()
end

local function queueLayout()
    if layoutQueued then return end
    layoutQueued = true
    C_Timer.After(0, placePanel)
end

local function hookBag(frame)
    if not frame or hooked[frame] then return end
    hooked[frame] = true
    frame:HookScript("OnShow", queueLayout); frame:HookScript("OnHide", queueLayout)
    if frame:IsVisible() then queueLayout() end
end

function FP.AttachBagValues()
    hookBag(ContainerFrameCombinedBags)
    local frames = ContainerFrameContainer and ContainerFrameContainer.ContainerFrames or {}
    for i = 1, NUM_CONTAINER_FRAMES or (#FP.CarriedBagIDs()) do hookBag(frames[i] or _G["ContainerFrame" .. i]) end
    if not anchorsHooked and type(UpdateContainerFrameAnchors) == "function" then
        anchorsHooked = true
        hooksecurefunc("UpdateContainerFrameAnchors", queueLayout)
    end
end
