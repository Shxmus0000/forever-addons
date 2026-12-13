local checks=0
local function check(value,message)
    assert(value,message)
    checks=checks+1
end
local allowed={
    HUNTER={0,1,2,3,6,7,8,10,13,15,18}, WARRIOR={0,1,2,3,4,5,6,7,8,10,13,15,16,18},
    PALADIN={0,1,4,5,6,7,8}, ROGUE={0,2,3,4,7,13,15,16,18}, DRUID={4,5,6,10,13,15},
    SHAMAN={0,1,4,5,10,13,15}, PRIEST={4,10,15,19}, MAGE={7,10,15,19}, WARLOCK={7,10,15,19},
}
local armor={WARRIOR=4,PALADIN=4,HUNTER=3,SHAMAN=3,DRUID=2,ROGUE=2,PRIEST=1,MAGE=1,WARLOCK=1}
local weapons={}
for class,list in pairs(allowed) do
    weapons[class]={}
    for _,sub in ipairs(list) do weapons[class][sub]=true end
end
local ranged={ [2]=true,[3]=true,[18]=true }
C_QuestLog=nil
for class,profiles in pairs(B.profiles) do
    for _,level in ipairs({1,19,20,39,40,60}) do
        local ctx=B.targetContext({class=class,bit=B.classBits[class],race=1,faction="A",level=60},level)
        for _,profile in ipairs(profiles) do
            local lists=B.rankItems(ctx,profile,"PvP")
            local set=B.buildSet(lists,{})
            for slot,list in pairs(lists) do
                for _,row in ipairs(list) do
                    local item=row.item
                    if item.cls==2 then
                        check(weapons[class][item.sub or 0],"wrong weapon proficiency")
                        if class=="HUNTER" and slot==18 then check(ranged[item.sub],"hunter ranged restriction") end
                        if slot==16 and profile[4]=="two" then check(item.slot==17,"two-handed build weapon") end
                        if slot==17 then check(ctx.dual and item.slot~=17 and item.slot~=21,"off-hand weapon eligibility") end
                    elseif item.cls==11 then
                        check(class=="HUNTER" and slot==B.ammoBagSlot,"hunter ammo bag eligibility")
                    elseif item.slot==28 then
                        check(({[7]="PALADIN",[8]="DRUID",[9]="SHAMAN"})[item.sub]==class,"wrong class relic")
                    elseif item.slot==14 then
                        check(class=="WARRIOR" or class=="PALADIN" or class=="SHAMAN","wrong shield user")
                    elseif item.slot~=16 then
                        local cap=armor[class]
                        if cap>=3 and level<40 then cap=cap-1 end
                        check((item.sub or 0)<=cap,"wrong armor proficiency")
                    end
                    check(item.level<=level and row.sources[1].level<=level,"future equipment")
                    if row.enchant then check(B.enchantAllowed(row.enchant,item,ctx),"ineligible enchant") end
                end
            end
            if set[16] and set[16].item.slot==17 then check(not set[17],"two-hand and off-hand collision") end
        end
    end
end
-- Existing saved throwing-weapon pins must fail eligibility and fall back to a bow.
local hunter=B.targetContext({class="HUNTER",bit=4,race=8,faction="A",level=60},19)
local thrown
for _,item in ipairs(B.items) do if item.sub==16 and item.level<=19 then thrown=item.id;break end end
check(thrown~=nil,"thrown regression fixture")
for _,profile in ipairs(B.profiles.HUNTER) do
    local lists=B.rankItems(hunter,profile,"PvP")
    local set=B.buildSet(lists,{[18]=thrown})
    check(set[18] and ranged[set[18].item.sub],"old throwing pin migration")
    for _,row in ipairs(B.options(lists,18,{})) do check(ranged[row.item.sub],"ranged alternatives") end
end
-- Branch the same plan through all three Hunter ranged weapon proficiencies.
local ammoSlot=B.ammoBagSlot
local bm=B.profiles.HUNTER[1]
local bags=B.rankItems(hunter,bm,"PvP")
local weaponsBySub={}
for _,row in ipairs(bags[18]) do weaponsBySub[row.item.sub]=row.item.id end
for sub,weapon in pairs(weaponsBySub) do
    local gun=sub==3
    local pins={[18]=weapon,[ammoSlot]=gun and 3605 or 3604}
    local set,locked=B.buildSet(bags,pins)
    local bag=set[ammoSlot]
    check(bag.item.id==(gun and 3604 or 3605) and not locked[ammoSlot],"replace incompatible ammo pin")
    check(bag.source.quest==58 and bag.source.level==18 and not bag.enchant,"Night Watch acquisition and eligibility")
    check(bag.item.stats.rangedHaste==11 and bag.item.capacity==12,"Night Watch speed and capacity")
    for _,row in ipairs(B.planOptions(bags,ammoSlot,locked,set)) do
        check(row.item.sub==bag.item.sub,"compatible recommended ammo")
    end
    local _,_,pages=B.browseOptions(bags,ammoSlot,locked,1,set)
    for page=1,pages do
        local rows=B.browseOptions(bags,ammoSlot,locked,page,set)
        for _,row in ipairs(rows) do check(row.item.sub==bag.item.sub,"compatible browsable ammo") end
    end
end
check(weaponsBySub[2] and weaponsBySub[3] and weaponsBySub[18],"bow, gun and crossbow fixtures")
local horde=B.targetContext({class="HUNTER",bit=4,race=2,faction="H",level=19},19)
local other=B.rankItems(horde,bm,"PvP")
local set=B.buildSet(other,{})
local bag=set[ammoSlot]
check(bag.source.quest~=58 and bag.item.stats.rangedHaste==10,"Horde cannot obtain the Night Watch rewards")
for _,row in ipairs(other[ammoSlot]) do
    if row.item.sub==bag.item.sub and row.score==bag.score then
        check(row.item.capacity<=bag.item.capacity,"largest compatible bag wins at equal speed")
    end
end
local set,locked=B.buildSet(bags,{[ammoSlot]=3605,[18]=weaponsBySub[2]})
check(locked[ammoSlot] and locked[ammoSlot].item.id==3605,"compatible bag pin persists")
local gunFound=false
local _,_,weaponPages=B.browseOptions(bags,18,locked,1,set)
for page=1,weaponPages do
    for _,row in ipairs(B.browseOptions(bags,18,locked,page,set)) do
        if row.item.sub==3 then gunFound=true end
    end
end
check(gunFound,"quiver pin leaves guns available")
local snapshot=B.snapshotSet({set=set,ctx=hunter,profile=bm,mode="PvP",state={}},"Hunter bag test")
local savedBag=false
for _,entry in ipairs(snapshot.pieces) do if entry.slot==ammoSlot and entry.id==3605 then savedBag=true end end
check(savedBag and not snapshot.purchases[B.priceKey(3605)],"save quest quiver without an auction purchase")
local venomstrike
for _,item in ipairs(B.items) do if item.id==6469 then venomstrike=item;break end end
for _,profile in ipairs(B.profiles.HUNTER) do
    local enchants=B.enchantOptions(venomstrike,18,hunter,profile,"PvP")
    check(enchants[1] and enchants[1].enchant.name=="Accurate Scope","every hunter role values a legal scope")
end
-- Weapon DPS and weapon-hit procs must not inflate a feral stat stick.
local originalItems=B.items
local druid=B.targetContext({class="DRUID",bit=1024,race=8,faction="A",level=60},60)
local stick
for _,item in ipairs(B.items) do
    if item.cls==2 and item.sub==10 and B.canWear(item,druid) and not item.roll and not item.review then stick=item;break end
end
local baseline={}
for key,value in pairs(stick) do baseline[key]=value end
baseline.stats={agi=10,dps=1}
B.items={baseline}
for _,id in ipairs({2,4}) do
    local profile=B.profiles.DRUID[id]
    local first=B.rankItems(druid,profile,"PvE")[16][1]
    baseline.stats.dps=999
    local second=B.rankItems(druid,profile,"PvE")[16][1]
    check(first and second and first.score==second.score,"feral ignores weapon DPS")
    baseline.stats.dps=1
    local weights=B.weights(profile,"PvE")
    check(not weights.extraSwing and not weights.swingHaste,"feral ignores weapon swing procs")
    for _,option in ipairs(B.enchantOptions(stick,16,druid,profile,"PvE")) do
        local stats=option.enchant.stats
        check(not stats.procStr and not stats.fireProc and not stats.damage,"feral rejects weapon damage/proc enchants")
    end
end
B.items=originalItems
local builds,allocations=0,0
for class,data in pairs(B.TalentData.classes) do
    for _,build in ipairs(data.builds) do
        local plan=assert(B.TalentPlan(class,build.id))
        local ranks,totals={},{0,0,0}
        check(#plan.sequence==51,"complete talent route")
        for _,t in ipairs(plan.sequence) do
            check(totals[t[3]+1]>=t[5],"talent tier prerequisite")
            check(not t[6] or (ranks[t[6]] or 0)>=t[7],"talent dependency")
            ranks[t[1]]=(ranks[t[1]] or 0)+1
            totals[t[3]+1]=totals[t[3]+1]+1
            check(ranks[t[1]]<=t[4],"talent max rank")
        end
        builds=builds+1
    end
    for level=1,60 do
        for _,mode in ipairs({"PvE","PvP"}) do
            for legacy=0,5 do
                local rec=assert(B.recommendation(class,level,mode,nil,legacy))
                check(rec.points==math.max(0,math.min(51,level-9+legacy)),"level and Legacy points")
                check(rec.totals[1]+rec.totals[2]+rec.totals[3]==rec.points,"allocated point total")
                check(#B.talentRows(rec,true)==rec.points,"point-by-point display")
                allocations=allocations+1
            end
        end
    end
    for id in ipairs(B.profiles[class]) do
        check(B.recommendation(class,19,"PvE",id)~=nil,"role override has talents")
    end
end

ForeverSetBuilderDB={}
UnitClass=function() return "Hunter","HUNTER",3 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitLevel=function() return 60 end
GetNumSpecGroups=function() return 2 end
local panel=ForeverSetBuilderFrame
panel:Hide()
SlashCmdList.FOREVERSETBUILDER()
local wizard=panel.wizard
check(wizard:IsShown() and wizard.step==1 and wizard.activity:IsVisible(),"start with activity")
Click(wizard.activity.pvp)
Click(wizard.continue)
check(wizard.step==2 and wizard.level:IsVisible(),"level step")
Click(wizard.level.buttons[19])
Click(wizard.continue)
check(wizard.step==3 and wizard.talents:IsVisible(),"talent step")
check(wizard.talents.rows[1]:GetRect()~=nil,"talent rows have a visible layout")
check(panel.planInfo.recommendation.profileID==1 and panel.planInfo.recommendation.points==10,"automatic hunter recommendation")
local guide=B.guideFrame
check(wizard.talents==guide and guide.rows[2].entry.icon,"Talents goes directly to the illustrated guide")
Click(guide.talentControls.view)
check(guide.rows[2].entry.title:match("Point 1"),"target allocation shows first point")
for i=1,5 do Click(wizard.talents.legacy) end
check(panel.planInfo.recommendation.points==15,"Legacy points through UI")
Click(guide.talentControls.view)
check(not guide.talentOrder and wizard.talents.rows[2].rank:GetText():find("/"),"rank allocation view")
Click(wizard.continue)
check(not wizard:IsShown() and panel.spec:GetText():match("Beast Mastery"),"gear follows recommended spec")
for _,r in ipairs(panel.runWindow.info.set and {panel.runWindow.info.set[18]} or {}) do
    check(ranged[r.item.sub],"guided gear has a hunter weapon")
end
local plannedBag=panel.runWindow.info.set[B.ammoBagSlot]
local bagButton,previousButton
for _,button in ipairs(panel.children) do
    if button.item and button.row then
        if button.row==plannedBag then bagButton=button end
        for slot,pick in pairs(panel.runWindow.info.set) do
            if button.row==pick and panel.slot:GetText()==B.slotName[slot] then previousButton=button end
        end
    end
end
check(bagButton and bagButton:IsVisible(),"hunter has a visible ammo bag row")
local getLink,getInstant=GetInventoryItemLink,C_Item.GetItemInfoInstant
GetInventoryItemLink=function(_,index)
    if index==20 then return "item:4496" end
    if index==22 then return "item:5439" end
end
C_Item.GetItemInfoInstant=function(link) return nil,nil,nil,nil,nil,link=="item:5439" and 11 or 1 end
Click(bagButton)
check(panel.slot:GetText()=="Ammo bag" and panel.equippedButton.link=="item:5439","ammo bag equipped in the third bag slot")
local details=false
for _,card in ipairs(panel.children) do
    if card.enchant and card.row and card.row.item==plannedBag.item then
        details=card.enchant:GetText()==B.ammoBagDetails(plannedBag.item)
    end
end
check(details,"ammo bag card shows speed, capacity and ammunition type")
GetInventoryItemLink,C_Item.GetItemInfoInstant=getLink,getInstant
Click(previousButton)
Click(panel.setup)
Click(wizard.steps[3])
Click(wizard.talents.role)
check(panel.planInfo.pref.override==2 and panel.spec:GetText():match("Marksmanship"),"manual spec updates gear")
Click(wizard.group)
check(panel.planInfo.group==2 and not panel.planInfo.pref.override,"independent secondary plan")
Click(wizard.group)
check(panel.planInfo.pref.override==2,"primary override preserved")
Click(wizard.talents.auto)
check(not panel.planInfo.pref.override and panel.planInfo.recommendation.profileID==1,"restore automatic recommendation")
Click(panel.runButton)
check(not wizard:IsShown() and panel.runWindow:IsVisible(),"runs open from setup")
panel:Hide()
SlashCmdList.FOREVERSETBUILDER()
check(wizard:IsShown() and not panel.runWindow:IsShown(),"reopening starts a clean setup")
Click(wizard.steps[4])
check(not wizard:IsShown() and not panel.runWindow:IsShown(),"gear step reveals equipment")
print(("Passed %d gear and guided-flow assertions, %d talent builds and %d level/activity/Legacy allocations."):format(checks,builds,allocations))
