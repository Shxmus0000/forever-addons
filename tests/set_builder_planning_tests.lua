local checks=0
local function check(value,message)
    assert(value,message)
    checks=checks+1
end
local items={}
for _,item in ipairs(B.items) do items[item.id]=item end
local function hunter(level)
    return B.targetContext({class="HUNTER",bit=4,race=8,faction="A",level=60,dual=true},level,202)
end
local profile=B.profiles.HUNTER[1]
local ctx=hunter(19)
check(not ctx.dual and ctx.level==19 and ctx.currentLevel==60,"target gates dual wield")
check(ctx.skills[202]==150 and not B.canWear(items[10503],ctx),"target profession cap")
check(B.canWear(items[19972],ctx),"fishing reward in target plan")
check(hunter(20).dual and hunter(20).skills[202]==225,"level twenty unlocks")
local scope=B.enchantOptions(items[6469],18,ctx,profile,"PvP")[1]
check(scope and scope.enchant.name=="Accurate Scope","level19 Venomstrike scope")
local complete=B.buildSet(B.rankItems(ctx,profile,"PvP"),{})
check(complete[13] and complete[14] and complete[13].item.id~=complete[14].item.id,"both hunter trinket slots")
local constellation
for _,e in ipairs(B.enchants) do if e.spell==15389 then constellation=e end end
local requirements={}
for i=1,#constellation.mats,2 do requirements[constellation.mats[i]]=constellation.mats[i+1] end
check(requirements[11952]==4 and requirements[8411]==1,"Constitution turn-in quantities")
local low={id=0,cls=2,sub=2,slot=15,ilvl=19}
check(not B.enchantAllowed(scope.enchant,low,ctx),"scope minimum item level")
low.ilvl,low.sub=24,16
check(not B.enchantAllowed(scope.enchant,low,ctx),"scope rejects thrown weapons")
for _,e in ipairs(B.enchants) do
    if e.skill then check(not B.enchantAllowed(e,items[6469],ctx),"self enchant skill gate") end
end
local single={item=items[6469],source={label="Drop: Lord Serpentis • Wailing Caverns",level=1},
    sources={},enchant=scope.enchant}
C_Item.GetItemCount=function() return 0 end
ForeverSetBuilderDB.prices={}
local state={}
local plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
check(plan.runs[1].group=="Wailing Caverns","group dungeon runs")
check(#plan.enchants==1 and plan.enchants[1].enchant.name=="Accurate Scope","enchant plan")
check(plan.unknown>0 and plan.subtotal==0,"unknown prices cannot become free")
local mats=B.recipes[4407].mats
for _,r in ipairs(plan.shopping) do if r.editable then check(B.savePrice(r.key,"1.25"),"save unit price") end end
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
local expected=2 -- one craft service and one application
for i=2,#mats,2 do expected=expected+mats[i] end
check(plan.unknown==0 and plan.subtotal==expected*12500,"exact aggregate recipe cost")
check(not B.savePrice("invalid","-1") and not B.savePrice("invalid","nan"),"invalid prices rejected")
check(B.savePrice("zero","0"),"explicit free service")
check(B.unitPrice({key="zero"})==0,"zero retained")
check(B.savePrice("zero","") and B.unitPrice({key="zero"})==nil,"clear manual override")
state.done[plan.enchants[1].key]=true
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
check(#plan.shopping==0,"applied enchant removes pending spend")
state={buyFinished=true}
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
check(#plan.shopping==2,"buy kit plus application")
C_Item.GetItemCount=function(id) return id==4407 and 1 or 0 end
state.useOwned=true
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
for _,r in ipairs(plan.shopping) do if r.id==4407 then check(r.need==0,"owned kit reduces budget") end end
local prices={quotes={["4407:0:0:0"]={unit=24000,at=time(),complete=true}},itemKeys={[4407]={itemID=4407}}}
ForeverProfitDB={settings={maxAge=3600},markets={["1:TestRealm:Alliance"]=prices}}
check(B.unitPrice({id=4407,key="item:4407"})==24000,"matching realm recent AH quote")
prices.quotes["4407:0:0:0"].at=time()-3601
check(B.unitPrice({id=4407,key="item:4407"})==nil,"stale AH quote rejected")
check(B.unitPrice({id=4407,key="item:4407suffix",variant="of the Monkey"})==nil,"variant needs exact estimate")
ForeverProfitDB=nil

-- Exercise the new flow through the same buttons and slash commands used in game.
ForeverSetBuilderDB={}
UnitClass=function() return "Hunter","HUNTER",3 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitLevel=function() return 60 end
C_QuestLog=nil
SlashCmdList.FOREVERSETBUILDER("19")
local panel=ForeverSetBuilderFrame
Click(panel.wizard.steps[4])
check(panel:IsShown() and panel.target:GetText():match("19"),"slash target")
Click(panel.target)
check(panel.levelPicker:IsShown(),"open level selector")
Click(panel.levelPicker.levels[29])
check(panel.context:GetText():match("Target level 29"),"select any level")
Click(panel.target)
Click(panel.levelPicker.levels[19])
Click(panel.runButton)
local window=panel.runWindow
check(window:IsShown() and window.plan.runs[1],"open gear plan")
Click(window.enchants)
check(window.rows[1].entry.title and window.tab=="enchants","enchant tab")
local doneButton
for _,r in ipairs(window.rows) do if r.action:IsShown() then doneButton=r.action; break end end
check(doneButton~=nil,"enchant completion button")
Click(doneButton)
Click(window.shopping)
local priced
for _,r in ipairs(window.rows) do if r.save:IsShown() then priced=r; break end end
if not priced and window.next:IsEnabled() then Click(window.next)
    for _,r in ipairs(window.rows) do if r.save:IsShown() then priced=r; break end end
end
check(priced~=nil,"reachable price editor")
local key=priced.entry.key
priced.price:SetText("12.3456")
Click(priced.save)
check(ForeverSetBuilderDB.prices[key]==123456,"save price through UI")
Click(window.profession)
check(window.info.ctx.skills[202]==150,"plan engineering through UI")
Click(window.close)
Click(panel.target)
Click(panel.levelPicker.current)
check(panel.context:GetText():match("Level 60") and panel.target:GetText():match("Current"),"resume current level")
print(("Passed %d target-level, enchant, budget and UI assertions."):format(checks))
