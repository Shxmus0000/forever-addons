local function plan(class,level,race,talents,profile)
    return {ctx={class=class,level=level,race=race,statTalents=talents or {}},mode="PvP",
        profile=B.profiles[class][profile or 1],state={enchants={}},set={}}
end

-- Numerical fixture independent of score weights. A level 19 Dwarf Hunter has
-- 193 base health, 428 base mana, and 30/42/40/29/31 baseline attributes.
local info=plan("HUNTER",19,4,{["Careful Aim"]=2,["Survivalist"]=3,["Lightning Reflexes"]=2})
local armor={id=123,slot=5,cls=4,sub=1,ilvl=25,level=1,stats={sta=3,agi=2,armor=40},effects={
    {text="Equip: +7 Attack Power",stats={ap=7}},
    {text="Use: Strength for 20 seconds",stats={str=4}},
    {text="Chance on hit: heal",stats={hp=100}}}}
local row={item=armor,roll={name="of the Monkey",stats={sta=2,agi=2}},
    enchant={spell=456,stats={hp=20}}}
info.set[5]=row
info.state.stock={[3385]=100} -- supplies are inventory goals
local total,base=B.projectedStats(info)
assert(base.str==30 and base.agi==44 and base.sta==40 and base.int==29 and base.spi==31)
assert(total.str==30 and total.agi==48 and total.sta==45 and total.hp==644 and total.mana==583)
assert(total.meleeAP==114 and total.rangedAP==142 and total.armor==136)
local enchants=B.enchants
B.enchants={{spell=789,stats={agi=3},name="Agility"}}
info.state.enchants[B.gearKey(5,row)]=789
local alt=B.projectedStats(info)
assert(alt.hp==623 and alt.agi==51,"selected alternative replaces the recommended enchant")
info.state.enchants[B.gearKey(5,row)]=99999
assert(B.projectedStats(info).hp==644,"stale overrides use the same fallback as Gear Runs")
B.enchants=enchants

local sets=B.itemSets
B.itemSets={[500]={bonuses={{count=2,stats={sta=5}},{count=3,stats={hp=40}}}}}
local ring={item={id=1000,setID=500,stats={sta=2},slot=11}}
info=plan("HUNTER",1,4)
info.set={[11]=ring,[12]=ring}
local twice,naked=B.projectedStats(info)
assert(twice.sta==naked.sta+4,"two rings supply two lots of stats")
info.set[2]={item={id=1001,setID=500,stats={},slot=2}}
local twoPiece=B.projectedStats(info)
assert(twoPiece.sta==naked.sta+9 and twoPiece.hp==twice.hp+75,"unique pieces unlock only the earned threshold")
B.itemSets=sets

for class,profiles in pairs(B.profiles) do
    for level=1,60 do
        for index,profile in ipairs(profiles) do
            for _,mode in ipairs({"PvE","PvP"}) do
                local rec=B.recommendation(class,level,mode,index,5)
                info=plan(class,level,nil,B.statTalentRanks(rec),index)
                info.mode=mode
                local s,b=B.projectedStats(info)
                for key,value in pairs(s) do assert(value==b[key] and value>=0 and value==math.floor(value)) end
                assert(s.hp>0 and s.sta>0)
                assert((s.mana~=nil)==(class~="ROGUE" and class~="WARRIOR"))
            end
        end
    end
end

info=plan("MAGE",1,64)
local gnome=B.projectedStats(info)
assert(gnome.mana==math.floor((B.characterBases.MAGE[1][7]+20+(gnome.int-20)*15)*1.05))
info=plan("HUNTER",1,8)
local low=B.projectedStats(info)
assert(low.sta==20 and low.hp==B.characterBases.HUNTER[1][6]+20)
info.set[1]={item={id=2,slot=1,stats={sta=1}}}
assert(B.projectedStats(info).hp==low.hp+15)
info=plan("ROGUE",19,64,{Vigor=2})
assert(B.projectedStats(info).energy==115 and not B.projectedStats(info).mana)
info=plan("PRIEST",60,1,{["Mental Strength"]=5,["Spiritual Guidance"]=2})
local priest=B.projectedStats(info)
assert(priest.int==132 and priest.spi==137 and priest.spell==4 and priest.heal==13)
info=plan("WARLOCK",60,128,{["Demonic Embrace"]=5,["Fel Vitality"]=3})
local lock=B.projectedStats(info)
assert(lock.sta==75 and lock.mana==math.floor((1373+20+(lock.int-20)*15)*1.15))
info=plan("DRUID",19,8,{["Heart of the Wild"]=2},2)
local _,_,form=B.projectedStats(info)
assert(form=="Caster Form")
info.ctx.level=20
local cat,_,form=B.projectedStats(info)
assert(form=="Cat Form" and cat.meleeAP==20+cat.str*2+cat.agi)
info.profile=B.profiles.DRUID[4]
local bear,_,form=B.projectedStats(info)
assert(form=="Bear Form" and bear.sta>cat.sta and bear.hp>cat.hp)
info.ctx.level=40
local _,_,dire=B.projectedStats(info)
assert(dire=="Dire Bear Form")
info=plan("HUNTER",19,2^32)
assert(B.projectedStats(info).agi==50 and B.projectedStats(info).int==34)
print("Passed projected character stats at all levels, including talent ranks, forms, resources, suffixes, enchants and set bonuses.")
