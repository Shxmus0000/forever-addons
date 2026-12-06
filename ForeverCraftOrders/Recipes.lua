local _, O = ...

function O.Item(id)
    if not O.Integer(id,1,10000000) then return end
    local name, _, _, _, _, _, _, stack, _, icon, _, _, _, bind = C_Item.GetItemInfo(id)
    if not name then C_Item.RequestLoadItemDataByID(id); return nil, "waiting for item data. Try posting again in a moment." end
    if not (bind == 0 or bind == 2 or bind == 3) or not stack or stack < 1 then return nil, "this item cannot be mailed." end
    return {name=name, stack=stack, icon=icon}
end

function O.ItemName(id)
    return C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or select(1,C_Item.GetItemInfo(id)) or ("Item #" .. id)
end

function O.ScanRecipes()
    local api = C_TradeSkillUI
    if not api or not api.GetBaseProfessionInfo then return end
    for _, check in ipairs({"IsDataSourceChanging","IsTradeSkillLinked","IsTradeSkillGuild","IsTradeSkillGuildMember","IsNPCCrafting"}) do
        if api[check] and api[check]() then return end
    end
    local book = api.GetBaseProfessionInfo()
    local ids = book and api.GetAllRecipeIDs and api.GetAllRecipeIDs()
    if book and (not ids or #ids == 0) and api.GetFilteredRecipeIDs then ids = api.GetFilteredRecipeIDs() end
    if not ids or #ids == 0 or not book.professionID then return end
    local profession = book.parentProfessionID and book.parentProfessionID > 0 and book.parentProfessionID or book.professionID
    for _, id in ipairs(ids) do
        local info = api.GetRecipeInfo(id)
        if info and info.learned == false then
            O.db.recipes[id] = nil
        elseif info and info.learned and not (info.isRecraft or info.isEnchantingRecipe or info.isSalvageRecipe
                or info.isGatheringRecipe or info.isDummyRecipe or info.supportsQualities) then
            local s = api.GetRecipeSchematic(id, false)
            local item = s and s.outputItemID
            if s and (not item or item == 0) and api.GetRecipeOutputItemData then
                local output = api.GetRecipeOutputItemData(id)
                item = output and output.itemID
            end
            if s and item and item > 0 and s.quantityMin and s.quantityMin > 0 then
                local mats, complete = {}, true
                for _, slot in ipairs(s.reagentSlotSchematics or {}) do
                    if slot.required or (Enum.CraftingReagentType and slot.reagentType == Enum.CraftingReagentType.Basic) then
                        local choices = slot.reagents or {}
                        if #choices ~= 1 or not choices[1].itemID or not slot.quantityRequired or slot.quantityRequired <= 0
                            or #(slot.variableQuantities or {}) > 0 then complete = false; break end
                        local mat = choices[1].itemID
                        mats[mat] = (mats[mat] or 0) + slot.quantityRequired
                    end
                end
                if complete then
                    O.db.recipes[id] = {id=id, item=item, name=info.name, profession=profession,
                        mats=mats, yield=s.quantityMin, fixedYield=s.quantityMin==s.quantityMax}
                end
            end
        end
    end
end

function O.Known(item)
    local best
    for _, recipe in pairs(O.db.recipes) do
        if recipe.item == item and (not best or recipe.id < best.id) then
            if not GetProfessions or not GetProfessionInfo then return end
            for _, slot in pairs({GetProfessions()}) do
                if select(7, GetProfessionInfo(slot)) == recipe.profession then best = recipe; break end
            end
        end
    end
    return best
end

function O.Materials(recipe, qty)
    local mats, casts = {}, math.ceil(qty / recipe.yield)
    for id, n in pairs(recipe.mats) do mats[id] = n * casts end
    return mats
end

function O.Estimate(mats)
    local price = ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost
    if not price then return end
    local cost = 0
    for id, n in pairs(mats) do
        local line = price(id, n)
        if not line then return end
        cost = cost + line
    end
    return cost
end

function O.Money(c)
    if c < 0 then return "-" .. O.Money(-c) end
    local g, s, coin = math.floor(c/10000), math.floor(c/100)%100, c%100
    local parts = {}
    if g > 0 then parts[#parts+1] = g.."g" end
    if s > 0 then parts[#parts+1] = s.."s" end
    if coin > 0 or #parts == 0 then parts[#parts+1] = coin.."c" end
    return table.concat(parts, " ")
end
