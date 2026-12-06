local checks=0
local function check(ok,message) assert(ok,message); checks=checks+1 end
local function equal(a,b,message) check(math.abs(a-b)<.000001,message) end
local rogue=B.profiles.ROGUE[2]
local hunter=B.profiles.HUNTER[1]
local rw=B.scoreWeights(rogue,"PvE",19)
equal(B.scoreStats({str=10},rw),B.scoreStats({ap=10},rw),"Rogue 10 Strength equals 10 AP")
check(B.scoreStats({ap=20},rw)>B.scoreStats({agi=10},rw),"enough direct AP beats Agility")
equal(rw.conversions.agi.meleeAP,1,"Rogue Agility grants 1 melee AP")
equal(rw.conversions.agi.crit,1/7.6,"Rogue uses level19 crit conversion")
equal(B.scoreWeights(rogue,"PvE",60).conversions.agi.crit,1/29,"Rogue uses different level60 conversion")
local hw=B.scoreWeights(hunter,"PvP",19)
equal(hw.ap,hw.rangedAP,"generic AP and ranged AP share the Hunter's combat value")
equal(hw.str,0,"Strength's melee AP does not become ranged AP")
equal(hw.conversions.agi.rangedAP,2,"Hunter Agility grants 2 ranged AP")
check(B.scoreStats({ap=30},hw)>B.scoreStats({agi=10},hw),"high AP competes with Hunter Agility")
equal(B.scoreStats({sta=10},hw),B.scoreStats({hp=150},hw),"December1 Stamina hotfix: 10 Stamina equals 150 health")
equal(rw.int,0,"Rogue gets no mana or spell-crit value from Intellect")
local ww=B.scoreWeights(B.profiles.WARRIOR[1],"PvE",19)
equal(B.scoreStats({str=10},ww),B.scoreStats({ap=20},ww),"Warrior Strength grants 2 AP")
local sw=B.scoreWeights(B.profiles.WARRIOR[3],"PvE",19)
equal(B.scoreStats({str=20},sw),B.scoreStats({ap=40,blockValue=1},sw),"shield tank Strength includes block value")
local cat=B.scoreWeights(B.profiles.DRUID[2],"PvE",19)
local bear=B.scoreWeights(B.profiles.DRUID[4],"PvE",19)
equal(cat.conversions.agi.meleeAP,1,"Cat Agility grants AP")
equal(bear.conversions.agi.meleeAP,0,"Bear Agility does not grant AP")
equal(cat.feralAP,cat.ap,"Feral-only AP equals ordinary AP in form")
equal(hw.feralAP,0,"Feral AP excluded from Hunters")
local mw=B.scoreWeights(B.profiles.MAGE[1],"PvE",19)
equal(B.scoreStats({int=10},mw),B.scoreStats({mana=150,spellCrit=10/B.statRules.classes.MAGE.spellCrit[19]},mw),
    "Intellect is mana plus level-specific spell crit")

-- Verify conservation of value across every conversion, role, level and activity.
for class,profiles in pairs(B.profiles) do
    check(#B.statRules.classes[class].crit==60 and #B.statRules.classes[class].spellCrit==60,"full conversion table")
    for _,profile in ipairs(profiles) do for level=1,60 do for _,mode in ipairs({"PvE","PvP"}) do
        local weights=B.scoreWeights(profile,mode,level)
        for primary,components in pairs(weights.conversions) do
            equal(B.scoreStats({[primary]=7},weights),7*B.scoreStats(components,weights),"primary conversion conserves score")
        end
        equal(weights.power,weights.spell+(weights.heal or 0),"universal spell power equals both channels")
        for _,school in ipairs({"arcane","fire","frost","holy","nature","shadow"}) do
            check(weights.spell>=(weights[school] or 0),"all-school damage covers "..school)
        end
        equal(weights.ap,profile[2]=="bow" and weights.rangedAP or weights.meleeAP,"AP follows role")
    end end end
end

local highTier={item={id=2,ilvl=22,quality=3},score=25}
local lowTier={item={id=1,ilvl=20,quality=3},score=25+1e-13}
check(B.rankBefore(highTier,lowTier) and not B.rankBefore(lowTier,highTier),"floating-point ties resolve by item level")
lowTier.score=25.00001
check(B.rankBefore(lowTier,highTier),"meaningful score differences still beat the tie-break")

-- Compare equal-DPS weapons in each attack channel and before the first ranged special.
local fast,slow={id=-1,cls=2,sub=2},{id=-2,cls=2,sub=2}
B.itemSpeed[-1],B.itemSpeed[-2]=2,3
local function weapon(item,slot,profile,level)
    return B.equipmentWeights(item,slot,profile,B.scoreWeights(profile,"PvE",level),level)
end
equal(weapon(fast,18,hunter,17).dps,weapon(slow,18,hunter,17).dps,"only auto shots below Multi-Shot level")
local fastBow,slowBow=weapon(fast,18,hunter,18),weapon(slow,18,hunter,18)
check(slowBow.dps>fastBow.dps and fastBow.damage>slowBow.damage,"weapon damage and flat scopes use the right speed")
equal(fastBow.dps/2,fastBow.damage,"flat damage on a 2-second bow equals half a DPS")
equal(weapon(fast,16,hunter,19).dps,0,"a ranged Hunter's melee weapon contributes passive stats")
local pull=weapon(fast,18,B.profiles.HUNTER[3],19)
check(pull.dps>0 and pull.dps<fastBow.dps and not pull.weaponStrike,"melee Hunter retains ranged pull and scope value")
equal(weapon(fast,18,rogue,19).weaponProc,0,"a Rogue's unused ranged weapon cannot trigger ranged hit procs")
equal(weapon(fast,16,B.profiles.MAGE[1],19).damage,0,"caster staff does not melee in the model")
check(weapon({id=-1,cls=2,sub=19},18,B.profiles.MAGE[1],19).dps>0,"wand retains leveling damage")
local function talented(profile,slot,talents)
    local two={id=-1,cls=2,slot=17}
    local weights=B.scoreWeights(profile,"PvE",60,{statTalents=talents})
    return B.equipmentWeights(two,slot,profile,weights,60).dps
end
equal(talented(rogue,17,{["Dual Wield Specialization"]=2}),2*talented(rogue,17,{}),"both Rogue ranks double off-hand damage")
equal(talented(rogue,16,{["Dual Wield Specialization"]=2}),talented(rogue,16,{}),"off-hand talents do not boost main hand")
equal(talented(B.profiles.WARRIOR[2],17,{["Dual Wield Specialization"]=5}),1.25*talented(B.profiles.WARRIOR[2],17,{}),"Warrior has different off-hand ranks")
equal(talented(B.profiles.WARRIOR[1],16,{["Two-Handed Weapon Specialization"]=3}),1.06*talented(B.profiles.WARRIOR[1],16,{}),"Warrior two-handed rank curve")
equal(talented(hunter,18,{["Ranged Weapon Specialization"]=5}),1.05*talented(hunter,18,{}),"Hunter ranged specialization")
B.itemSpeed[-1],B.itemSpeed[-2]=nil,nil

-- Known selected talents change the conversion, not the base AP valuation.
local hc={class="HUNTER",level=19,statTalents={["Careful Aim"]=2}}
local aim=B.scoreWeights(hunter,"PvP",19,hc)
equal(aim.int-hw.int,.4*hw.ap,"Careful Aim: 40% Intellect to AP at rank2")
hc.statTalents={["Lightning Reflexes"]=5,["Survivalist"]=5}
local survival=B.scoreWeights(hunter,"PvP",60,hc)
local normal=B.scoreWeights(hunter,"PvP",60)
equal(survival.agi,normal.agi*1.15,"Hunter Agility talent scales all Agility contributions")
equal(survival.hp,normal.hp*1.1,"Survivalist also benefits flat max-health enchants")
equal(B.scoreEffect({stats={useHealth=100}},survival,"PvP"),100*normal.hp,"max-health talent does not inflate a flat heal")
local rec=B.recommendation("HUNTER",19,"PvE",1,0)
local ranks=B.statTalentRanks(rec)
for _,talent in ipairs(rec.plan.data.talents) do equal(ranks[talent[2]],rec.ranks[talent[1]] or 0,"target talent ranks exported") end

-- Direct AP effects and equivalent primary stats rank equally through real gear/enchant paths.
local source={label="Vendor",level=1}
local oldItems,oldSources,oldEnchants,oldRolls=B.items,B.sources,B.enchants,B.rolls
B.sources={source}
B.enchants={{spell=1,name="Strength",stats={str=10}},{spell=2,name="Attack power",stats={ap=10}}}
B.rolls={{{"of Strength",{str=10}},{"of Power",{ap=20}}}}
B.items={
    {id=900001,name="Strength neck",cls=4,slot=2,sub=0,level=1,ilvl=20,quality=2,stats={str=10},sources={1}},
    {id=900002,name="AP neck",cls=4,slot=2,sub=0,level=1,ilvl=20,quality=2,stats={},effect=1,
        effects={{text="Equip: +10 Attack Power.",stats={ap=10}}},sources={1}},
    {id=900003,name="Agility neck",cls=4,slot=2,sub=0,level=1,ilvl=20,quality=2,stats={agi=10},sources={1}},
    {id=900004,name="High AP neck",cls=4,slot=2,sub=0,level=1,ilvl=20,quality=2,stats={},effect=1,
        effects={{text="Equip: +20 Attack Power.",stats={ap=20}}},sources={1}},
    {id=900005,name="Suffix neck",cls=4,slot=2,sub=0,level=1,ilvl=20,quality=2,stats={},roll=1,sources={1}},
}
local rc={class="ROGUE",bit=8,race=1,level=19,faction="A"}
local list=B.rankItems(rc,rogue,"PvE")[2]
local byID={}
for _,row in ipairs(list) do byID[row.item.id]=row end
equal(byID[900001].score,byID[900002].score,"direct AP effect equals Strength in the real ranking")
check(byID[900004].score>byID[900003].score,"real high-AP candidate outranks Agility candidate")
check(byID[900005].roll.name=="of Power","suffix selection also uses derived weights")
local enchants=B.enchantOptions(B.items[1],2,rc,rogue,"PvE")
equal(enchants[1].score,enchants[2].score,"AP and equivalent Strength enchants score equally")
local explanation=table.concat(B.scoreExplanation(byID[900001],{mode="PvE"},{}),"\n")
check(explanation:match("10 Strength %-> 10.00 Melee AP"),"tooltip explains the conversion")
B.items,B.sources,B.enchants,B.rolls=oldItems,oldSources,oldEnchants,oldRolls

local ids={}
for _,item in ipairs(B.items) do ids[item.id]=item end
local rune=assert(ids[19120],"Rune of the Guard Captain missing")
local found=false
for _,effect in ipairs(rune.effects) do
    if effect.stats.ap==14 then found=true; check(effect.unmodeled,"conditional extra AP remains flagged") end
end
check(found,"Rune's guaranteed 14 AP is retained")
print(("Passed %d class-stat, direct-AP and talent-conversion assertions."):format(checks))
