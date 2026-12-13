local _, B = ...

local profileClasses={}
for class,profiles in pairs(B.profiles) do for _,profile in ipairs(profiles) do profileClasses[profile]=class end end

function B.statTalentRanks(recommendation)
    local result={}
    if recommendation then
        for _,talent in ipairs(recommendation.plan.data.talents) do
            result[talent[2]]=recommendation.ranks[talent[1]] or 0
        end
    end
    return result
end

-- Model recorded primary-stat talents from the selected target allocation, never
-- the active character's different build. Other talent interactions are not simulated.
function B.primaryConversions(profile,level,ctx)
    local class=ctx and ctx.class or profileClasses[profile]
    local rule=assert(B.statRules.classes[class],"Unknown class for stat conversion")
    local talents=ctx and ctx.statTalents or {}
    local function rank(name) return talents[name] or 0 end
    local strength,agility,stamina,intellect,spirit,health=1,1,1,1,1,1
    local intAP,spiritHeal,spiritSpell=0,0,0
    if class=="HUNTER" then
        agility=1+.03*rank("Lightning Reflexes")
        health=1+.02*rank("Survivalist")
        intAP=.2*rank("Careful Aim")
    elseif class=="PALADIN" then
        strength=1+.02*rank("Divine Strength")
        intellect=1+.02*rank("Divine Intellect")
    elseif class=="SHAMAN" then
        intellect=1+.02*rank("Ancestral Knowledge")
        intAP=({0,.33,.66,1})[math.min(3,rank("Mental Dexterity"))+1]
    elseif class=="DRUID" then
        intellect=1+.02*rank("Heart of the Wild")
        if profile[4]=="feral" and profile[2]=="bear" then stamina=1+.04*rank("Heart of the Wild")
        elseif profile[4]=="feral" then strength=1+.02*rank("Heart of the Wild") end
        spirit=1+.05*rank("Living Spirit")
    elseif class=="PRIEST" then
        intellect=1+.03*rank("Mental Strength")
        spiritHeal=.05*rank("Spiritual Guidance")
        spiritSpell=.016*rank("Spiritual Guidance")
    end
    local manaUser=class~="ROGUE" and class~="WARRIOR"
    local cat=class=="DRUID" and profile[4]=="feral" and profile[2]~="bear"
    local shield=profile[2]=="shield" and (class=="WARRIOR" or class=="PALADIN" or class=="SHAMAN")
    local c={
        str={meleeAP=rule.strengthAP*strength,blockValue=shield and strength/20 or 0},
        agi={meleeAP=(cat and 1 or rule.agilityAP)*agility,rangedAP=rule.agilityRAP*agility,
            crit=agility/rule.crit[level],armor=B.statRules.armorPerAgility*agility},
        sta={hp=B.statRules.healthPerStamina*stamina},
        int={mana=manaUser and B.statRules.manaPerIntellect*intellect or 0,
            spellCrit=manaUser and intellect/rule.spellCrit[level] or 0,ap=intAP*intellect},
        spi={spiritUtility=spirit,heal=spiritHeal*spirit,spell=spiritSpell*spirit},
    }
    return c,health,class
end

-- The same units and level scaling apply to items, suffixes, set bonuses and enchants.
function B.scoreWeights(profile,mode,level,ctx)
    local w=B.weights(profile,mode)
    local conversions,health,class=B.primaryConversions(profile,level,ctx)
    local scale=.25+.75*level/60
    for _,key in ipairs({"hit","crit","spellHit","spellCrit","expertisePct"}) do
        w[key]=(w[key] or 0)*scale
    end
    local talents=ctx and ctx.statTalents or {}
    if class=="HUNTER" then
        w.rangedWeaponBonus=.01*(talents["Ranged Weapon Specialization"] or 0)
    elseif class=="WARRIOR" or class=="ROGUE" then
        local perRank=class=="ROGUE" and .50 or .05
        w.offhandWeaponBonus=perRank*(talents["Dual Wield Specialization"] or 0)
        if class=="WARRIOR" then w.twoHandWeaponBonus=.02*(talents["Two-Handed Weapon Specialization"] or 0) end
    elseif class=="PRIEST" then
        w.shadow=(w.shadow or 0)*(1+.02*(talents.Darkness or 0))
    end
    -- Unrestricted spell damage covers every school the spec values. Spell
    -- power grants both damage and healing, just like the two explicit bonuses.
    w.spell=math.max(w.spell or 0,w.arcane or 0,w.fire or 0,w.frost or 0,w.holy or 0,w.nature or 0,w.shadow or 0)
    w.power=w.spell+(w.heal or 0)
    if profile[2]=="bow" and level>=18 then w.weaponStrike="Multi-Shot"
    elseif profile==B.profiles.ROGUE[2] then w.weaponStrike="Sinister Strike"
    elseif (talents["Mortal Strike"] or 0)>0 then w.weaponStrike="Mortal Strike"
    elseif (talents["Stormstrike"] or 0)>0 then w.weaponStrike="Stormstrike" end
    w.healHealth=w.hp or 0
    w.hp=w.healHealth*health
    w.mana=(class=="ROGUE" or class=="WARRIOR") and 0 or (w.mana or 0)
    w.meleeAP=profile[2]=="bow" and 0 or (w.ap or 0)
    w.rangedAP=profile[2]=="bow" and (w.rangedAP or 0) or 0
    -- Generic item AP benefits the role's attack channel once. Strength supplies
    -- melee AP, so it never masquerades as ranged AP for a ranged Hunter.
    w.ap=w.meleeAP+w.rangedAP
    w.feralAP=profile[4]=="feral" and w.meleeAP or 0
    w.spiritUtility=w.spi or 0
    -- Mana-using physical profiles otherwise had no value at all for MP5.
    -- Value 30 sec of regeneration in PvP and 60 sec in PvE in mana units.
    if (w.mp5 or 0)==0 and w.mana>0 then w.mp5=w.mana*(mode=="PvP" and 6 or 12) end
    w.hp5=w.healHealth*(mode=="PvP" and 2 or 6)
    w.resist=mode=="PvP" and .22 or .06
    w.schoolResist=w.resist/5
    w.speed=mode=="PvP" and 3 or 1.1
    w.dodgePct=w.dodge and w.dodge*10 or .5
    w.parryPct=w.parry and w.parry*10 or .5
    w.blockPct=w.block and w.block*10 or 0
    w.attackHaste=(w.dps or 0)*.65*scale
    if profileClasses[profile]=="HUNTER" then
        local rangedDPS=profile[2]=="bow" and w.dps or .12
        w.rangedHaste=rangedDPS*.65*scale
    end
    w.spellHaste=(w.spellCrit or 0)*.8
    w.polyCleanse=mode=="PvP" and 20 or 0
    for primary,components in pairs(conversions) do
        w[primary]=B.scoreStats(components,w)
    end
    w.conversions=conversions
    w.healthMultiplier=health
    return w
end

function B.weaponWeight(item,slot,profile,w,level)
    if item.cls~=2 then return 0 end
    if slot==18 then
        if profile[2]=="bow" then return w.dps end
        -- Melee Survival can still pull at range and use a scope.
        if profileClasses[profile]=="HUNTER" then return .12 end
        if item.sub==19 then return math.max(.2,1.2-level/60) end
        return 0
    end
    if (slot~=16 and slot~=17) or profile[4]=="feral" or profile[2]=="bow" then return 0 end
    if not w.dps then return 0 end
    return slot==17 and w.dps*.5 or w.dps
end

function B.equipmentWeights(item,slot,profile,w,level,class)
    local result={}
    for k,v in pairs(w) do result[k]=v end
    local swing=B.weaponWeight(item,slot,profile,w,level)
    local speed=B.itemSpeed[item.id] or 2.5
    -- Single-target comparison at one extra weapon-damage attack per ten
    -- seconds. Speed affects the damage of that strike independently of auto DPS.
    local strike=w.weaponStrike and ((profile[2]=="bow" and slot==18) or
        (profile[2]~="bow" and slot==16)) and swing>0
    result.weaponStrike=strike and w.weaponStrike or nil
    local rate=strike and .1 or 0
    local talentBonus=(slot==18 and w.rangedWeaponBonus) or (slot==17 and w.offhandWeaponBonus)
        or (slot==16 and item.slot==17 and w.twoHandWeaponBonus) or 0
    local weaponDamage=swing*(1+talentBonus)
    result.weaponTalentBonus=talentBonus
    result.dps=weaponDamage*(1+speed*rate)
    result.damage=weaponDamage*(1/speed+rate)
    result.weaponProc=swing/60
    result.procStr=swing>0 and slot~=18 and (w.str or 0)*.23 or 0
    result.fireProc=slot~=18 and swing/60 or 0
    return result
end

-- Round only for ordering so equal scores have the same tie-break on every client.
function B.scoreOrder(score)
    return math.floor(score*100000+.5)
end

function B.scoreStats(stats,w)
    local score=0
    for key,n in pairs(stats or {}) do score=score+n*(w[key] or 0) end
    return score
end

function B.scoreEffect(effect,w,mode)
    local score=B.scoreStats(effect.stats,w)
    local stats=effect.stats or {}
    local health=(stats.useHealth or 0)+(stats.reserveHealth or 0)
    local mana=(stats.useMana or 0)+(stats.reserveMana or 0)
    if mode=="PvP" then
        score=score+health*(w.healHealth or w.hp)+mana*w.mana
    elseif effect.cooldown and effect.cooldown>0 then
        score=score+(health*(w.hp5 or 0)+mana*(w.mp5 or 0))*5/effect.cooldown
    end
    return score
end

function B.itemScore(item,slot,profile,w,level,mode,roll,class,shared)
    local weights=shared or B.equipmentWeights(item,slot,profile,w,level,class)
    local base=B.scoreStats(item.stats,weights)
    local suffix=B.scoreStats(roll and roll.stats,weights)
    local effects,uncertain=0,false
    for _,e in ipairs(item.effects or {}) do
        effects=effects+B.scoreEffect(e,weights,mode)
        uncertain=uncertain or e.unmodeled or e.estimated
    end
    return base+suffix+effects,{base=base,suffix=suffix,effects=effects,uncertain=uncertain,weights=weights}
end

local statNames={str="Strength",agi="Agility",sta="Stamina",int="Intellect",spi="Spirit",
    rangedHaste="Ranged attack speed (%)",ap="Attack power",meleeAP="Melee AP",rangedAP="Ranged AP",feralAP="Feral AP",
    hp="Health",mana="Mana",crit="Crit (%)",spellCrit="Spell crit (%)",armor="Armor",
    blockValue="Block value",spiritUtility="Spirit regen estimate",heal="Healing",spell="Spell damage",
    power="Spell power",mp5="Mana per 5 sec"}

local enchantFormats={
    dodgePct="+%g%% Dodge", speed="+%g%% Movement Speed", crit="+%g%% Critical Strike",
    spellCrit="+%g%% Spell Critical Strike", defense="+%g Defense", damage="+%g Weapon Damage",
    fireProc="Chance on hit for %g Fire damage", procStr="Chance on hit for +%g Strength",
    arcane="+%g Arcane Spell Damage", fire="+%g Fire Spell Damage", frost="+%g Frost Spell Damage",
    holy="+%g Holy Spell Damage", nature="+%g Nature Spell Damage", shadow="+%g Shadow Spell Damage",
}
local primary={str=true,agi=true,sta=true,int=true,spi=true}

function B.enchantLabel(enchant)
    local stats=enchant.stats or {}
    local all=stats.str and stats.str==stats.agi and stats.str==stats.sta and stats.str==stats.int and stats.str==stats.spi
    local bonuses={}
    if all then bonuses[1]=("+%g All Stats"):format(stats.str) end
    for key,value in pairs(stats) do
        if not (all and primary[key]) and not (key=="spellCrit" and value==stats.crit) then
            local format=enchantFormats[key]
            local name=statNames[key] or key
            if key=="resist" then name=enchant.resistance or "Resistance" end
            if key=="damage" and enchant.kit then format="+%g Ranged Weapon Damage" end
            bonuses[#bonuses+1]=format and format:format(value) or ("+%g %s"):format(value,name)
        end
    end
    if #bonuses==0 then return enchant.name end
    table.sort(bonuses)
    -- Libram variants already have their stat in parentheses in the catalogue name.
    local name=enchant.name:gsub(" %([^()]+ %+[%.%d]+%)$","")
    return table.concat(bonuses,", ").." • "..name
end

function B.addGearStats(tooltip,stats)
    local lines={}
    for key,value in pairs(stats or {}) do
        lines[#lines+1]=("+%g %s"):format(value,statNames[key] or key)
    end
    table.sort(lines)
    for _,line in ipairs(lines) do tooltip:AddLine(line,1,1,1) end
end

function B.statScoreLines(stats,w)
    local lines,keys={},{}
    for key in pairs(stats or {}) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local n=stats[key]
        local components=w.conversions and w.conversions[key]
        local detail={}
        for stat,factor in pairs(components or {}) do
            if factor~=0 then
                local value=n*factor*(stat=="hp" and (w.healthMultiplier or 1) or 1)
                detail[#detail+1]=("%.2f %s"):format(value,statNames[stat] or stat)
            end
        end
        table.sort(detail)
        lines[#lines+1]=("%g %s%s = %.2f pts"):format(n,statNames[key] or key,
            #detail>0 and " -> "..table.concat(detail," + ") or "",n*(w[key] or 0))
    end
    return lines
end

function B.scoreExplanation(row,context,set)
    local lines={}
    local d=row.breakdown
    if d then
        lines[#lines+1]=("Item %.2f + suffix %.2f + effects %.2f + enchant %.2f = %.2f points"):format(
            d.base,d.suffix,d.effects,d.enchant or 0,row.score)
        for _,line in ipairs(B.statScoreLines(row.item.stats,d.weights)) do lines[#lines+1]=line end
        if (d.weights.weaponTalentBonus or 0)>0 and row.item.cls==2 then
            lines[#lines+1]=("Selected talents grant +%g%% weapon damage in this hand."):format(d.weights.weaponTalentBonus*100)
        end
        if d.weights.weaponStrike then
            lines[#lines+1]=d.weights.weaponStrike.." estimate assumes one extra weapon-damage attack per 10 sec on one target."
        end
        if row.roll and row.roll.stats then
            lines[#lines+1]="Random suffix contributions"
            for _,line in ipairs(B.statScoreLines(row.roll.stats,d.weights)) do lines[#lines+1]=line end
        end
        for _,e in ipairs(row.item.effects or {}) do
            lines[#lines+1]=e.text
            lines[#lines+1]=("Effect points: %.2f%s"):format(B.scoreEffect(e,d.weights,context.mode),
                e.note and " • "..e.note or "")
            if e.cooldown then lines[#lines+1]=("Cooldown: %g sec%s"):format(e.cooldown,e.charges and " • "..e.charges.." charges" or "") end
        end
        if row.enchant then
            lines[#lines+1]="Enchant contributions"
            for _,line in ipairs(B.statScoreLines(row.enchant.stats,d.weights)) do lines[#lines+1]=line end
        end
        lines[#lines+1]="Primary stats are valued through the combat stats they grant. Crit conversion uses your target level."
        lines[#lines+1]="Equipment values assume total Stamina/Intellect above 20; Agility's dodge and external buffs are not modeled. Spirit regeneration remains estimated."
    end
    if row.item.setID and B.itemSets[row.item.setID] then
        local data=B.itemSets[row.item.setID]
        local count,seen=0,{}
        for _,pick in pairs(set or {}) do
            if pick.item.setID==row.item.setID and not seen[pick.item.id] then
                count=count+1; seen[pick.item.id]=true
            end
        end
        lines[#lines+1]=data.name.." • "..count.." pieces in current plan"
        for _,e in ipairs(data.bonuses) do
            lines[#lines+1]=("%d pieces%s: %s"):format(e.count,count>=e.count and " (active)" or "",e.text)
            if e.note then lines[#lines+1]=e.note end
        end
    end
    if row.planDelta then lines[#lines+1]=("Complete-plan change after choosing this item: %+.2f points (includes set bonuses and both hands)"):format(row.planDelta) end
    if row.enchant then
        for _,key in ipairs({"procStr","fireProc"}) do
            if row.enchant.stats[key] then lines[#lines+1]="Enchant proc estimate assumes continuous melee contact: Crusader 23% uptime; Fiery 1 proc/min."; break end
        end
    end
    return lines
end
