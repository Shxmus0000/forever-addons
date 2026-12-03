local _, Meter = ...
local public, readable = Meter.publicValue, Meter.readableTable
local metrics = {"DamageDone", "HealingDone"}

-- DungeonEncounter IDs, including Classic wings and Forever encounters.
local finalBoss = {}
for _, id in ipairs({
    167, 2747, 226, 2767, 2910, 245, 275, 280, 3069, 346, 361, 368, 382, 429,
    433, 2735, 437, 2785, 443, 2778, 445, 447, 448, 450, 471, 2755, 478, 484,
    493, 554, 592, 600, 2760, 2801,
    3303, 3334, 3354, 3409, 3451, 3479, 3482, 3496, 3502,
    617, 672, 717, 723, 793, 1084, 1114,
}) do finalBoss[id] = true end
-- Also recognise the boss unit when an edition uses a different encounter ID.
local finalRaidNPC = {[11502]=true, [10184]=true, [11583]=true, [14834]=true,
    [15339]=true, [15727]=true, [15990]=true}

function Meter.startEncounter(run, id)
    run.finalEncounter = nil
    if run.kind ~= "raid" or not UnitGUID then return end
    for i = 1, 5 do
        local guid = public(UnitGUID("boss" .. i))
        local npc = guid and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
        if finalRaidNPC[tonumber(npc)] then run.finalEncounter = id; return end
    end
end

local function lockoutComplete()
    if GetInstanceLockTimeRemaining then
        local _, _, total, killed = GetInstanceLockTimeRemaining()
        total, killed = public(total), public(killed)
        if type(total) == "number" and total > 0 and type(killed) == "number" then return killed == total end
    end
end

function Meter.instanceCleared(run, id)
    if finalBoss[id] or (id and run.finalEncounter == id) then return true end
    return not run.completeOnEntry and (run.completeOnEntry == false or run.kills > 0) and lockoutComplete()
end

function Meter.runRoster(run)
    run.members.player = true
    local prefix = IsInRaid and IsInRaid() and "raid" or "party"
    local count = GetNumGroupMembers and public(GetNumGroupMembers()) or 0
    local own = UnitGUID and public(UnitGUID("player"))
    run.own = own or run.own
    local missing = 0
    for i = 1, (prefix == "raid" and count or math.max(0, count - 1)) do
        local guid = UnitGUID and public(UnitGUID(prefix .. i))
        if not guid then missing = missing + 1 end
        if guid and guid ~= run.own then run.members[guid] = true end
    end
    if missing > 0 and next(run.pulls) then run.rosterGap = true end
    run.rosterMissing = missing > 0
    if run.own then run.members[run.own] = nil end
end

local function history()
    if not Meter.available() or not C_DamageMeter.GetAvailableCombatSessions or not C_DamageMeter.GetCombatSessionFromID then return end
    local sessions = C_DamageMeter.GetAvailableCombatSessions()
    if readable(sessions) then return sessions end
end

function Meter.beginRun(kind, name, map, difficulty)
    local run = {kind=kind, name=name, map=map, difficulty=difficulty, start=GetTime(), members={},
        bosses={}, kills=0, wipes=0, deaths=0, excluded={}, pulls={}, completeOnEntry=lockoutComplete()}
    Meter.runRoster(run)
    local sessions = history()
    run.baselineKnown = sessions ~= nil
    for _, s in ipairs(sessions or {}) do
        local id = readable(s) and public(s.sessionID)
        if id then run.excluded[id] = true end
    end
    return run
end

function Meter.markPull(run, id)
    id = public(id)
    if type(id) ~= "number" or id <= 0 or run.excluded[id] then return end
    if (run.sealed or run.nextCombat) and not run.pulls[id] then return end
    if not run.pulls[id] then run.pulls[id] = {} end
    run.pulls[id].dirty = true
end

local function amounts(run, id, metric)
    local kind = Meter.metricValue(metric)
    if not kind then return end
    local data = C_DamageMeter.GetCombatSessionFromID(id, kind)
    if not readable(data) or not readable(data.combatSources) then return end
    local result, partial = {}, false
    for _, source in ipairs(data.combatSources) do
        if not readable(source) then return end
        local guid = public(source.sourceGUID)
        local mine = public(source.isLocalPlayer) or (guid and guid == run.own)
        local key = mine and "player" or guid
        local creature = public(source.sourceCreatureID)
        if not key and (not creature or creature == 0) then return end
        if key and (run.members[key] or (type(guid) == "string" and guid:match("^Player%-"))) then
            local amount = public(source.totalAmount)
            if type(amount) ~= "number" then result[key], partial = false, true
            elseif result[key] ~= false then result[key] = (result[key] or 0) + amount end
        end
    end
    return result, partial
end

function Meter.sampleRun(run)
    local sessions = history()
    if not sessions then return end
    for i, s in ipairs(sessions) do
        local id = readable(s) and public(s.sessionID)
        if type(id) == "number" and not run.excluded[id] then
            if not run.pulls[id] then
                if run.sealed and run.lastBoss and not run.nextCombat and public(s.name) == run.lastBoss
                    and GetTime() - run.finish <= 3 then
                    -- The final encounter can be listed after the completion event.
                    run.pulls[id] = {dirty=true}
                elseif run.baselineKnown then Meter.markPull(run, id) else run.excluded[id] = true end
            end
            local pull = run.pulls[id]
            if pull and (pull.dirty or i == #sessions) then
                pull.dirty = false
                for _, metric in ipairs(metrics) do
                    local values, partial = amounts(run, id, metric)
                    pull[metric] = values
                    if not values or partial then pull.dirty = true end
                end
            end
        end
    end
    run.baselineKnown = true
end

local function runRank(run, metric, label)
    if not next(run.pulls) then return {label} end
    local totals = {}
    for member in pairs(run.members) do totals[member] = 0 end
    for _, pull in pairs(run.pulls) do
        if not pull[metric] then return {label} end
        for member, amount in pairs(pull[metric]) do
            if run.members[member] then
                if amount == false then totals[member] = false
                elseif totals[member] ~= false then totals[member] = totals[member] + amount end
            end
        end
    end
    local values = {}
    for _, total in pairs(totals) do values[#values + 1] = total end
    local rank
    if not run.rosterGap and not run.rosterMissing then rank = Meter.recapRank(totals.player, values, #values) end
    return {label, totals.player or nil, rank, #values}
end

function Meter.runRecap(run, result)
    local rows = {runRank(run, "DamageDone", "Damage"), runRank(run, "HealingDone", "Healing"),
        {"Deaths", run.deaths}, {"Bosses defeated", run.kills}, {"Failed boss attempts", run.wipes}}
    if run.lastBoss then rows[#rows + 1] = {"Last boss defeated", run.lastBoss} end
    return {kind = run.kind == "raid" and "Raid" or "Dungeon", name=run.name, result=result,
        seconds=(run.finish or GetTime()) - run.start, rows=rows}
end
