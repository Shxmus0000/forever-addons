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

function B.ItemName(id)
    return (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or B.items[id] or ("Item " .. id)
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
function B.MaterialQuote(slots)
    local price = ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost
    if not price then return end
    local total = 0
    for _, slot in ipairs(slots) do
        if not slot.optional then
            if not slot.count or slot.count <= 0 or #slot.choices == 0 then return end
            local best
            for _, id in ipairs(slot.choices) do
                local value = price(id, slot.count)
                if not value then return end
                best = best and math.min(best, value) or value
            end
            total = total + best
        end
    end
    return total
end
