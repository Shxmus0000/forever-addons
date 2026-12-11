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
local labels={}
for _,enchant in ipairs(B.enchants) do labels[enchant.spell]=B.enchantLabel(enchant) end
check(labels[25080]=="+15 Agility • Enchant Gloves - Superior Agility","glove bonus uses the actual stat value")
check(labels[1213616]:find("+4 All Stats",1,true) and labels[1213616]:find("+15 Nature Resistance",1,true),"multi-effect enchant and resistance school")
check(labels[13890]:find("+4% Movement Speed",1,true) and labels[13898]:find("Chance on hit for 40 Fire damage",1,true),"percent and conditional bonuses")
check(labels[25079]:find("+35 Healing",1,true) and labels[25079]:find("+12 Spell damage",1,true),"distinct healing and damage amounts")
local complete=B.buildSet(B.rankItems(ctx,profile,"PvP"),{})
check(complete[13] and complete[14] and complete[13].item.id~=complete[14].item.id,"both hunter trinket slots")
do
    local neck=complete[2]
    local agility=neck.enchant
    check(agility and agility.spell==1249059 and agility.stats.agi==5,"level 19 Hunter recommends +5 Agility on necklaces")
    check(labels[agility.spell]=="+5 Agility • Enchant Necklace - Agility","necklace bonus label")
    for _,enchant in ipairs(B.enchants) do
        if enchant.name:find("Enchant Necklace",1,true) then
            check(B.enchantAllowed(enchant,neck.item,ctx),"necklace enchant can be supplied by another enchanter at 19")
            check(not B.enchantAllowed(enchant,complete[11].item,ctx),"necklace enchant rejects rings")
        end
    end
    local state={done={}} -- Existing saved sets have no necklace enchant selection.
    local info={set={[2]=neck},ctx=ctx,profile=profile,mode="PvP",state=state}
    local plan=B.runPlan(info.set,ctx,profile,"PvP",state)
    check(plan.enchants[1].enchant==agility,"Gear Runs includes necklace enchant")
    local snapshot=B.snapshotSet(info,"Neck enchant regression")
    check(snapshot.enchants[B.gearKey(2,neck)]==agility.spell,"saved set keeps necklace enchant")
    local expected={[11175]=2,[11178]=8,[11176]=6,[249410]=4,[249430]=4}
    for id,quantity in pairs(expected) do
        local purchase=snapshot.purchases[B.priceKey(id)]
        check(purchase and purchase.quantity==quantity,"saved shopping list includes exact necklace reagents")
    end
    local enchanted=B.projectedStats(info)
    local bare={item=neck.item,source=neck.source,roll=neck.roll}
    info.set={[2]=bare}
    local unenchanted=B.projectedStats(info)
    check(enchanted.agi-unenchanted.agi==5,"set overview counts necklace Agility once")
    check(enchanted.rangedAP-unenchanted.rangedAP==10,"necklace Agility contributes Hunter ranged attack power")
    state.done[plan.enchants[1].key]=true
    plan=B.runPlan({[2]=neck},ctx,profile,"PvP",state)
    for _,purchase in ipairs(plan.shopping) do
        check(not expected[purchase.id],"completed necklace enchant no longer requests reagents")
    end
end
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
check(plan.runs[1]==plan.ammo and plan.runs[2].group=="Wailing Caverns","group dungeon runs")
check(#plan.enchants==1 and plan.enchants[1].detail:find("+3 Ranged Weapon Damage • Accurate Scope",1,true),"enchant plan includes the scope bonus")
check(plan.unknown>0 and plan.subtotal==0,"unknown prices cannot become free")
local mats=B.recipes[4407].mats
for _,r in ipairs(plan.shopping) do if r.editable then check(B.savePrice(r.key,"1.25"),"save unit price") end end
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
local expected=2+200 -- one craft service, one application and one stack of arrows
for i=2,#mats,2 do expected=expected+mats[i] end
check(plan.unknown==0 and plan.subtotal==expected*12500,"exact aggregate recipe cost")
check(not B.savePrice("invalid","-1") and not B.savePrice("invalid","nan"),"invalid prices rejected")
check(B.savePrice("zero","0"),"explicit free service")
check(B.unitPrice({key="zero"})==0,"zero retained")
check(B.savePrice("zero","") and B.unitPrice({key="zero"})==nil,"clear manual override")
state.done[plan.enchants[1].key]=true
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
check(#plan.shopping==1 and plan.shopping[1].id==3464,"applied enchant leaves only ammunition")
state={buyFinished=true}
plan=B.runPlan({[18]=single},ctx,profile,"PvP",state)
check(#plan.shopping==3,"buy kit, application and arrows")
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
for _,child in ipairs(panel.children) do
    if child.item and child.row and child.row.item.slot==2 then Click(child); break end
end
local displayed
local necklaceDisplayed
for _,card in ipairs(panel.children) do
    if card.enchant and card.row and card.row.enchant and card:IsShown() then
        displayed=card.enchant:GetText()
        check(displayed==labels[card.row.enchant.spell],"gear card shows its own enchant bonus")
        if card.row.item.slot==2 then necklaceDisplayed=displayed end
    end
end
check(displayed,"a gear recommendation displays an enchant")
check(necklaceDisplayed==labels[1249059],"Hunter gear card displays +5 Agility necklace enchant")
for _,child in ipairs(panel.children) do
    if child.item and child.row and child.row.item.slot==10 then Click(child); break end
end
Click(panel.consumablesButton)
local supplies=panel.wizard.consumables
check(supplies:IsVisible() and supplies.rows[1].item.id==929,"gear opens the level 19 healing potions")
Click(supplies.categories.Mana)
check(supplies.rows[1].item.id==3385 and supplies.rows[1].detail:GetText():find("280–360 mana",1,true),"Hunter mana tiers and quantities")
do
    local original=GameTooltip
    local hovered
    GameTooltip={SetOwner=function() end,SetHyperlink=function(_,link) hovered=link end,Show=function() end}
    supplies.rows[1]:GetScript("OnEnter")(supplies.rows[1])
    check(hovered=="item:3385","native tooltip uses the consumable's exact item ID")
    GameTooltip=original
end
Click(supplies.categories.Food)
local first=supplies.rows[1].item.id
Click(supplies.next)
check(supplies.rows[1].item.id~=first and supplies.previous:IsEnabled(),"food alternatives remain accessible")
Click(supplies.previous)
check(supplies.rows[1].item.id==first,"paging returns to the top ranked food")
Click(supplies.categories.Flasks)
check(supplies.empty:IsShown() and not supplies.rows[1]:IsShown() and not supplies.next:IsEnabled(),"no flask for level 19")
Click(panel.wizard.back)
check(not panel.wizard:IsShown(),"return directly to the gear plan")
Click(panel.setup)
Click(panel.wizard.steps[5])
check(supplies:IsVisible(),"consumables also accessible from Setup")
Click(panel.wizard.steps[4])

check(panel.ammo:IsShown() and panel.ammo:GetText():find("Feathered Arrow"),"gear window shows recommended arrows")
Click(panel.ammo)
local window=panel.runWindow
local ammoRow=window.rows[1]
check(ammoRow.entry.id==3464 and ammoRow.addAmmo:IsShown() and ammoRow.waypoint:IsShown(),"gear ammo button opens the restock row")
Click(ammoRow.addAmmo)
check(ForeverSetBuilderShopping.Rows()[1].remaining==200 and not ammoRow.action:IsShown(),"queue a stack without acquiring permanent gear")
Click(window.savedSets); Click(panel.savedSets.all)
check(panel.savedSets.rows[1].entry.id==3464 and panel.savedSets.rows[1].mark:IsShown(),"standalone list works before saving an outfit")
Click(panel.savedSets.rows[1].mark)
check(ForeverSetBuilderShopping.Rows()[1].remaining==0,"standalone purchase can be marked bought")
Click(panel.savedSets.rows[1].mark); Click(panel.savedSets.close); Click(panel.ammo)
Click(ammoRow.addAmmo)
check(#ForeverSetBuilderShopping.Rows()==0,"remove standalone restock")
local oldMenu=MenuUtil
local choices={}
MenuUtil={CreateContextMenu=function(_,populate)
    populate(nil,{CreateButton=function(_,title,fn) choices[title]=fn end})
end}
Click(ammoRow.chooseAmmo); choices["Sharp Arrow • +3.5 DPS"]()
check(ammoRow.entry.id==2515 and panel.ammo:GetText():find("Sharp Arrow"),"select vendor ammunition from the gear run")
Click(ammoRow.chooseAmmo);choices["Feathered Arrow • +9.5 DPS (best)"]()
check(not window.info.state.ammoID and ammoRow.entry.id==3464,"return to automatic best ammo")
MenuUtil=oldMenu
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
-- Use the same save, shopping and restore buttons as the player.
Click(panel.target); Click(panel.levelPicker.levels[19]); Click(panel.savedButton)
local book=panel.savedSets
book.name:SetText("Hunter 19"); Click(book.save)
local snap=ForeverSetBuilderDB.savedSets[1]
check(book:IsVisible() and snap.name=="Hunter 19" and #snap.pieces>0,"named snapshot from gear")
check(#ForeverSetBuilderShopping.Rows()==0 and next(snap.purchases),"saving and queuing are separate")
-- Older snapshots store the enchant name in the detail and the exact spell in a separate table.
local piece=book.rows[1].entry
local oldDetail,oldEnchants=piece.detail,snap.enchants
piece.detail="Enchant Bracer - Agility • Test source"
local pieceKey=piece.slot.."/"..piece.id
snap.enchants={[pieceKey]=1217203}
book.render()
check(book.rows[1].detail:GetText()=="+9 Agility • Enchant Bracer - Agility • Test source","saved enchant resolved by spell")
snap.enchants[pieceKey]=1248497
book.render()
check(book.rows[1].detail:GetText()=="+5 Agility • Enchant Bracer - Agility • Test source","same-name enchant has a distinct bonus")
piece.detail,snap.enchants=oldDetail,oldEnchants
Click(book.list)
local basket=ForeverSetBuilderShopping.Rows()
check(#basket>0 and book.rows[1].entry.key and book.rows[1].icon.texture,"standalone purchase list")
local entry=book.rows[1].entry
Click(book.rows[1].mark)
check(snap.purchases[entry.key].bought,"mark standalone purchase")
ForeverSetBuilderShopping.Mark(entry.key,false)
check(not snap.purchases[entry.key].bought,"Profit and standalone marks share persisted state")
Click(book.list); check(#ForeverSetBuilderShopping.Rows()==0,"remove just this set's purchases")
Click(book.list); check(#ForeverSetBuilderShopping.Rows()==#basket,"re-adding a set does not duplicate it")
Click(book.close); Click(panel.target); Click(panel.levelPicker.levels[29])
Click(panel.savedButton); Click(book.load)
check(panel.runWindow.info.ctx.level==19,"loading restores saved level")
for _,piece in ipairs(snap.pieces) do
    check(panel.runWindow.info.set[piece.slot].item.id==piece.id,"loading restores exact eligible gear")
end
local fi={set={[18]=single},ctx=ctx,profile=profile,mode="PvP",state={}}
local scoped=B.snapshotSet(fi,"Scope")
check(not scoped.purchases[B.priceKey(6469)] and #scoped.pieces==1,"bound boss bow excluded")
for i=1,#mats,2 do check(scoped.purchases[B.priceKey(mats[i])].quantity==mats[i+1],"scope materials included") end
fi.state.done={[B.runPlan(fi.set,ctx,profile,"PvP",fi.state).enchants[1].key]=true}
local applied=B.snapshotSet(fi,"Applied").purchases
for key in pairs(applied) do check(key==B.priceKey(3464),"applied scope materials omitted") end
fi.state={buyFinished=true}
check(B.snapshotSet(fi,"Kit").purchases[B.priceKey(4407)].quantity==1,"finished kit uses one shopping row")
local src={quest=737,label="Quest: Forbidden Knowledge"}
check(B.questPickup(src,"H")[1]=="Keeper Bel'dugur","Horde pickup in Undercity")
local oldTom,oldMap,oldPoint,oldTrack=TomTom,C_Map,UiMapPoint,C_SuperTrack
local marked,removed,tracked
TomTom={AddWaypoint=function(_,map,x,y,opts) marked={map,x,y}; return opts.title end,
    RemoveWaypoint=function(_,old) removed=old end}
B.navigateQuest(src,"A"); B.navigateQuest(src,"H")
check(marked[1]==1458 and removed:find("Ironforge"),"replace this addon's waypoint when changing pickups")
TomTom=nil
UiMapPoint={CreateFromCoordinates=function(map,x,y) return {map,x,y} end}
C_Map={SetUserWaypoint=function(p) marked=p end}
C_SuperTrack={SetSuperTrackedUserWaypoint=function(v) tracked=v end}
B.navigateQuest(src,"A")
check(marked[1]==1455 and marked[2]>.50 and marked[2]<.51 and tracked,"native tracked waypoint uses normalized coordinates")
check(B.navigateQuest({quest=0,label="Test quest"},"A"):find("No mapped") and marked[1]==1455,"missing points leave map intact")

-- Every catalogue quest must have a usable pickup for at least one eligible faction.
local covered={}
for _,source in ipairs(B.sources) do
    if source.quest then
        local p=B.questPickup(source,source.faction or "A") or (not source.faction and B.questPickup(source,"H"))
        check(p and p[3]>0 and p[4]>0 and p[4]<100 and p[5]>0 and p[5]<100,"unroutable source: "..source.label)
        covered[source.quest]=true
    end
end
local count=0
for _ in pairs(covered) do count=count+1 end
check(count>=878,"expected complete gear quest catalogue")
for _,quest in ipairs({1051,1142,1144,1200,2240,2904,3525,4201,4242,4322,4743,4982,5125,5724,6561,6922,
        7461,7498,7499,7500,7503,7703,8949,79970,92415,95195,95250,95483,95795,96395,96987,97288}) do
    local p=B.questStarts[quest][1]
    check(p.kind=="Entrance" and #p.directions>24,"missing indoor directions for "..quest)
end
check(not B.questPickup({quest=93971,label=""},"A"),"Horde-only patrol")
local patrol=B.navigateQuest({quest=93971,label=""},"H")
check(marked[1]==2548 and patrol:find("Patrol") and patrol:find("Alturin"),"navigate to the scout's patrol")
local cave=B.navigateQuest({quest=7704,label=""},"A")
check(marked[1]==1427 and cave:find("Cave entrance") and cave:find("sleeping quarters"),"Slag Pit approach")

local previousInfo=window.info
local source={quest=1144,label="Quest: Willix the Importer"}
window.info={set={[18]={item=single.item,source=source,sources={source}}},ctx=ctx,profile=profile,mode="PvP",state={}}
window:Show(); Click(window.runs)
local row=window.rows[2]
check(row.waypoint:GetText()=="Entrance" and row.waypoint.menuIcon.texture==B.menuIcons.entrance,"dungeon button")
check(not row.fishing:IsShown(),"dungeon quests have no fishing waypoint")
Click(row.waypoint)
local message=window.summary:GetText()
check(marked[1]==1413 and math.abs(marked[2]-.429)<.00001 and math.abs(marked[3]-.902)<.00001,"pin the outdoor entrance")
check(message:find("Inside") and message:find("Willix") and row.fullDetail:find("tent"),"visible and hover directions")
window.render()
check(window.summary:GetText()==message,"keep directions through a redraw")
Click(window.shopping)
check(not window.summary:GetText():find("Willix"),"clear directions when changing tabs")
local hat=B.buildSet(B.rankItems(ctx,profile,"PvP"),{[1]=19972})[1]
check(hat.item.id==19972 and hat.source.quest==8221,"level 19 Hunter can plan the Lucky Fishing Hat")
window.info.set={[1]=hat}
Click(window.runs)
row=window.rows[1]
local eventText=row.detail:GetText()
check(eventText:find("Sundays 14:00–16:00 realm time",1,true) and eventText:find("School of Tastyfish",1,true)
    and eventText:find("Keefer's Angelfish",1,true) and eventText:find("Wild Shore",1,true),"schedule and fishing instructions on gear row")
check(row.waypoint:IsShown() and row.waypoint:GetText()=="Turn-in" and eventText:find("Fishbot 5000 • Booty Bay",1,true),
    "show the turn-in on the hat row")
local oldTip=GameTooltip
GameTooltip={SetOwner=function() end,SetText=function() end,AddLine=function(self,text) self.body=text end,Show=function() end}
row.waypoint:GetScript("OnEnter")(row.waypoint)
check(GameTooltip.body==eventText,"waypoint tooltip shows the full fishing route")
GameTooltip=oldTip
check(row.fishing:IsShown() and row.fishing.menuIcon.texture==B.menuIcons.fishing,"hat row shows the fishing action")
local playerMap,position=1434,{x=.30,y=.78}
C_Map.GetBestMapForUnit=function(unit) assert(unit=="player"); return playerMap end
C_Map.GetPlayerMapPosition=function(map,unit) assert(map==playerMap and unit=="player"); return position end
local function checkPool(x,y,caption)
    Click(row.fishing)
    check(marked[1]==1434 and math.abs(marked[2]-x/100)<.00001 and math.abs(marked[3]-y/100)<.00001
        and window.summary:GetText():find(caption,1,true),"pool waypoint at "..x..", "..y)
end
checkPool(31.68,82.03,"Nearest recorded") -- A raw map-percentage comparison picks the wrong school here.
position={x=.25,y=.56}
checkPool(24.92,56.26,"Nearest recorded")
local oldVector=CreateVector2D
CreateVector2D=function(x,y) return {x=x,y=y} end
playerMap=1431
local playerWorld=0
C_Map.GetWorldPosFromMapPos=function(map,p)
    if map==playerMap then return playerWorld,{x=-30,y=110} end
    return 0,{x=p.x*1500,y=p.y*1000}
end
checkPool(19.29,13.81,"Nearest recorded")
playerWorld=1
checkPool(26.16,82.46,"Starting site near Booty Bay")
position=nil
checkPool(26.16,82.46,"player distance unavailable")
CreateVector2D=oldVector
Click(row.waypoint)
check(marked[1]==1434 and math.abs(marked[2]-.273)<.00001 and math.abs(marked[3]-.769)<.00001
    and window.summary:GetText()==eventText,"turn-in button pins Fishbot on the Stranglethorn map")
check(B.questPickup(hat.source,"H")==row.pickup,"same fishing turn-in for both factions")
playerMap,position=1434,{x=.30,y=.78}
TomTom={AddWaypoint=function(_,map,x,y,opts) marked={map,x,y}; return opts.title end,
    RemoveWaypoint=function(_,old) removed=old end}
checkPool(31.68,82.03,"TomTom")
Click(row.waypoint)
check(removed:find("School of Tastyfish",1,true) and marked[1]==1434 and math.abs(marked[2]-.273)<.00001
    and math.abs(marked[3]-.769)<.00001 and window.summary:GetText():find("Fishbot 5000",1,true),
    "Fishbot turn-in replaces the fishing pin in TomTom")
Click(window.enchants)
check(not row.fishing:IsShown(),"recycled hat row hides fishing action in the enchant tab")
window:Hide(); window.info=previousInfo
TomTom,C_Map,UiMapPoint,C_SuperTrack=oldTom,oldMap,oldPoint,oldTrack

for _,widget in ipairs(FRAMES) do
    if widget.template=="UIPanelButtonTemplate" and not tonumber(widget:GetText()) then
        local owner=widget.parent
        while owner and owner~=panel do owner=owner.parent end
        if owner==panel then
            check(widget.menuIcon and widget.menuIcon.texture,"menu art for "..widget:GetText())
            local caption=widget:GetFontString()
            check(caption:GetWidth()+widget.menuIcon:GetWidth()<widget:GetWidth(),"caption beside icon for "..widget:GetText())
        end
    end
end
check(not panel.levelPicker.levels[19].menuIcon,"compact level grid")
print(("Passed %d target-level, enchant, budget and UI assertions."):format(checks))
