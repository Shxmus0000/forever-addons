local ids, checks = {}, 0
local function check(ok,reason)
    assert(ok,reason)
    checks=checks+1
end
local function context(class,level,side)
    return {class=class,bit=B.classBits[class],level=level,faction=side or "A",race=side=="H" and 2 or 1,
        dual=(level>=10 and class=="ROGUE") or (level>=20 and (class=="WARRIOR" or class=="HUNTER"))}
end

for _,item in ipairs(B.items) do
    check(not ids[item.id] and item.level<=60 and item.level>=1 and item.name~="","invalid catalog item")
    ids[item.id]=item
    if item.roll then check(#B.rolls[item.roll]>0,"empty suffix table for "..item.name) end
    if item.cls==2 and not item.review then check(item.stats.dps and B.itemSpeed[item.id],"missing base damage on "..item.name) end
    for _,id in ipairs(item.sources) do check(B.sources[id] and #B.sources[id].label>5,"missing source") end
end
check(ids[270227] and ids[279899] and ids[274445],"missing Forever gear")
check(not ids[288930] and not ids[22589] and not ids[21210],"out-of-phase equipment")
check(ids[880] and ids[809] and ids[13968] and ids[11684],"missing sourced equipment")
check(ids[273939].classes==64 and ids[273939].limit==708,"current Shaman raid craft")
check(ids[280904].classes==1 and ids[280904].setID==2102 and ids[280904].stats.str==29,"Warrior tier token")
check(B.sources[ids[278209].sources[1]].label:find("Hyjal Summit") and ids[278209].stats.power==94,"Hyjal raid drop")
local review=B.rankItems(context("MAGE",19),B.profiles.MAGE[1],"PvP")
local autoHead=B.buildSet(review,{})[1]
check(ids[281685].review and (not autoHead or not autoHead.item.review),"unverified helm cannot win automatically")
local pinned,locks=B.buildSet(review,{[1]=281685})
check(locks[1] and pinned[1].item.id==281685,"manual selection of an unverified helm")
for _,query in ipairs({"281685","  restored CLOTH helm "}) do
    local choices=B.browseOptions(review,1,{},1,nil,query)
    check(choices[1] and choices[1].item.id==281685,"find a manual item by name or ID")
end
check(not B.browseOptions(review,1,{},1,nil,"%[")[1],"literal search")
local paladin=context("PALADIN",60)
check(not B.canWear(ids[10503],paladin),"untrained profession")
paladin.skills[ids[10503].skill]=300
check(B.canWear(ids[10503],paladin),"trained profession")
check(not B.canWear({level=1,cls=4,slot=5,sub=4},context("PALADIN",39)),"early plate")
check(B.canWear({level=1,cls=4,slot=5,sub=4},context("PALADIN",40)),"plate at forty")
check(not B.canWear({level=1,cls=2,slot=17,sub=7},context("PRIEST",60)),"illegal weapon")
check(B.maskAllows(4294967373,2^32) and not B.maskAllows(4294967373,2^33),"Skyborne races")

local both = {label="Vendor",level=1}
local quest = {label="Quest",level=12,quest=100,choice=100}
local function row(id,score,inv,limit,sources)
    return {item={id=id,slot=inv,limit=limit,quality=2,ilvl=20},score=score,sources=sources or {both}}
end
local lists={}
for _,slot in ipairs(B.slots) do lists[slot]={} end
lists[16]={row(1,100,17), row(2,70,13)}
lists[17]={row(3,50,14)}
lists[11]={row(4,15,11,-4),row(5,9,11,-5)}
lists[12]=lists[11]
lists[1]={row(6,50,1,nil,{quest})}
lists[5]={row(7,60,5,nil,{quest}),row(8,10,5)}
local set,locked=B.buildSet(lists,{})
check(set[16].item.id==2 and set[17].item.id==3,"weapon pair comparison")
check(B.options(lists,16,locked)[1].item.id==2,"main-hand alternatives use pair scores")
check(set[11].item.id~=set[12].item.id and set[5].item.id==8,"unique ring and quest choice collision")
set,locked=B.buildSet(lists,{[12]=4,[16]=1,[5]=7})
check(set[11].item.id==5 and not set[17] and not set[1],"pinned items reserve conflicting slots")
check(#B.options(lists,17,locked)==0,"two-handed lock")
lists[5][1].sources={quest,both}
set=B.buildSet(lists,{})
check(set[5].source==both,"alternate eligible acquisition route")

-- Exercise every level, profile and activity against the shipped item tables.
local plans=0
for class,profiles in pairs(B.profiles) do
    for profileID,profile in ipairs(profiles) do
        for level=1,60 do
            for _,mode in ipairs({"PvE","PvP"}) do
                local ctx=context(class,level,level%2==0 and "H" or "A")
                ctx.legacy=level%6
                local rec=B.recommendation(class,level,mode,profileID,ctx.legacy)
                check(rec and rec.profileID==profileID and rec.plan.level==level,"incorrect automatic spec")
                ctx.statTalents=B.statTalentRanks(rec)
                local ranked=B.rankItems(ctx,profile,mode)
                local outfit,locks=B.buildSet(ranked,{})
                local limits = {}
                check(outfit[16]~=nil,"no main-hand option for "..class.." at "..level)
                for slot,pick in pairs(outfit) do
                    check(not pick.item.review and B.canWear(pick.item,ctx) and pick.source.level<=level,"unusable recommended item")
                    check(not pick.enchant or B.enchantAllowed(pick.enchant,pick.item,ctx),"illegal cached enchant")
                    check(not pick.source.faction or pick.source.faction==ctx.faction,"unobtainable faction")
                    check(not pick.item.limit or not limits[pick.item.limit],"two unique items")
                    if pick.item.limit then limits[pick.item.limit]=true end
                    if slot==17 then check(outfit[16].item.slot~=17,"two-hander plus off-hand") end
                    local opts=B.options(ranked,slot,locks)
                    check(#opts>=1 and #opts<=3,"option count")
                    for i=2,#opts do
                        local before,after=opts[i-1],opts[i]
                        local a=math.floor((before.pairScore or before.score)*100000+.5)
                        local b=math.floor((after.pairScore or after.score)*100000+.5)
                        check(a>=b,"unordered options")
                    end
                end
                plans=plans+1
            end
        end
    end
end

check(plans==3600,"expected all 30 profiles through level 60 in both activities")

-- Exercise native entry points, inactive talent reads and persisted user choices.
local active,groups,level=1,2,39
UnitLevel=function() return level end
UnitClass=function() return "Paladin","PALADIN",2 end
UnitRace=function() return "Skyborne","Skyborne",95 end
CanDualWield=function() return false end
GetNumSpecGroups=function() return groups end
C_SpecializationInfo={GetActiveSpecGroup=function() return active end,GetCombatConfigIDForSpecGroup=function(g) return 100+g end}
C_Traits={
    GetConfigInfo=function() return {treeIDs={9}} end,
    GetGroupDisplayInfoByTreeID=function() return {{groupID=70},{groupID=50},{groupID=80}} end,
    GetGroupCurrencyInfo=function(id)
        return {{traitNodeGroupID=50,currencyInfos={{spent=id==102 and 22 or 4}}},
            {traitNodeGroupID=70,currencyInfos={{spent=id==101 and 21 or 1}}}}
    end,
}
local function event(name) events.dispatch(nil,name) end
event("PLAYER_LOGIN")
ForeverSetBuilderDB.groups={[1]={mode="PvE",sets={},override=1},[2]={mode="PvE",sets={},override=2}}
SlashCmdList.FOREVERSETBUILDER()
local panel=ForeverSetBuilderFrame
Click(panel.wizard.steps[4])
check(panel:IsShown() and panel.spec:GetText():match("Holy") and panel.secondary:IsEnabled(),"primary on open")
local function card()
    for _,child in ipairs(panel.children) do if child.score and child.row and child:IsShown() then return child end end
end
do
    local native=GameTooltip
    local tip={IsForbidden=function() return false end,GetProcessingTooltipInfo=function() return {} end,Show=function() end}
    function tip:SetOwner(owner) self.owner=owner end
    function tip:GetOwner() return self.owner end
    function tip:GetItem() if not self.loading then return "Fixture",self.link end end
    function tip:SetText(name) self.lines={name} end
    function tip:AddLine(line) self.lines[#self.lines+1]=line end
    function tip:SetHyperlink(link)
        self.link,self.lines=link,{}
        MockSetBuilderItemPostCall(self,{id=tonumber(link:match("item:(%d+)")),hyperlink=link})
    end
    GameTooltip=tip
    local gear=card()
    for _,loading in ipairs({false,true}) do
        tip.loading=loading
        gear:GetScript("OnEnter")(gear)
        local count=0
        for _,line in ipairs(tip.lines) do
            if line:find("BIS Score:",1,true) then
                local plan=B.tooltipPlan()
                check(line==("BIS Score: %.1f - %s - %s - %d"):format(gear.row.score,plan.profile[1],plan.mode,plan.ctx.level),"gear tooltip matches displayed card")
                count=count+1
            end
        end
        check(count==1,"one score on cached and uncached planner card")
        check(not table.concat(tip.lines,"\n"):find(gear.row.source.label,1,true),"source is shown on Shift")
    end
    local oldShift=IsShiftKeyDown
    IsShiftKeyDown=function() return true end
    tip.loading=false
    gear:GetScript("OnEnter")(gear)
    check(table.concat(tip.lines,"\n"):find("Why this score",1,true),"Shift expands the planner explanation")
    IsShiftKeyDown=oldShift
    local original=gear.row
    local cloak
    for _,item in ipairs(B.items) do if item.id==8215 then cloak=item; break end end
    local power=B.bestRoll(cloak,{ap=1},{})
    check(power.name=="of Power" and power.bonusID==12733 and power.stats.ap==24,"Wild Leather Cloak of Power catalogue")
    gear.row={item=cloak,roll=power,source=original.source,sources=original.sources,score=24}
    for _,displayed in ipairs({"Wild Leather Cloak of Power","Wild Leather Cloak",""}) do
        function tip:GetItem() if displayed~="" then return displayed,self.link end end
        gear:GetScript("OnEnter")(gear)
        check(tip.link=="item:8215::::::::::::1:12733","native tooltip receives the specific Forever bonus")
        if displayed~="Wild Leather Cloak of Power" then
            check(table.concat(tip.lines,"\n"):find("Wild Leather Cloak of Power",1,true) and
                table.concat(tip.lines,"\n"):find("+24 Attack power",1,true),"base-only or uncached tooltip shows rolled stats")
        end
    end
    gear.row=original
    GameTooltip=native
end
Click(card())
if panel.enchantPicker:IsShown() then Click(panel.enchantPicker.rows[1]) end
local holy=ForeverSetBuilderDB.groups[1].sets["PALADIN/1/PvE"]
check(holy[1]~=nil,"pin through normal UI")
Click(panel.pvp)
check(not ForeverSetBuilderDB.groups[1].sets["PALADIN/1/PvP"][1],"separate purpose")
Click(panel.filter)
check(panel.filter:GetText()=="PvE sources","source filtering")
Click(panel.secondary)
check(panel.spec:GetText():match("Protection") and active==1,"inactive tank group")
check(B.tooltipPlan().profile==B.profiles.PALADIN[2],"tooltips follow edited group while planner is open")
Click(panel.pvp)
Click(card())
if panel.enchantPicker:IsShown() then Click(panel.enchantPicker.rows[1]) end
check(ForeverSetBuilderDB.groups[2].sets["PALADIN/2/PvP"][1] and holy[1],"distinct group pins")
Click(panel.primary)
Click(panel.pve)
check(panel.release:IsEnabled(),"pin restored")
Click(panel.release)
check(holy[1]==nil,"unpin")
Click(panel.spec)
local menu
for _,child in ipairs(panel.children) do if child.buttons then menu=child end end
Click(menu.buttons[4])
check(panel.spec:GetText():match("Retribution"),"manual specialization")
Click(panel.spec)
Click(menu.buttons[1])
active=2
event("ACTIVE_TALENT_GROUP_CHANGED")
check(panel.spec:GetText():match("Protection"),"follow real group changes")
level=40
event("PLAYER_LEVEL_UP")
check(panel.context:GetText():match("Level 40"),"refresh on level-up")
groups,active=1,1
event("PLAYER_TALENT_UPDATE")
check(not panel.secondary:IsEnabled(),"single spec")
SlashCmdList.FOREVERSETBUILDER()
Click(ForeverSetBuilderMinimapButton)
check(panel:IsShown(),"minimap entry point")
local pvp=B.scoreWeights(B.profiles.PALADIN[1],"PvP",40)
local pve=B.scoreWeights(B.profiles.PALADIN[1],"PvE",40)
check(pvp.freedom and not pve.freedom and pvp.sta>pve.sta,"PvP priorities")
local function has(ranked,id)
    for _,list in pairs(ranked) do for _,r in ipairs(list) do if r.item.id==id then return r end end end
end
local ctx=context("PALADIN",9)
local profile=B.profiles.PALADIN[1]
check(not has(B.rankItems(ctx,profile,"PvE"),279899),"quest minimum level")
ctx.level=10
check(has(B.rankItems(ctx,profile,"PvE"),279899),"available quest reward")
C_QuestLog={IsQuestFlaggedCompleted=function(q) return q==96395 end}
C_Item.GetItemCount=function() return 0 end
check(not has(B.rankItems(ctx,profile,"PvE"),279899),"spent reward choice")
C_Item.GetItemCount=function(id) return id==279899 and 1 or 0 end
check(has(B.rankItems(ctx,profile,"PvE"),279899),"owned reward remains eligible")
ctx.level=60
ctx.filter="PvP"
for _,list in pairs(B.rankItems(ctx,profile,"PvP")) do
    for _,row in ipairs(list) do check(row.sources[1].label:match("^PvP:"),"PvP vendor filter") end
end
ctx.filter="PvE"
local matched=false
for _,list in pairs(B.rankItems(ctx,profile,"PvE")) do
    for _,row in ipairs(list) do
        for _,s in ipairs(row.sources) do check(not s.label:match("^PvP:"),"PvE source filter") end
        if row.roll and row.roll.name then matched=true end
    end
end
check(matched,"best random suffix is identified")
print(("Passed %d assertions across %d full gear plans and UI interactions."):format(checks,plans))
