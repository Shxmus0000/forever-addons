local _, FP = ...
local LIMIT = 1000
local replacementFunctions = {REPLACE_TRADESKILL_ENCHANT = "ReplaceTradeskillEnchant", REPLACE_ENCHANT = "ReplaceEnchant"}
local function popup()
    return FP.Call(StaticPopup_FindVisible, "REPLACE_TRADESKILL_ENCHANT") or
        FP.Call(StaticPopup_FindVisible, "REPLACE_ENCHANT") or FP.Call(StaticPopup_FindVisible, "END_BOUND_TRADEABLE")
end

local function rememberPopup(pending, frame)
    if frame and (not pending.popup or pending.accepted and
        (frame ~= pending.popup or frame.which ~= pending.popupWhich or frame.data ~= pending.popupData)) then
        pending.popup, pending.popupWhich, pending.popupData, pending.accepted = frame, frame.which, frame.data, nil
    end
end

function FP.EnchantQueuePopup(pending)
    local frame = pending and pending.popup
    if frame and frame:IsShown() and frame.which == pending.popupWhich and frame.data == pending.popupData and
        FP.Call(StaticPopup_FindVisible, pending.popupWhich) == frame then return frame end
end

function FP.EnchantQueueHooks()
    if not hooksecurefunc or not C_Item then return end
    FP.enchantQueueHooks = FP.enchantQueueHooks or {}
    for name, kind in pairs({ReplaceTradeskillEnchant = "REPLACE_TRADESKILL_ENCHANT", ReplaceEnchant = "REPLACE_ENCHANT", EndBoundTradeable = "END_BOUND_TRADEABLE"}) do
        if type(C_Item[name]) == "function" and FP.enchantQueueHooks[name] ~= C_Item[name] then
            local expectedKind = kind
            hooksecurefunc(C_Item, name, function()
                local pending = FP.enchantQueue and FP.enchantQueue.pending
                local prompt = FP.EnchantQueuePopup(pending)
                if prompt and prompt.which == expectedKind then pending.accepted, pending.at = true, GetTime() end
            end)
            FP.enchantQueueHooks[name] = C_Item[name]
        end
    end
end

function FP.EnchantQueueQuantity(value)
    value = tonumber(value)
    return FP.Positive(value) and value == math.floor(value) and value <= LIMIT and value or nil
end

function FP.IsRepeatEnchantRecipe(page)
    local form = page and page.SchematicForm
    local info = form and FP.Call(form.GetRecipeInfo, form)
    local transaction = form and FP.Call(form.GetTransaction, form)
    local kind = Enum and Enum.TradeskillRecipeType and Enum.TradeskillRecipeType.Enchant
    return info and info.learned == true and not info.isRecraft and not info.isDummyRecipe and
        transaction and kind and FP.Call(transaction.IsRecipeType, transaction, kind) == true and
        not FP.Call(C_TradeSkillUI and C_TradeSkillUI.IsRuneforging), info, transaction
end

local function context(job)
    local page = job.page
    local valid, info, transaction = FP.IsRepeatEnchantRecipe(page)
    if not valid or page ~= FP.nativeProfessionPage or not page:IsVisible() or
        FP.ForeignProfessionOpen() or FP.ProfessionDataChanging() or info.recipeID ~= job.recipeID or
        page.fpProfessionSource ~= job.source or FP.CharacterKey() ~= job.character then return end
    return info, transaction
end

local function ownedLocation(location)
    if not location then return false end
    if FP.Call(location.IsEquipmentSlot, location) then
        local slot = FP.Call(location.GetEquipmentSlot, location)
        return FP.Finite(slot) and slot >= 1 and slot <= 19
    elseif FP.Call(location.IsBagAndSlot, location) then
        local bag, slot = FP.Call(location.GetBagAndSlot, location)
        return FP.Finite(bag) and bag >= 0 and bag <= (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) and FP.Positive(slot)
    end
    return false
end

local function itemAt(location, recipeID, reagents)
    if not ownedLocation(location) then return end
    local guid = FP.Call(C_Item and C_Item.GetItemGUID, location)
    if type(guid) ~= "string" or guid == "" then return end
    local id, link = FP.Call(C_Item.GetItemID, location), FP.Call(C_Item.GetItemLink, location)
    if not FP.Positive(id) or not link or FP.Call(C_TradeSkillUI.IsEnchantTargetValid, recipeID, guid, reagents) ~= true or
        FP.Call(C_TradeSkillUI.CanStoreEnchantInItem, guid) ~= false then return end
    local equipment = FP.Call(location.IsEquipmentSlot, location)
    local bag, slot = FP.Call(location.GetBagAndSlot, location)
    return {guid = guid, itemID = id, link = link, location = location, name = FP.ItemName(id),
        where = equipment and "Equipped" or ("Bag " .. bag .. ", slot " .. slot),
        locked = FP.Call(C_Item.IsLocked, location) == true}
end

local function resolve(job, reagents)
    local target = job.target
    local location = target and FP.Call(C_Item and C_Item.GetItemLocation, target.guid)
    local row = location and itemAt(location, job.recipeID, reagents)
    if row and row.guid == target.guid and row.itemID == target.itemID then return row end
end

local function materialSignature(transaction, reagents)
    local parts = {tostring(FP.Call(transaction.IsApplyingConcentration, transaction))}
    for _, row in ipairs(reagents) do
        local item = row.reagent or {}
        parts[#parts + 1] = table.concat({tostring(row.dataSlotIndex), tostring(row.quantity),
            tostring(item.itemID), tostring(item.currencyID), tostring(item.reagentType)}, ":")
    end
    table.sort(parts);return table.concat(parts, "|")
end

function FP.ReadEnchantTargets()
    local job = FP.enchantQueue
    if not job then return end
    local info, transaction = context(job)
    job.rows, job.dirty, job.loadingIDs = {}, nil, {}
    if not info then return end
    local reagents = FP.Call(transaction.GetCraftingReagentInfos, transaction)
    if type(reagents) ~= "table" then return end
    local function add(location)
        local row = itemAt(location, job.recipeID, reagents)
        if row then job.rows[#job.rows + 1] = row
        elseif location then
            local id = FP.Call(C_Item.GetItemID, location)
            if id then job.loadingIDs[id] = true end
        end
    end
    if not ItemLocation then return end
    for slot = 1, 19 do add(FP.Call(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)) end
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot = 1, FP.Call(C_Container and C_Container.GetContainerNumSlots, bag) or 0 do
            if FP.Call(C_Container.GetContainerItemInfo, bag, slot) then add(FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)) end
        end
    end
    table.sort(job.rows, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.guid < b.guid
    end)
    if job.target then
        job.liveTarget = resolve(job, reagents)
    elseif not job.started then
        -- Reuse an explicitly selected native target; never choose the first bag
        -- item merely because it can accept this enchant.
        local allocation = FP.Call(transaction.GetEnchantAllocation, transaction)
        local guid = allocation and FP.Call(allocation.GetItemGUID, allocation)
        for _, row in ipairs(job.rows) do if row.guid == guid then job.target, job.liveTarget = row, row;break end end
    end
end

function FP.SelectEnchantTarget(row)
    local job = FP.enchantQueue
    if not job or job.started or job.pending or FP.Call(InCombatLockdown) then return end
    job.target, job.liveTarget, job.message = row, row, "Target selected. Review the quantity, then click to apply."
    FP.RefreshEnchantQueueUI()
end

function FP.EnchantQueueReadiness()
    local job, frame = FP.enchantQueue, FP.enchantQueueFrame
    if not job or not frame or not frame:IsVisible() then return false, "Open the enchant queue" end
    if FP.Call(InCombatLockdown) then return false, "Unavailable in combat" end
    if job.stopped then return false, "Reset queue to continue" end
    if job.started and job.done >= job.quantity then return false, "Quantity completed" end
    local info, transaction = context(job)
    if not info then return false, "Reopen this character's selected enchant recipe" end
    if job.pending then return false, popup() and "Confirm in WoW's popup" or job.pending.started and "Enchanting..." or "Waiting for the enchant..." end
    if popup() or FP.Call(SpellIsTargeting) then return false, "Finish or cancel the current confirmation" end
    if FP.queueCraftRun or FP.Call(UnitCastingInfo, "player") or FP.Call(UnitChannelInfo, "player") then return false, "Finish the current cast" end
    local quantity = job.started and job.quantity or FP.EnchantQueueQuantity(frame.quantity:GetText())
    if not quantity then return false, "Enter 1 to 1000 whole enchants" end
    if not job.target then return false, "Select the item to enchant" end
    local reagents = FP.Call(transaction.GetCraftingReagentInfos, transaction)
    if type(reagents) ~= "table" then return false, "Reagent selections are loading" end
    if job.signature and job.signature ~= materialSignature(transaction, reagents) then return false, "Materials changed: reset and review" end
    local row = resolve(job, reagents)
    if not row then return false, "The selected item is missing or no longer valid" end
    if row.locked then return false, "Waiting for the item to unlock" end
    local nativeItem = FP.Call(transaction.GetEnchantAllocation, transaction)
    if job.started and nativeItem and FP.Call(nativeItem.GetItemGUID, nativeItem) ~= row.guid then
        return false, "Profession target changed: reset and review"
    end
    local count = FP.Call(job.page.GetCraftableCount, job.page)
    if not FP.Finite(count) or count < 1 then return false, "Not enough materials for the next enchant" end
    if type(job.page.ValidateCraftRequirements) ~= "function" then return false, "Use the profession's normal Enchant button" end
    local ok, reason = pcall(job.page.ValidateCraftRequirements, job.page, info, transaction, false, count)
    if not ok or reason then return false, "Check recipe requirements, materials and cooldown" end
    if type(C_TradeSkillUI.CraftEnchant) ~= "function" or not Item or not Item.CreateFromItemGUID or
        type(transaction.CraftEnchant) ~= "function" or type(transaction.SetEnchantAllocation) ~= "function" then
        return false, "This client cannot prepare the selected target"
    end
    return true, nil, row, transaction, reagents, quantity, count
end

local function confirmReplacementInClick(job, pending, transaction)
    -- Called only in the same button handler that requested this enchant. A
    -- delayed prompt, another confirmation stage or a later tick stays manual.
    local prompt = FP.EnchantQueuePopup(pending)
    local name = prompt and replacementFunctions[prompt.which]
    if not name or type(C_Item[name]) ~= "function" or pending.started or pending.accepted then return end
    local info, currentTransaction = context(job)
    local reagents = currentTransaction and FP.Call(currentTransaction.GetCraftingReagentInfos, currentTransaction)
    local row = type(reagents) == "table" and resolve(job, reagents)
    local allocation = currentTransaction and FP.Call(currentTransaction.GetEnchantAllocation, currentTransaction)
    if FP.enchantQueue ~= job or job.pending ~= pending or job.stopped or FP.Call(InCombatLockdown) or
        not info or currentTransaction ~= transaction or not row or row.guid ~= pending.guid or
        not allocation or FP.Call(allocation.GetItemGUID, allocation) ~= pending.guid or
        materialSignature(currentTransaction, reagents) ~= job.signature then
        if FP.EnchantQueuePopup(pending) == prompt then prompt:Hide() end
        job.pending, job.stopped, job.message = nil, true, "Selection changed. Reset and review before enchanting."
        return
    end
    local kind, data = prompt.which, prompt.data
    pending.accepted, pending.at = true, GetTime()
    local ok, err = pcall(C_Item[name])
    if not ok then
        pending.accepted = nil;FP.lastError = tostring(err)
        job.message = "Use WoW's confirmation for this enchant."
        return
    end
    if FP.enchantQueue ~= job or job.stopped then return end
    -- Mimic the native button's dismissal only for the prompt just confirmed.
    -- Never dismiss or accept a new binding/replacement prompt opened by it.
    if prompt:IsShown() and prompt.which == kind and prompt.data == data and
        FP.Call(StaticPopup_FindVisible, kind) == prompt then prompt:Hide() end
    local nextPrompt = popup()
    if nextPrompt and (nextPrompt ~= prompt or nextPrompt.which ~= kind or nextPrompt.data ~= data) then
        rememberPopup(pending, nextPrompt);pending.accepted = nil
    end
end

function FP.EnchantQueueNext()
    local ready, reason, row, transaction, reagents, quantity = FP.EnchantQueueReadiness()
    local job = FP.enchantQueue
    if not ready then if job then job.message = reason;FP.RefreshEnchantQueueUI() end;return false end
    -- Exactly one native enchant per hardware click. The quantity is a progress
    -- limit, not an automatic repeat loop on an equipment target.
    local item = Item:CreateFromItemGUID(row.guid)
    transaction:SetEnchantAllocation(item)
    local checked, why, current, currentTransaction, currentReagents = FP.EnchantQueueReadiness()
    if not checked or current.guid ~= row.guid or transaction ~= currentTransaction or
        materialSignature(transaction, currentReagents) ~= materialSignature(transaction, reagents) then
        job.message = why or "Selection changed. Review the target and click again.";FP.RefreshEnchantQueueUI();return false
    end
    job.started, job.quantity, job.signature = true, quantity, materialSignature(transaction, reagents)
    local replaceInClick = FP.db.settings.oneClickEnchants ~= false
    local pending = {at = GetTime(), guid = row.guid}
    job.pending = pending
    job.message = "Applying the enchant. Accept any replacement prompt in WoW."
    local ok, err = pcall(transaction.CraftEnchant, transaction, job.recipeID, 1)
    if not ok then
        job.pending, job.stopped = nil, true;FP.lastError = tostring(err)
        job.message = "The enchant did not start. Check the game message and reset the queue."
    elseif FP.enchantQueue == job and job.pending == pending and not job.stopped then
        rememberPopup(pending, popup())
        if replaceInClick then confirmReplacementInClick(job, pending, transaction) end
    end
    FP.RefreshEnchantQueueUI();return ok
end

function FP.ResetEnchantQueue()
    local job = FP.enchantQueue
    if not job or job.pending or FP.Call(UnitCastingInfo, "player") then return end
    job.started, job.stopped, job.signature, job.quantity, job.done, job.dirty = nil, nil, nil, nil, 0, true
    job.message = "Review the target and quantity. Click once for each enchant."
    FP.EnchantQueueTick()
end

function FP.CloseEnchantQueue()
    if FP.enchantQueueFrame then FP.enchantQueueFrame:Hide() end
end

function FP.EnchantQueueEvent(event, unit, cast, spellID, sentSpellID)
    local job = FP.enchantQueue
    if not job then return end
    if event == "GET_ITEM_INFO_RECEIVED" then
        if job.loadingIDs and job.loadingIDs[unit] then job.dirty = true end
    elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "ITEM_LOCK_CHANGED" or
        event == "TRADE_SKILL_LIST_UPDATE" or event == "SKILL_LINES_CHANGED" then job.dirty = true
    elseif event == "TRADE_SKILL_CLOSE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGING" or event == "PLAYER_REGEN_DISABLED" then
        job.stopped, job.message = true, "Queue paused. Reopen your recipe and reset to continue."
    end
    local pending = job.pending
    if not pending then return end
    if event == "UNIT_SPELLCAST_SENT" and unit == "player" and sentSpellID == job.recipeID and not pending.cast and
        spellID and not job.seenCasts[spellID] then
        pending.cast, job.seenCasts[spellID] = spellID, true
    elseif unit == "player" and spellID == job.recipeID then
        if event == "UNIT_SPELLCAST_START" and cast and (not pending.cast and not job.seenCasts[cast] or pending.cast == cast) then
            job.seenCasts[cast] = true
            pending.cast, pending.started, pending.at = cast, true, GetTime()
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" and pending.cast == cast and cast ~= nil then
            job.pending, job.done, job.dirty = nil, job.done + 1, true
            job.message = job.done >= job.quantity and "Requested quantity completed." or "Enchant completed. Click to apply the next enchant."
        elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and
            (pending.cast == cast or not pending.cast and not job.seenCasts[cast]) then
            if cast then job.seenCasts[cast] = true end
            job.pending, job.message = nil, "Enchant stopped. No completed application was counted; click to retry."
        end
    elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and unit == "ForeverProfit" then
        job.pending, job.stopped, job.message = nil, true, "The client blocked this enchant. Use the normal profession button."
    end
end

function FP.EnchantQueueTick()
    local job, frame = FP.enchantQueue, FP.enchantQueueFrame
    if not job or not frame or not frame:IsVisible() then return end
    if not job.dirty and GetTime() < (job.nextTick or 0) then return end
    job.nextTick = GetTime() + .2
    if not context(job) then job.stopped = true end
    if job.dirty then FP.ReadEnchantTargets();FP.RefreshEnchantQueueUI() end
    local pending = job.pending
    if pending then
        local prompt = popup()
        if prompt and not pending.started then rememberPopup(pending, prompt) end
        if FP.EnchantQueuePopup(pending) and not pending.started then pending.at = GetTime()
        elseif pending.popup and not FP.EnchantQueuePopup(pending) and not pending.started and not pending.accepted then
            job.pending, job.message = nil, "Confirmation cancelled. Click Enchant next when ready."
        elseif GetTime() - pending.at > (pending.started and 45 or 10) then
            job.pending, job.stopped = nil, true
            job.message = "No completed enchant was confirmed. Check your materials, then reset."
        end
    end
    local ready, reason = FP.EnchantQueueReadiness()
    if ready ~= job.displayReady or reason ~= job.displayReason or job.message ~= job.displayMessage then FP.RefreshEnchantQueueUI() end
end
