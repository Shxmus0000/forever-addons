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
assert(not f.cards[1].option and f.skip:GetText()=="Keep item")
Click(f.skip)
assert(f.draft.set[20] and f.use:IsVisible())
Click(f.slots[18]); search("13136")
Click(f.cards[1]); Click(f.skip)
assert(not f.draft.set[20] and f.cards[1].row.item.sub==3)
Click(f.back); Click(f.clear)
Click(f.review)
assert(f.lines[1]:GetText():find("100") and f.lines[2]:GetText()=="No enchant")
Click(f.save)
local book=panel.savedSets
assert(book:IsVisible())
book.name:SetText("Two choices")
Click(book.save)
local snap=ForeverSetBuilderDB.savedSets[1]
assert(snap.custom and #snap.pieces==2 and snap.enchants[B.gearKey(2,neck)]==0)
assert(snap.purchases["item:11733"] and snap.purchases["item:11754"])
local info=panel.runWindow.info
local plan=B.runPlan(info.set,info.ctx,info.profile,info.mode,info.state)
assert(#plan.enchants==2 and not plan.enchants[2].enchant and plan.enchants[1].enchant==alternative.enchant)
assert(B.currentLootPlan().set==info.set and not info.set[16])
Click(book.close)
local stats=B.projectedStats(panel.planInfo)
Click(panel.customButton)
Click(f.slots[1]); Click(f.clear)
Click(f.cancel)
assert(panel.planInfo.set[1].enchant==alternative.enchant)
Click(panel.customButton)
Click(f.slots[2]); Click(f.changeEnchant); Click(f.cards[1])
Click(f.review); Click(f.use)
assert(B.projectedStats(panel.planInfo).agi==stats.agi+5)
assert(snap.enchants[B.gearKey(2,neck)]==0)
Click(panel.reset)
assert(not panel.planInfo.state.custom and panel.planInfo.set[16].item.id==890)
Click(panel.savedButton); Click(book.load)
assert(panel.planInfo.state.custom and not panel.planInfo.set[16] and not panel.planInfo.set[2].enchant)
assert(panel.planInfo.set[1].enchant==alternative.enchant and B.projectedStats(panel.planInfo).agi==stats.agi)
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
