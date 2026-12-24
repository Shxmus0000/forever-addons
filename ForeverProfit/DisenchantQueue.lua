local _, FP = ...
local SPELL, TIMEOUT = 13262, 20

local function combat() return FP.Call(InCombatLockdown) end
local function visible() return FP.disenchantQueueFrame and FP.disenchantQueueFrame:IsVisible() end

-- Observe the same targeting change as Blizzard's bags. Never hook UseAction
-- or build the secure queue window inside a native action button's click.
local checkCursor, seenDisenchant
local function itemTarget()
    if not (FP.Call(SpellCanTargetItem) or FP.Call(SpellCanTargetItemID)) then return false, false end
    if C_Spell and C_Spell.GetTargetSpellID then
        local id = FP.Call(C_Spell.GetTargetSpellID)
        if issecretvalue and issecretvalue(id) then return true, false end
        return true, id == SPELL
    end
    return true, FP.Call(C_Spell and C_Spell.IsCurrentSpell or IsCurrentSpell, SPELL) == true
end

function FP.CanDisenchantNow()
    return FP.Call(IsPlayerSpell, SPELL) == true or FP.Call(IsSpellKnown, SPELL) == true or
        FP.Call(C_SpellBook and C_SpellBook.ContainsAnyDisenchantSpell) == true
end

local function readSlot(bag, slot)
    local info = FP.Call(C_Container and C_Container.GetContainerItemInfo, bag, slot)
    if not info then return end
    local location = ItemLocation and FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    local guid = location and FP.Call(C_Item and C_Item.GetItemGUID, location)
    local link = info.hyperlink or location and FP.Call(C_Item and C_Item.GetItemLink, location)
    if type(guid) ~= "string" or guid == "" or not link or not FP.Positive(info.itemID) or not FP.Positive(info.stackCount) then
        return nil, true, info.itemID
    end
    return {guid = guid, link = link, itemID = info.itemID, count = info.stackCount,
        bag = bag, slot = slot, locked = info.isLocked == true, key = FP.ItemKey(info.itemID, link)}
end

local function readBags()
    local rows, byGUID, complete, loadingIDs = {}, {}, true, {}
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        local slots = FP.Call(C_Container and C_Container.GetContainerNumSlots, bag)
        if not FP.Finite(slots) then complete = false else
            for slot = 1, slots do
                local row, loading, loadingID = readSlot(bag, slot)
                if loading then complete = false;if loadingID then loadingIDs[loadingID] = true end end
                if row then
                    byGUID[row.guid] = row
                    local eligible = FP.DisenchantEligibility(row.key, row.link)
                    if eligible then
                        row.name = FP.ItemName(row.itemID); rows[#rows + 1] = row
                    elseif eligible == nil then complete = false;loadingIDs[row.itemID] = true end
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    return rows, byGUID, complete, loadingIDs
end

-- The button's native secure OnClick is the only code which casts or targets.
-- In particular, clear target attributes too: the native handler can target an
-- existing spell cursor even when the button has no action type.
function FP.DisarmDisenchantButton()
    local button = FP.disenchantQueueFrame and FP.disenchantQueueFrame.cast
    if not button or combat() then return end
    for _, attribute in ipairs({"type", "spell", "target-bag", "target-slot", "target-item"}) do
        button:SetAttribute(attribute, nil)
    end
end

local function fail(job, message)
    job.pending, job.dirty, job.message = nil, true, message
    FP.DisarmDisenchantButton()
end

function FP.ReadDisenchantQueue()
    local job = FP.disenchantQueue
    if not job or not visible() or combat() then return end
    job.rows, job.byGUID, job.complete, job.loadingIDs = readBags()
    local pending = job.pending
    if pending and pending.success and pending.closed and job.complete then
        local remaining = job.byGUID[pending.target.guid]
        local delta = pending.target.count - (remaining and remaining.count or 0)
        if delta == 1 then
            local selected = job.selected[pending.target.guid]
            if selected then
                selected.remaining = selected.remaining - 1
                if selected.remaining <= 0 then job.selected[pending.target.guid] = nil end
            end
            job.done, job.pending = job.done + 1, nil
            job.message = "Loot collected. Click Disenchant next when ready."
        elseif delta ~= 0 then
            fail(job, "Bag quantities changed unexpectedly. Review your selection before continuing.")
        end
    end
    -- Selections belong to item GUIDs, not slots or names. Never select new mail
    -- or a replacement item because it happens to occupy an old bag slot.
    job.nextItem, job.remaining = nil, 0
    for guid, selected in pairs(job.selected) do
        local row = job.byGUID[guid]
        if row and row.link == selected.link and FP.DisenchantEligibility(row.key, row.link) == true then
            if not job.pending or job.pending.target.guid ~= guid then selected.remaining = math.min(selected.remaining, row.count) end
            job.remaining = job.remaining + selected.remaining
            if not job.nextItem or selected.order < job.selected[job.nextItem.guid].order then job.nextItem = row end
        elseif job.complete and not job.pending then
            job.selected[guid] = nil
        end
    end
    job.dirty = nil
end

local function selectRow(job, row)
    local current = readSlot(row.bag, row.slot)
    if not current or current.guid ~= row.guid or current.link ~= row.link then return false end
    job.sequence = job.sequence + 1
    job.selected[row.guid] = {remaining = math.min(current.count, row.count), link = current.link, order = job.sequence}
    return true
end

function FP.SelectDisenchantItem(row)
    local job = FP.disenchantQueue
    if not job or job.pending or not row or combat() then return end
    FP.DisarmDisenchantButton()
    if job.selected[row.guid] then job.selected[row.guid] = nil else
        if not selectRow(job, row) then
            job.message = "Your bags changed. Select the item again.";job.dirty = true;return
        end
    end
    job.dirty = true;job.message = "Selected items will be destroyed. One click disenchants one item."
    FP.DisenchantQueueTick()
end

local function selectBatch(all)
    local job, frame = FP.disenchantQueue, FP.disenchantQueueFrame
    if not job or not frame or not frame:IsVisible() or job.pending or combat() then return end
    FP.DisarmDisenchantButton()
    local changed, rows = false, job.rows or {}
    for i = 1, all and #rows or #frame.rows do
        local row = all and rows[i] or frame.rows[i].data
        if row and not job.selected[row.guid] and not selectRow(job, row) then changed = true end
    end
    job.dirty = true
    job.message = changed and "Some items moved. Review your selection before disenchanting." or
        (all and "All listed items selected." or "Visible items selected.") .. " Click once per disenchant."
    FP.DisenchantQueueTick()
end

function FP.SelectDisenchantPage() selectBatch(false) end
function FP.SelectAllDisenchantItems() selectBatch(true) end

function FP.ClearDisenchantQueue()
    local job = FP.disenchantQueue
    if not job or job.pending or combat() then return end
    FP.DisarmDisenchantButton()
    job.selected, job.dirty, job.message = {}, true, "Select the bag items you want to disenchant."
    FP.DisenchantQueueTick()
end

function FP.DisenchantQueueReadiness()
    local job = FP.disenchantQueue
    if not job or not visible() then return false end
    if combat() then return false, "Unavailable in combat" end
    if not FP.CanDisenchantNow() then return false, "This character needs Disenchant" end
    if job.pending then return false, job.pending.success and "Collecting loot..." or "Disenchanting..." end
    if not job.nextItem then return false, "Select an item" end
    if not job.complete then return false, "Loading bag item data..." end
    if job.nextItem.locked then return false, "Waiting for item unlock..." end
    if job.lootOpen or LootFrame and LootFrame:IsShown() or FP.Call(UnitCastingInfo, "player") or FP.Call(UnitChannelInfo, "player") then
        return false, "Finish the current action"
    end
    local itemCursor, disenchantCursor = itemTarget()
    if (itemCursor or FP.Call(SpellIsTargeting)) and not disenchantCursor then return false, "Finish the current action" end
    local cooldown = FP.Call(C_Spell and C_Spell.GetSpellCooldown, SPELL)
    if cooldown and FP.Positive(cooldown.duration) and
        (cooldown.startTime or 0) + cooldown.duration > GetTime() then return false, "Waiting for spell cooldown..." end
    return true, nil, disenchantCursor
end

function FP.DisenchantPreClick(button, mouse)
    FP.DisarmDisenchantButton()
    if mouse ~= "LeftButton" then return end
    local ready, _, disenchantCursor = FP.DisenchantQueueReadiness()
    if not ready then return end
    local job, shown = FP.disenchantQueue, FP.disenchantQueue.nextItem
    local row = readSlot(shown.bag, shown.slot)
    if not row or row.guid ~= shown.guid or row.link ~= shown.link or row.count ~= shown.count or row.locked or
        FP.DisenchantEligibility(row.key, row.link) ~= true then
        job.dirty, job.message = true, "Your bags changed. Review the next item and click again.";return
    end
    job.pending = {target = row, at = GetTime()}
    job.message = "Disenchanting the selected item. Waiting for the cast and loot."
    -- An existing Disenchant cursor can take the selected bag target through
    -- the secure handler on this click. Casting again would toggle it off.
    if not disenchantCursor then
        button:SetAttribute("type", "spell");button:SetAttribute("spell", SPELL)
    end
    button:SetAttribute("target-bag", row.bag);button:SetAttribute("target-slot", row.slot)
end

function FP.DisenchantPostClick()
    FP.DisarmDisenchantButton()
    FP.DisenchantQueueTick()
end

function FP.CloseDisenchantQueue()
    local f = FP.disenchantQueueFrame
    if not f then return end
    if combat() then
        f.closeAfterCombat = true;FP.Say("The disenchant window will close after combat.");return
    end
    f:Hide()
end

function FP.DisenchantQueueEvent(event, unit, cast, spell)
    if event == "CURRENT_SPELL_CAST_CHANGED" then
        checkCursor = not combat()
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        checkCursor, seenDisenchant = nil, nil
    end
    local job = FP.disenchantQueue
    if not job then return end
    if event == "PLAYER_REGEN_ENABLED" then
        if FP.disenchantQueueFrame.closeAfterCombat then
            FP.disenchantQueueFrame.closeAfterCombat = nil;FP.CloseDisenchantQueue();return
        end
        FP.DisarmDisenchantButton();job.dirty = true
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- The secure visibility driver hides the button during combat. Leave
        -- protected attributes alone until combat ends.
        job.dirty = true
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if job.loadingIDs and job.loadingIDs[unit] then job.dirty = true end
    elseif event == "BAG_UPDATE_DELAYED" or event == "ITEM_LOCK_CHANGED" or
        event == "SPELLS_CHANGED" or event == "SKILL_LINES_CHANGED" then job.dirty = true
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        job.lootOpen = true
        if job.pending then job.pending.lootSeen = true end
    elseif event == "LOOT_CLOSED" then
        job.lootOpen = nil
        if job.pending and job.pending.lootSeen then job.pending.closed = true;job.dirty = true end
    elseif unit == "player" and spell == SPELL and job.pending then
        local pending = job.pending
        if event == "UNIT_SPELLCAST_START" then
            pending.cast = cast
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" and (not pending.cast or pending.cast == cast) then
            pending.success, job.dirty = true, true
        elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and
            (not pending.cast or pending.cast == cast) then
            fail(job, "Disenchant did not finish. Check the game message, then click to try again.")
        end
    elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and unit == "ForeverProfit" and job.pending then
        fail(job, "The client blocked the action. Use the normal Disenchant spell for this item.")
    end
end

function FP.DisenchantQueueTick()
    if checkCursor then
        checkCursor = nil
        if combat() then return end
        local _, disenchant = itemTarget()
        local opening = disenchant and not seenDisenchant and not visible()
        seenDisenchant = disenchant
        if opening and FP.CanDisenchantNow() then FP.ShowDisenchantQueue(); return end
    end
    local job = FP.disenchantQueue
    if not job or not visible() or combat() then return end
    if job.pending and GetTime() - job.pending.at > TIMEOUT then
        fail(job, "No completed disenchant was confirmed. Check your bags and loot before trying again.")
    end
    if job.dirty then FP.ReadDisenchantQueue();FP.RefreshDisenchantQueueUI() end
    local ready, reason = FP.DisenchantQueueReadiness()
    if ready ~= job.displayReady or reason ~= job.displayReason then FP.RefreshDisenchantQueueUI() end
end
