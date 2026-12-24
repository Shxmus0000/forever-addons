-- Switch characters as a client reload would, keeping only account-wide snapshots.
local class,name="HUNTER","Tracker"
UnitClass=function() return B.TalentData.classes[class].name,class end
UnitFullName=function() return name,"TestRealm" end
UnitGUID=function() return "Player-"..name end
UnitLevel=function() return class=="HUNTER" and 25 or 42 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitFactionGroup=function() return class=="HUNTER" and "Alliance" or "Horde" end
C_SkillInfo={GetSkillLineInfoByID=function(id)
    return {rank=class=="HUNTER" and id==202 and 45 or 0}
end}
C_QuestLog={IsQuestFlaggedCompleted=function(id) return class=="HUNTER" and id%2==0 end}
C_Item.GetItemCount=function(id) return class=="HUNTER" and id%3==0 and 1 or 0 end
GetNumSpecGroups=function() return 1 end
CanDualWield=function() return true end -- preserve the capability the client reported for this saved set
C_Traits=nil
ForeverSetBuilderAccountDB={}
local function login()
    ForeverSetBuilderDB=class=="HUNTER" and {
        talentedRank=5,groups={{mode="PvP",target=19,sets={["HUNTER/1/PvP/19"]={[16]=890}},filters={PvP="PvE"}}}
    } or {talentedRank=0,classPlans={HUNTER={groups={{target=19,override=2,mode="PvE",sets={}}}}}}
    B.InitTalentGuide(ForeverSetBuilderDB)
    B.shareSavedSets()
    B.OpenTalents()
    ForeverSetBuilderFrame.wizard.setStep(4)
end
login()
local panel=ForeverSetBuilderFrame
local function recommendations()
    local info=panel.runWindow.info
    local result={}
    local function record(slot,row)
        result[#result+1]=row and table.concat({slot,row.item.id,row.roll and row.roll.bonusID or 0,
            row.source.label,row.enchant and row.enchant.spell or 0,("%.6f"):format(row.score),
            ("%.6f"):format(row.planDelta or 0)},"/") or "-"
    end
    local context=B.tooltipPlan()
    local lists=B.rankItems(info.ctx,info.profile,info.mode,context.weights)
    local set,locked=B.buildSet(lists,panel.planInfo.pref.sets["HUNTER/1/PvP/19"])
    for _,slot in ipairs(B.slots) do
        record(slot,info.set[slot])
        for _,row in ipairs(B.planOptions(lists,slot,locked,set)) do record(slot,row) end
        for _,row in ipairs(lists[slot]) do
            result[#result+1]=slot.."/"..row.item.id.."/"..("%.6f"):format(row.score)
            for _,source in ipairs(row.sources) do result[#result+1]=source.label end
        end
    end
    return table.concat(result,"\n")
end
local native=recommendations()
Click(panel.statsButton)
assert(panel.stats:IsVisible() and panel.stats.context:GetText():find("Level 19 • Night Elf Hunter"))
assert(panel.stats.context:GetText():find("15 points",1,true))
local hunterHP=panel.stats.rows[1].value:GetText()
local hunterAP=panel.stats.rows[10].value:GetText()
assert(tonumber(hunterHP)>0 and tonumber(hunterAP)>0)
Click(panel.stats.back)
panel.planInfo.state.stock={[3385]=11}
local book=panel.savedSets
Click(panel.savedButton)
book.name:SetText("Hunter kit"); Click(book.save)
local hunter=ForeverSetBuilderDB.savedSets[1]
assert(hunter.class=="HUNTER" and #hunter.pieces>0 and next(hunter.purchases))
-- An older, pre-account snapshot learns its class when the owner logs in.
hunter.class,hunter.character=nil,nil
B.shareSavedSets()
assert(hunter.class=="HUNTER" and hunter.character.race==8)
Click(book.close)
class,name="ROGUE","Scout"; login()
local rogue=B.currentLootPlan()
assert(panel.planInfo.ctx.class=="ROGUE" and rogue)
Click(panel.consumablesButton)
assert(not panel.wizard.consumables.categories.Mana:IsEnabled())
Click(panel.wizard.back)
local function chooseClass(title)
    Click(panel.classButton)
    for _,frame in ipairs(panel.children) do
        local choice=FindButton(frame,title)
        if choice then Click(choice); return end
    end
    error("Missing class choice "..title)
end
-- Old account-wide files contained only named sets; a class with no recorded
-- planner still opens as a generic preview. Multiple recorded Hunters are selectable.
ForeverSetBuilderAccountDB["Old-Mage"]={class="MAGE",label="Old Mage",sets={}}
chooseClass("Mage")
assert(panel.planInfo.ctx.class=="MAGE" and panel.context:GetText():find("preview"))
local owner=ForeverSetBuilderAccountDB["Player-Tracker"]
ForeverSetBuilderAccountDB["Second-Hunter"]={class="HUNTER",label="Second Hunter",character=owner.character,
    updated=owner.updated+1,group=1,groupCount=1,sets={},groups={{target=40,mode="PvE",sets={}}}}
local choices={}
MenuUtil={CreateContextMenu=function(_,populate)
    populate(nil,{CreateButton=function(_,label,select) choices[label]=select end})
end}
chooseClass("Hunter")
assert(choices["Second Hunter"] and choices["Tracker-TestRealm"])
choices["Second Hunter"]()
assert(panel.planInfo.ctx.level==40)
choices["Tracker-TestRealm"]()
ForeverSetBuilderAccountDB["Second-Hunter"]=nil
MenuUtil=nil
assert(panel.planInfo.ctx.class=="HUNTER" and panel.planInfo.ctx.foreign and panel.runWindow.info.set[18])
local target=panel.runWindow.info
assert(target.state.stock[3385]==11 and target.state.stock~=hunter.stock,"independent Hunter supply preview on Rogue")
assert(target.ctx.level==19 and target.ctx.currentLevel==25 and target.ctx.legacy==5 and target.ctx.filter=="PvE")
assert(target.profileID==1 and target.mode=="PvP" and target.ctx.race==8 and target.ctx.faction=="A")
assert(B.skillRank(target.ctx,202)==150 and B.currentLootPlan()==rogue)
assert(target.set[16].item.id==890 and recommendations()==native,"Hunter picks, alternatives, scores or routes differ on Rogue")
Click(panel.consumablesButton)
local supplies=panel.wizard.consumables
Click(supplies.categories.Mana)
assert(supplies.rows[1].item.id==3385 and supplies.rows[1].item.level<=target.ctx.level)
Click(panel.wizard.back)
Click(panel.pve)
assert(ForeverSetBuilderAccountDB["Player-Tracker"].groups[1].mode=="PvP")
chooseClass("Hunter")
assert(panel.runWindow.info.mode=="PvP" and panel.context:GetText():find("Tracker%-TestRealm"))
Click(panel.savedButton)
assert(book.title:GetText():find("Hunter kit • Tracker%-TestRealm") and not book.delete:IsEnabled())
Click(book.shop)
assert(book.rows[1].entry and not book.rows[1].mark:IsShown() and #ForeverSetBuilderShopping.Rows()==0)
Click(book.load)
local info=panel.runWindow.info
assert(info.ctx.class=="HUNTER" and info.ctx.race==8 and B.currentLootPlan()==rogue)
assert(info.state.stock[3385]==11 and not B.stockSet(info),"foreign saved gear loads its own supply targets")
Click(panel.statsButton)
assert(panel.stats.title:GetText():find("Hunter kit",1,true))
assert(panel.stats.rows[1].value:GetText()==hunterHP and panel.stats.rows[10].value:GetText()==hunterAP)
Click(panel.runButton)
assert(not panel.stats:IsShown() and panel.runWindow:IsShown())
Click(panel.runButton)
info.state.stock[3385]=7
B.saveStock(info,true)
local foreignOrder=ForeverSetBuilderShopping.Rows()[1]
assert(foreignOrder.id==3385 and foreignOrder.remaining==7 and hunter.stock[3385]==11,"queue locally without changing the Hunter's set")
B.removeStockOrder(info)
for _,piece in ipairs(hunter.pieces) do
    assert(info.set[piece.slot] and info.set[piece.slot].item.id==piece.id,"Lost saved piece "..piece.title)
end
local key="CHATLINK"
local search,handled
IsModifiedClick=function(action) return action==key end
AuctionHouseFrame={IsShown=function() return true end,SetSearchText=function(_,text) search=text; return true end}
HandleModifiedItemClick=function(link) handled=link end
local row
for _,child in ipairs(panel.children) do if child.row and child.row.item then row=child; break end end
assert(row)
local original=row.row
row.row={item={id=8215,name="Wild Leather Cloak"},roll={name="of Power",bonusID=12748}}
Click(row)
assert(search=="Wild Leather Cloak of Power" and not handled)
key="DRESSUP"; Click(row)
assert(handled:find("item:8215::::::::::::1:12748",1,true))
row.row=original
Click(panel.runButton); Click(panel.runWindow.runs)
key="CHATLINK"; Click(panel.runWindow.rows[1])
assert(search==panel.runWindow.rows[1].entry.ammo.name,"search by the ammunition item name")
Click(panel.runWindow.rows[2])
assert(search==B.gearItemName(info.set[panel.runWindow.rows[2].entry.slot]))
Click(panel.runWindow.savedSets); Click(book.gear); Click(book.rows[1])
assert(search==hunter.pieces[1].itemName)
Click(book.close)
local necklace=B.gearKey(2,info.set[2])
local originalSpell=hunter.enchants[necklace]
panel.editEnchant(2)
Click(panel.enchantPicker.none)
assert(not panel.planInfo.set[2].enchant and originalSpell and hunter.enchants[necklace]==originalSpell,
    "editing a foreign preview cannot overwrite its owner's gear")
Click(panel.savedButton)
assert(book.save:GetText()=="Save a copy")
Click(book.close)
chooseClass("Rogue")
assert(panel.planInfo.ctx.class=="ROGUE" and B.currentLootPlan().state==rogue.state)
print("Passed cross-character recommendations, saved sets, loot isolation and modified item clicks.")
