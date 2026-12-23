local _, B = ...

function B.FindBook(value)
    for _, book in ipairs(B.books) do
        if book.id == value or book.name:lower() == tostring(value):lower() then return book end
    end
end

local function itemName(id)
    return C_Item.GetItemNameByID(id) or B.items[id]
end

function B.ItemName(id)
    return itemName(id) or ("Item " .. id)
end

function B.OutputLink(recipe)
    local getOutput = C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData
    if not getOutput then return end
    local ok, output = pcall(getOutput, recipe.id)
    if ok and type(output) == "table" and (not canaccesstable or canaccesstable(output)) then
        local link, id = output.hyperlink, output.itemID
        if (not canaccessallvalues or canaccessallvalues(link, id)) and type(link) == "string"
            and (not id or id == recipe.output) and tonumber(link:match("item:(%d+)")) == recipe.output then
            return link
        end
    end
end

local pendingSearch

function B.FillAuctionSearch()
    local ah = AuctionHouseFrame
    if not pendingSearch or not ah or not ah:IsVisible() then return end
    local name = pendingSearch.name or itemName(pendingSearch.itemID)
    if not name then return end
    if not ah:SetSearchText(name) then
        ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
        if not ah:SetSearchText(name) then return end
    end
    pendingSearch = nil
end

function B.ShiftSearch(itemID, spellName)
    if not IsShiftKeyDown() or not (itemID or spellName) then return false end
    local request = {itemID=itemID, name=spellName}
    pendingSearch = request
    if itemID and not itemName(itemID) then
        Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
            if pendingSearch == request then B.FillAuctionSearch() end
        end)
    end
    B.FillAuctionSearch()
    if pendingSearch and not (AuctionHouseFrame and AuctionHouseFrame:IsVisible()) then
        print("Recipe Browser: open the auction house to search for " .. (spellName or B.ItemName(itemID)) .. ".")
    end
    return true
end

function B.ShoppingMaterials(slots, choices, crafts)
    if not crafts or crafts ~= math.floor(crafts) or crafts < 1 or crafts > 1000 then
        return nil, "Enter a craft count from 1 to 1000."
    end
    local needs = {}
    for i, slot in ipairs(slots) do
        if not slot.optional then
            local id = choices[i]
            if not id or not slot.count or slot.count <= 0 then
                return nil, "The client has no complete item requirements for this recipe."
            end
            needs[id] = (needs[id] or 0) + slot.count * crafts
        end
    end
    if not next(needs) then return nil, "This recipe has no required item reagents." end
    return needs
end

function B.AddToShopping(recipe, slots, choices, crafts)
    local api = ForeverProfitPlansAPI
    local totals, reason = B.ShoppingMaterials(slots, choices, crafts)
    if not totals then return false, reason end
    if api and api.AddShoppingRecipe then
        return api.AddShoppingRecipe({
            id = recipe.id, name = recipe.name, icon = C_Spell.GetSpellTexture(recipe.id),
            outputID = recipe.output > 0 and recipe.output or nil,
        }, crafts, totals)
    end
    if api and api.AddShoppingMaterials and api.AddShoppingMaterials(totals) then
        return true, "Added loose materials. Update Forever Profit to group by recipe."
    end
    return false
end

-- Read the game's schematic when available, including reagent choices. The
-- bundled spell data is also available with no active trade-skill source.
local function recipeSchematic(recipe)
    local api = C_TradeSkillUI
    if api and api.GetRecipeSchematic then
        local ok, data = pcall(api.GetRecipeSchematic, recipe.id, false)
        if ok and data and (not data.recipeID or data.recipeID == recipe.id) then
            -- An unopened profession can return an empty schematic while item data loads.
            if data.outputItemID or data.isRecraft or next(data.reagentSlotSchematics or {}) then return data end
        end
    end
end

local function materialSlots(recipe, schematic)
    local slots = {}
    for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
        local choices = {}
        for _, reagent in ipairs(slot.reagents or {}) do
            if reagent.itemID and reagent.itemID > 0 then choices[#choices + 1] = reagent.itemID end
        end
        local required = slot.required or slot.reagentType == Enum.CraftingReagentType.Basic
        slots[#slots + 1] = {choices=choices, count=slot.quantityRequired,
            variable=#(slot.variableQuantities or {}) > 0, optional=not required, label=slot.slotInfo and slot.slotInfo.slotText}
    end
    if #slots == 0 then
        for i = 1, #recipe.mats, 2 do
            slots[#slots + 1] = {choices={recipe.mats[i]}, count=recipe.mats[i + 1]}
        end
    end
    return slots
end

function B.Materials(recipe)
    return materialSlots(recipe, recipeSchematic(recipe))
end

local function auctionCraftCost(recipe, choices, price)
    -- The catalogue stores exceptions to a fixed one-item yield. Zero means unknown or variable.
    local schematic = recipeSchematic(recipe)
    local outputCount = recipe.outputCount or 1
    if schematic then
        if schematic.isRecraft or schematic.quantityMin ~= schematic.quantityMax
            or not next(schematic.reagentSlotSchematics or {}) then return end
        if schematic.outputItemID then
            if schematic.outputItemID ~= recipe.output then return end
        elseif not B.OutputLink(recipe) then return end
        outputCount = schematic.quantityMin
    end
    if not outputCount or outputCount <= 0 then return end
    local slots = materialSlots(recipe, schematic)
    local selected = {}
    for i, slot in ipairs(slots) do
        if slot.variable and not slot.optional then return end
        local choice = choices and choices[i]
        selected[i] = slot.choices[1]
        if choice then
            for _, id in ipairs(slot.choices) do
                if id == choice then selected[i] = id; break end
            end
        end
    end
    -- Quote the combined quantity when several slots use the same item.
    local needs = B.ShoppingMaterials(slots, selected, 1)
    if not needs then return end
    local total = 0
    for id, count in pairs(needs) do
        local cost = price(id, count)
        if not cost then return end
        total = total + cost
    end
    return total / outputCount
end

local recipesByOutput
function B.TooltipCraftCost(id, recipe, choices, price)
    if recipe then
        if id == recipe.output then return auctionCraftCost(recipe, choices, price) end
        return
    end
    if not recipesByOutput then
        recipesByOutput = {}
        for _, book in ipairs(B.books) do
            for _, entry in ipairs(book.recipes) do
                if entry.output > 0 then
                    local recipes = recipesByOutput[entry.output] or {}
                    recipes[entry.id] = entry
                    recipesByOutput[entry.output] = recipes
                end
            end
        end
    end
    local best
    for _, entry in pairs(recipesByOutput[id] or {}) do
        local cost = auctionCraftCost(entry, nil, price)
        if cost and (not best or cost < best) then best = cost end
    end
    return best
end

-- Quote a full craft against the same depth and freshness rules Profit uses.
-- For interchangeable reagents only report a total if all choices can be compared.
function B.MaterialQuote(slots, choices)
    local price = ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost
    if not price then return end
    local total = 0
    for index, slot in ipairs(slots) do
        if not slot.optional then
            if not slot.count or slot.count <= 0 or #slot.choices == 0 then return end
            local best
            for _, id in ipairs(choices and {choices[index]} or slot.choices) do
                local value = price(id, slot.count)
                if not value then return end
                best = best and math.min(best, value) or value
            end
            if not best then return end
            total = total + best
        end
    end
    return total
end
