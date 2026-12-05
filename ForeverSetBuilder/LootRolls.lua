local _, B = ...

local function readable(...)
    return not canaccessallvalues or canaccessallvalues(...)
end

local function hasSuffix(name,suffix)
    return name and name:sub(-#suffix-1)==" "..suffix
end

-- The item count API groups random suffixes under the same item ID. For those
-- pieces compare the actual equipped and bag links against the planner's roll.
local function ownedCopies(id,suffix)
    if not suffix then return C_Item.GetItemCount(id,true) end
    local function matches(link)
        if not readable(link) or type(link)~="string" or tonumber(link:match("item:(%d+)"))~=id then return false end
        local name=link:match("|h%[(.-)%]|h")
        return hasSuffix(name,suffix)
    end
    local count=0
    for _,slot in ipairs(B.slots) do
        if matches(GetInventoryItemLink("player",slot)) then count=count+1 end
    end
    for bag=0,NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot=1,C_Container.GetContainerNumSlots(bag) do
            if matches(C_Container.GetContainerItemLink(bag,slot)) then count=count+1 end
        end
    end
    return count
end

local function missingPiece(id,name)
    local plan=B.currentLootPlan()
    if not plan then return false end
    local wanted,marked,suffix=0,0,nil
    for slot,row in pairs(plan.set) do
        if row.item.id==id then
            local target=row.roll and row.roll.name
            if not target or hasSuffix(name,target) then
                suffix=target
                wanted=wanted+1
                if plan.state.done and plan.state.done[B.gearKey(slot,row)] then marked=marked+1 end
            end
        end
    end
    if marked==wanted then return false end
    local owned=ownedCopies(id,suffix)
    return readable(owned) and owned and owned<wanted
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
    local id=tonumber(link:match("item:(%d+)"))
    local dropName=link:match("|h%[(.-)%]|h") or name
    display(frame,id and missingPiece(id,dropName),canNeed and frame.LootButtonContainer.NeedButton:IsEnabled())
end

function B.refreshLootRolls()
    for frame in pairs(active) do refresh(frame) end
end

local function onDisplay(frame)
    if not decorations[frame] then
        decorations[frame]={}
        frame:HookScript("OnHide",function()
            active[frame],waiting[frame]=nil,nil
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
events:SetScript("OnEvent",function(_,event)
    if event=="ADDON_LOADED" then install(); return end
    for frame in pairs(waiting) do refresh(frame) end
end)
