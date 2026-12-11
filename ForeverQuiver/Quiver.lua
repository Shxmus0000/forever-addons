local _, Q = ...
local defaultLow = 100
local arrows = {name = "arrows", bag = "Quiver", subclass = 2}
local bullets = {name = "bullets", bag = "Ammo pouch", subclass = 3}
local weaponAmmo = {[2] = arrows, [18] = arrows, [3] = bullets}
local container = C_Container

local function public(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function itemClass(id)
    local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(id)
    return public(class), public(subclass)
end

-- A zero-sized equipped bag or an unreadable occupied slot is an incomplete snapshot.
-- Only count the backpack and the four carried bag slots. Bank inventory is separate.
local function stock()
    local weapon = GetInventoryItemID("player", INVSLOT_RANGED or 18)
    if issecretvalue and issecretvalue(weapon) then return end
    if not weapon then return nil, "inactive" end
    local class, subclass = itemClass(weapon)
    if not class or not subclass then return end
    local ammo = class == 2 and weaponAmmo[subclass]
    if not ammo then return nil, "inactive" end
    local total, inQuiver = 0, nil
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local slots = public(container.GetContainerNumSlots(bag))
        if not slots or (bag == 0 and slots == 0) then return end
        local matchingBag = false
        if bag > 0 then
            local inventorySlot = container.ContainerIDToInventoryID(bag)
            if not inventorySlot then return end
            local bagID = GetInventoryItemID("player", inventorySlot)
            if issecretvalue and issecretvalue(bagID) then return end
            if bagID then
                local bagClass, bagSubclass = itemClass(bagID)
                if not bagClass or not bagSubclass or slots == 0 then return end
                matchingBag = bagClass == 11 and bagSubclass == ammo.subclass
                if matchingBag then inQuiver = inQuiver or 0 end
            elseif slots > 0 then return end
        end
        for slot = 1, slots do
            local info = container.GetContainerItemInfo(bag, slot)
            if issecretvalue and issecretvalue(info) then return end
            if info then
                if canaccesstable and not canaccesstable(info) then return end
                local id = public(info.itemID)
                if not id then return end
                local itemType, itemSub = itemClass(id)
                if not itemType or not itemSub then return end
                if itemType == 6 and itemSub == ammo.subclass then
                    local n = public(info.stackCount)
                    if type(n) ~= "number" or n < 1 then return end
                    total = total + n
                    if matchingBag then inQuiver = inQuiver + n end
                end
            elseif container.HasContainerItem and public(container.HasContainerItem(bag, slot)) ~= false then
                return
            end
        end
    end
    return ammo, total, inQuiver
end

local previousAmmo, previousTotal, previousBag
local noWarning = math.huge
local function warningThreshold(ammo, count)
    if count == nil then return noWarning end
    if count == 0 then return 0 end
    local threshold = noWarning
    if count <= ForeverQuiverDB.low then threshold = ForeverQuiverDB.low end
    if ammo == arrows then
        if count <= 200 then return math.min(threshold, 200) end
        if count <= 500 then return math.min(threshold, 500) end
    end
    return threshold
end

local function quantities(ammo, total, inside)
    if inside == nil then return ("%d %s carried."):format(total, ammo.name) end
    return ("%d %s in your %s, %d in other bags."):format(inside, ammo.name, ammo.bag:lower(), total - inside)
end

local banner
local function warn(title, detail, empty)
    if not banner then
        banner = CreateFrame("Frame", "ForeverQuiverWarning", UIParent, "BackdropTemplate")
        banner:SetSize(420, 76)
        banner:SetPoint("CENTER", UIParent, "CENTER", 0, 125)
        banner:SetFrameStrata("HIGH")
        banner:EnableMouse(false)
        Q.SuiteUI.surface(banner, "window")
        banner.title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        banner.title:SetPoint("TOP", 0, -9)
        banner.detail = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        banner.detail:SetPoint("BOTTOM", 0, 11)
        banner:SetScript("OnUpdate", function(self)
            if GetTime() >= self.expires then self:Hide() end
        end)
    end
    local r, g, b = unpack(Q.SuiteUI.colors.heading)
    if empty then r, g, b = 1, .35, .25 end
    banner:SetBackdropBorderColor(r, g, b, 1)
    banner.title:SetTextColor(r, g, b)
    banner.title:SetText(title)
    banner.detail:SetText(detail)
    banner.expires = GetTime() + 6
    banner:Show()
    print(Q.SuiteUI.iconText(Q.SuiteUI.logo, title .. " " .. detail))
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
end

local function refresh()
    if CursorHasItem and CursorHasItem() then return false end
    local ammo, total, inside = stock()
    if not ammo then
        if total == "inactive" then
            previousAmmo = nil
            if banner then banner:Hide() end
            return true
        end
        return false
    end
    if previousAmmo ~= ammo then
        previousTotal, previousBag = noWarning, noWarning
        if banner then banner:Hide() end
    end
    local allLevel, bagLevel = warningThreshold(ammo, total), warningThreshold(ammo, inside)
    local totalDropped, bagDropped = allLevel < previousTotal, bagLevel < previousBag
    local recovered = allLevel > previousTotal or bagLevel > previousBag
    previousAmmo, previousTotal, previousBag = ammo, allLevel, bagLevel
    if (totalDropped or bagDropped) and total == 0 then
        warn("Out of " .. ammo.name .. "!", "Restock before your next shot.", true)
    elseif bagDropped and inside == 0 then
        warn(ammo.bag .. " empty!", ("%d %s in other bags."):format(total, ammo.name), true)
    elseif totalDropped then
        local detail = inside and ("%d in your %s, %d in other bags."):format(inside, ammo.bag:lower(), total - inside)
            or "Time to restock."
        warn(("%d %s left!"):format(total, ammo.name), detail, false)
    elseif bagDropped then
        warn(("%d %s in your %s!"):format(inside, ammo.name, ammo.bag:lower()),
            ("%d in other bags. %d %s total."):format(total - inside, total, ammo.name), false)
    elseif banner and recovered then
        banner:Hide()
    end
    return true
end

local pending = false
local function schedule(retries)
    if pending then return end
    pending = true
    C_Timer.After(.25, function()
        pending = false
        if not refresh() and retries > 0 then schedule(retries - 1) end
    end)
end

local function validLow(n)
    return type(n) == "number" and n >= 1 and n <= 10000 and n == math.floor(n)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, unit)
    if event == "PLAYER_LOGIN" then
        if select(2, UnitClass("player")) ~= "HUNTER" then return end
        if type(ForeverQuiverDB) ~= "table" then ForeverQuiverDB = {} end
        if not validLow(ForeverQuiverDB.low) then ForeverQuiverDB.low = defaultLow end
        SLASH_FOREVERQUIVER1 = "/fquiver"
        SlashCmdList.FOREVERQUIVER = function(input)
            local n = tonumber(input)
            if validLow(n) then
                ForeverQuiverDB.low = n
                print(("Forever Quiver: Custom warning at %d shots. Arrow reminders at 500 and 200."):format(n))
                schedule(2)
            else
                local ammo, total, inside = stock()
                local status = ammo and quantities(ammo, total, inside) or
                    (total == "inactive" and "Equip a bow, crossbow or gun." or "Bag data is loading.")
                print(("Forever Quiver: %s Arrow reminders at 500 and 200. Custom warning at %d. Use /fquiver 50 to change it (1-10000)."):format(status, ForeverQuiverDB.low))
            end
        end
        for _, e in ipairs({"PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "CURSOR_CHANGED", "UNIT_INVENTORY_CHANGED"}) do
            self:RegisterEvent(e)
        end
        return
    end
    if event == "UNIT_INVENTORY_CHANGED" and public(unit) ~= "player" then return end
    if ForeverQuiverDB then schedule(2) end
end)
