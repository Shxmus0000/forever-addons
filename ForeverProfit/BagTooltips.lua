local _, FP = ...
local gold, muted = FP.Palette.heading, FP.Palette.muted

local function accessible(...)
    return not canaccessallvalues or canaccessallvalues(...)
end

local function readableTable(value)
    return accessible(value) and type(value) == "table" and (not canaccesstable or canaccesstable(value))
end

local function hasItemData(info)
    local data = readableTable(info) and info.tooltipData
    return readableTable(data) and accessible(data.type) and Enum and Enum.TooltipDataType and
        data.type == Enum.TooltipDataType.Item
end

local function itemIDFromLink(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)"))
end

local function recordedCost(itemID)
    local quantity, cost, unknown = 0, 0, 0
    for _, lot in ipairs(FP.LedgerDB().lots[itemID] or {}) do
        if FP.Positive(lot.quantity) then
            quantity = quantity + lot.quantity
            if type(lot.unit) == "number" and lot.unit >= 0 then cost = cost + lot.unit * lot.quantity
            else unknown = unknown + lot.quantity end
        end
    end
    return quantity > 0 and unknown == 0 and cost / quantity or nil, unknown
end

local function recipeCandidates(itemID)
    local planning = FP.AccountPlanning()
    local cache = FP.tooltipRecipeIndex
    if not cache or cache.recipes ~= FP.db.recipes or cache.catalog ~= FP.db.catalog or cache.revision ~= planning.revision or
        cache.alts ~= FP.db.settings.useAltCrafting then
        cache = {recipes = FP.db.recipes, catalog = FP.db.catalog, revision = planning.revision,
            alts = FP.db.settings.useAltCrafting, byItem = {}, schematics = {}}
        local function indexSchematic(r)
            if r.outputID and FP.Positive(r.outputCount) and not r.costUnsupported and
                (not r.unsupported or r.vendorEligible) and r.reagents and #r.reagents > 0 then
                local list = cache.schematics[r.outputID] or {}
                list[r.id or r] = r
                cache.schematics[r.outputID] = list
            end
        end
        for _, r in pairs(FP.db.catalog or {}) do indexSchematic(r) end
        for _, r in pairs(FP.db.recipes) do indexSchematic(r) end
        for _, candidate in ipairs(FP.KnownCrafters()) do
            local r = candidate.recipe
            if not candidate.current then indexSchematic(r) end
            if r.outputID and FP.Positive(r.outputCount) and (not r.unsupported or r.vendorEligible) then
                cache.byItem[r.outputID] = cache.byItem[r.outputID] or {}
                table.insert(cache.byItem[r.outputID], candidate)
            end
        end
        FP.tooltipRecipeIndex = cache
    end
    return cache.byItem[itemID] or {}, cache.schematics[itemID] or {}
end

local function auctionInputCost(id, quantity)
    local price = FP.GetAuctionPrice(id)
    if price and not price.stale and not price.incomplete then return FP.QuoteCost(price, quantity) end
end

local function auctionCraftCost(recipe)
    local total = 0
    for _, input in ipairs(recipe.reagents) do
        local cost = auctionInputCost(input.itemID, input.quantity)
        if not cost then return end
        total = total + cost
    end
    return total / recipe.outputCount
end

function FP.BagItemDetails(itemID, link, count, location, exactKey, owner, context)
    local facts = FP.ItemFacts(link or itemID)
    local nativeKey = location and FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyFromItem, location)
    if nativeKey and nativeKey.itemID ~= itemID then nativeKey = nil end
    if nativeKey then FP.RememberAuctionKey(nativeKey, nil, true) end
    local key = FP.AuctionKey(exactKey or nativeKey or FP.ItemKey(itemID, link))
    local bound = location and FP.Call(C_Item and C_Item.IsBound, location) == true
    bound = bound or facts.bindType == 1 or facts.bindType == 4 or
        (context and (context.bound or (context.equipped and facts.bindType == 2)))
    local settings = FP.Copy(FP.db.settings); settings.batch = 1
    local data = {itemID = itemID, link = link, count = count or 1, key = key, bound = bound,
        price = FP.GetAuctionPrice(itemID, link, key), vendor = facts.sellPrice, settings = settings}
    data.recorded, data.unknownCosts = recordedCost(itemID)
    local candidates, schematics = recipeCandidates(itemID)
    for _, recipe in pairs(schematics) do
        local cost = auctionCraftCost(recipe)
        if cost and (not data.auctionCraft or cost < data.auctionCraft) then data.auctionCraft = cost end
    end
    if not data.auctionCraft and owner and type(owner.foreverOrderAuctionCost) == "function" then
        data.auctionCraft = owner:foreverOrderAuctionCost(itemID, auctionInputCost)
    end
    for _, candidate in ipairs(candidates) do
        local recipe = FP.Copy(candidate.recipe)
        recipe.outputLink, recipe.ownerKey = link or recipe.outputLink, candidate.owner
        if bound then recipe.unsupported, recipe.vendorEligible, recipe.cannotAuction = "Bound item", true, true end
        local basePrices = FP.GetPrice
        if settings.buyOrCraft ~= false then basePrices = FP.RecipeSourcePrices(recipe, 1) end
        local function prices(id, itemLink, purpose, quantity)
            if id == itemID and purpose == "output" then return data.price end
            return basePrices(id, itemLink, purpose, quantity)
        end
        local result = FP.Calculate(recipe, prices, settings)
        local cost = result.materialsComplete and result.cost / recipe.outputCount or nil
        local usable = cost ~= nil and not result.stale and not result.thin and not result.unknownDepth
        if not data.candidate or (usable and not data.usable) or (usable == data.usable and cost and
            (not data.cost or cost < data.cost)) then
            data.candidate, data.result, data.cost, data.usable = candidate, result, cost, usable
            data.outputCount, data.basis = recipe.outputCount, "craft"
        end
    end
    if not data.result or data.cost == nil then
        local recipe = {outputID = itemID, outputLink = link, outputCount = 1}
        if bound then recipe.unsupported, recipe.vendorEligible = "Bound item", true end
        settings.overhead = data.candidate and settings.overhead / data.candidate.recipe.outputCount or 0
        data.result = {recipe = recipe, cost = data.recorded or 0, materialsComplete = data.recorded ~= nil,
            outputPrice = not bound and data.price or nil}
        FP.CompareSales(data.result, FP.GetSaleInfo(recipe, settings), settings)
        data.outputCount, data.cost, data.basis = 1, data.recorded, data.recorded ~= nil and "recorded" or nil
    end
    data.disenchant, data.disenchantReason = FP.DisenchantEstimate(key, link, FP.DisenchantMarketPrice)
    data.disenchantEligible = data.disenchant ~= nil or FP.DisenchantEligibility(key, link, nil, "cached")
    if location and data.recorded ~= nil then
        data.deCost, data.deBasis = data.recorded, "Recorded cost"
    elseif location and data.basis == "craft" and data.usable then
        data.deCost, data.deBasis = data.cost + settings.overhead / data.outputCount, "Craft estimate"
    elseif data.price and not data.price.stale then
        data.deCost, data.deBasis = data.price.unit, "Scanned AH"
    elseif data.basis == "craft" and data.usable then
        data.deCost, data.deBasis = data.cost + settings.overhead / data.outputCount, "Craft estimate"
    end
    data.deProjection = FP.DisenchantProjection(data.disenchant, data.deCost, 100)
    data.essence = not bound and FP.EssenceSaleComparison(itemID, data.count) or nil
    return data
end

local function signedProfit(profit, cost)
    return FP.ProfitText(profit, cost) .. (profit ~= nil and not FP.Positive(cost) and
        (" " .. FP.ColorText("(percentage unavailable)", "muted")) or "")
end

local function quoteDescription(price)
    if not price then return "No AH price cached for this item variant. Scan it at the auction house." end
    local age = price.age and string.format("%.1fh old", math.max(0, price.age) / 3600) or "age unknown"
    return (price.source or "AH") .. " / " .. age .. (price.stale and " / STALE: rescan before selling" or "")
end

function FP.BagTooltipLines(data, expanded)
    local lines = {}
    local function row(label, value, color)
        lines[#lines + 1] = {label = label, value = value, color = color or FP.Palette.body, labelColor = FP.Palette.muted}
    end
    local function note(text) row(text, nil, muted) end
    local function disenchant()
        if not data.disenchant and data.disenchantEligible ~= true then return end
        local details = FP.DisenchantTooltipLines(data.disenchant, data.disenchantReason,
            {hasCost = expanded, cost = data.deCost, basis = data.deBasis, expanded = expanded, compact = not expanded,
                bound = data.bound, eligible = data.disenchantEligible})
        if expanded and details[1] then details[1].gap = true end
        for _, line in ipairs(details) do lines[#lines + 1] = line end
    end
    local function essence()
        for _, line in ipairs(FP.EssenceTooltipLines(data.essence, expanded)) do lines[#lines + 1] = line end
    end
    local result, units, settings = data.result, data.outputCount, data.settings
    local function perItem(value) return value and value / units end
    FP.TooltipSection(lines, FP.SuiteUI.iconText(FP.ItemIcon(data.itemID, data.link), "Forever Profit / per item", 18))
    if not expanded then
        if data.price and not data.price.incomplete then
            row(data.bound and "AH market value (bound)" or "AH sale price",
                FP.MoneyText(data.price.unit) .. (data.price.stale and " (old)" or ""))
        elseif data.bound then
            row("Auction house", "Bound · cannot list")
        end
        if data.auctionCraft then row("AH craft cost / item", FP.CostText(data.auctionCraft)) end
        local de = data.disenchant
        if de then
            local skill = data.bound and FP.DisenchantSkillUp()
            if skill and not skill.known then
                row("Disenchanting", FP.DisenchantSkillUpText(skill))
            elseif de.net then
                row(de.floor and "Disenchant value (floor)" or "Disenchant value after AH cut",
                    "~" .. FP.MoneyText(de.net, "estimate"))
            else
                row(de.floor and "Disenchant materials (minimum yield)" or "Disenchant materials")
            end
            for _, outcome in ipairs(de.outcomes) do
                local yield = FP.DisenchantYieldText(outcome)
                if not outcome.chance then yield = string.format("%.2fx avg / %s", outcome.average, yield) end
                local price = outcome.price
                if price and FP.Positive(price.unit) and not price.incomplete then
                    yield = yield .. "  ·  " .. FP.MoneyText(price.unit) .. " each" .. (price.stale and " (old)" or "")
                end
                row(FP.ItemLabel(outcome.itemID), yield)
            end
        end
        if #lines == 1 then row("Auction house", data.price and "Incomplete scan" or "No cached price") end
        lines[#lines + 1] = {detailsHint = true, label = "Hold Shift for full breakdown."}
        return lines
    end
    local estimate = FP.FirstSaleEstimate(result)
    row("AH sale price", FP.MoneyText(data.price and data.price.unit) .. (data.bound and " (bound: cannot list)" or ""))
    if data.auctionCraft then row("AH craft cost / item", FP.CostText(data.auctionCraft)) end
    note(quoteDescription(data.price))
    row("Vendor sale", FP.MoneyText(data.vendor, "vendor"))
    if data.count > 1 then
        row("Stack of " .. data.count .. " / AH gross", FP.MoneyText(data.price and data.price.unit * data.count))
        row("Stack / vendor", FP.MoneyText(data.vendor and data.vendor * data.count, "vendor"))
    end
    FP.TooltipSection(lines, "Sale comparison")
    if not data.bound then
        row("AH after cut / other loss", FP.MoneyText(perItem(result.ahFirstNet)))
        local deposit = result.sales and result.sales.deposit
        row("Deposit (" .. FP.DurationName(settings.duration) .. ")", (deposit and deposit.estimated and "~" or "") ..
            FP.CostText(deposit and not deposit.stale and deposit.perCraft / units or nil))
        if deposit and deposit.estimated then note("Calculated deposit estimate; successful listings refund it.") end
        row("AH after " .. settings.failedListings .. " failed listing(s)", FP.MoneyText(perItem(result.ahRiskNet)))
    end
    row("AH / vendor advice", result.recommendation or "Sale data needed", gold)
    if result.firstListingOnly then note("First-sale estimate only; a deposit quote is still needed.") end
    FP.TooltipSection(lines, "Costs & profit")
    if data.basis == "craft" then
        if data.cost ~= data.auctionCraft then row("Craft cost / item", FP.CostText(data.cost)) end
        if not data.candidate.current then note(data.candidate.recipe.name .. " / " .. FP.CrafterName(data.candidate.owner)) end
        if result.stale or result.thin or result.unknownDepth then note(FP.Status(result) .. ": crafting profit remains an estimate.") end
    elseif data.basis == "recorded" then
        row("Recorded average cost / item", FP.CostText(data.cost))
        note("Profit uses your recorded inventory average for this item.")
    else
        row("Cost basis", "Unknown")
        note("No fully priced learned recipe or complete recorded inventory cost.")
    end
    if data.recorded ~= nil and data.basis ~= "recorded" then row("Recorded average cost / item", FP.CostText(data.recorded)) end
    local basis = data.basis == "craft" and "Craft" or "Estimated"
    if not data.bound then
        row(basis .. " profit / AH first sale", signedProfit(perItem(result.ahFirstProfit), data.cost))
        if (result.failedListings or 0) > 0 then
            row("Profit after " .. result.failedListings .. " failed listing(s)", signedProfit(perItem(result.ahRiskProfit), data.cost))
        end
    end
    row(basis .. " profit / vendor", signedProfit(perItem(result.vendorProfit), data.cost))
    if data.count > 1 then
        row("Stack profit / " .. estimate.basis,
            signedProfit(estimate.profit and estimate.profit / units * data.count, data.cost and data.cost * data.count))
    end
    if data.disenchant or data.disenchantEligible == true then disenchant()
    elseif data.disenchantEligible == nil then note(data.disenchantReason) end
    essence()
    if data.basis == "craft" then
        FP.TooltipSection(lines, "Materials / craft (" .. units .. " output)")
        for _, input in ipairs(result.lines) do
            row(FP.ItemLabel(input.itemID, input.quantity .. "x " .. FP.ItemName(input.itemID)), FP.CostText(input.cost))
        end
    end
    FP.TooltipSection(lines, "Stored inventory", "price")
    note(FP.StockDescription(data.itemID))
    return lines
end

local function comparisonParent(tooltip)
    local parent = FP.Call(tooltip.GetOwner, tooltip)
    if parent and FP.Call(parent.IsForbidden, parent) then return end
    local comparisons = parent and parent.shoppingTooltips
    if comparisons and (tooltip == comparisons[1] or tooltip == comparisons[2]) then return parent end
end

local extraTooltips = setmetatable({}, {__mode = "k"})
local itemSetters = {"SetBagItem", "SetHyperlink", "SetItemByID", "SetItemKey", "SetInventoryItem",
    "SetItemByGUID", "SetInventoryItemByID", "SetMerchantItem", "SetBuybackItem", "SetLootItem",
    "SetLootRollItem", "SetInboxItem", "SetSendMailItem", "SetTradePlayerItem", "SetTradeTargetItem",
    "SetQuestItem", "SetQuestLogItem", "SetGuildBankItem", "SetRecipeReagentItem", "SetRecipeResultItem"}
local setterForGetter = {}
for _, name in ipairs(itemSetters) do setterForGetter[name:gsub("^Set", "Get")] = name end

local function canAdd(tooltip)
    return FP.db and FP.db.settings.bagTooltips ~= false and tooltip and
        not FP.Call(tooltip.IsForbidden, tooltip) and tooltip.fpBagHooks and
        not tooltip.fpBuilding and not tooltip.fpBagAdded
end

local function appendItem(tooltip, itemID, link, count, location, key, context)
    if not canAdd(tooltip) then return end
    tooltip.fpBuilding = true
    local oldFacts = FP.refreshFacts
    FP.refreshFacts = oldFacts or {}
    local ok, lines = pcall(function()
        local owner = FP.Call(tooltip.GetOwner, tooltip)
        if owner and FP.Call(owner.IsForbidden, owner) then owner = nil end
        return FP.BagTooltipLines(FP.BagItemDetails(itemID, link, count, location, key, owner, context),
            FP.Call(IsShiftKeyDown) == true)
    end)
    FP.refreshFacts = oldFacts
    if ok then
        tooltip.fpBagAdded, tooltip.fpItemInfo = true, context
        if #lines > 0 then
            tooltip:AddLine(" ")
            FP.AppendTooltipLines(tooltip, lines)
        end
    else FP.lastError = tostring(lines) end
    tooltip.fpBuilding = nil
    return ok
end

function FP.AddBagTooltip(tooltip, bag, slot, expectedID)
    if not canAdd(tooltip) then return end
    if not accessible(bag, slot, expectedID) or type(bag) ~= "number" or not FP.Positive(slot) then return end
    local info = FP.Call(C_Container and C_Container.GetContainerItemInfo, bag, slot)
    if not readableTable(info) or not accessible(info.itemID, info.stackCount, info.hyperlink) or not FP.Positive(info.itemID) or
        (expectedID and info.itemID ~= expectedID) then return end
    local location = FP.Call(ItemLocation and ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    local link = info.hyperlink or FP.Call(C_Container.GetContainerItemLink, bag, slot) or
        (location and FP.Call(C_Item and C_Item.GetItemLink, location))
    if not accessible(link) or (link and itemIDFromLink(link) ~= info.itemID) then return end
    if appendItem(tooltip, info.itemID, link, info.stackCount, location, nil,
        {setter = "SetBagItem", args = {bag, slot}, itemID = info.itemID, bound = accessible(info.isBound) and info.isBound == true}) then
        tooltip.fpBagInfo = {bag = bag, slot = slot, itemID = info.itemID, link = link}
    end
end

local function tooltipSaysBound(data)
    if not ITEM_SOULBOUND or not readableTable(data.lines) then return end
    for _, line in ipairs(data.lines) do
        if readableTable(line) and accessible(line.leftText) and line.leftText == ITEM_SOULBOUND then return true end
    end
end

function FP.AddItemTooltip(tooltip, data, info)
    if not canAdd(tooltip) or not readableTable(data) or not readableTable(info) or
        not accessible(info.append, info.getterArgs, info.getterName) or (info.append and not comparisonParent(tooltip)) then return end
    local id, link, guid = data.id, data.hyperlink, data.guid
    if not accessible(id, link, guid) then return end
    if link == "" then link = nil end
    if id == 0 then id = nil end
    local args, getter = info.getterArgs or {}, info.getterName
    if not readableTable(args) then return end
    local key, location, equipped
    if getter == "GetBagItem" then return FP.AddBagTooltip(tooltip, args[1], args[2], id) end
    if getter == "GetHyperlink" then
        if not accessible(args[1]) or type(args[1]) ~= "string" then return end
        link = args[1]
    elseif getter == "GetItemKey" then
        if not accessible(args[1], args[2], args[3]) or not FP.Positive(args[1]) then return end
        key = {itemID = args[1], itemLevel = args[2] or 0, itemSuffix = args[3] or 0, battlePetSpeciesID = 0}
        if id and key.itemID ~= id then return end
        id = key.itemID
    elseif getter == "GetInventoryItem" then
        local unit, slot = args[1], args[2]
        if not accessible(unit, slot) or type(unit) ~= "string" or not FP.Positive(slot) then return end
        local slotLink = FP.Call(GetInventoryItemLink, unit, slot)
        if not accessible(slotLink) then return end
        if slotLink then
            local slotID = itemIDFromLink(slotLink)
            if not slotID or (id and slotID ~= id) or (link and itemIDFromLink(link) ~= slotID) then return end
        end
        link = slotLink or link
        if not id and not link then id = FP.Call(GetInventoryItemID, unit, slot) end
        equipped = slot <= (INVSLOT_LAST_EQUIPPED or 19)
        if unit == "player" then
            location = FP.Call(ItemLocation and ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
        end
    elseif getter == "GetItemByGUID" then
        if not accessible(args[1]) then return end
        guid = guid or args[1]
    elseif getter == "GetItemByID" or getter == "GetInventoryItemByID" then
        if not accessible(args[1]) or (id and args[1] and args[1] ~= id) then return end
        id = id or args[1]
    end
    if guid and guid ~= "" then
        if not location then location = FP.Call(C_Item and C_Item.GetItemLocation, guid) end
        if not link then link = FP.Call(C_Item and C_Item.GetItemLinkByGUID, guid) end
    end
    if not accessible(id, link, location) then return end
    if location and location.IsValid and not FP.Call(location.IsValid, location) then location = nil end
    if location and guid and not equipped then equipped = FP.Call(location.IsEquipmentSlot, location) end
    if location and not link then link = FP.Call(C_Item and C_Item.GetItemLink, location) end
    if not accessible(link) then return end
    if not link then
        local _, displayed = FP.Call(tooltip.GetItem, tooltip)
        if not accessible(displayed) then return end
        link = displayed
    end
    if link then
        local linkedID = itemIDFromLink(link)
        if not linkedID or (id and id ~= linkedID) then return end
        id = linkedID
    end
    if not FP.Positive(id) then return end
    -- GetItemKey is authoritative even when GetItem only returns a generic link.
    appendItem(tooltip, id, link, 1, location, key, {itemID = id, equipped = equipped, bound = tooltipSaysBound(data),
        setter = setterForGetter[getter], args = args})
end

local function tooltipFrames()
    local frames = {}
    if GameTooltip then frames[#frames + 1] = GameTooltip end
    if ItemRefTooltip and ItemRefTooltip ~= GameTooltip then frames[#frames + 1] = ItemRefTooltip end
    for tooltip in pairs(extraTooltips) do frames[#frames + 1] = tooltip end
    return frames
end

local function hookClearing(tooltip)
    if tooltip.fpBagHooks then return end
    tooltip.fpBagHooks = true
    local function clear(self) self.fpBagAdded, self.fpBagInfo, self.fpItemInfo = nil, nil, nil end
    tooltip:HookScript("OnTooltipCleared", clear)
    tooltip:HookScript("OnHide", clear)
end

function FP.AppendPrimaryItemPrices(tooltip, data)
    if not tooltip or FP.Call(tooltip.IsForbidden, tooltip) then return end
    if not tooltip.fpBagHooks then
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
            -- Native embedded rewards and comparison panes build before Show. Other
            -- item windows have a display anchor; private scanning frames use ANCHOR_NONE.
            local anchor = FP.Call(tooltip.GetAnchorType, tooltip)
            if not comparisonParent(tooltip) and not tooltip.IsEmbedded and
                (not anchor or anchor == "ANCHOR_NONE" or not FP.Call(tooltip.GetOwner, tooltip)) then return end
            extraTooltips[tooltip] = true
        end
        hookClearing(tooltip)
    end
    if not canAdd(tooltip) then return end
    local info = FP.Call(tooltip.GetProcessingTooltipInfo, tooltip)
    local primary = FP.Call(tooltip.GetPrimaryTooltipInfo, tooltip)
    if not info and readableTable(primary) and accessible(primary.tooltipData) and primary.tooltipData == data then info = primary end
    if readableTable(info) and accessible(info.append) and
        (not primary or primary == info or (info.append and comparisonParent(tooltip))) then
        FP.AddItemTooltip(tooltip, data, info)
    end
end

function FP.BagTooltipHooks()
    if not hooksecurefunc then return end
    -- Only the two standard tooltips need legacy setter hooks. Embedded
    -- and third-party tooltips already reached us through the item post-call.
    local function hookStandardTooltip(tooltip)
        if not tooltip or FP.Call(tooltip.IsForbidden, tooltip) then return end
        hookClearing(tooltip)
        -- Setter hooks cover bag addons/clients that don't run a post-call. The
        -- added flag also prevents duplication when the modern callback runs.
        tooltip.fpItemSetters = tooltip.fpItemSetters or {}
        for _, setter in ipairs(itemSetters) do
            if type(tooltip[setter]) == "function" and not tooltip.fpItemSetters[setter] then
                local name = setter
                hooksecurefunc(tooltip, name, function(self, ...)
                    if not canAdd(self) then return end
                    local args = {...}
                    local primary = FP.Call(self.GetPrimaryTooltipInfo, self)
                    if primary then
                        if not readableTable(primary) or not accessible(primary.getterName, primary.getterArgs) or
                            not readableTable(primary.getterArgs) or primary.getterName ~= name:gsub("^Set", "Get") or
                            not self:IsShown() then return end
                        if not hasItemData(primary) then return end
                        for i, arg in ipairs(args) do
                            if not accessible(arg, primary.getterArgs[i]) or arg ~= primary.getterArgs[i] then return end
                        end
                        FP.AddItemTooltip(self, primary.tooltipData, primary)
                    elseif name == "SetBagItem" then FP.AddBagTooltip(self, args[1], args[2])
                    else
                        FP.AddItemTooltip(self, {}, {getterName = name:gsub("^Set", "Get"), getterArgs = args})
                    end
                    if self.fpBagAdded and self:IsShown() then self:Show() end
                end)
                tooltip.fpItemSetters[setter] = true
            end
        end
    end
    hookStandardTooltip(GameTooltip)
    if ItemRefTooltip ~= GameTooltip then hookStandardTooltip(ItemRefTooltip) end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item ~= nil then
        if FP.bagTooltipProcessor then return end
        FP.bagTooltipProcessor = true
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, FP.AppendPrimaryItemPrices)
    end
end

-- Native action tooltips can also report Item data. They may display our
-- prices, but only WoW should rebuild them or run their owner callbacks.
local function refreshTarget(tooltip)
    if FP.Call(tooltip.IsForbidden, tooltip) or not tooltip:IsVisible() then return end
    local owner = FP.Call(tooltip.GetOwner, tooltip)
    -- GameTooltip_OnUpdate already calls UpdateTooltip on native bag buttons.
    -- Let it refresh prices on its own timer, including while Shift is down.
    if owner and (FP.Call(owner.IsForbidden, owner) or FP.Call(owner.IsProtected, owner) or owner.UpdateTooltip) then return end
    if tooltip.UpdateTooltip or comparisonParent(tooltip) then return end
    local context = tooltip.fpItemInfo
    if not context and FP.db.settings.bagTooltips == false then return end
    local primary = FP.Call(tooltip.GetPrimaryTooltipInfo, tooltip)
    if primary then
        if not hasItemData(primary) or not accessible(primary.getterName, primary.getterFunction,
            primary.rebuildPreCall, primary.rebuildPostCall) then return end
        if not setterForGetter[primary.getterName] or primary.getterFunction or primary.rebuildPreCall or primary.rebuildPostCall then return end
        return primary
    elseif context and context.setter then
        return context
    end
end

local pending = {}
function FP.RefreshBagTooltip()
    if FP.tooltipRefreshDue or FP.Call(InCombatLockdown) then return end
    pending = {}
    for _, tooltip in ipairs(tooltipFrames()) do
        local target = refreshTarget(tooltip)
        if target then
            pending[tooltip] = target
            FP.tooltipRefreshDue = GetTime() + 0.2
        end
    end
end

function FP.BagTooltipTick()
    if not FP.tooltipRefreshDue or GetTime() < FP.tooltipRefreshDue then return end
    local targets = pending
    FP.tooltipRefreshDue, pending = nil, {}
    if FP.Call(InCombatLockdown) then return end
    local comparison = TooltipComparisonManager
    local comparisonsFor
    for tooltip, target in pairs(targets) do
        if refreshTarget(tooltip) == target then
            if comparison and comparison.tooltip == tooltip and tooltip.shoppingTooltips then
                for _, pane in ipairs(tooltip.shoppingTooltips) do
                    if not FP.Call(pane.IsForbidden, pane) and pane.fpItemInfo and pane:IsVisible() then
                        comparisonsFor = tooltip
                        break
                    end
                end
            end
            if target == tooltip.fpItemInfo then
                FP.Call(tooltip[target.setter], tooltip, unpack(target.args))
            else
                FP.Call(tooltip.RebuildFromTooltipInfo, tooltip)
            end
        end
    end
    if comparisonsFor and comparison.tooltip == comparisonsFor and refreshTarget(comparisonsFor) then
        FP.Call(comparison.RefreshItems, comparison)
    end
end
