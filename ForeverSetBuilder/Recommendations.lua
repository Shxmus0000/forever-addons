local _, B = ...

-- Defaults describe an accessible damage role. Role overrides remain available for
-- tanking and healing, with distinct gear and talent plans for each talent group.
local defaults={
    HUNTER={1,2,1}, WARRIOR={1,1,2}, PALADIN={3,3,3}, DRUID={2,2,2},
    PRIEST={3,3,3}, SHAMAN={2,1,1}, MAGE={3,3,3}, WARLOCK={1,2,1}, ROGUE={2,3,2},
}
local buildNames={
    HUNTER={
        {"PvE Talent Build","Beast Mastery Hunter PvP / World / Leveling Talent Build"},
        {"Pet PvE Talent Build","PvP / World / Leveling Talent Build"},
        {"Melee Hunter Build","Melee Hunter Build"},
        {"Ranged-Only Talent Build","Ranged-Only Talent Build"},
    },
    WARRIOR={{"Mortal Strike Two Handed Build"},{"Bloodthirst Dual Wield Build"},{"Shield Slam Tank Build"}},
    PALADIN={{"Light's Vigil Talent Build"},{"Deep Protection Talent Build"},{"Unsealed Wrath Talent Build"}},
    DRUID={{"Balance Default - Eclipse & DoTs"},{"Cat DPS Talent Build"},{"Restoration Default Build"},{"Bear Tank Only Talent Build"}},
    PRIEST={{"The Mitigation Machine"},{"Full Throttle Group Healer"},{"Cookie Cutter Talent Build"}},
    SHAMAN={{"Elemental PvE Raid Maximum Throughput Talent Build","PvP / World / Leveling Talent Build"},
        {"Solo and Dungeon Level 60 Build"},{"Restoration Standard Talent Build"},{"Solo and Dungeon Level 60 Build"}},
    MAGE={{"Arcane Fire Talent Build"},{"Frostfire Bolt Talent Build"},{"Deep Frost Build"}},
    WARLOCK={{"Wrack Build"},{"Demonic Pact Succubus Build"},{"Demonic Sacrifice Destruction Fire Talent Build"}},
    ROGUE={{"Mutilate Assassination"},{"Sinister Strike Combat"},{"Subtlety Bleed Build"}},
}

function B.recommendedProfile(class,level,mode,legacy)
    local choice=defaults[class]
    if not choice then return 1 end
    if mode=="PvP" then
        if class=="HUNTER" and B.talentPoints(level,legacy)<21 then return 1 end
        if class=="SHAMAN" and level<30 then return 2 end
        return choice[2]
    end
    return level<60 and choice[1] or choice[3]
end

function B.talentPoints(level,legacy)
    return math.max(0,math.min(51,math.floor(level)-9+math.max(0,math.min(5,math.floor(tonumber(legacy) or 0)))))
end

-- The Adventure Legacy tree is independent of either combat spec.
function B.characterTalentedRank()
    local db=ForeverSetBuilderDB
    local traits=C_Traits
    local config=traits and traits.GetConfigIDByTreeID and traits.GetConfigIDByTreeID(1188)
    if config and traits.GetNodeInfo and traits.ConfigHasStagedChanges and not traits.ConfigHasStagedChanges(config) then
        local node=traits.GetNodeInfo(config,110298) -- Talented (spell 1225474)
        if node and node.ID==110298 and node.maxRanks==5 and type(node.currentRank)=="number" then
            local rank=node.currentRank
            if rank>=0 and rank<=5 then
                if db then db.talentedRank=rank end
                return rank
            end
        end
    end
    return db and db.talentedRank
end

local cache={}
function B.recommendation(class,level,mode,override,legacy,guide19)
    if level==19 and mode=="PvP" and guide19 and B.twinkRecommendation then
        local rec=B.twinkRecommendation(class,guide19,legacy)
        if rec then return rec end
    end
    level=math.max(1,math.min(60,math.floor(tonumber(level) or 1)))
    legacy=math.max(0,math.min(5,math.floor(tonumber(legacy) or 0)))
    mode=mode=="PvP" and "PvP" or "PvE"
    local profileID=tonumber(override)
    if not (buildNames[class] and buildNames[class][profileID]) then
        profileID=B.recommendedProfile(class,level,mode,legacy)
    end
    local names=buildNames[class] and buildNames[class][profileID]
    if not names then return end
    local name=names[mode=="PvP" and 2 or 1] or names[1]
    if class=="HUNTER" and profileID==1 and level<60 then name=names[2] end
    local classData=B.TalentData.classes[class]
    local routes=B.LevelTalents.classes[class] and B.LevelTalents.classes[class][profileID]
    local route=routes and routes[mode][level][legacy+1]
    if not route then return nil,"No level-specific talent plan is available." end
    for _,build in ipairs(classData.builds) do
        if build.name==name then
            local count=B.talentPoints(level,legacy)
            local key=table.concat({class,profileID,mode,level,legacy},"/")
            local plan=cache[key]
            if not plan then
                plan={class=class,data=classData,level=level,legacy=legacy,profileID=profileID,mode=mode,build={source=build.source,
                    id=("level/%d/%s/%d/%d"):format(profileID,mode,level,legacy),
                    name=("Level %d %s • %s"):format(level,mode,B.profiles[class][profileID][1])},sequence={},target={},byCode={}}
                for _,t in ipairs(classData.talents) do plan.byCode[t[1]]=t end
                for code in route:gmatch(".") do
                    local t=plan.byCode[code]
                    plan.sequence[#plan.sequence+1]=t
                    plan.target[code]=(plan.target[code] or 0)+1
                end
                cache[key]=plan
            end
            local ranks,totals={}, {0,0,0}
            for _,t in ipairs(plan.sequence) do
                ranks[t[1]]=(ranks[t[1]] or 0)+1
                totals[t[3]+1]=totals[t[3]+1]+1
            end
            local objective=mode=="PvP" and "burst, control and survival" or "damage and resource efficiency"
            local role=B.profiles[class][profileID][2]
            if role=="healer" then objective=mode=="PvP" and "healing, control and survival" or "healing and mana efficiency"
            elseif role=="shield" or role=="bear" then objective="survival, mitigation and threat" end
            local note=("Level %d %s • Prioritises %s. Changing targets may require a respec."):format(level,mode,objective)
            return {profileID=profileID,plan=plan,points=count,ranks=ranks,totals=totals,note=note,legacy=legacy,
                optimized=true,objective=objective}
        end
    end
end

function B.talentRows(recommendation,order)
    local rows={}
    local r=recommendation
    if order then
        local counts={}
        for i=1,r.points do
            local t=r.plan.sequence[i]
            counts[t[1]]=(counts[t[1]] or 0)+1
            rows[#rows+1]={title=("Point %d • %s"):format(i,t[2]),
                detail=r.plan.data.trees[t[3]+1],rank=counts[t[1]].."/"..t[4]}
        end
    else
        for _,t in ipairs(r.plan.data.talents) do
            local count=r.ranks[t[1]] or 0
            if count>0 then
                rows[#rows+1]={title=t[2],detail=r.plan.data.trees[t[3]+1],rank=count.."/"..t[4]}
            end
        end
    end
    return rows
end
