local _, S = ...
local public, number, str = S.public, S.number, S.stringValue

function S.realm()
    return (GetNormalizedRealmName and str(GetNormalizedRealmName())) or
        (GetRealmName and str(GetRealmName()))
end

local function roster(asGroup)
    if asGroup == false then return {members={},complete=true} end
    if asGroup ~= true then return end
    -- Unit tokens can refer to the instance raid while the home party still exists.
    -- Only snapshot a roster whose tokens belong to the group that queued.
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and public(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) then return end
    local category = LE_PARTY_CATEGORY_HOME
    local count = GetNumGroupMembers and number(GetNumGroupMembers(category))
    if not count or count < 2 or count > 40 then return end
    local raid = IsInRaid and public(IsInRaid(category))
    local group = {members={},complete=true}
    local seen = {}
    local mine = UnitGUID and str(UnitGUID("player"))
    for i=1,raid and count or count-1 do
        local unit = (raid and "raid" or "party")..i
        local guid = UnitGUID and str(UnitGUID(unit))
        local isMe = (guid and mine and guid == mine) or
            (UnitIsUnit and public(UnitIsUnit(unit,"player")) == true)
        if not isMe then
            local name, realm
            if UnitFullName then name,realm = UnitFullName(unit) end
            name,realm = str(name),str(realm)
            realm = realm or S.realm()
            if name and realm and not name:find("-",1,true) then name = name.."-"..realm:gsub("%s","") end
            local key = guid or name
            if key and not seen[key] then
                seen[key] = true
                group.members[#group.members+1] = {guid=guid,name=name}
            end
        end
    end
    group.complete = #group.members == count-1
    return group
end

function S.updateQueues(db, observeNew, inBattleground)
    if not GetBattlefieldStatus then return end
    db.queues = db.queues or {}
    local maximum = GetMaxBattlefieldID and number(GetMaxBattlefieldID()) or 3
    for i=1,math.min(maximum,32) do
        local values = {GetBattlefieldStatus(i)}
        local status, name = str(values[1]), str(values[2])
        local prior = db.queues[i]
        if status == "none" then
            db.queues[i] = nil
        elseif status == "queued" or status == "confirm" or status == "active" then
            local waited = GetBattlefieldTimeWaited and number(GetBattlefieldTimeWaited(i))
            local fresh = not prior or (status == "queued" and name and prior.name and prior.name ~= name) or
                (status == "queued" and prior.status ~= "queued") or
                (status == "queued" and waited and prior.waited and waited < prior.waited)
            if fresh then
                prior = {name=name}
                db.queues[i] = prior
                if observeNew and status == "queued" then
                    -- Classic and current clients expose asGroup at different positions.
                    local asGroup
                    if str(values[6]) then asGroup = public(values[9])
                    elseif str(values[10]) then asGroup = public(values[13]) end
                    if asGroup == false or not inBattleground then prior.group = roster(asGroup) end
                end
            end
            prior.status,prior.waited = status,waited
        end
    end
end

function S.queueForMatch(db, name, map)
    local session = db.queueSession
    if not session or session.name ~= name or session.map ~= map then
        session = {name=name,map=map}
        db.queueSession = session
    end
    -- The active slot identifies the accepted queue even when several queues exist
    -- or a random queue's label differs from the battleground's name.
    local active
    for _,queue in pairs(db.queues or {}) do
        if queue.status == "active" then
            if active then return session.group end
            active = queue
        end
    end
    if active and not session.group then session.group = active.group end
    return session.group
end
