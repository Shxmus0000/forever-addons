local checks=0
local function check(ok,message) assert(ok,message); checks=checks+1 end
local function near(a,b,message) check(math.abs(a-b)<.0001,message) end
local items={}
for _,item in ipairs(B.items) do items[item.id]=item end
local function context(level,profession)
    return B.targetContext({class="HUNTER",bit=4,race=1,faction="A",level=19},level,profession)
end
local profile=B.profiles.HUNTER[1]
local ctx=context(19,202)
check(B.canWear(items[4385],ctx) and ctx.skills[202]==150,"planned Engineering includes Green Tinted Goggles")
check(not B.canWear(items[10503],ctx),"planned professions still obey the bracket cap")
local current=context(nil,202)
check(current.skills[202]==150 and not current.planning,"profession plan works when following current level")
check(items[4381] and next(items[4381].stats)==nil and #items[4381].effects==1,"effect-only trinket retained")
check(items[890] and items[890].level==19,"Twisted Chanter included at equip level")
C_QuestLog=nil
local lists=B.rankItems(ctx,profile,"PvP")
local function find(slot,id)
    for _,row in ipairs(lists[slot]) do if row.item.id==id then return row end end
end
local recomb=find(13,4381)
check(recomb and recomb.breakdown.effects>0,"use effect contributes without primary stats")
local staff=find(16,890)
check(staff and staff.sources[1].label:match("Buy:"),"world-drop staff has a purchase route")
near(staff.score,staff.breakdown.base+staff.breakdown.suffix+staff.breakdown.effects+staff.breakdown.enchant,"score breakdown reconciles")
local venom=find(18,6469)
check(venom and venom.breakdown.effects>0 and venom.breakdown.uncertain,"Venomstrike proc is explicitly estimated")
local w=B.scoreWeights(profile,"PvP",19)
local equipped=B.equipmentWeights(items[6469],18,profile,w,19,"HUNTER")
near(equipped.crit,w.crit,"percent stats use the same units for equipment and enchants")
check(find(16,20434).breakdown.effects>0,"hunter mana regeneration is not silently valued at zero")
local enchant={spell=1,name="Test hit",stats={hit=1}}
local original=B.enchants
B.enchants={enchant}
local one=B.enchantOptions(items[6469],18,ctx,profile,"PvP")[1]
near(one.score,B.scoreStats({hit=1},equipped),"identical hit on gear and enchant scores equally")
B.enchants=original
local feral=B.profiles.DRUID[2]
local fw=B.equipmentWeights(items[890],16,feral,B.scoreWeights(feral,"PvE",19),19,"DRUID")
near(B.scoreEffect({stats={weaponProc=10000}},fw,"PvE"),0,"weapon proc does not inflate feral")
local hw=B.equipmentWeights(items[890],16,profile,w,19,"HUNTER")
near(B.scoreEffect({stats={weaponProc=10000}},hw,"PvP"),0,"hunter stat-stick proc is not ranged damage")
local outfit,locks=B.buildSet(lists,{})
do
    local bow=items[20438]
    check(bow.stats.agi==2 and bow.stats.sta==3,"level 18 Alliance bow uses its own bracket's stats")
    check(items[20437].stats.agi==2 and items[19562].stats.sta==10,"Horde counterpart and higher bracket retain their own stats")
    local root=find(11,282283)
    check(root and root.item.level==1 and root.item.stats.sta==7 and root.breakdown.effects>0,"Malignant Root is an eligible Alliance reward")
    local source=root.sources[1]
    local p=B.questPickup(source,"A")
    check(source.faction=="A" and not source.quest and p[3]==1437 and p[1]=="Rethiel the Greenwarden","dialogue exchange has a Wetlands waypoint")
    local horde=context(19,202)
    horde.faction="H"
    for _,row in ipairs(B.rankItems(horde,profile,"PvP")[11]) do
        assert(row.item.id~=282283,"Horde cannot use the Alliance exchange")
    end
    local double=B.buildSet(lists,{[11]=282283,[12]=282283})
    check((double[11].item.id==282283)~=(double[12].item.id==282283),"a single turn-in cannot fill both ring slots")
    local row=B.selection(root,source)
    local info={ctx=ctx,mode="PvP",profile=profile,set={[11]=row},state={}}
    local snap=B.snapshotSet(info,"Exchange")
    local mat=snap.purchases["item:279537"]
    check(mat and mat.quantity==1 and mat.title=="Rotheap Innards" and not snap.purchases["item:282283"],"saved set shops for the tradable innards")
    info.state.done[B.gearKey(11,row)]=true
    check(not B.snapshotSet(info,"Owned").purchases["item:279537"],"acquired ring needs no further exchange")
    check(items[3235].stats.spi==-3 and items[1155].stats.dps==17.6786,"signed stats and caster weapon damage survive regeneration")
end
local fang=0
for _,row in pairs(outfit) do if row.item.setID==162 then fang=fang+1 end end
check(fang==4,"level19 PvP Hunter compares the four-piece Fang bundle")
local _,bonus=B.setScore(outfit,lists.context)
near(bonus,B.scoreStats({int=10,ap=10},lists.context.weights)+B.scoreEffect(
    {stats={reserveHealth=100,reserveMana=100},cooldown=300},lists.context.weights,"PvP"),
    "Fang bonuses counted once using the same stat conversions as gear")
local greedy=B.buildSet(lists,{},true)
check(B.setScore(outfit,lists.context)>B.setScore(greedy,lists.context),"bundle improves complete plan")
local pinned=B.buildSet(lists,{[16]=890})
check(pinned[16].item.id==890 and not pinned[17],"manual staff pin respected")
local again=B.buildSet(lists,{})
check(again[16].item.id==outfit[16].item.id,"previous pin does not affect fresh automatic score")
local options=B.planOptions(lists,10,locks,outfit)
check(options[1].item.id==outfit[10].item.id,"chosen bundle piece appears among recommended alternatives")
for _,row in ipairs(options) do
    local alternative=B.buildSet(lists,{[10]=row.item.id})
    near(row.planDelta,B.setScore(alternative,lists.context)-B.setScore(outfit,lists.context),"alternative delta is complete-plan change")
end
local seen=false
for page=1,100 do
    local rows,_,pages=B.browseOptions(lists,16,{},page)
    for _,row in ipairs(rows) do if row.item.id==890 then seen=true end end
    if page>=pages then break end
end
check(seen,"non-top-three staff remains reachable in Browse all")
local purchase=B.runPlan({[16]=B.selection(staff,staff.sources[1])},ctx,profile,"PvP",{})
local cost
for _,entry in ipairs(purchase.shopping) do if entry.key=="item:890" then cost=entry end end
check(cost and cost.editable and cost.priceLabel=="Price unknown","BoE item enters the shopping budget without an invented price")
check(B.recipes[4381] and #B.recipes[4381].mats>0,"restored Engineering trinket has crafting materials")

-- Independent tiny fixture: all three individually weaker pieces must be explored together.
local data=B.itemSets[999999]
B.itemSets[999999]={name="Fixture",bonuses={{count=3,stats={agi=9}}}}
local synthetic=setmetatable({}, {__index={context={weights={agi=1,hp=0,mana=0},mode="PvP"}}})
local route={label="Vendor",level=1}
for _,slot in ipairs(B.slots) do synthetic[slot]={} end
for _,slot in ipairs({1,5,6}) do
    synthetic[slot]={{item={id=slot,slot=slot,quality=1,ilvl=1},score=10,sources={route}},
        {item={id=slot+100,slot=slot,quality=1,ilvl=1,setID=999999},score=8,sources={route}}}
end
local bundle=B.buildSet(synthetic,{})
near(B.setScore(bundle,synthetic.context),33,"search crosses three-piece breakpoint")
local fixed=B.buildSet(synthetic,{[5]=5})
check(fixed[5].item.id==5,"bundle search keeps pins")
near(B.setScore(fixed,synthetic.context),30,"broken bonus no longer inflates partial set")
local duplicate={[11]={item={id=101,setID=999999},score=8},[12]={item={id=101,setID=999999},score=8},[1]={item={id=105,setID=999999},score=8}}
near(B.setScore(duplicate,synthetic.context),24,"duplicate copy never counts as two distinct set pieces")
B.itemSets[999999]=data
synthetic[13]={{item={id=999,slot=12,quality=2,ilvl=10,effect=1},score=0,sources={route}}}
local noUtility=B.buildSet(synthetic,{},true)
check(not noUtility[13],"unknown zero-point utility is not presented as an automatic best pick")
check(B.browseOptions(synthetic,13,{},1)[1].item.id==999,"unmodeled utility remains browseable")

-- The level-step profession setting and pin reset are usable through actual controls.
local panel=ForeverSetBuilderFrame
panel:Hide()
ForeverSetBuilderDB={}
UnitClass=function() return "Hunter","HUNTER",3 end
UnitRace=function() return "Human","Human",1 end
UnitLevel=function() return 19 end
SlashCmdList.FOREVERSETBUILDER("19")
Click(panel.wizard.activity.pvp)
Click(panel.wizard.steps[2])
Click(panel.wizard.level.profession)
check(panel.planInfo.ctx.skills[202]==150,"Engineering reachable in step 2")
check(panel.wizard.level.professionNote:GetText():match("150"),"planned cap explained")
Click(panel.wizard.steps[4])
check(panel.explanation:GetText():match("set bonuses"),"complete-plan score displayed")
Click(panel.browse)
check(panel.explanation:GetText():match("All eligible items"),"browse mode explained")
check(panel.itemSearch:IsShown(),"slot search visible in browse mode")
panel.itemSearch:SetText("impossible[slot")
panel.itemSearch:GetScript("OnTextChanged")(panel.itemSearch,true)
check(panel.empty:GetText():find("No matching item",1,true),"search uses literal typed text")
panel.itemSearch:GetScript("OnEscapePressed")(panel.itemSearch)
check(panel.itemSearch:GetText()=="","escape clears search")
Click(panel.browse)
check(not panel.itemSearch:IsShown(),"search hidden for recommendations")
local prefs=ForeverSetBuilderDB.groups[panel.planInfo.group]
local key="HUNTER/"..panel.planInfo.recommendation.profileID.."/PvP/19"
prefs.sets[key][16]=890
Click(panel.pvp)
Click(panel.reset)
check(next(prefs.sets[key])==nil,"Reset picks clears pins in current plan")
print(("Passed %d effect, set-bonus, source and profession regressions."):format(checks))
