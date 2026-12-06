-- Drive the native character and load-on-demand inspect entry points.
do
local dispatch
for _,frame in ipairs(FRAMES) do
    if frame:IsEventRegistered("INSPECT_READY") and frame:IsEventRegistered("PLAYER_EQUIPMENT_CHANGED") then
        dispatch=frame:GetScript("OnEvent")
    end
end
assert(dispatch,"equipped score events registered")
local function event(name,...) dispatch(nil,name,...) end
local function label(parent)
    parent.SetMouseMotionEnabled=function(self,v) self.mouseMotion=v end
    local text=parent:CreateFontString()
    text.GetUnboundedStringWidth=text.GetStringWidth
    return text
end
local units={player={id="mine",class="ROGUE",level=19,gear={}},target={id="hunter",class="HUNTER",level=39,gear={}}}
UnitGUID=function(unit) return units[unit].id end
UnitClass=function(unit) return units[unit].class,units[unit].class end
UnitLevel=function(unit) return units[unit].level end
GetInventoryItemLink=function(unit,slot) return units[unit].gear[slot] end
GetInventoryItemID=function(unit,slot)
    local link=units[unit].gear[slot]
    return link and tonumber(link:match("item:(%d+)")) or units[unit].pending==slot and 1602 or nil
end
GetInventoryItemTexture=function(unit,slot) return GetInventoryItemID(unit,slot) and 100 end
Constants={TraitConsts={INSPECT_TRAIT_CONFIG_ID=-1}}
local valid=true
C_Traits={
    HasValidInspectData=function() return valid end,
    GetConfigInfo=function(id) return {treeIDs={id}} end,
    GetGroupDisplayInfoByTreeID=function() return {{groupID=1},{groupID=2},{groupID=3}} end,
    GetGroupCurrencyInfo=function(id) return {{traitNodeGroupID=id==-1 and 1 or 2,currencyInfos={{spent=10}}}} end,
    GetTreeNodes=function() return {700} end,
    GetNodeInfo=function(id) return {activeRank=id==-1 and 3 or 0,activeEntry={entryID=70}} end,
    GetEntryInfo=function() return {definitionID=7} end,
    GetDefinitionInfo=function() return {overrideName="Survivalist"} end,
}
C_SpecializationInfo={GetActiveSpecGroup=function() return 1 end,GetCombatConfigIDForSpecGroup=function() return 100 end}
ForeverSetBuilderDB={groups={{mode="PvP",target=60,override=3}}}
C_Timer.After=function(_,fn) fn() end
local items={}
for _,item in ipairs(B.items) do items[item.id]=item end
local function expected(unit,index,gear,ranks)
    local u=units[unit]
    local p=B.profiles[u.class][index]
    local mode=ForeverSetBuilderDB.groups[1].mode
    local w=B.scoreWeights(p,mode,u.level,{class=u.class,statTalents=ranks})
    local rows={}
    for slot,part in pairs(gear) do
        local item=items[part[1]]
        local points,detail=B.itemScore(item,slot,p,w,u.level,mode,part[2],u.class)
        rows[slot]={item=item,score=points+B.scoreStats(part[3],detail.weights)}
    end
    return ("BiS Score: %.1f"):format(B.setScore(rows,{weights=w,mode=mode}))
end
local function displayed(text)
    return TextOnly(text:GetText()):match("(BiS Score: .*)")
end
CharacterFrameLeftPaneHost=CreateFrame("Frame",nil,UIParent)
CharacterFrameLeftPaneHost:SetWidth(398)
PaperDollLevelInfo=CreateFrame("Frame",nil,CharacterFrameLeftPaneHost)
CharacterLevelText=label(PaperDollLevelInfo)
PaperDollFrame_SetLevel=function() CharacterLevelText:SetText("Level 19 Rogue") end
PaperDollFrame_SetLevel()
units.player.gear={[16]="item:1602",[15]="item:8215",[20]="item:1602"}
local base={[16]={1602},[15]={8215}}
event("PLAYER_LOGIN")
assert(displayed(CharacterLevelText)==expected("player",2,base),"active tree, real level, bare gear, no ideal rolls or bag")
PaperDollFrame_SetLevel()
assert(TextOnly(CharacterLevelText:GetText())=="Level 19 Rogue   "..expected("player",2,base),"native level refresh keeps one score")
units.player.gear[15]="item:8215:15:::::::::::1:12733"
local actual=B.linkRoll(items[8215],units.player.gear[15])
assert(actual)
base[15]={8215,{stats=actual[2]},{armor=8,sta=1}}
event("PLAYER_EQUIPMENT_CHANGED",15)
assert(displayed(CharacterLevelText)==expected("player",2,base),"worn suffix and applied enchant counted once")
-- Client-only gear and enhancements are valued from the actual stat difference.
local u=units.player
local profile=B.profiles.ROGUE[2]
local ctx={class=u.class,profile=profile,mode="PvP",level=u.level}
ctx.weights=B.scoreWeights(profile,ctx.mode,ctx.level,ctx)
local oldStats,oldInventoryType=C_Item.GetItemStats,C_Item.GetItemInventoryTypeByID
C_Item.GetItemInventoryTypeByID=function() return 16 end
C_Item.GetItemStats=function(link)
    return {ITEM_MOD_STAMINA_SHORT=link=="item:999998:9500:1" and 8 or link=="item:999998::1" and 6 or 3}
end
FACTS[999998]={name="Client-only cloak",class=4,subclass=1}
local unknown=B.equippedItemRow(999998,"item:999998:9500:1",15,ctx)
assert(math.abs(unknown.score-8*ctx.weights.sta)<.0001,"unknown enchant and gem counted once on uncatalogued gear")
local known=B.equippedItemRow(999998,"item:999998:15:1",15,ctx)
assert(math.abs(known.score-(7*ctx.weights.sta+8*ctx.weights.armor))<.0001,"known enchant and socket delta counted separately")
C_Item.GetItemStats,C_Item.GetItemInventoryTypeByID=oldStats,oldInventoryType
-- Compare a real multi-piece bonus with the planner’s complete-set calculation.
local pieces={}
for _,item in ipairs(B.items) do
    if item.setID and B.itemSets[item.setID] then
        local slots=B.inventorySlots[item.slot]
        local slot=slots and slots[1]
        if slot and slot~=20 then
            pieces[item.setID]=pieces[item.setID] or {}
            pieces[item.setID][slot]=item
        end
    end
end
local testedBonus=false
for _,group in pairs(pieces) do
    local gear,links={},{}
    local rows={}
    for slot,item in pairs(group) do gear[slot]={item.id};links[slot]="item:"..item.id;rows[slot]={item=item,score=0} end
    local w=B.scoreWeights(B.profiles.ROGUE[2],"PvP",19,{class="ROGUE"})
    local _,bonus=B.setScore(rows,{weights=w,mode="PvP"})
    if bonus>0 then
        units.player.gear=links
        event("PLAYER_EQUIPMENT_CHANGED")
        assert(displayed(CharacterLevelText)==expected("player",2,gear),"active set thresholds are included")
        testedBonus=true
        break
    end
end
assert(testedBonus)
InspectFrame=CreateFrame("Frame",nil,UIParent)
InspectPaperDollFrame=CreateFrame("Frame",nil,InspectFrame)
InspectPaperDollFrame:SetWidth(365)
InspectPaperDollFrame.LevelTextWrapper=CreateFrame("Frame",nil,InspectPaperDollFrame)
InspectLevelText=label(InspectPaperDollFrame.LevelTextWrapper)
InspectPaperDollFrame.SetLevel=function() InspectLevelText:SetText("Level 39 Hunter") end
InspectPaperDollFrame:SetLevel()
InspectFrame.unit="target"
units.target.gear={[15]="item:8215:15"}
local hunterGear={[15]={8215,nil,{armor=8,sta=1}}}
event("ADDON_LOADED","Blizzard_InspectUI")
assert(displayed(InspectLevelText)=="BiS Score: …","no number before this unit is ready")
event("INSPECT_READY","hunter")
assert(displayed(InspectLevelText)==expected("target",1,hunterGear,{Survivalist=3}),"inspected character's class, level and spent talents")
units.target.gear[17]=nil
units.target.pending=17
event("UNIT_INVENTORY_CHANGED","target")
assert(displayed(InspectLevelText)=="BiS Score: …","uncached slot never yields a partial total")
event("GET_ITEM_INFO_RECEIVED",1602,false)
assert(displayed(InspectLevelText)=="BiS Score: Unavailable","item cache failure does not publish a partial score")
units.target.gear[17]="item:1602"
hunterGear[17]={1602}
event("GET_ITEM_INFO_RECEIVED",1602)
assert(displayed(InspectLevelText)==expected("target",1,hunterGear,{Survivalist=3}),"data arrival completes inspected total")
ForeverSetBuilderDB.groups[1].mode="PvE"
B.refreshEquippedScores()
assert(displayed(InspectLevelText)==expected("target",1,hunterGear,{Survivalist=3}),"PvE/PvP setting refreshes both panels")
InspectFrame:Hide()
units.target={id="mage",class="MAGE",level=11,gear={}}
InspectFrame:Show()
InspectPaperDollFrame:SetLevel()
event("INSPECT_READY","hunter")
assert(displayed(InspectLevelText)=="BiS Score: …","late previous response cannot fill new inspect")
valid=false
event("INSPECT_READY","mage")
assert(displayed(InspectLevelText)=="BiS Score: 0.0","fully loaded empty character can score zero")
units.target.level=-1
InspectPaperDollFrame:SetLevel()
assert(displayed(InspectLevelText)=="BiS Score: Unavailable","unknown level is not scored as level one")
print("Passed equipped BiS header, applied gear, talent, set bonus and inspect lifecycle checks.")
end
