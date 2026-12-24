-- Exercise saved supply targets through their real editor, snapshot and shopping controls.
local oldDB,oldAccount=ForeverSetBuilderDB,ForeverSetBuilderAccountDB
local oldCount,oldProfit=C_Item.GetItemCount,ForeverProfitSetShopping
local bags,refreshes,additions={[3385]=3},0,0
C_Item.GetItemCount=function(id,bank) return bags[id] or 0 end
ForeverProfitSetShopping={Refresh=function(added)
    refreshes=refreshes+1
    if added then additions=additions+1 end
end}
ForeverSetBuilderDB,ForeverSetBuilderAccountDB={},{}
SlashCmdList.FOREVERSETBUILDER("19")
local panel=ForeverSetBuilderFrame
panel.wizard.setStep(5)
local editor,run,book=panel.wizard.consumables,panel.runWindow,panel.savedSets
local function setQty(value)
    local row=editor.rows[1]
    row.qty:SetText(value)
    Click(row.apply)
end
local function listed(id)
    for _,row in ipairs(ForeverSetBuilderShopping.Rows()) do if row.id==id then return row end end
end
local function openRuns()
    Click(panel.runButton)
    Click(run.stock)
end
Click(editor.categories.Mana)
assert(editor.rows[1].item.id==3385)
for _,bad in ipairs({"-2","1.5","bad","1000000"}) do
    setQty(bad)
    assert(not next(panel.planInfo.state.stock or {}),"invalid quantity changed targets")
end
setQty("10")
Click(editor.categories.Stock)
assert(editor.rows[1].item.id==3385 and editor.rows[1].qty:GetText()=="10")
openRuns()
assert(run.rows[1].entry.stockTarget==10 and run.rows[1].entry.stockNeed==7 and run.rows[1].entry.stockOwned==3)
Click(run.queueStock); Click(run.queueStock)
assert(listed(3385).remaining==7 and refreshes>=2,"retry queues only the shortfall")
assert(additions==1,"repeat queue does not request another scan")
ForeverSetBuilderShopping.Mark("item:3385",true)
Click(run.queueStock)
assert(listed(3385).remaining==0,"repeat queue preserves the bought mark")
assert(additions==1,"bought marks do not request scans")
ForeverSetBuilderShopping.Mark("item:3385",false)
assert(additions==2,"undoing a purchase refreshes the list")
Click(run.savedSets)
book.name:SetText("Arena"); Click(book.save)
local arena=ForeverSetBuilderDB.savedSets[1]
assert(arena.stock[3385]==10 and arena.stockListed and not arena.listed and not next(ForeverSetBuilderDB.stockDrafts))
assert(listed(3385).remaining==7,"naming a queued draft transfers its order once")
Click(book.close); Click(panel.consumablesButton); Click(editor.categories.Stock)
setQty("6")
assert(arena.stock[3385]==10,"draft changes cannot alter an existing snapshot")
Click(panel.wizard.back); Click(panel.savedButton)
book.name:SetText("Dungeons"); Click(book.save)
local dungeon=ForeverSetBuilderDB.savedSets[2]
assert(dungeon.stock[3385]==6 and not dungeon.stockListed and not dungeon.listed)
Click(book.close); openRuns(); Click(run.queueStock)
assert(listed(3385).remaining==13,"10 + 6 targets less the same three owned once")
Click(run.unlistStock)
assert(listed(3385).remaining==7,"remove only this set's order")
Click(run.savedSets)
assert(book.title:GetText()=="Dungeons","the book opens on the active set")
Click(book.prevSet); Click(book.load)
assert(panel.planInfo.state.stock[3385]==10 and panel.planInfo.state.stock~=arena.stock)
Click(panel.consumablesButton); Click(editor.categories.Stock); setQty("5"); Click(editor.save)
assert(arena.stock[3385]==5 and dungeon.stock[3385]==6 and listed(3385).remaining==2)
Click(panel.savedButton); Click(book.all)
bags[3385]=5
B.refreshAcquiredGear()
assert(not listed(3385) and not book.rows[1]:IsShown(),"fully stocked items disappear from the open list")
bags[3385]=4
B.refreshAcquiredGear()
assert(listed(3385).remaining==1 and book.rows[1].entry.remaining==1,"the open list shows a new shortage")
Click(book.close)
setQty("0"); Click(editor.save)
assert(not next(arena.stock) and editor.empty:IsShown() and not listed(3385))
Click(panel.wizard.back)
-- Existing snapshots load with an empty selection even after a plan with supplies.
dungeon.stock=nil
Click(panel.savedButton); Click(book.nextSet); Click(book.load)
assert(not next(panel.planInfo.state.stock) and not next(B.copyStock("old")))

-- One item can be both a reagent and a stock target. Its budget uses inventory once.
local state={stock={[3385]=10,[8411]=2},useOwned=true}
local info=panel.runWindow.info
local gear={id=1,name="Fixture",slot=15,cls=2,sub=2,ilvl=15,level=1,stats={}}
local row={item=gear,source={label="Buy: Fixture"},score=0,enchant={name="Fixture",spell=1,mats={3385,4},stats={agi=1},route="Fixture"}}
bags[3385],bags[8411]=12,1
local plan=B.runPlan({[18]=row},info.ctx,info.profile,info.mode,state)
local snap=B.snapshotSet({set={[18]=row},ctx=info.ctx,profile=info.profile,mode=info.mode,state=state},"Overlap")
assert(snap.purchases["item:3385"].quantity==2 and snap.stockReserved[3385]==2)
assert(not snap.purchases["item:8411"] and snap.stock[8411]==2)
for _,r in ipairs(plan.stock) do
    if r.id==3385 then assert(r.quantity==14 and r.stockNeed==0 and r.need==2)
    else assert(r.id==8411 and r.kind=="collect" and r.stockNeed==1) end
end
snap.listed=true; ForeverSetBuilderDB.savedSets={snap}
assert(listed(3385).remaining==2 and not listed(8411))
snap.stockForeign=true; snap.stockReserved={}
assert(listed(3385).remaining==12,"foreign supply requests never spend the viewer's stock")
ForeverSetBuilderDB,ForeverSetBuilderAccountDB=oldDB,oldAccount
C_Item.GetItemCount,ForeverProfitSetShopping=oldCount,oldProfit
print("Passed saved consumable quantities, ownership, quest collection, restocking and shopping integration checks.")
