local checks=0
local function check(ok,message) assert(ok,message); checks=checks+1 end
local function fire(event,...)
    for i=1,#FRAMES do
        local f=FRAMES[i]
        if f:IsEventRegistered(event) and f:GetScript("OnEvent") then f:GetScript("OnEvent")(f,event,...) end
    end
end

local active=1
UnitClass=function() return "Hunter","HUNTER",3 end
UnitLevel=function() return 60 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitFactionGroup=function() return "Alliance" end
GetNumSpecGroups=function() return 2 end
C_SpecializationInfo={GetActiveSpecGroup=function() return active end}
C_QuestLog=nil
local panel=ForeverSetBuilderFrame
if panel then panel:Hide() end
local counts,bags,equipment={},{},{}
C_Item.GetItemCount=function(id) return counts[id] or 0 end
GetInventoryItemLink=function(_,slot) return equipment[slot] end
C_Container=C_Container or {}
C_Container.GetContainerNumSlots=function(bag) return bag==0 and #bags or 0 end
C_Container.GetContainerItemLink=function(bag,slot) return bag==0 and bags[slot] or nil end
local ctx=B.targetContext(B.character(),19)
ctx.filter="All"
local otherBow
for _,row in ipairs(B.rankItems(ctx,B.profiles.HUNTER[1],"PvE")[18]) do
    if row.item.id~=6469 and not row.item.roll then otherBow=row.item.id; break end
end
check(otherBow,"second eligible bow for a distinct primary plan")
local function group(mode,bow)
    local key="HUNTER/1/"..mode.."/19"
    return {target=19,mode=mode,override=1,sets={[key]={[18]=bow}},plans={[key]={done={}}}}
end
ForeverSetBuilderDB={groups={group("PvE",otherBow),group("PvP",6469)},lootGroup=2,lootActiveGroup=1}
fire("PLAYER_ENTERING_WORLD")

local rolls={}
GetLootRollItemLink=function(id) return rolls[id].link end
GetLootRollItemInfo=function(id) return 1,rolls[id].name,1,3,false,rolls[id].need end
RollOnLoot=function() error("Set Builder must leave the roll to the player") end
local function roll(id,item,name,need)
    rolls[id]={link=("|Hitem:%d::::::::|h[%s]|h"):format(item,name),name=name,need=need}
end
GroupLootFrame_SetupItemDisplay=function(frame)
    frame.LootButtonContainer.NeedButton:SetEnabled(rolls[frame.rollID].need)
    return rolls[frame.rollID].name~=nil
end
local function rollFrame()
    local f=CreateFrame("Frame",nil,UIParent)
    f.Timer=CreateFrame("StatusBar",nil,f)
    f.LootButtonContainer=CreateFrame("Frame",nil,f)
    f.LootButtonContainer.NeedButton=CreateFrame("Button",nil,f.LootButtonContainer)
    return f
end
local function show(f,id)
    f.rollID=id; f:Show()
    return GroupLootFrame_SetupItemDisplay(f)
end
local function cue(f)
    local label,glow
    for _,r in ipairs(f.LootButtonContainer.NeedButton.children) do
        if r.kind=="FontString" and r:IsVisible() then label=r:GetText() end
        if r.kind=="Texture" and r:IsVisible() then glow=r.atlas end
    end
    return label,glow
end
local function highlighted(f)
    local label,glow=cue(f)
    return label=="Roll Need • Selected set" and glow=="lootroll-toast-icon-need-highlight"
end
local a,b=rollFrame(),rollFrame()
roll(1,6469,"Venomstrike",true); roll(2,otherBow,"Primary bow",true)
a.rollID,b.rollID=1,2
GroupLootContainer={rollFrames={a,CreateFrame("Frame",nil,UIParent)}}
GamepadGroupLootRollFrame=CreateFrame("Frame",nil,UIParent)
GamepadGroupLootRollFrame.ScrollBox={ForEachFrame=function(_,fn) fn(b) end}
fire("ADDON_LOADED","Blizzard_UIPanels_Game")
check(highlighted(a) and not cue(b),"attach to existing mouse and gamepad rolls when the UI loads")
local hooked=GroupLootFrame_SetupItemDisplay
fire("ADDON_LOADED","AnotherAddon")
check(hooked==GroupLootFrame_SetupItemDisplay,"install the native post-hook only once")
check(show(a,1) and highlighted(a),"closed planner restores the selected group's pinned weapon")
show(b,2)
check(not cue(b) and highlighted(a),"simultaneous rolls use their own item and only the selected plan")
fire("ACTIVE_TALENT_GROUP_CHANGED")
check(highlighted(a),"same active spec notification preserves the selected secondary plan")
active=2; fire("ACTIVE_TALENT_GROUP_CHANGED")
active=1; fire("ACTIVE_TALENT_GROUP_CHANGED")
check(highlighted(b) and not cue(a),"switch to the new active group's plan")
B.toggle(); panel=ForeverSetBuilderFrame; panel.wizard.setStep(4); Click(panel.secondary)
check(highlighted(a) and not cue(b),"planner selection refreshes pending rolls")
panel:Hide()
check(B.currentLootPlan().group==2,"selected group survives closing the planner")
counts[6469]=1; fire("BAG_UPDATE_DELAYED")
check(not cue(a),"one owned copy satisfies a one-slot target")
check(ForeverSetBuilderDB.groups[2].plans["HUNTER/1/PvP/19"].done["18/6469"],
    "direct loot marks the closed selected plan's persisted checklist")
counts[6469]=0
ForeverSetBuilderDB.groups[2].plans["HUNTER/1/PvP/19"].done["18/6469"]=true
B.refreshLootRolls()
check(not cue(a),"manual Acquired flag satisfies the target")

B.toggle(); panel.wizard.setStep(4); Click(panel.primary); Click(panel.savedButton)
panel.savedSets.name:SetText("Primary dungeon set"); Click(panel.savedSets.save)
Click(panel.savedSets.close); Click(panel.secondary); Click(panel.savedButton)
Click(panel.savedSets.load); panel:Hide()
check(B.currentLootPlan().group==1 and highlighted(b) and not cue(a),"loading a saved set replaces the loot targets")

local current=B.currentLootPlan
local row={item={id=90001},roll={name="of the Monkey"}}
local plan={set={[11]=row,[12]=row},state={done={}}}
B.currentLootPlan=function() return plan end
roll(3,90001,"Ring of the Monkey",true); roll(4,90001,"Ring of the Bear",true)
rolls[3].name="Ring" -- Some roll data arrives with only the base name.
show(a,3); show(b,4)
check(highlighted(a) and not cue(b),"match the selected suffix on a shared item ID")
bags[1]=rolls[4].link; equipment[11]=rolls[3].link
plan.state.done[B.gearKey(11,row)]=true
B.refreshLootRolls()
check(highlighted(a),"one owned and marked copy still leaves the second ring outstanding")
bags[2]=rolls[3].link; fire("BAG_UPDATE_DELAYED")
check(not cue(a),"two matching copies across bags and equipment satisfy both slots")
check(plan.state.done[B.gearKey(12,row)],"second looted ring checks off the second slot")
bags[2]=nil
plan.state.done[B.gearKey(12,row)]=false -- Undo an acquisition to track a replacement.
rolls[3].need=false; show(a,3)
local label,glow=cue(a)
check(label=="Set item • Need unavailable" and not glow and not a.LootButtonContainer.NeedButton:IsEnabled(),
    "ineligible roll is identified without highlighting or enabling Need")
rolls[3].need=true; rolls[3].link=nil; show(a,3)
check(not cue(a),"clear any stale cue while waiting for item data")
roll(3,90001,"Ring of the Monkey",true); fire("GET_ITEM_INFO_RECEIVED",90001,true)
check(highlighted(a),"late item data updates the same pending roll")
a:Hide(); show(a,4); fire("GET_ITEM_INFO_RECEIVED",90001,true)
check(not cue(a),"recycled roll frame cannot inherit a previous reminder")
a:Hide(); b:Hide()
local first,second=B.gearKey(11,row),B.gearKey(12,row)
bags,equipment={},{}
plan.state={done={}}
fire("BAG_UPDATE_DELAYED")
fire("START_LOOT_ROLL",3); fire("START_LOOT_ROLL",4)
fire("LOOT_ITEM_ROLL_WON",rolls[4].link,1,1)
fire("LOOT_ITEM_ROLL_WON",rolls[3].link,1,3)
check(not next(plan.state.done),"other variants and disenchant wins never mark a planned piece")
show(a,3)
fire("LOOT_ITEM_ROLL_WON",rolls[3].link,1,1)
check(plan.state.done[first] and not plan.state.done[second] and highlighted(a),"win marks one slot immediately and still prompts for a second")
bags[1]=rolls[3].link; fire("BAG_UPDATE_DELAYED"); fire("BAG_UPDATE_DELAYED")
check(plan.state.done[first] and not plan.state.done[second],"delivery of the winning item cannot fill a second slot")
fire("START_LOOT_ROLL",3); fire("LOOT_ITEM_ROLL_WON",rolls[3].link,1,2)
check(plan.state.done[second] and not cue(a),"second win completes the set before delivery")
plan.state={done={}}
bags={}; fire("BAG_UPDATE_DELAYED"); fire("START_LOOT_ROLL",3)
bags[1]=rolls[3].link; fire("BAG_UPDATE_DELAYED"); fire("LOOT_ITEM_ROLL_WON",rolls[3].link,1,1)
check(plan.state.done[first] and not plan.state.done[second],"bag delivery before the win notification is counted once")
bags[2]=rolls[3].link; fire("BAG_UPDATE_DELAYED")
check(plan.state.done[second],"a separate direct pickup completes the pair")
local oldTimeLeft=GetLootRollTimeLeft
GetLootRollTimeLeft=function() return 10000 end
plan.state={done={}}; bags={}; fire("BAG_UPDATE_DELAYED")
fire("START_LOOT_ROLL",3)
bags[1]=rolls[3].link; fire("BAG_UPDATE_DELAYED")
roll(5,90001,"Ring of the Monkey",true); fire("START_LOOT_ROLL",5)
fire("LOOT_ITEM_ROLL_WON",rolls[3].link,1,1)
check(not plan.state.done[second],"an overlapping roll starting between delivery and notification does not count the same award twice")
fire("LOOT_ITEM_ROLL_WON",rolls[5].link,1,1)
check(plan.state.done[second],"two simultaneous identical wins complete both slots")
GetLootRollTimeLeft=oldTimeLeft
local oldLocation,oldGUID=ItemLocation,C_Item.GetItemGUID
ItemLocation={CreateFromBagAndSlot=function(_,_,slot) return {bagSlot=slot} end,
    CreateFromEquipmentSlot=function(_,slot) return {equipment=slot} end}
local guid="first ring"
C_Item.GetItemGUID=function() return guid end
plan.state={done={[second]=true}}
bags={rolls[3].link}; fire("BAG_UPDATE_DELAYED")
check(not plan.state.done[first] and plan.state.gearGUIDs[second]==guid,"bind an owned copy to the already marked slot")
bags={}; equipment[11]=rolls[3].link; fire("PLAYER_EQUIPMENT_CHANGED")
check(not plan.state.done[first],"moving a known item between bags and equipment never consumes a second slot")
equipment={}; fire("BAG_UPDATE_DELAYED") -- first ring is banked
guid="second ring"
bags={rolls[3].link}; fire("BAG_UPDATE_DELAYED")
check(plan.state.done[first] and plan.state.gearGUIDs[first]==guid,"second distinct pickup counts with the first copy banked")
ItemLocation,C_Item.GetItemGUID=oldLocation,oldGUID
local cloak
for _,item in ipairs(B.items) do if item.id==8215 then cloak=item; break end end
local physician=B.linkRoll(cloak,"item:8215::::::::::::1:12748")
plan={set={[15]={item=cloak,roll={name=physician[1],stats=physician[2],bonusID=physician[3]}}},state={done={}}}
bags={"|Hitem:8215::::::::::::1:12749|h[Wild Leather Cloak of the Physician]|h"}
fire("BAG_UPDATE_DELAYED")
check(not next(plan.state.done),"identical suffix text with different stats cannot mark the target")
bags={"|Hitem:8215::::::::::::1:12748|h[Wild Leather Cloak]|h"}
fire("GET_ITEM_INFO_RECEIVED",8215,true)
check(plan.state.done[B.gearKey(15,plan.set[15])],"late inventory links confirm the exact suffix bonus even when the name is generic")
a:Hide()
B.currentLootPlan=current
print(("Passed %d selected-set loot roll checks."):format(checks))
