local _, Q = ...
local cache = {}
local function normal(name) return tostring(name or ""):lower():gsub("[^%w]", "") end

function Q.TalentClass()
    if UnitClass then local _, class = UnitClass("player"); return class end
end

function Q.TalentPlan(class, id)
    local c = Q.TalentData.classes[class]
    if not c then return end
    local guide,points=tostring(id):match("^twink19/([%w]+)/(%d+)$")
    if guide and Q.twinkRecommendation then
        local rec=Q.twinkRecommendation(class,guide,tonumber(points))
        return rec and rec.plan.build.id==id and rec.plan or nil
    end
    local role,mode,level,legacy=tostring(id):match("^level/(%d+)/(Pv[EP])/(%d+)/(%d+)$")
    if role then
        local rec=Q.recommendation(class,tonumber(level),mode,tonumber(role),tonumber(legacy))
        return rec and rec.plan.build.id==id and rec.plan or nil
    end
    for _, build in ipairs(c.builds) do
        if build.id == id then
            local key = class .. ":" .. id
            if cache[key] then return cache[key] end
            local p = {class=class, data=c, build=build, sequence={}, target={}, byCode={}}
            for i, t in ipairs(c.talents) do
                p.byCode[t[1]] = t
                p.target[t[1]] = tonumber(build.target:sub(i,i)) or 0
            end
            local pending, ranks, totals = {}, {}, {0,0,0}
            for char in build.code:match("^[^~]+"):gmatch(".") do pending[#pending+1]=char end
            while #pending>0 do
                local chosen
                for i, code in ipairs(pending) do
                    local t = p.byCode[code]
                    if t and (ranks[code] or 0)<t[4] and totals[t[3]+1]>=t[5]
                        and (not t[6] or (ranks[t[6]] or 0)>=(t[7] or 0)) then chosen=i; break end
                end
                if not chosen then return nil, "The bundled build has an invalid spending order." end
                local code=table.remove(pending,chosen)
                local t=p.byCode[code]
                ranks[code]=(ranks[code] or 0)+1; totals[t[3]+1]=totals[t[3]+1]+1
                p.sequence[#p.sequence+1]=t
            end
            for code, rank in pairs(p.target) do
                if (ranks[code] or 0)~=rank then return nil, "The bundled build target does not match its route." end
            end
            cache[key]=p; return p
        end
    end
end

function Q.TalentAllocation(plan, level, legacy)
    local ranks, totals = {}, {0,0,0}
    level=math.max(1,math.min(60,math.floor(tonumber(level) or 60)))
    for i=1,math.min(#plan.sequence,Q.talentPoints(level,legacy or plan.legacy)) do
        local t=plan.sequence[i]; ranks[t[1]]=(ranks[t[1]] or 0)+1; totals[t[3]+1]=totals[t[3]+1]+1
    end
    return ranks, totals
end

function Q.ActiveTalentSpec()
    local get=C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup
    if not get then return 1 end -- Single-spec clients without the group API.
    local ok,spec=pcall(get)
    if ok and (spec==1 or spec==2) then return spec end
    -- Do not guess a slot during login or a spec transition.
end

local function talentBuilds()
    if not Q.db then return end
    if type(Q.db.talentBuilds)~="table" then Q.db.talentBuilds={} end
    local legacy,active=Q.db.talentBuild,Q.ActiveTalentSpec()
    if legacy and active then
        if type(legacy)=="table" and Q.TalentPlan(legacy.class,legacy.id) and not Q.db.talentBuilds[active] then
            Q.db.talentBuilds[active]={class=legacy.class,id=legacy.id}
        end
        Q.db.talentBuild=nil
    end
    return Q.db.talentBuilds
end

-- A level-up event can arrive before UnitLevel reflects the new level.
function Q.playerLevel()
    return math.max(UnitLevel("player"),Q.lastLevelUp or 0)
end

function Q.FollowTalentBuild(class, id, spec, autoLegacy)
    if class~=Q.TalentClass() then return false end
    local plan=Q.TalentPlan(class,id)
    if not plan then return false end
    spec=spec or Q.ActiveTalentSpec()
    if spec~=1 and spec~=2 then return false end
    local builds=talentBuilds()
    if not builds then return false end
    -- A future target becomes live once reached. An intentionally lower preview stays fixed.
    builds[spec]={class=class,id=id,autoLegacy=autoLegacy,fixedPreview=plan.level and plan.level<Q.playerLevel()}
    return true
end

function Q.StopFollowingTalentBuild(spec)
    spec=spec or Q.ActiveTalentSpec()
    if spec~=1 and spec~=2 then return false end
    local builds=talentBuilds()
    if not builds then return false end
    builds[spec]=nil
    return true
end

-- Level-specific optimizations can redistribute earlier points. Keep the followed
-- order and extend it with legal picks from the new target as the character grows.
local continued={}
local function continuePlan(plan,route)
    local hit=continued[plan.class]
    if hit and hit.base==plan and hit.route==route then return hit.plan,hit.route end
    local sequence,ranks,totals={}, {}, {0,0,0}
    local function legal(t)
        return t and (ranks[t[1]] or 0)<t[4] and totals[t[3]+1]>=t[5]
            and (not t[6] or (ranks[t[6]] or 0)>=(t[7] or 0))
    end
    local function add(t)
        local code,tree=t[1],t[3]+1
        sequence[#sequence+1]=t
        ranks[code]=(ranks[code] or 0)+1
        totals[tree]=totals[tree]+1
    end
    for code in route:gmatch(".") do
        local t=plan.byCode[code]
        if not legal(t) or #sequence>=#plan.sequence then return plan end
        add(t)
    end
    while #sequence<#plan.sequence do
        local nextTalent
        for _,t in ipairs(plan.sequence) do
            if (ranks[t[1]] or 0)<plan.target[t[1]] and legal(t) then nextTalent=t; break end
        end
        if not nextTalent then return plan end
        add(nextTalent)
        route=route..nextTalent[1]
    end
    local result={class=plan.class,data=plan.data,build=plan.build,level=plan.level,legacy=plan.legacy,
        profileID=plan.profileID,mode=plan.mode,byCode=plan.byCode,target=ranks,sequence=sequence}
    continued[plan.class]={base=plan,plan=result,route=route}
    return result,route
end

function Q.FollowedTalentPlan(spec)
    local builds=talentBuilds()
    spec=spec or Q.ActiveTalentSpec()
    local saved=builds and spec and builds[spec]
    if type(saved)~="table" or saved.class~=Q.TalentClass() then return end
    local plan=Q.TalentPlan(saved.class,saved.id)
    if plan and plan.level then
        -- Old default-rank guides should pick up the character's learned perk.
        -- Previously chosen nonzero ranks remain exact saved previews.
        if saved.autoLegacy==nil then
            local pref=Q.db.groups and Q.db.groups[spec]
            saved.autoLegacy=plan.legacy==0 and not (pref and pref.legacy~=nil)
        end
        local rank=saved.autoLegacy and Q.characterTalentedRank()
        local current=math.min(60,Q.playerLevel())
        -- Older saves set followLevel=false for every bracket guide, including live ones.
        local level=saved.fixedPreview and plan.level or math.max(current,plan.level)
        if level~=plan.level or (rank and rank~=plan.legacy) then
            local rec=Q.recommendation(saved.class,level,plan.mode,plan.profileID,rank or plan.legacy,plan.guide19)
            local updated=rec and rec.plan
            if updated then
                if level>plan.level and #updated.sequence>=#plan.sequence then
                    -- Release the matching wizard target only when it is outgrown.
                    -- A different saved set or a newly selected preview stays put.
                    local pref=Q.db.groups and Q.db.groups[spec]
                    if pref and pref.target==plan.level and pref.mode==plan.mode
                        and pref.custom~=table.concat({saved.class,plan.profileID,plan.mode,plan.level},"/")
                        and (not pref.override or pref.override==plan.profileID)
                        and (not plan.guide19 or pref.guide19==plan.guide19) then
                        pref.target=nil
                    end
                    if not saved.route then
                        local codes={}
                        for _,t in ipairs(plan.sequence) do codes[#codes+1]=t[1] end
                        saved.route=table.concat(codes)
                    end
                else saved.route=nil end
                saved.id,plan=updated.build.id,updated
            end
        end
        if saved.route then plan,saved.route=continuePlan(plan,saved.route) end
    end
    return plan
end

-- Read only the active character configuration. Never spend, refund or commit points.
function Q.ReadTalentAllocation(plan, spec)
    if not C_Traits then
        return nil, "Live talent APIs are unavailable on this client."
    end
    spec=spec or Q.ActiveTalentSpec()
    if not spec or spec~=Q.ActiveTalentSpec() then return nil,"Waiting for your active specialization." end
    local configID
    if C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
        configID=C_SpecializationInfo.GetCombatConfigIDForSpecGroup(spec)
    else
        configID=C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    end
    local config=configID and C_Traits.GetConfigInfo(configID)
    if not config or not config.treeIDs or #config.treeIDs==0 then return nil, "Waiting for your active talent configuration." end
    local byName, matched, seen, ranks, nodes = {}, {}, {}, {}, {}
    for _, t in ipairs(plan.data.talents) do
        local name=normal(t[2])
        if byName[name]~=nil then byName[name]=false else byName[name]=t end
    end
    for _, treeID in ipairs(config.treeIDs) do
        local ids=C_Traits.GetTreeNodes(treeID)
        if not ids then return nil,"Waiting for the talent tree." end
        for _, nodeID in ipairs(ids) do
            if not seen[nodeID] then
                seen[nodeID]=true
                local node=C_Traits.GetNodeInfo(configID,nodeID)
                if not node then return nil,"Waiting for talent details." end
                local spent=node.ranksPurchased or 0
                if node.isVisible or spent>0 then
                    local entryID=node.activeEntry and node.activeEntry.entryID or (node.entryIDs and node.entryIDs[1])
                    local entry=entryID and C_Traits.GetEntryInfo(configID,entryID)
                    local def=entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                    local name=def and ((def.overrideName and def.overrideName~="" and def.overrideName) or (def.spellID and C_Spell and C_Spell.GetSpellName(def.spellID)))
                    local t=byName[normal(name)]
                    if t then
                        if Q.talentIcons then Q.talentIcons[plan.class..":"..t[1]]=(def.overrideIcon and def.overrideIcon~=0 and def.overrideIcon) or Q.SpellIcon(def.spellID) end
                        if matched[t[1]] or (node.maxRanks and node.maxRanks~=t[4]) then
                            return nil,"Talent data differs from the guide; live advice is paused."
                        end
                        matched[t[1]]=true; ranks[t[1]]=spent; nodes[t[1]]=node
                    elseif spent>0 then return nil,"A spent talent could not be matched. Live advice requires matching English talent data." end
                end
            end
        end
    end
    for code, rank in pairs(plan.target) do
        if rank>0 and not matched[code] then return nil,"Guide talents could not be matched. Check the client language and guide version." end
    end
    if spec~=Q.ActiveTalentSpec() then return nil,"Your specialization is changing; live advice is paused." end
    return {configID=configID,spec=spec,ranks=ranks,nodes=nodes,
        staged=C_Traits.ConfigHasStagedChanges and C_Traits.ConfigHasStagedChanges(configID) or false}
end

function Q.EvaluateTalents(plan, live)
    local result={plan=plan,live=live,excess={},spent=0,totals={0,0,0}}
    for _, t in ipairs(plan.data.talents) do
        local rank=live.ranks[t[1]] or 0
        result.spent=result.spent+rank; result.totals[t[3]+1]=result.totals[t[3]+1]+rank
        if rank>(plan.target[t[1]] or 0) then
            result.excess[#result.excess+1]=t[2].." ("..rank.."; build wants "..(plan.target[t[1]] or 0)..")"
        end
    end
    if #result.excess>0 then
        result.state=live.staged and "undo" or "respec"
        result.message=(live.staged and "Undo pending changes; allocation differs from the build: " or "Respec needed to follow this build: ")..table.concat(result.excess,", ")
        return result
    end
    local counts={}
    for _, t in ipairs(plan.sequence) do
        local code=t[1]; counts[code]=(counts[code] or 0)+1
        if counts[code]>(live.ranks[code] or 0) and result.totals[t[3]+1]>=t[5]
            and (not t[6] or (live.ranks[t[6]] or 0)>=(t[7] or 0)) then result.next=t; break end
    end
    if not result.next then result.state="complete"; result.message="Build complete. Your allocation matches the guide."
    else
        result.state="next"
        local t=result.next
        result.node=live.nodes and live.nodes[t[1]]
        result.message="Next: "..t[2].." - rank "..((live.ranks[t[1]] or 0)+1).."/"..t[4].." ("..plan.data.trees[t[3]+1]..")"
        if result.node and result.node.canPurchaseRank==false then result.message=result.message..". When available." end
        if live.staged then result.message=result.message.." [Includes pending changes]" end
    end
    return result
end

function Q.TalentAdvice(plan)
    local spec=Q.ActiveTalentSpec()
    if not spec then return {state="none",message="Waiting for your active specialization."} end
    plan=plan or Q.FollowedTalentPlan(spec)
    if not plan then return {state="none",message="No build followed for active spec "..spec..". Choose a build and click Follow spec "..spec.."."} end
    local ok, live, reason=pcall(Q.ReadTalentAllocation,plan,spec)
    if not ok then reason="Talent data is not ready; live advice is paused."; live=nil end
    if not live then return {state="unknown",message=reason,plan=plan} end
    return Q.EvaluateTalents(plan,live)
end
