local checks=0
local function check(value,message) assert(value,message);checks=checks+1 end
local function row(id,inv) return {item={id=id,slot=inv or 1,name="Preview item "..id}} end
local function has(model,id,hand)
    for _,entry in ipairs(model.tried) do if entry.id==id and entry.hand==hand then return true end end
    return false
end
local oldEquip,oldInventory=EquipItemByName,GetInventoryItemLink
EquipItemByName=function() error("preview must never equip real gear") end
ForeverSetBuilderDB={}
C_QuestLog=nil
UnitClass=function() return "Hunter","HUNTER",3 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitLevel=function() return 60 end
GetNumSpecGroups=function() return 2 end
CanDualWield=function() return true end
C_SpecializationInfo={GetActiveSpecGroup=function() return 1 end}
if ForeverSetBuilderFrame then ForeverSetBuilderFrame:Hide() end
SlashCmdList.FOREVERSETBUILDER("19")
local panel=ForeverSetBuilderFrame
local f=panel.preview
check(not f.model,"model is lazy until opened")
Click(panel.previewButton)
local model=f.model
check(f:IsVisible() and not panel.wizard:IsShown() and not panel.runWindow:IsShown(),"preview opens from setup")
check(model.unit=="player" and model.native and model.autoDress==false,"native player model without auto dressing")
check(not model.worn.oldEquipment,"equipped items cleared from planned preview")
check(f.ranged and has(model,f.info.set[18].item.id,"MAINHANDSLOT"),"Hunter starts with the planned bow")
check(not has(model,f.info.set[16].item.id,"MAINHANDSLOT"),"bow does not collide with melee")
Click(f.melee)
check(has(model,f.info.set[16].item.id,"MAINHANDSLOT"),"melee selection shows actual planned weapon")
check(not has(model,f.info.set[18].item.id,"MAINHANDSLOT"),"bow cleared in melee view")
local oldSet=f.info.set
Click(panel.pvp)
check(f.info==panel.runWindow.info and f.info.set~=oldSet and f.heading:GetText():find("PvP"),"live activity update")
Click(panel.secondary)
check(panel.planInfo.group==2 and f.info==panel.runWindow.info,"secondary plan updates preview")
Click(panel.primary)
Click(f.back)
local pinCard
for _,child in ipairs(panel.children) do
    if child.score and child.row and child:IsShown() then pinCard=child end
end
check(pinCard~=nil,"pin fixture available")
local pinned=pinCard.row.item.id
Click(pinCard)
if panel.enchantPicker:IsShown() then Click(panel.enchantPicker.rows[1]) end
Click(panel.previewButton)
check(has(model,pinned),"preview uses item pinned through gear UI")

local fixture={[1]=row(900001),[3]=row(900003),[16]=row(900016,13),[17]=row(900017,13),[18]=row(900018,15),
    [2]=row(900002,2),[11]=row(900011,11),[13]=row(900013,12)}
f.info={set=fixture,ctx={class="ROGUE",level=19},mode="PvP"}
f.render()
check(has(model,900016,"MAINHANDSLOT") and has(model,900017,"SECONDARYHANDSLOT"),"dual wield preserves both hands")
check(not has(model,900002) and not has(model,900011) and not has(model,900013),"nonvisual slots skipped")
fixture[16]=row(900026,17)
f.render()
check(has(model,900026,"MAINHANDSLOT") and not model.worn.SECONDARYHANDSLOT,"two-hand clears old off-hand")
fixture[1]=nil;f.render()
check(not model.worn[900001],"missing planned armor does not retain an old item")
fixture[18]=row(900028,28);f.ranged=true;f.render()
check(not f.range:IsEnabled() and not has(model,900028,"MAINHANDSLOT") and has(model,900026,"MAINHANDSLOT"),"relic falls back to melee")

local inventory={[1]="item:910001",[4]="item:910004",[19]="item:910019",[16]="item:910016",[17]="item:910017",[18]="item:910018"}
GetInventoryItemLink=function(unit,slot) check(unit=="player","equipped comparison uses player");return inventory[slot] end
FACTS[910001]={name="Equipped helm",loading=true}
local loads={}
local oldRequest=C_Item.RequestLoadItemDataByID
C_Item.RequestLoadItemDataByID=function(id) loads[id]=(loads[id] or 0)+1 end
Click(f.current)
check(not model.worn[900003] and has(model,910018,"MAINHANDSLOT"),"comparison clears planned armor and shows equipped ranged")
check(has(model,910004) and has(model,910019),"equipped shirt and tabard retained")
check(f.needsRetry and loads[910001]==1 and f.status:GetText():find("Loading"),"uncached equipped item requested")
f:GetScript("OnUpdate")(f,.3)
check(loads[910001]==1,"one item request per refresh")
FACTS[910001].loading=false
f:GetScript("OnUpdate")(f,.3)
check(has(model,910001) and not f.needsRetry and f.rows[1].name:GetText()=="Equipped helm","async item arrival updates appearance and label")
FACTS[910018]={equip="INVTYPE_RELIC",loading=true};f.render()
FACTS[910018].loading=false
f:GetScript("OnUpdate")(f,.3)
check(not f.range:IsEnabled() and has(model,910016,"MAINHANDSLOT") and has(model,910017,"SECONDARYHANDSLOT"),"equipped relic does not replace weapons")

Click(f.planned)
MODEL_TRY_RESULTS[900003]=3;f.render()
check(f.needsRetry,"native pending appearance retries")
MODEL_TRY_RESULTS[900003]=nil
f:GetScript("OnUpdate")(f,.3)
check(not f.needsRetry and has(model,900003),"appearance loaded after pending result")
MODEL_TRY_RESULTS[900003]=2;f.render()
check(not f.needsRetry and f.status:GetText():find("could not be displayed"),"unavailable appearance is reported")
MODEL_TRY_RESULTS[900003]=nil
MODEL_READY=false;f.render(true)
check(f.needsRetry,"wait for delayed player geometry")
MODEL_READY=true
model.worn={oldEquipment=true}
model:GetScript("OnModelLoaded")(model)
check(not model.worn.oldEquipment and has(model,900003),"model-loaded callback reapplies selected outfit")
MODEL_TRY_RESULTS[900003]=3;f.render()
for i=1,45 do f:GetScript("OnUpdate")(f,.25) end
check(f.retryTime>=10 and f.status:GetText():find("Click Retry"),"loading timeout is bounded and recoverable")
local attempts=model.unitCalls
MODEL_TRY_RESULTS[900003]=nil;Click(f.retry)
check(not f.needsRetry and model.unitCalls==attempts+1,"retry restarts model load")
local rotation=model.rotation
Click(f.right);check(model.rotation>rotation,"rotate right")
Click(f.left);check(math.abs(model.rotation-rotation)<.001,"rotate left")
for i=1,20 do Click(f.into) end
check(model.zoom==.9,"zoom in clamped")
for i=1,20 do Click(f.out) end
check(model.zoom==0,"zoom out clamped")
local oldCursor=GetCursorPosition
GetCursorPosition=function() return 100,100 end
model:GetScript("OnMouseDown")(model,"LeftButton")
GetCursorPosition=function() return 125,100 end
f:GetScript("OnUpdate")(f,.01)
check(model.rotation>rotation,"mouse drag rotates model")
model:GetScript("OnMouseUp")(model)
check(not f.dragX,"drag release")
model:GetScript("OnMouseWheel")(model,1)
check(model.zoom>.09,"wheel zoom")
Click(f.reset)
check(model.rotation==0 and model.zoom==0,"reset camera")
GetCursorPosition=oldCursor
Click(panel.runButton)
check(not f:IsShown() and panel.runWindow:IsShown(),"run planner closes preview")
Click(panel.previewButton)
check(f:IsShown() and not panel.runWindow:IsShown(),"preview closes run planner")
Click(panel.setup)
check(not f:IsShown() and panel.wizard:IsShown(),"setup closes preview")
Click(panel.previewButton);Click(f.back)
check(not f:IsShown() and not panel.wizard:IsShown(),"back returns to gear")
Click(panel.previewButton);Click(f.current);Click(f.back);Click(panel.previewButton)
check(not f.equipped,"Preview set always opens the plan after comparing equipped gear")
-- A late model callback must use the latest plan, not a prior loading outfit.
f.info={set={[1]=row(920001)},ctx={class="MAGE",level=19},mode="PvP"}
MODEL_TRY_RESULTS[920001]=3;f.render()
f.info={set={[1]=row(920002)},ctx={class="MAGE",level=29},mode="PvE"};f.render()
MODEL_TRY_RESULTS[920001]=nil;model:GetScript("OnModelLoaded")(model)
check(has(model,920002) and not has(model,920001),"late callback keeps latest plan")
for class in pairs(B.profiles) do
    f.info={set=fixture,ctx={class=class,level=19},mode="PvP"};f.render()
    check(model.unit=="player" and has(model,900003),"preview supports "..class)
end
Click(f.back)
Click(panel.previewButton);panel:Hide()
check(not f:IsShown() and not f.needsRetry,"closing main window stops preview")
model:GetScript("OnModelLoaded")(model) -- Must ignore late notifications while closed.
SlashCmdList.FOREVERSETBUILDER()
check(panel.wizard:IsShown() and not f:IsShown(),"reopen starts clean")
GetInventoryItemLink,EquipItemByName=oldInventory,oldEquip
C_Item.RequestLoadItemDataByID=oldRequest
print(("Passed %d preview assertions (hands, compare, cache, model loading, camera and UI flow)."):format(checks))
