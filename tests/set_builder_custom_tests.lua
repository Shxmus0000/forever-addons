local class="HUNTER"
UnitClass=function() return B.TalentData.classes[class].name,class end
UnitLevel=function() return 19 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitFactionGroup=function() return "Alliance" end
CanDualWield=function() return false end
GetNumSpecGroups=function() return 1 end
C_Traits=nil
C_QuestLog=nil
C_SpecializationInfo=nil
C_SkillInfo={GetSkillLineInfoByID=function() return {rank=0} end}
IsModifiedClick=function() return false end
ForeverSetBuilderAccountDB={}
ForeverSetBuilderDB={talentedRank=5,groups={{mode="PvP",target=19,override=1,sets={}}}}
ForeverSetBuilderDB.groups[1].sets["HUNTER/1/PvP/19"]={[16]=890}
C_Item.GetItemCount=function() return 0 end
GetInventoryItemLink=function() end
B.InitTalentGuide(ForeverSetBuilderDB)
B.OpenTalents()
local panel=ForeverSetBuilderFrame
local f=panel.custom
panel.wizard.setStep(1)
Click(panel.wizard.activity.custom)
Click(f.classes.HUNTER)
assert(f.builds[4]:IsVisible() and f.builds[4]:GetText():find("Ranged"))
Click(f.builds[1])
Click(f.PvE); Click(f.back)
Click(f.PvP)
Click(f.levels[19])
local function search(query)
    f.search:SetText(query)
    f.search:GetScript("OnTextChanged")(f.search,true)
end
assert(f:IsVisible() and not next(f.draft.set) and f.context:GetText():find("PvP"))
assert(panel.planInfo.set[16].item.id==890 and not panel.planInfo.state.custom)
Click(f.review)
assert(not f.use:IsEnabled() and not f.save:IsEnabled())
Click(f.back)
assert(f.prompt:GetText():find("Head"))
Click(f.skip)
assert(not f.draft.set[1] and f.prompt:GetText():find("Neck"))
Click(f.cards[1])
assert(f.cards[1].option.enchant.stats.agi==5 and f.next:IsVisible())
Click(f.next); Click(f.previous)
Click(f.back)
assert(not f.draft.set[2] and f.cards[1].row)
Click(f.back)
search("19972")
local hat=f.cards[1].row
assert(hat.item.id==19972)
Click(f.cards[1])
local alternative=f.cards[2].option
assert(alternative.enchant.stats.hp==100)
Click(f.cards[2])
local head=f.draft.set[1]
assert(head.enchant==alternative.enchant and hat.enchant~=head.enchant)
assert(math.abs(head.score-(hat.score-hat.breakdown.enchant+alternative.score))<.001)
local neck=f.cards[1].row
Click(f.cards[1]); Click(f.skip)
assert(not f.draft.set[2].enchant and f.draft.set[2].breakdown.enchant==0)
Click(f.back)
Click(f.cards[1]); Click(f.back)
assert(not f.draft.set[2].enchant and f.draft.set[2].item==neck.item)
Click(f.skip)
assert(f.draft.set[2] and f.prompt:GetText():find("Shoulders"))
Click(f.slots[16])
search("890"); Click(f.cards[1]); Click(f.skip)
assert(f.draft.set[16].item.slot==17 and not f.cards[1].row and f.empty:GetText():find("two%-handed"))
Click(f.back); Click(f.clear)
assert(not f.draft.set[16])
Click(f.slots[20])
assert(not f.cards[1].row)
Click(f.back)
search("Outrunner")
Click(f.cards[1]); Click(f.skip)
assert(f.cards[1].row.item.sub==2)
Click(f.cards[1])
assert(f.draft.set[20] and f.use:IsVisible(),"no redundant confirmation for an ammo bag")
Click(f.slots[18]); search("13136")
Click(f.cards[1]); Click(f.skip)
assert(not f.draft.set[20] and f.cards[1].row.item.sub==3)
Click(f.back); Click(f.clear)
Click(f.review)
assert(f.lines[1]:GetText():find("100") and f.lines[2]:GetText()=="No enchant")
local book=panel.savedSets
f.name:SetText("Two choices")
Click(f.save)
assert(not book:IsVisible() and not f:IsVisible() and panel.context:GetText():find("Two choices"))
local snap=ForeverSetBuilderDB.savedSets[1]
assert(snap.custom and #snap.pieces==2 and snap.enchants[B.gearKey(2,neck)]==0)
assert(snap.purchases["item:11733"] and snap.purchases["item:11754"])
local info=panel.runWindow.info
local plan=B.runPlan(info.set,info.ctx,info.profile,info.mode,info.state)
assert(#plan.enchants==2 and not plan.enchants[2].enchant and plan.enchants[1].enchant==alternative.enchant)
assert(B.currentLootPlan().set==info.set and not info.set[16])
local stats=B.projectedStats(panel.planInfo)
local function selectSlot(index)
    for _,b in ipairs(panel.children) do
        if b.item and b.row==panel.planInfo.set[index] and b.row then Click(b); return end
    end
    error("Missing gear slot "..index)
end
local function card(id)
    for _,b in ipairs(panel.children) do
        if b.score and b.row and b.row.item.id==id then return b end
    end
    error("Missing item card "..id)
end
local picker=panel.enchantPicker
selectSlot(1); Click(panel.enchantButton)
assert(picker.next:IsVisible())
Click(picker.next); Click(picker.previous); Click(picker.cancel)
assert(panel.planInfo.set[1].enchant==alternative.enchant)
selectSlot(2); Click(panel.enchantButton); Click(picker.rows[1])
assert(B.projectedStats(panel.planInfo).agi==stats.agi+5)
assert(snap.enchants[B.gearKey(2,neck)]==1249059 and snap.purchases["item:11178"])
assert(not picker:IsVisible() and not book:IsVisible() and not f:IsVisible())
Click(panel.reset)
assert(not panel.planInfo.state.custom and panel.planInfo.set[16].item.id==890)
Click(panel.savedButton); Click(book.load)
assert(panel.planInfo.state.custom and not panel.planInfo.set[16] and panel.planInfo.set[2].enchant.spell==1249059)
assert(panel.planInfo.set[1].enchant==alternative.enchant and B.projectedStats(panel.planInfo).agi==stats.agi+5)
panel:Hide(); B.toggle()
assert(not panel.wizard:IsShown() and panel.context:GetText():find("Two choices"))
local priorProfit=ForeverProfitSetShopping
local refreshes,scans=0,0
ForeverProfitSetShopping={Refresh=function(added) refreshes=refreshes+1; if added then scans=scans+1 end end}
Click(panel.savedButton); Click(book.list); Click(book.close)
ForeverSetBuilderShopping.Mark("item:11733",true)
snap.stock,snap.stockBought,snap.stockListed={[3385]=6},{[3385]=true},true
local id=snap.stockID
selectSlot(2)
Click(card(279870))
assert(picker:IsVisible() and not f:IsShown() and picker.note:GetText():find("Two choices"))
assert(panel.planInfo.set[2].item==neck.item and snap.pieces[2].id==neck.item.id)
Click(picker.cancel)
assert(snap.enchants[B.gearKey(2,neck)]==1249059 and panel.planInfo.set[2].item==neck.item)
Click(card(279870)); Click(picker.none)
assert(snap.pieces[2].id==279870 and snap.enchants["2/279870"]==0 and not snap.enchants[B.gearKey(2,neck)])
assert(snap.listed and snap.stockListed and snap.stockBought[3385] and snap.stock[3385]==6)
assert(snap.stockID==id and #ForeverSetBuilderDB.savedSets==1 and snap.purchases["item:11733"].bought)
assert(not snap.purchases["item:11178"] and not snap.purchases["item:20444"])
assert(not picker:IsVisible() and not book:IsVisible() and panel.slot:GetText()=="Neck")
local before=scans
Click(card(20444)); Click(picker.rows[1])
assert(snap.enchants[B.gearKey(2,neck)]==1249059 and snap.purchases["item:11178"] and scans==before+1)
Click(panel.runButton); Click(panel.runWindow.enchants)
Click(panel.runWindow.rows[2].nextEnchant); Click(picker.none)
assert(panel.runWindow:IsVisible() and snap.enchants[B.gearKey(2,neck)]==0 and not snap.purchases["item:11178"])
Click(panel.runButton)
Click(panel.savedButton); book.name:SetText("Second outfit"); Click(book.save)
local second=ForeverSetBuilderDB.savedSets[2]
Click(book.prevSet); Click(book.close)
Click(card(279870)); Click(picker.rows[1])
assert(second.pieces[2].id==279870 and snap.pieces[2].id==20444 and second.stockID~=id)
Click(panel.savedButton); Click(book.prevSet); Click(book.load)
assert(not panel.planInfo.set[2].enchant and panel.planInfo.set[2].item==neck.item)
ForeverProfitSetShopping=priorProfit
-- One-slot edits also work on named automatic plans. Browsing the saved
-- pieces or switching plans while a picker is open must not misdirect a save.
Click(panel.reset)
Click(panel.setup); Click(panel.wizard.activity.saved)
book.name:SetText("Automatic"); Click(book.save)
local automatic=ForeverSetBuilderDB.savedSets[3]
assert(not automatic.custom and book.rows[2].edit:IsVisible())
Click(book.rows[2].edit)
assert(panel.slot:GetText()=="Neck" and not book:IsVisible())
Click(card(279870))
Click(panel.pvp) -- force a catalogue rebuild while the choice is pending
Click(picker.none)
assert(automatic.pieces[2].id==279870 and automatic.enchants["2/279870"]==0 and card(279870).enchant:GetText()=="No enchant")
Click(panel.savedButton); Click(book.load)
assert(panel.planInfo.set[2].item.id==279870 and not panel.planInfo.set[2].enchant)
selectSlot(3)
Click(card(5404))
assert(not picker:IsVisible() and automatic.pieces[3].id==5404 and panel.slot:GetText()=="Shoulders")
selectSlot(2)
Click(card(20444))
Click(panel.pve)
Click(picker.rows[1])
assert(automatic.pieces[2].id==279870 and not panel.planInfo.state.stockSet)
Click(panel.pvp)
Click(panel.savedButton); Click(book.prevSet); Click(book.prevSet); Click(book.rows[2].edit)
assert(panel.planInfo.state.custom and panel.slot:GetText()=="Neck" and panel.planInfo.set[2].item==neck.item)
Click(panel.filter)
assert(not B.activeGearSet(panel.runWindow.info),"a filtered view cannot erase hidden saved pieces")
Click(panel.filter); Click(panel.filter)
assert(B.activeGearSet(panel.runWindow.info)==snap and #snap.pieces==2)
panel:Hide()
SlashCmdList.FOREVERSETBUILDER("custom")
Click(f.classes.DRUID); Click(f.builds[4]); Click(f.PvE); Click(f.levels[60])
assert(B.tooltipPlan().ctx.class=="DRUID" and not f.slots[20]:IsVisible())
Click(f.cards[1]); Click(f.skip)
Click(f.review); Click(f.use)
assert(panel.planInfo.ctx.class=="DRUID" and panel.planInfo.ctx.level==60 and panel.planInfo.profile[2]=="bear")
assert(panel.planInfo.state.custom and panel.planInfo.set[1] and not panel.planInfo.set[2])
assert(B.currentLootPlan().set[2].item==neck.item,"preview cannot replace active loot plan")
SlashCmdList.FOREVERSETBUILDER("custom")
Click(f.classes.WARRIOR); Click(f.builds[1]); Click(f.PvE); Click(f.levels[19])
Click(f.slots[16])
assert(f.cards[1].row.item.slot==17,"Arms still recommends a two-hander")
search("727")
assert(f.cards[1].row.item.slot==13,"a wearable one-hander is available by search")
Click(f.cards[1]); Click(f.skip)
for _,row in ipairs(f.draft.lists.browseOnly[17]) do assert(row.item.cls~=2,"level 19 cannot dual wield") end
Click(f.review); Click(f.use)
assert(panel.planInfo.set[16].item.id==727 and not panel.planInfo.set[17])
print("Passed custom builder setup, slot navigation, enchant choices, constraints, stats, saving and class preview checks.")
