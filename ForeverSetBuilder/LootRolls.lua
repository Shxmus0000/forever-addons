local _, B = ...

local function readable(...)
    return not canaccessallvalues or canaccessallvalues(...)
end

local function matchesRoll(row,link,name)
    local roll=row.roll
    if not roll or not roll.name then return true end
    local option=B.linkRoll(row.item,link)
    if option then return option[3]==roll.bonusID end
    name=name or link:match("|h%[(.-)%]|h")
    if not name or name:sub(-#roll.name-1)~=" "..roll.name then return false end
    -- Two bonuses can have the same display name but different stats.
    for _,other in ipairs(B.rolls[row.item.roll] or {}) do
        if other[1]==roll.name and other[3]~=roll.bonusID then return false end
    end
    return true
end

-- The planner chooses one roll per item across all slots. Preserve slot order
-- so the first copy fills Ring 1 (or main hand) before the second.
local observed=setmetatable({},{__mode="k"})
local function targets(plan)
    if plan.lootTargets then return plan.lootTargets end
    local byID={}
    for _,slot in ipairs(B.slots) do
        local row=plan.set[slot]
        if row then
            local id=row.item.id
            local target=byID[id] or {row=row,keys={}}
            byID[id]=target
            target.keys[#target.keys+1]=B.gearKey(slot,row)
        end
    end
    plan.lootTargets=byID
    return byID
end

local function inventory(byID,identifyCopies)
    local counts,instances={},{}
    local scan=false
    for id,target in pairs(byID) do
        if identifyCopies and #target.keys>1 and ItemLocation and C_Item.GetItemGUID then
            instances[id]={}
            scan=true
        end
        if target.row.roll and target.row.roll.name then
            counts[id]=0
            scan=true
        else
            local n=C_Item.GetItemCount(id,true)
            if readable(n) then counts[id]=n end
        end
    end
    if scan then
        local function countLink(link,slot,bag)
            if not readable(link) or type(link)~="string" then return end
            local id=tonumber(link:match("item:(%d+)"))
            local target=byID[id]
            if target and matchesRoll(target.row,link) then
                if target.row.roll and target.row.roll.name then counts[id]=counts[id]+1 end
                if instances[id] then
                    local loc=bag and ItemLocation:CreateFromBagAndSlot(bag,slot) or ItemLocation:CreateFromEquipmentSlot(slot)
                    local guid=C_Item.GetItemGUID(loc)
                    if readable(guid) and guid then instances[id][guid]=true end
                end
            end
        end
        for _,slot in ipairs(B.slots) do
            if GetInventoryItemLink then countLink(GetInventoryItemLink("player",slot),slot) end
        end
        if C_Container then
            for bag=0,NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
                for slot=1,C_Container.GetContainerNumSlots(bag) do
                    countLink(C_Container.GetContainerItemLink(bag,slot),slot,bag)
                end
            end
        end
    end
    return counts,instances
end

local function markedCopies(state,target)
    local n=0
    for _,key in ipairs(target.keys) do
        if state.done and state.done[key] then n=n+1 end
    end
    return n
end

local function markCopies(state,target,amount)
    local n=markedCopies(state,target)
    if n>=amount then return end
    state.done=state.done or {}
    for _,key in ipairs(target.keys) do
        if not state.done[key] then
            state.done[key]=true
            n=n+1
            if n>=amount then break end
        end
    end
end

-- Remember individual copies for paired slots. Re-equipping a ring keeps its
-- GUID. Looting another ring after banking the first gives a different GUID.
local function rememberCopies(state,target,held)
    if not held or not next(held) then return end
    state.gearGUIDs=state.gearGUIDs or {}
    local saved=state.gearGUIDs
    for _,key in ipairs(target.keys) do
        if saved[key] then held[saved[key]]=nil end
    end
    for _,key in ipairs(target.keys) do
        local guid=next(held)
        if not guid then return end
        if not saved[key] and state.done and state.done[key] then
            saved[key],held[guid]=guid,nil
        end
    end
    for _,key in ipairs(target.keys) do
        local guid=next(held)
        if not guid then break end
        if not saved[key] or not (state.done and state.done[key]) then
            saved[key],held[guid]=guid,nil
            state.done=state.done or {}
            state.done[key]=true
        end
    end
end

function B.syncLootInventory(plan)
    if not plan then return end
    local byID=targets(plan)
    local counts,instances=inventory(byID,true)
    local state=plan.state
    local changed=false
    observed[state]=observed[state] or {}
    for id,target in pairs(byID) do
        local key=target.keys[1]
        local record=observed[state][key] or {}
        observed[state][key]=record
        local n=counts[id]
        local before=markedCopies(state,target)
        rememberCopies(state,target,instances[id])
        if n then
            if n>(record.owned or 0) then
                markCopies(state,target,n)
            end
            record.owned=n
        end
        if markedCopies(state,target)>before then changed=true end
    end
    return changed
end

local function lootTarget(link,name)
    if not readable(link) or type(link)~="string" then return end
    local plan=B.currentLootPlan()
    if not plan then return end
    local id=tonumber(link:match("item:(%d+)"))
    local target=targets(plan)[id]
    if target and matchesRoll(target.row,link,name) then return plan.state,target,id end
end

local function recordRoll(link,quantity,rollID)
    local state,target=lootTarget(link)
    if not state then return end
    observed[state]=observed[state] or {}
    local key=target.keys[1]
    local record=observed[state][key] or {}
    observed[state][key]=record
    if rollID then
        if rollID==record.lastRoll then return end
        local left=record.lastRoll and GetLootRollTimeLeft and GetLootRollTimeLeft(record.lastRoll)
        if not record.awards or not (readable(left) and left and left>0) then
            record.awards=markedCopies(state,target)
        end
        record.lastRoll=rollID
    else
        -- Inventory delivery and the win notification can arrive in either order.
        -- Count wins from the start of rolling, independently of bag updates.
        record.awards=(record.awards or 0)+quantity
        markCopies(state,target,record.awards)
        B.refreshAcquiredGear()
    end
end

local active,waiting={},{}
local decorations={}
local function display(frame,match,eligible)
    local art=decorations[frame]
    if not art.glow then
        if not match then return end
        local need=frame.LootButtonContainer.NeedButton
        local glow=need:CreateTexture(nil,"OVERLAY")
        glow:SetAtlas("lootroll-toast-icon-need-highlight")
        glow:SetAllPoints(need)
        local label=need:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
        label:SetPoint("BOTTOMLEFT",frame.Timer,"TOPLEFT",7,1)
        label:SetJustifyH("LEFT")
        label:SetIgnoreParentAlpha(true)
        art.glow,art.label=glow,label
    end
    art.glow:SetShown(match and eligible)
    art.label:SetShown(match)
    if match then
        art.label:SetText(eligible and "Roll Need • Selected set" or "Set item • Need unavailable")
    end
end

local function refresh(frame)
    local rollID=frame.rollID
    if not readable(rollID) or not rollID then
        waiting[frame]=nil
        display(frame,false)
        return
    end
    local link=GetLootRollItemLink(rollID)
    local _,name,_,_,_,canNeed=GetLootRollItemInfo(rollID)
    if not readable(link,name,canNeed) then
        waiting[frame]=nil
        display(frame,false)
        return
    end
    if not link or not name then
        waiting[frame]=true
        display(frame,false)
        return
    end
    waiting[frame]=nil
    if decorations[frame].rollID~=rollID then
        decorations[frame].rollID=rollID
        recordRoll(link,nil,rollID)
    end
    local dropName=link:match("|h%[(.-)%]|h") or name
    local state,target,id=lootTarget(link,dropName)
    local missing=false
    if target and markedCopies(state,target)<#target.keys then
        local owned=inventory({[id]=target})[id]
        missing=owned and owned<#target.keys
    end
    display(frame,missing,canNeed and frame.LootButtonContainer.NeedButton:IsEnabled())
end

function B.refreshLootRolls()
    for frame in pairs(active) do refresh(frame) end
end

local function onDisplay(frame)
    if not decorations[frame] then
        decorations[frame]={}
        frame:HookScript("OnHide",function()
            active[frame],waiting[frame]=nil,nil
            decorations[frame].rollID=nil
            display(frame,false)
        end)
    end
    active[frame]=true
    refresh(frame)
end

-- Both Blizzard's mouse roll popup and its recycled gamepad rows call this
-- after assigning their current roll ID and configuring the Need button.
local events=CreateFrame("Frame")
local function install()
    if not GroupLootFrame_SetupItemDisplay then return false end
    hooksecurefunc(_G,"GroupLootFrame_SetupItemDisplay",onDisplay)
    events:UnregisterEvent("ADDON_LOADED")
    -- A reload can restore an in-progress roll before the hook is installed.
    C_Timer.After(0,function()
        local function attach(frame)
            if frame.LootButtonContainer and frame:IsVisible() and not active[frame] then onDisplay(frame) end
        end
        for _,frame in pairs(GroupLootContainer and GroupLootContainer.rollFrames or {}) do attach(frame) end
        if GamepadGroupLootRollFrame and GamepadGroupLootRollFrame:IsVisible() then
            GamepadGroupLootRollFrame.ScrollBox:ForEachFrame(attach)
        end
    end)
    return true
end
if not install() then events:RegisterEvent("ADDON_LOADED") end
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("START_LOOT_ROLL")
events:RegisterEvent("LOOT_ITEM_ROLL_WON")
events:SetScript("OnEvent",function(_,event,arg,quantity,rollType)
    if event=="ADDON_LOADED" then install(); return end
    if event=="START_LOOT_ROLL" then
        if readable(arg) and arg then recordRoll(GetLootRollItemLink(arg),nil,arg) end
        return
    end
    if event=="LOOT_ITEM_ROLL_WON" then
        if readable(quantity,rollType) and quantity and quantity>0 and rollType~=3 then recordRoll(arg,quantity) end
        return
    end
    if readable(arg,quantity) and arg and quantity then
        local plan=B.currentLootPlan()
        if plan and targets(plan)[arg] and B.syncLootInventory(plan) then B.refreshAcquiredGear() end
    end
    for frame in pairs(waiting) do refresh(frame) end
end)
