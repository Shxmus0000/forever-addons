local _, B = ...

local qualityNames = {"Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary"}
local function qualityName(quality)
    return _G["ITEM_QUALITY" .. quality .. "_DESC"] or qualityNames[quality + 1]
end

-- Some older/seasonal outputs have an Item row but no ItemSparse row in the export.
-- Let the client fill those gaps once its item cache is ready.
local pending = {}
function B.OutputInfo(id, loadLevels)
    local info = B.outputInfo[id]
    if info and loadLevels and info.quality == nil and pending[id] == nil then
        pending[id] = true
        local _, _, quality, level, required = C_Item.GetItemInfo(id)
        if quality and level and required then
            info.quality, info.itemLevel, info.requiredLevel = quality, level, required
            pending[id] = nil
        end
    end
    return info
end

function B.FilterItemLoaded(id, success)
    if pending[id] == nil then return false end
    if not success then pending[id] = false; return false end
    pending[id] = nil
    return B.OutputInfo(id, true).quality ~= nil
end

local function recipeCategory(recipe)
    return B.categories[recipe.category] or "Uncategorized"
end

function B.FilterOptions(book)
    local options = {category={}, slot={}, kind={}, target={}, quality={}, stat={},bagSlots={}}
    local hasOutputs = false
    for _, recipe in ipairs(book.recipes) do
        options.category[recipeCategory(recipe)] = true
        local info = B.outputInfo[recipe.output]
        if info then
            hasOutputs = true
            if info.slot then options.slot[info.slot] = true end
            if info.kind then options.kind[info.kind] = true end
            if info.bagSlots then options.bagSlots[info.bagSlots]=true end
            if info.quality then
                options.quality[qualityName(info.quality)] = true
            else
                for q = 0, #qualityNames - 1 do options.quality[qualityName(q)] = true end
            end
        end
        for _, target in ipairs(B.enchantTargets[recipe.id] or {}) do options.target[target] = true end
        for _, stat in ipairs(B.recipeStats[recipe.id] or {}) do options.stat[stat] = true end
    end
    for key, values in pairs(options) do
        local sorted = {}
        if key == "quality" then
            for q = 0, #qualityNames - 1 do
                local name = qualityName(q)
                if values[name] then sorted[#sorted + 1] = name end
            end
        else
            for name in pairs(values) do sorted[#sorted + 1] = name end
            table.sort(sorted)
        end
        options[key] = sorted
    end
    return options, hasOutputs
end

local function characterMatches(id, f)
    local api = C_TradeSkillUI
    local own = api and not (api.IsTradeSkillLinked and api.IsTradeSkillLinked())
        and not (api.IsTradeSkillGuild and api.IsTradeSkillGuild())
    local info = own and api.GetRecipeInfo and api.GetRecipeInfo(id)
    local learned = (info and info.learned) or (C_SpellBook and C_SpellBook.IsSpellKnown(id)) or false
    if f.learned ~= nil and learned ~= f.learned then return false end
    if f.skillUp and not (learned and info and info.canSkillUp) then return false end
    if f.craftable then
        return learned and own and api.GetCraftableCount and (api.GetCraftableCount(id) or 0) > 0
    end
    return true
end

local function overlaps(chosen, labels)
    if not chosen then return true end
    for _, label in ipairs(labels or {}) do
        if chosen[label] then return true end
    end
    return false
end

local function matches(recipe, f, ctx)
    if f.requestable and not (ForeverCraftOrdersAPI and recipe.output>0 and ForeverCraftOrdersAPI.CanRequest(recipe.output)) then return false end
    if f.category and not f.category[recipeCategory(recipe)] then return false end
    if not overlaps(f.target, B.enchantTargets[recipe.id]) or not overlaps(f.stat, B.recipeStats[recipe.id]) then return false end
    local bounds = f.minRequired or f.maxRequired or f.minItem or f.maxItem
    local rule = B.enchantRules[recipe.id]
    if f.gear and not rule then return false end
    local enchant = rule and (f.gear or (bounds and (recipe.output == 0 or f.target)))
    if enchant and not B.EnchantMatches(recipe, rule, f, ctx) then return false end
    local outputLevels = bounds and not enchant
    local item = B.OutputInfo(recipe.output, f.quality or outputLevels)
    if f.minBag and (not item or (item.bagSlots or 0)<f.minBag) then return false end
    if f.kind and not (item and f.kind[item.kind]) then return false end
    if f.slot and not (item and f.slot[item.slot]) then return false end
    if f.quality and not (item and item.quality and f.quality[qualityName(item.quality)]) then return false end
    if outputLevels then
        if not item or item.quality == nil then return false end
        if f.minRequired and item.requiredLevel < f.minRequired or f.maxRequired and item.requiredLevel > f.maxRequired
                or f.minItem and item.itemLevel < f.minItem or f.maxItem and item.itemLevel > f.maxItem then return false end
    end
    if f.learned ~= nil or f.skillUp or f.craftable then
        return characterMatches(recipe.id, f)
    end
    return true
end

function B.Search(book, text, filters)
    local result = {}
    local ctx = B.EnchantContext(filters or {})
    if ctx.message then return result, ctx end
    local query = (text or ""):lower():match("^%s*(.-)%s*$")
    for _, recipe in ipairs(book.recipes) do
        local itemName = B.items[recipe.output] or ""
        if (query == "" or recipe.name:lower():find(query, 1, true) or itemName:lower():find(query, 1, true)
                or recipeCategory(recipe):lower():find(query, 1, true) or tostring(recipe.id) == query)
                and (not filters or matches(recipe, filters, ctx)) then
            result[#result + 1] = recipe
        end
    end
    return result, ctx
end
