local checks=0
local function check(value,message)
    assert(value,message)
    checks=checks+1
end
local active,level=1,60
UnitClass=function() return "Warrior","WARRIOR" end
UnitRace=function() return "Human","Human",1 end
UnitLevel=function() return level end
CanDualWield=function() return true end
C_SpecializationInfo={GetActiveSpecGroup=function() return active end}
ForeverSetBuilderDB={groups={[1]={mode="PvE",override=2,sets={}},[2]={mode="PvP",override=3,target=39,sets={}}}}
local catalog={}
for _,item in ipairs(B.items) do catalog[item.id]=item end
local context=B.tooltipPlan()
local loose=catalog[1602]
local function points(item,slot,roll)
    return B.planItemScore(item,slot,context.ctx,context.profile,context.weights,context.mode,roll,{})
end
local function expected(n) return ("%.1f pts"):format(n) end
local tip={lines={}}
function tip:AddLine(s) self.lines[#self.lines+1]=s end
function tip:IsForbidden() return self.forbidden end
function tip:IsShown() return true end
function tip:GetProcessingTooltipInfo() return self.info end
function tip:GetPrimaryTooltipData() return self.data end
function tip:GetItem() return nil,self.itemLink end
local function display(getter,data,args,append)
    tip.lines={}
    tip.info={getterName=getter,getterArgs=args,append=append}
    if not append then tip.data=data end
    MockSetBuilderItemPostCall(tip,data)
    return tip.lines[1] or ""
end
local main=expected(points(loose,16))
local off=expected(points(loose,17))
check(main~=off,"weapon fixture must distinguish hands")
for _,getter in ipairs({"GetBagItem","GetLootItem","GetMerchantItem","GetQuestItem","GetQuestLogItem",
    "GetMailItem","GetTradeTargetItem","GetRecipeResultItem","GetItemKey","GetItemByID","GetHyperlink"}) do
    local args=getter=="GetHyperlink" and {"item:1602"} or {}
    local line=display(getter,{id=1602},args)
    check(line:find(main,1,true) and line:find("Fury · PvE · Level 60",1,true),getter)
    check(#tip.lines==1,"one score per item")
end
check(display("GetInventoryItem",{id=1602},{"target",17}):find(off,1,true),"inspected off hand")
check(display("GetItemByID",{}, {1602}):find(main,1,true),"ID-only preview")
C_Item.GetItemLocation=function() return {IsEquipmentSlot=function() return true end,GetEquipmentSlot=function() return 17 end} end
check(display("GetItemByGUID",{id=1602,guid="equipped"},{}):find(off,1,true),"comparison tooltip uses its own equipped hand")
check(display("GetItemByID",{id=1602},{1602},true):find(main,1,true),"score appended item independently of primary tooltip")
tip.forbidden=true
check(display("GetItemByID",{id=1602},{})=="","forbidden tooltip")
tip.forbidden=false
local secret={}
canaccessallvalues=function(...) for i=1,select("#",...) do if select(i,...)==secret then return false end end return true end
check(display("GetItemByID",{id=secret},{})=="","restricted ID")
check(display("GetHyperlink",{id=1602},{"item:890"})=="","conflicting item identity")
canaccessallvalues=nil

local rolled=catalog[1608]
local options=B.rolls[rolled.roll]
local option=options[1]
local visible="|cffffffff|Hitem:1608::::::-101|h["..rolled.name.." "..option[1].."]|h|r"
check(display("GetHyperlink",{id=1608},{visible}):find(expected(points(rolled,16,{stats=option[2]})),1,true),"actual named roll")
local bestRoll=B.bestRoll(rolled,context.weights,{})
local generic=display("GetItemByID",{id=1608},{1608})
check(generic:find(expected(points(rolled,16,bestRoll)),1,true) and generic:find("Target ",1,true),"generic preview labels target roll")
local statLink
C_Item.GetItemStats=function(link)
    statLink=link
    if link=="item:1608" then return {ITEM_MOD_STRENGTH_SHORT=4} end
    if link=="item:1608::::::-123" then return {ITEM_MOD_STRENGTH_SHORT=7} end
end
local suffix=display("GetItemKey",{id=1608,hyperlink="item:1608"},{1608,47,-123})
local cloak=catalog[8215]
local power=B.linkRoll(cloak,"|Hitem:8215::::::::45:1489:::2:3524:12733::::|h[Wild Leather Cloak]|h")
check(power and power[1]=="of Power" and power[2].ap==24,"resolve actual Forever bonus among multiple IDs")
check(not B.linkRoll(cloak,"item:8215::::::::::::1:3524:12733"),"ignore fields beyond the declared bonus count")
local rolledCloak=display("GetHyperlink",{id=8215},{"item:8215::::::::::::1:12733"})
check(rolledCloak:find(expected(points(cloak,15,{stats=power[2]})),1,true),"score the exact cloak roll without a display name")
check(suffix:find(expected(points(rolled,16,{stats={str=3}})),1,true),"auction suffix overrides generic link and subtracts base stats")
check(display("GetHyperlink",{id=1608},{"item:1608:9999:123::::-123"}):find(expected(points(rolled,16,{stats={str=3}})),1,true),"applied enchant and gem excluded from plan enchant score")

local ready=false
C_Item.GetItemInventoryTypeByID=function(id) return id==99999 and 13 or 0 end
FACTS[99999]={name="Uncatalogued blade",level=55,requiredLevel=45,class=2,subclass=7}
C_Item.GetItemStats=function()
    if ready then return {ITEM_MOD_STRENGTH_SHORT=9,ITEM_MOD_DAMAGE_PER_SECOND_SHORT=20} end
end
local afterLoad
local originalItem=Item
Item={CreateFromItemID=function() return {IsItemDataCached=function() return ready end,
    ContinueOnItemLoad=function(_,cb) afterLoad=cb end} end}
function tip:RebuildFromTooltipInfo() self.rebuilt=(self.rebuilt or 0)+1; display("GetItemByID",self.data,{}) end
function tip:HasDataInstanceID(id) return self.data.dataInstanceID==id end
check(display("GetItemByID",{id=99999,dataInstanceID=111},{}):find("Item data unavailable",1,true),"loading tooltip")
local reagent=display("GetItemByID",{id=123456,dataInstanceID=222},{})
check(reagent:find("N/A",1,true),"consumable or material")
tip.lines={}
tip.info={getterName="GetToyByItemID",getterArgs={123456}}
MockSetBuilderToyPostCall(tip,{})
check(tip.lines[1]:find("N/A",1,true),"toy item tooltip")
afterLoad()
check(not tip.rebuilt,"delayed item load must not overwrite another tooltip")
display("GetItemByID",{id=99999,dataInstanceID=333},{})
ready=true
afterLoad()
local unknown={id=99999,slot=13,cls=2,sub=7,ilvl=55,level=45,stats={str=9,dps=20}}
check(tip.rebuilt==1 and tip.lines[1]:find(expected(points(unknown,16)),1,true) and tip.lines[1]:find("Stat estimate",1,true),"uncatalogued gear refreshes in place")
Item=originalItem
C_Item.GetItemLocation=nil

active=2
events.dispatch(nil,"ACTIVE_TALENT_GROUP_CHANGED")
check(display("GetBagItem",{id=1602},{}):find("Protection · PvP · Level 39",1,true),"closed UI follows saved active group")
level=19; active=1
events.dispatch(nil,"PLAYER_LEVEL_UP")
local outside=display("GetMerchantItem",{id=1602},{})
check(outside:find("Level 19",1,true) and outside:find("Outside plan",1,true),"future gear stays scored at current target")
-- The planner's own gear rows preserve the selected slot, even on an uncached native hyperlink.
local linesBefore=#tip.lines
B.addItemScore(tip,1602,nil,nil,{score=12.75})
check(#tip.lines==linesBefore+1 and tip.lines[#tip.lines]:find(expected(12.75),1,true),"planner row uses its displayed score")
ForeverSetBuilderDB=nil
events.dispatch(nil,"PLAYER_ENTERING_WORLD")
print(("Passed %d universal Set Builder tooltip checks."):format(checks))
