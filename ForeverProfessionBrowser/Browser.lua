local _, B = ...

function B.FindBook(value)
    for _, book in ipairs(B.books) do
        if book.id == value or book.name:lower() == tostring(value):lower() then return book end
    end
end

function B.Search(book, text)
    local result = {}
    local query = (text or ""):lower():match("^%s*(.-)%s*$")
    for _, recipe in ipairs(book.recipes) do
        local category = B.categories[recipe.category] or ""
        if query == "" or recipe.name:lower():find(query, 1, true)
                or category:lower():find(query, 1, true) or tostring(recipe.id) == query then
            result[#result + 1] = recipe
        end
    end
    return result
end

local function itemName(id)
    return C_Item.GetItemNameByID(id) or B.items[id]
end

function B.ItemName(id)
    return itemName(id) or ("Item " .. id)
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

-- Read the game's schematic when available, including reagent choices. The
-- bundled spell data is also available with no active trade-skill source.
function B.Materials(recipe)
    local slots = {}
    local api = C_TradeSkillUI
    local schematic
    if api and api.GetRecipeSchematic then
        local ok, data = pcall(api.GetRecipeSchematic, recipe.id, false)
        if ok then schematic = data end
    end
    for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
        local choices = {}
        for _, reagent in ipairs(slot.reagents or {}) do
            if reagent.itemID and reagent.itemID > 0 then choices[#choices + 1] = reagent.itemID end
        end
        local required = slot.required or slot.reagentType == Enum.CraftingReagentType.Basic
        slots[#slots + 1] = {choices=choices, count=slot.quantityRequired,
            optional=not required, label=slot.slotInfo and slot.slotInfo.slotText}
    end
    if #slots == 0 then
        for i = 1, #recipe.mats, 2 do
            slots[#slots + 1] = {choices={recipe.mats[i]}, count=recipe.mats[i + 1]}
        end
    end
    return slots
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
