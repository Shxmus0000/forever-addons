-- Switch characters as a client reload would, keeping only account-wide snapshots.
local class,name="HUNTER","Tracker"
UnitClass=function() return B.TalentData.classes[class].name,class end
UnitFullName=function() return name,"TestRealm" end
UnitGUID=function() return "Player-"..name end
UnitLevel=function() return 19 end
UnitRace=function() return "Night Elf","NightElf",4 end
UnitFactionGroup=function() return "Alliance" end
GetNumSpecGroups=function() return 1 end
CanDualWield=function() return true end -- preserve the capability the client reported for this saved set
C_Traits=nil
ForeverSetBuilderAccountDB={}
local function login()
    ForeverSetBuilderDB={}
    B.InitTalentGuide(ForeverSetBuilderDB)
    B.shareSavedSets()
    B.OpenTalents()
    ForeverSetBuilderFrame.wizard.setStep(4)
end
login()
local panel=ForeverSetBuilderFrame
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
local function chooseClass(title)
    Click(panel.classButton)
    for _,frame in ipairs(panel.children) do
        local choice=FindButton(frame,title)
        if choice then Click(choice); return end
    end
    error("Missing class choice "..title)
end
chooseClass("Hunter")
assert(panel.planInfo.ctx.class=="HUNTER" and panel.planInfo.ctx.foreign and panel.runWindow.info.set[18])
assert(B.currentLootPlan()==rogue and B.skillRank(panel.planInfo.ctx,165)==0)
Click(panel.savedButton)
assert(book.title:GetText():find("Hunter kit • Tracker%-TestRealm") and not book.delete:IsEnabled())
Click(book.shop)
assert(book.rows[1].entry and not book.rows[1].mark:IsShown() and #ForeverSetBuilderShopping.Rows()==0)
Click(book.load)
local info=panel.runWindow.info
assert(info.ctx.class=="HUNTER" and info.ctx.race==8 and B.currentLootPlan()==rogue)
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
assert(search==B.gearItemName(info.set[panel.runWindow.rows[1].entry.slot]))
Click(panel.runWindow.savedSets); Click(book.gear); Click(book.rows[1])
assert(search==hunter.pieces[1].itemName)
Click(book.close)
chooseClass("Rogue")
assert(panel.planInfo.ctx.class=="ROGUE" and B.currentLootPlan().state==rogue.state)
print("Passed cross-character recommendations, saved sets, loot isolation and modified item clicks.")
