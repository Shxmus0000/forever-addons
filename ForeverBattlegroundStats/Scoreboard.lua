local _, S = ...

local function public(v)
    if not (issecretvalue and issecretvalue(v)) then return v end
    return nil
end
local function number(v)
    v = public(v)
    if type(v) == "number" and v == v and math.abs(v) < math.huge then return v end
end
local function stringValue(v)
    v = public(v)
    if type(v) == "string" and v ~= "" then return v end
end
local function readable(v)
    return type(public(v)) == "table" and (not canaccesstable or canaccesstable(v))
end
S.public, S.number, S.stringValue = public, number, stringValue

local function side(v)
    v = number(v)
    if v == 0 or v == 1 then return v end
end

local function copyNumbers(row, fields, info)
    for _, field in ipairs(fields) do
        local key = field[1]
        local v = number(info[key])
        if v ~= nil then row[key] = v end
    end
end

local function objective(match, row, id, name, value)
    if not id then return end
    local key = type(id) == "number" and ("stat:"..id) or ("map:"..(match.map or match.name)..":"..id)
    match.objectives[key] = name or match.objectives[key] or ("Objective "..id)
    if value ~= nil then row[key] = value end
end

local function add(match, info, index, mine, pvp)
    if not readable(info) then return end
    local guid, name = stringValue(info.guid), stringValue(info.name)
    local key = guid or name
    if not key then return end
    local alias = name and match.byName[name]
    if alias == false and not guid then return end
    -- Some refreshes omit GUIDs. Merge a name-only row when its GUID becomes available.
    if alias and not guid then key = alias end
    local row = match.players[key]
    if guid and alias == name and name and name ~= guid then
        row = row or match.players[name]
        match.players[name] = nil
        if match.selfKey == name then match.selfKey = guid end
    end
    row = row or {}
    match.players[key] = row
    if name then
        row.name = name
        if alias == false or (guid and alias and alias ~= name and alias ~= guid) then
            match.byName[name] = false
        else match.byName[name] = key end
    end
    row.faction = side(info.faction) or row.faction
    for _, attr in ipairs({"raceName","className","classToken","talentSpec"}) do
        row[attr] = stringValue(info[attr]) or row[attr]
    end
    row.roleAssigned = number(info.roleAssigned) or row.roleAssigned
    row.honorLevel = number(info.honorLevel) or row.honorLevel
    copyNumbers(row,S.fields,info)
    if match.rated then copyNumbers(row,S.ratings,info) end
    if (guid and mine.guid and guid == mine.guid) or
        (not (guid and mine.guid) and name and (name == mine.full or name == mine.short)) then
        match.selfKey, match.team = key, row.faction or match.team
    end
    local stats = info.stats
    if readable(stats) and #stats > 0 then
        for i=1,math.min(#stats,64) do
            local stat = stats[i]
            if readable(stat) then
                local id, label = number(stat.pvpStatID), stringValue(stat.name)
                if not label and id and pvp.GetMatchPVPStatColumn then
                    local column = pvp.GetMatchPVPStatColumn(id)
                    if readable(column) then label = stringValue(column.name) end
                end
                objective(match,row,id or label,label,number(stat.pvpStatValue))
            end
        end
    elseif index and GetNumBattlefieldStats and GetBattlefieldStatInfo and GetBattlefieldStatData then
        for i=1,math.min(64,number(GetNumBattlefieldStats()) or 0) do
            local label = stringValue(GetBattlefieldStatInfo(i))
            objective(match,row,label,label,number(GetBattlefieldStatData(index,i)))
        end
    end
end

local function legacy(index)
    if not GetBattlefieldScore then return end
    local name,kb,hk,d,h,f,race,class,token,damage,healing,rating,change,mmr,delta,spec = GetBattlefieldScore(index)
    if not stringValue(name) then return end
    return {name=name,killingBlows=kb,honorableKills=hk,deaths=d,honorGained=h,faction=f,
        raceName=race,className=class,classToken=token,damageDone=damage,healingDone=healing,
        rating=rating,ratingChange=change,prematchMMR=mmr,mmrChange=delta,talentSpec=spec}
end

function S.capture(match)
    local pvp = C_PvP or {}
    local mine = {guid=UnitGUID and stringValue(UnitGUID("player"))}
    if UnitFullName then
        local name, realm = UnitFullName("player")
        mine.short, realm = stringValue(name), stringValue(realm)
        if mine.short and realm then mine.full = mine.short.."-"..realm end
    end
    if pvp.IsRatedBattleground and public(pvp.IsRatedBattleground()) or
        pvp.DoesMatchOutcomeAffectRating and public(pvp.DoesMatchOutcomeAffectRating()) then match.rated = true end
    for faction=0,1 do
        local info = pvp.GetTeamInfo and pvp.GetTeamInfo(faction)
        if readable(info) then
            local team = match.teams[faction] or {}
            match.teams[faction] = team
            local size = number(info.size)
            if size and size > 0 then team.size = size end
            if match.rated then
                copyNumbers(team,{{"rating"},{"ratingNew"},{"ratingMMR"}},info)
            end
        end
    end
    local count = GetNumBattlefieldScores and number(GetNumBattlefieldScores())
    for i=1,math.min(count or 160,160) do
        local info
        if pvp.GetScoreInfo then info = pvp.GetScoreInfo(i) end
        if not (issecretvalue and issecretvalue(info)) and info == nil then info = legacy(i) end
        if not (issecretvalue and issecretvalue(info)) and info == nil and not count then break end
        add(match,info,i,mine,pvp)
    end
    if pvp.GetScoreInfoByPlayerGuid and UnitGUID then
        local function unit(token)
            local guid = stringValue(UnitGUID(token))
            if guid then add(match,pvp.GetScoreInfoByPlayerGuid(guid),nil,mine,pvp) end
        end
        unit("player")
        local raid = IsInRaid and public(IsInRaid())
        local n = GetNumGroupMembers and number(GetNumGroupMembers()) or 0
        for i=1,math.min(40,raid and n or n-1) do unit((raid and "raid" or "party")..i) end
    end
    if match.team == nil and GetBattlefieldArenaFaction then match.team = side(GetBattlefieldArenaFaction()) end
end
