local originalDB,originalCount,originalQuest=ForeverSetBuilderDB,C_Item.GetItemCount,C_QuestLog
ForeverSetBuilderDB={}
C_Item.GetItemCount=function(id) return id==3464 and 70 or 0 end
C_QuestLog=nil
local ctx={class="HUNTER",level=19,faction="A"}
local function weapon(sub)
    return {[18]={item={cls=2,sub=sub}}}
end
local bow,crossbow,gun=weapon(2),weapon(18),weapon(3)
local function pick(set,id)
    local options,index=B.ammoOptions(ctx,set,id)
    return options[index]
end
for level=1,60 do
    ctx.level=level
    for _,set in ipairs({bow,crossbow,gun}) do
        local options=B.ammoOptions(ctx,set)
        assert(#options>0)
        for i,item in ipairs(options) do
            assert(item.level<=level and (i==1 or options[i-1].dps>=item.dps))
        end
    end
end
local clock=GetServerTime
GetServerTime=function() return 1796857199 end
assert(pick(bow,274387).id==12654 and pick(gun,274388).id==13377)
GetServerTime=function() return 1796857200 end
assert(pick(bow).id==274387 and pick(gun).id==274388)
GetServerTime=clock
ctx.level=19
assert(pick(bow).id==3464 and pick(crossbow).id==3464 and pick(gun,3464).id==3465)
assert(pick(bow,10579).id==3464 and pick(bow,2515).id==2515)
assert(not pick({}) and not pick(weapon(16)))
ctx.class="ROGUE"; assert(not pick(bow));ctx.class="HUNTER"
-- Use actual ranged gear for run budgets and saved-set integration.
local items={}
for _,item in ipairs(B.items) do items[item.id]=item end
local set={[18]={item=items[6469],source={label="Drop: Lord Serpentis • Wailing Caverns",level=1},sources={}}}
local info={ctx=ctx,set=set,mode="PvP",profile=B.profiles.HUNTER[1],state={useOwned=true}}
local function runs() return B.runPlan(set,ctx,info.profile,info.mode,info.state) end
local row=runs().ammo
assert(row.id==3464 and row.questSource.quest==79980 and B.questPickup(row.questSource,"A")[1]=="Pocket Litter")
assert(row.detail:find("Auction House") and row.purchase.need==130 and row.purchase.quantity==200)
ctx.level=10
assert(not runs().ammo.questSource and runs().ammo.detail:find("Auction House"))
ctx.level=30
C_QuestLog={IsQuestFlaggedCompleted=function(id) return id==79980 end}
assert(runs().ammo.questSource.quest==1370)
ctx.foreign=true; ctx.completedQuests={[79980]=true,[1370]=true}
assert(not runs().ammo.questSource and runs().ammo.purchase.need==200)
ctx.foreign=false;ctx.level=19;C_QuestLog=nil
info.state.ammoID=2515
local vendor=runs().ammo
assert(vendor.purchase.kind=="vendor" and vendor.purchase.total==50 and vendor.detail:find("Stormwind"))
C_Item.GetItemCount=function(id) return id==2515 and 190 or 0 end
vendor=runs().ammo
assert(vendor.purchase.need==10 and vendor.purchase.buyQuantity==200 and vendor.purchase.total==50)
assert(B.snapshotSet(info,"Vendor").purchases["item:2515"].quantity==200)
ctx.faction="H";assert(runs().ammo.detail:find("Orgrimmar"));ctx.faction="A"
C_Item.GetItemCount=function(id) return id==3464 and 70 or 0 end
info.state.ammoID=nil;ctx.level=54
assert(runs().ammo.id==12654 and runs().ammo.detail:find("Lower Blackrock Spire") and not runs().ammo.purchase)
assert(not B.snapshotSet(info,"Dungeon").purchases[B.priceKey(12654)])
ctx.level=19
-- A saved outfit and a direct top-up can share a target stock of one stack.
local snap=B.snapshotSet(info,"Hunter 19")
local key=B.priceKey(3464)
assert(snap.purchases[key].quantity==130)
B.toggleAmmoPurchase(row.purchase)
local function listed()
    for _,entry in ipairs(ForeverSetBuilderShopping.Rows()) do if entry.key==key then return entry end end
end
assert(listed().remaining==130)
snap.listed=true;ForeverSetBuilderDB.savedSets={snap}
assert(listed().quantity==130 and listed().remaining==130)
ForeverSetBuilderShopping.Mark(key,true)
assert(listed().remaining==0 and snap.purchases[key].bought)
ForeverSetBuilderShopping.Mark(key,false)
B.toggleAmmoPurchase(row.purchase);assert(listed().remaining==130 and not ForeverSetBuilderDB.ammoShopping[key])
snap.listed=false;assert(not listed())
ForeverSetBuilderDB,C_Item.GetItemCount,C_QuestLog=originalDB,originalCount,originalQuest
print("Passed Hunter ammunition progression, acquisition, pricing and shopping regressions.")
