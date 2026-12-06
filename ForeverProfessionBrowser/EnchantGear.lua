local _, B = ...

local slotNames = {"Head", "Neck", "Shoulders", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist",
    "Hands", "Ring 1", "Ring 2", "Trinket 1", "Trinket 2", "Back", "Main hand", "Off hand", "Ranged", "Tabard"}

local function bagCount()
    return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

-- Keep the item instance, so swapping to another weapon in the same slot cannot change the target.
function B.GearChoices()
    local worn, bags = {}, {}
    local function add(list, loc, where)
        if not C_Item.DoesItemExist(loc) then return end
        local id, guid = C_Item.GetItemID(loc), C_Item.GetItemGUID(loc)
        if not id or not guid then return end
        local _, _, _, _, _, cls = C_Item.GetItemInfoInstant(id)
        if (cls == 2 or cls == 4) and (C_Item.GetItemInventoryType(loc) or 0) > 0 then
            list[#list + 1] = {id=id, guid=guid, label=where .. " · " .. B.ItemName(id)}
        end
    end
    for slot, name in ipairs(slotNames) do add(worn, ItemLocation:CreateFromEquipmentSlot(slot), name) end
    for bag = 0, bagCount() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            add(bags, ItemLocation:CreateFromBagAndSlot(bag, slot), ("Bag %d, slot %d"):format(bag, slot))
        end
    end
    return worn, bags
end

local function readGear(choice)
    local loc = C_Item.GetItemLocation(choice.guid)
    if not loc or not C_Item.DoesItemExist(loc) or C_Item.GetItemGUID(loc) ~= choice.guid then return end
    if not loc:IsEquipmentSlot() then
        local bag = loc:GetBagAndSlot()
        if not bag or bag < 0 or bag > bagCount() then return end
    end
    local link = C_Item.GetItemLink(loc)
    local _, _, _, _, required = C_Item.GetItemInfo(link or choice.id)
    local _, _, _, _, _, cls, sub = C_Item.GetItemInfoInstant(choice.id)
    local level, inv = C_Item.GetCurrentItemLevel(loc), C_Item.GetItemInventoryType(loc)
    if not required or not level or not inv or not cls or not sub then return nil, "Loading item details…" end
    return {guid=choice.guid, cls=cls, sub=sub, inv=inv, level=level, required=required}
end

function B.EnchantContext(f)
    local ctx = {}
    if f.gear then
        local gear, message = readGear(f.gear)
        ctx.gear = gear
        if not gear then ctx.message = message or "The selected item is no longer equipped or in your bags." end
    end
    -- A single entered character level also works as an exact wearer level for enchant searches.
    ctx.low, ctx.high = f.minRequired or f.maxRequired, f.maxRequired or f.minRequired
    if f.gear and not ctx.high then
        ctx.high = UnitLevel("player")
        ctx.low = ctx.high
    end
    return ctx
end

local function professionRank(ctx, skill)
    if not ctx.skills then
        ctx.skills = {}
        local slots = {GetProfessions()}
        for i = 1, 7 do
            if slots[i] then
                local _, _, rank, _, _, _, id = GetProfessionInfo(slots[i])
                if id then ctx.skills[id] = rank end
            end
        end
    end
    return ctx.skills[skill] or 0
end

local function flagAllowed(mask, index)
    return not mask or math.floor(mask / 2 ^ index) % 2 == 1
end

function B.EnchantMatches(recipe, rule, f, ctx)
    local gear = ctx.gear
    if gear and (gear.cls ~= rule.cls or not flagAllowed(rule.slots, gear.inv)
            or not flagAllowed(rule.subs, gear.sub)) then return false end
    local low, high = ctx.low, ctx.high
    if high and math.max(low, rule.minLevel or 0, gear and gear.required or 0) > math.min(high, rule.maxLevel or high) then
        return false
    end
    -- The precise low-level necklace unlock is unknown. Show it in unrestricted browsing.
    if rule.neck and high and high < 60 then return false end
    if rule.skill then
        local rank = rule.rank or 1
        if high and (rank > 225 and high < 35 or rank > 150 and high < 20 or rank > 75 and high < 10) then return false end
        if f.gear and professionRank(ctx, rule.skill) < rank then return false end
    end
    local itemLow, itemHigh = f.minItem, f.maxItem
    if gear then
        if itemLow and gear.level < itemLow or itemHigh and gear.level > itemHigh then return false end
        itemLow, itemHigh = gear.level, gear.level
    end
    if itemLow and itemHigh and itemLow > itemHigh then return false end
    local minimum = rule.minItem or 0
    if rule.weaponLevelFromOutput and itemHigh then
        local info = B.OutputInfo(recipe.output, true)
        if not info or info.requiredLevel == nil then return false end
        minimum = math.max(minimum, info.requiredLevel)
    end
    if itemHigh and minimum > itemHigh or itemLow and rule.maxItem and rule.maxItem < itemLow then return false end
    if gear and recipe.output == 0 then
        local check = C_TradeSkillUI and C_TradeSkillUI.IsEnchantTargetValid
        if check then
            local ok, valid = pcall(check, recipe.id, gear.guid)
            if ok and type(valid) == "boolean" then
                if valid then
                    ctx.validated = ctx.validated or {}
                    ctx.validated[recipe.id] = true
                end
                return valid
            end
        end
    end
    return true
end
