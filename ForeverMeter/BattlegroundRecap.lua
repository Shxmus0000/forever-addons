local _, Meter = ...
local public, readable = Meter.publicValue, Meter.readableTable

local function matchesPlayer(info, guid, short, full)
    local id = public(info.guid)
    if id and guid then return id == guid end
    local name = public(info.name)
    return name and (name == full or name == short)
end

local function scoreboardRow(i)
    if C_PvP and C_PvP.GetScoreInfo then
        local info = C_PvP.GetScoreInfo(i)
        if readable(info) then return info end
        if (issecretvalue and issecretvalue(info)) or type(info) == "table" then return false end
    end
    if not GetBattlefieldScore then return end
    local name, kb, hk, deaths, honour, faction, _, _, _, damage, healing = GetBattlefieldScore(i)
    if not public(name) then return end
    return {name = name, killingBlows = kb, honorableKills = hk, deaths = deaths, honorGained = honour,
        faction = faction, damageDone = damage, healingDone = healing}
end

local function appendObjectives(rows, me, playerIndex)
    local stats = me.stats
    if readable(stats) and #stats > 0 then
        for _, stat in ipairs(stats) do
            if readable(stat) then
                local id, name = public(stat.pvpStatID), public(stat.name)
                if (not name or name == "") and id and C_PvP and C_PvP.GetMatchPVPStatColumn then
                    local column = C_PvP.GetMatchPVPStatColumn(id)
                    if readable(column) then name = public(column.name) end
                end
                if name and name ~= "" then rows[#rows + 1] = {name, public(stat.pvpStatValue)} end
            end
        end
    elseif playerIndex and GetNumBattlefieldStats and GetBattlefieldStatInfo and GetBattlefieldStatData then
        for i = 1, public(GetNumBattlefieldStats()) or 0 do
            local name = public(GetBattlefieldStatInfo(i))
            if name then rows[#rows + 1] = {name, public(GetBattlefieldStatData(playerIndex, i))} end
        end
    end
end

function Meter.battlegroundResult()
    if GetBattlefieldWinner then
        local winner = public(GetBattlefieldWinner())
        if winner ~= nil then return winner end
    end
    local states = Enum and Enum.PvPMatchState
    if states and states.Complete and C_PvP and C_PvP.GetActiveMatchState and C_PvP.GetActiveMatchWinner
        and public(C_PvP.GetActiveMatchState()) == states.Complete then return public(C_PvP.GetActiveMatchWinner()) end
end

function Meter.scoreRecap(match)
    local guid = UnitGUID and public(UnitGUID("player"))
    local short, realm
    if UnitFullName then short, realm = UnitFullName("player") end
    short, realm = public(short), public(realm)
    local full = short and realm and realm ~= "" and (short .. "-" .. realm)
    local me, playerIndex
    if guid and C_PvP and C_PvP.GetScoreInfoByPlayerGuid then
        local info = C_PvP.GetScoreInfoByPlayerGuid(guid)
        if readable(info) then me = info end
    end
    local listed, unknown = {}, false
    local count = GetNumBattlefieldScores and public(GetNumBattlefieldScores())
    -- Clients without the legacy count return nil at the end of the indexed scoreboard.
    for i = 1, count or 160 do
        local info = scoreboardRow(i)
        if info == nil and not count then break end
        if info then
            listed[#listed + 1] = info
            if matchesPlayer(info, guid, short, full) then me, playerIndex = info, i end
        else unknown = true end
    end
    local team = me and public(me.faction)
    if team == nil and GetBattlefieldArenaFaction then team = public(GetBattlefieldArenaFaction()) end
    local damage, healing, seen, friends = {}, {}, {}, 0
    local foundPlayer = playerIndex ~= nil
    local function addFriendly(info)
        local faction = public(info.faction)
        if faction == nil then unknown = true
        elseif faction == team then
            local key = public(info.guid) or public(info.name)
            if key and seen[key] then return end
            if key then seen[key] = true end
            friends = friends + 1
            damage[friends], healing[friends] = public(info.damageDone), public(info.healingDone)
        end
    end
    for _, info in ipairs(listed) do addFriendly(info) end
    if team ~= nil and C_PvP and C_PvP.GetTeamInfo then
        local t = C_PvP.GetTeamInfo(team)
        local size = readable(t) and public(t.size)
        if type(size) == "number" and size > friends then
            -- The native scoreboard may currently be filtered to the opposite team.
            -- GUID lookups leave that tab selection alone.
            if C_PvP.GetScoreInfoByPlayerGuid and UnitGUID then
                local prefix = IsInRaid and IsInRaid() and "raid" or "party"
                local count = GetNumGroupMembers and public(GetNumGroupMembers()) or 0
                for i = 0, (prefix == "raid" and count or math.max(0, count - 1)) do
                    local id = i == 0 and guid or public(UnitGUID(prefix .. i))
                    if id and not seen[id] then
                        local member = C_PvP.GetScoreInfoByPlayerGuid(id)
                        if readable(member) and public(member.guid) == id then
                            addFriendly(member)
                            if id == guid and seen[id] then foundPlayer, me = true, member end
                        end
                    end
                end
            end
            unknown = unknown or friends ~= size
        end
    end
    local result = "Match ended"
    if match.winner == 0 or match.winner == 1 then
        if team == 0 or team == 1 then result = match.winner == team and "Victory" or "Defeat" end
    elseif match.winner ~= nil then result = "Draw" end
    if not me and match.snapshot then
        if result ~= "Match ended" then match.snapshot.result = result end
        if match.duration then match.snapshot.seconds = match.duration end
        return match.snapshot
    end
    local rows = {}
    me = me or {}
    local function ranked(label, value, values)
        local rank
        if foundPlayer and not unknown then rank = Meter.recapRank(value, values, friends) end
        return {label, value, rank, friends}
    end
    rows[1] = ranked("Damage", public(me.damageDone), damage)
    rows[2] = ranked("Healing", public(me.healingDone), healing)
    rows[3] = {"Honour gained", public(me.honorGained)}
    rows[4] = {"Killing blows", public(me.killingBlows)}
    rows[5] = {"Deaths", public(me.deaths)}
    appendObjectives(rows, me, playerIndex)
    local summary = {kind = "Battleground", name = match.name, result = result, seconds = match.duration, rows = rows}
    if foundPlayer or not match.snapshot or not match.hadIndexedScore then match.snapshot = summary end
    if foundPlayer then match.hadIndexedScore = true end
    return match.snapshot
end
