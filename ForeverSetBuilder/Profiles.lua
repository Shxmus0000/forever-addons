local _, B = ...

-- The first three entries follow the left-to-right Forever talent headers.
-- Additional entries let a player distinguish roles sharing the same tree.
B.profiles = {
    PALADIN = {{"Holy","healer",{mana=1.6/15,spellCrit=9}}, {"Protection","shield",{power=.65,holy=.7}},
        {"Retribution","strength",{holy=.4},"two"}},
    WARRIOR = {{"Arms","strength",{},"two"}, {"Fury","strength",{ap=.8,crit=9},"dual"}, {"Protection","shield",{defense=2}}},
    DRUID = {{"Balance","caster",{arcane=1.1,nature=1.1}}, {"Feral • Cat","agility",{ap=.75},"feral"},
        {"Restoration","healer",{spi=1.35}}, {"Feral • Bear","bear",{ap=.4},"feral"}},
    PRIEST = {{"Discipline","healer",{mana=1.5/15,spi=1.35}}, {"Holy","healer",{heal=1.3,spi=1.4}},
        {"Shadow","caster",{shadow=1.4}}},
    SHAMAN = {{"Elemental","caster",{nature=1.3,fire=.85}}, {"Enhancement","strength",{nature=.35,mana=.02}},
        {"Restoration","healer",{mp5=3}}, {"Enhancement • Tank","shield",{nature=.35}}},
    HUNTER = {{"Beast Mastery","bow",{}}, {"Marksmanship","bow",{rangedAP=.9,crit=9}},
        {"Survival • Melee","agility",{ap=.8,mana=.02},"two"},
        {"Survival • Ranged","bow",{rangedAP=.9}}},
    ROGUE = {{"Assassination","agility",{},"daggers"}, {"Combat","agility",{expertise=1.2},"dual"},
        {"Subtlety","agility",{ap=.9},"dual"}},
    MAGE = {{"Arcane","caster",{arcane=1.25,mana=1.25/15}}, {"Fire","caster",{fire=1.35,spellCrit=9}},
        {"Frost","caster",{frost=1.35}}},
    WARLOCK = {{"Affliction","caster",{shadow=1.35,spellHit=10}}, {"Demonology","caster",{shadow=1.15,hp=.07}},
        {"Destruction","caster",{fire=1.25,shadow=.9,spellCrit=9}}},
}
B.classBits = {WARRIOR=1,PALADIN=2,HUNTER=4,ROGUE=8,PRIEST=16,SHAMAN=64,MAGE=128,WARLOCK=256,DRUID=1024}
local starting = {PALADIN=3, PRIEST=3, DRUID=2, SHAMAN=2, MAGE=3, ROGUE=2}
local armor = {WARRIOR=4,PALADIN=4,HUNTER=3,SHAMAN=3,DRUID=2,ROGUE=2}
local weapons = {[0]=79,[1]=71,[2]=13,[3]=13,[4]=1115,[5]=1091,[6]=1031,[7]=399,[8]=7,
    [10]=1493,[13]=1101,[15]=1501,[16]=13,[18]=13,[19]=400}
local relics = {[7]="PALADIN",[8]="DRUID",[9]="SHAMAN"}

function B.maskAllows(mask, flag)
    return not mask or mask == 0 or (flag and mask % (2*flag) >= flag)
end

function B.skillRank(ctx,skill)
    ctx.skills=ctx.skills or {}
    if ctx.foreign then return ctx.skills[skill] or (ctx.knownSkills and ctx.knownSkills[skill]) or 0 end
    if ctx.skills[skill]==nil then
        local info=C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID and C_SkillInfo.GetSkillLineInfoByID(skill)
        ctx.skills[skill]=info and info.rank or 0
        if not info and GetProfessions and GetProfessionInfo then
            for _,index in pairs({GetProfessions()}) do
                local _,_,rank,_,_,_,id=GetProfessionInfo(index)
                if id==skill then ctx.skills[skill]=rank or 0 end
            end
        end
    end
    return ctx.skills[skill]
end

B.professions={{0,"Current professions"},{202,"Engineering"},{333,"Enchanting"},{165,"Leatherworking"},
    {164,"Blacksmithing"},{197,"Tailoring"},{171,"Alchemy"},{755,"Jewelcrafting"}}

function B.targetContext(ctx,level,profession)
    ctx.currentLevel=ctx.level
    if not level and (not profession or profession==0) then return ctx end
    ctx.level=math.max(1,math.min(60,math.floor(level or ctx.level)))
    ctx.planning=level~=nil
    local cap=ctx.level>=35 and 300 or (ctx.level>=20 and 225 or (ctx.level>=10 and 150 or 75))
    ctx.skills={}
    for _,entry in ipairs(B.professions) do
        if entry[1]>0 then
            local rank=B.skillRank(ctx,entry[1])
            ctx.skills[entry[1]]=level and (rank>0 and cap or 0) or rank
        end
    end
    -- A profession override limits the hypothetical plan to the selected profession.
    if profession and profession>0 then
        for _,entry in ipairs(B.professions) do ctx.skills[entry[1]]=0 end
        ctx.skills[profession]=cap
    end
    if level then ctx.skills[356]=cap end
    ctx.plannedProfession=profession and profession>0 and profession or nil
    ctx.skillCap=cap
    ctx.dual=(ctx.class=="ROGUE" and ctx.level>=10) or
        ((ctx.class=="WARRIOR" or ctx.class=="HUNTER") and ctx.level>=20)
    return ctx
end

function B.canWear(item, ctx)
    if item.level > ctx.level or (item.faction and item.faction ~= ctx.faction)
        or not B.maskAllows(item.classes,ctx.bit) or not B.maskAllows(item.races,ctx.race) then return false end
    if item.skill then
        if B.skillRank(ctx,item.skill)<math.max(1,item.rank or 1) then return false end
    end
    if item.ability then
        local known
        if ctx.foreign then known=ctx.abilities and ctx.abilities[item.ability]
        elseif C_SpellBook and C_SpellBook.IsSpellKnown then known=C_SpellBook.IsSpellKnown(item.ability) end
        if not known then return false end
    end
    local sub = item.sub or 0
    if item.cls == 11 then return ctx.class=="HUNTER" and (sub==2 or sub==3) end
    if item.cls == 2 then
        if ctx.class=="HUNTER" and (item.slot==15 or item.slot==25 or item.slot==26) then
            return sub==2 or sub==3 or sub==18
        end
        return weapons[sub] and B.maskAllows(weapons[sub],ctx.bit) and (sub ~= 6 or ctx.level >= 20)
    end
    if item.slot == 28 then return relics[sub] == ctx.class end
    if item.slot == 14 then return ctx.class=="WARRIOR" or ctx.class=="PALADIN" or ctx.class=="SHAMAN" end
    if item.slot == 16 then return true end
    local ceiling = armor[ctx.class] or 1
    if ceiling >= 3 and ctx.level < 40 then ceiling = ceiling - 1 end
    return sub <= ceiling
end

-- Priorities are per derived combat stat. Primary stats are converted in Scoring.lua.
local weights = {
    strength={hp=.038,ap=.78,crit=8,hit=8,expertise=.85,expertisePct=8,haste=.8,dps=4.8,meleeRelic=5},
    agility={hp=.038,ap=.72,crit=8,hit=8,expertise=.9,expertisePct=8,haste=.85,dps=4.8,meleeRelic=5},
    bow={mana=.02,hp=.04,rangedAP=.82,crit=8,hit=8,haste=.85,dps=5.5},
    caster={mana=.07,spi=.5,hp=.035,power=1.2,spell=1.2,mp5=1.3,spellCrit=7,spellHit=8,haste=.8,casterRelic=5},
    healer={mana=1.3/15,spi=1.05,hp=.035,power=1.05,heal=1.15,mp5=2.7,spellCrit=6,haste=.7,healingRelic=5},
    shield={hp=.175,mana=.02,armor=.055,ap=.35,crit=4,defense=1.6,dodge=1.25,parry=1.15,block=1,blockValue=.85,
        dps=1.6,hit=4,expertise=.7,expertisePct=6,tankRelic=5},
    bear={hp=.185,armor=.12,defense=1.4,dodge=1.45,dps=2,ap=.35,crit=4,hit=4,tankRelic=5},
}

function B.weights(profile, mode)
    local w = {armor=.006,spi=.05}
    for k,v in pairs(weights[profile[2]]) do w[k]=v end
    for k,v in pairs(profile[3]) do w[k]=v end
    if w.dps and profile[2]~="bow" and profile[4]~="feral" then
        w.extraSwing=8
        w.swingHaste=3.5
    end
    if profile[2]=="shield" or profile[2]=="bear" then w.absorb=.025 end
    if mode=="PvP" then
        w.hp = w.hp + .145
        w.armor = w.armor + .012
        w.freedom = 38
        w.absorb = .045
        w.pierce = profile[2]=="caster" and .9 or 0
        w.hit = (w.hit or 0)*.65
        w.spellHit = (w.spellHit or 0)*.65
        w.mp5 = (w.mp5 or 0)*.7
    end
    return w
end

function B.character()
    local _, cls = UnitClass("player")
    if not B.profiles[cls] then return end
    local faction=UnitFactionGroup("player")
    if faction~="Horde" and faction~="Alliance" then return end
    local _, _, id = UnitRace("player")
    local race = ({[95]=2^32,[96]=2^33})[id] or (id and id<=32 and 2^(id-1))
    return {class=cls,bit=B.classBits[cls],race=race,faction=faction=="Horde" and "H" or "A",
        level=B.playerLevel(),dual=CanDualWield and CanDualWield()}
end

function B.activeGroup()
    local api = C_SpecializationInfo
    return api and api.GetActiveSpecGroup and api.GetActiveSpecGroup() == 2 and 2 or 1
end

function B.groupCount()
    return (GetNumSpecGroups and GetNumSpecGroups() or B.activeGroup()) >= 2 and 2 or 1
end

local treeAliases={["Feral Combat"]=2,["Feral"]=2,["Shadow Magic"]=3,["Elemental Combat"]=1}
local function detected(id,cls)
    if not id or not C_Traits then return end
    local config = id and C_Traits.GetConfigInfo(id)
    for _,tree in ipairs(config and config.treeIDs or {}) do
        local headers = C_Traits.GetGroupDisplayInfoByTreeID(tree)
        if headers and #headers==3 then
            local ids = {headers[1].groupID,headers[2].groupID,headers[3].groupID}
            local spent = {}
            for _,g in ipairs(C_Traits.GetGroupCurrencyInfo(id,ids) or {}) do
                local currency = g.currencyInfos and g.currencyInfos[1]
                spent[g.traitNodeGroupID] = currency and currency.spent or 0
            end
            local max, winner, tied = 0,nil,false
            for index,groupID in ipairs(ids) do
                local n = spent[groupID] or 0
                if n>max then max,winner,tied=n,index,false elseif n==max then tied=true end
            end
            if winner then
                local name=headers[winner].displayName
                local tree=treeAliases[name] or winner
                for i=1,3 do if B.profiles[cls][i][1]==name then tree=i end end
                return tree,tied and "Tied trees • choose your role" or "From talents"
            end
            return nil,"No talents spent"
        end
    end
end

function B.profileForConfig(cls,id)
    local ok,index,reason = pcall(detected,id,cls)
    if ok and index then return index,reason end
    return starting[cls] or 1,(ok and reason or nil) or "Talents unavailable"
end

function B.groupConfigID(group)
    if C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
        local ok,id=pcall(C_SpecializationInfo.GetCombatConfigIDForSpecGroup,group)
        if ok then return id end
    end
end

function B.resolveProfile(cls, group, override)
    if override and B.profiles[cls][override] then return override,"Manual" end
    return B.profileForConfig(cls,B.groupConfigID(group))
end
