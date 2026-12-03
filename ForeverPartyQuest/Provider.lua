local _, Q = ...
local db, zones, lib
local cache = {}

function Q.BindProvider()
    if not QuestieLoader or not LibQuestieDB then return false end
    local ok, result = pcall(function()
        local valid = LibQuestieDB.RequireContract(1)
        if not valid then return false end
        db = QuestieLoader:ImportModule("QuestieDB")
        zones = QuestieLoader:ImportModule("ZoneDB")
        lib = LibQuestieDB
        return db and db.IsDoableVerbose and zones and Questie and Questie.started and Questie.db and Questie.db.char
    end)
    return ok and result and true or false
end

-- Validate the current character independently of Questie's cached availability.
-- Forever's custom race bits come from the provider, not 2^(raceID-1).
function Q.MeetsQuestRequirements(id, unit)
    unit = unit or "player"
    if not lib or not lib.Quest.Get(id, "name") then return false, "Quest data is not available." end
    local level = UnitLevel(unit)
    local minimum, maximum = lib.Quest.Get(id,"requiredLevel") or 0, lib.Quest.Get(id,"requiredMaxLevel") or 0
    if minimum > 0 and level < minimum then return false, "Minimum level: " .. minimum end
    if maximum > 0 and level > maximum then return false, "Maximum level: " .. maximum end
    local classes, races = lib.Quest.Get(id,"requiredClasses"), lib.Quest.Get(id,"requiredRaces")
    if classes and classes ~= 0 then
        local classID = UnitClass and select(3,UnitClass(unit))
        local flag = classID and 2^(classID-1)
        if not flag or classes % (2*flag) < flag then return false, "Class requirement not fulfilled." end
    end
    if races and races ~= 0 then
        local raceID = UnitRace and select(3,UnitRace(unit))
        local flag = raceID and lib.Enum and lib.Enum.raceMaskById and lib.Enum.raceMaskById[raceID]
        if not flag or races % (2*flag) < flag then return false, "Race / faction requirement not fulfilled." end
    end
    return true
end

function Q.CanTake(id)
    if not db or C_QuestLog.IsOnQuest(id) then return false end
    if C_QuestLog.IsQuestFlaggedCompleted(id) then return false end
    local maximum = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
    if maximum then
        local _, count = C_QuestLog.GetNumQuestLogEntries()
        if count and count >= maximum then return false end
    end
    local valid, allowed = pcall(Q.MeetsQuestRequirements, id, "player")
    if not valid or not allowed then return false end
    -- Verbose mode checks actual minimum level instead of Questie's visibility slider.
    local ok, _, _, state = pcall(db.IsDoableVerbose, id, false, true, false)
    return ok and state == 0
end

function Q.MemberCanTake(id, name, snapshot)
    if name == Q.me then return Q.CanTake(id) end
    if not snapshot or not snapshot.eligible[id] or snapshot.quests[id] then return false end
    local unit = Q.roster[name]
    if unit then
        local ok, allowed = pcall(Q.MeetsQuestRequirements,id,unit)
        if not ok or not allowed then return false end
    end
    return true
end

function Q.Title(id)
    return lib and lib.Quest.name(id) or ("Quest #" .. id)
end

-- Read-only adapters for the dungeon browser. These never mutate Questie's projections.
function Q.QuestField(id, field) return lib and lib.Quest.Get(id, field) end
function Q.QuestIDs() return lib and lib.Quest.GetAllIds() or {} end
function Q.EntityField(kind, id, field)
    if not lib or not lib[kind] then return end
    local e = lib[kind]
    if e.Get then return e.Get(id, field) end
    if e[field] then return e[field](id) end
end
function Q.DungeonRecords() return zones and zones.GetDungeons and zones:GetDungeons() or {} end
function Q.ParentArea(area) return zones and zones.GetParentZoneId and zones:GetParentZoneId(area) end
function Q.MapForArea(area) return zones and zones:GetUiMapIdByAreaId(area) end
function Q.AvailabilityReason(id)
    if not db then return "Waiting for Questie." end
    local checked, allowed, requirement = pcall(Q.MeetsQuestRequirements,id,"player")
    if not checked then return "Could not check quest requirements." end
    if not allowed then return requirement end
    local ok, reason = pcall(db.IsDoableVerbose, id, false, true, false)
    if not ok then return "Could not check eligibility: " .. tostring(reason) end
    return type(reason)=="string" and reason~="" and reason or "Quest requirements are not available yet."
end

local function addSpawns(out, seen, spawns, map)
    for area, points in pairs(spawns or {}) do
        if zones:GetUiMapIdByAreaId(area) == map then
            for _, p in ipairs(points) do
                local x, y = p[1], p[2]
                -- Negative instance sentinels and phase-specific coordinates are not safe waypoints.
                if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100
                    and (not p[3] or p[3] == 0) then
                    local key = math.floor(x / 2) .. ":" .. math.floor(y / 2)
                    if not seen[key] then
                        seen[key] = true
                        out[#out + 1] = {map = map, x = x / 100, y = y / 100}
                    end
                end
            end
        end
    end
end

local function entity(out, seen, kind, id, map, depth)
    if not id or id <= 0 then return end
    if kind == "Npc" or kind == "Object" then
        addSpawns(out, seen, lib[kind].spawns(id), map)
    elseif kind == "Item" and (depth or 0) < 2 then
        for _, npc in ipairs(lib.Item.npcDrops(id) or {}) do entity(out, seen, "Npc", npc, map) end
        for _, obj in ipairs(lib.Item.objectDrops(id) or {}) do entity(out, seen, "Object", obj, map) end
        for _, item in ipairs(lib.Item.itemDrops(id) or {}) do entity(out, seen, "Item", item, map, (depth or 0) + 1) end
    end
end

function Q.GiverPoints(id, kind, map)
    local key = kind .. ":" .. id .. ":" .. map
    if cache[key] then return cache[key] end
    local result, seen = {}, {}
    local givers = lib.Quest.Get(id, kind == "pickup" and "startedBy" or "finishedBy") or {}
    for i, entityKind in ipairs({"Npc", "Object", "Item"}) do
        for _, giver in ipairs(givers[i] or {}) do entity(result, seen, entityKind, giver, map) end
    end
    cache[key] = result
    return result
end

function Q.ObjectivePoints(id, index, row, map)
    local key = "o:" .. id .. ":" .. index .. ":" .. row.type .. ":" .. map
    if cache[key] then return cache[key] end
    local result, seen = {}, {}
    local quest = db.GetQuest(id)
    local data = quest and quest.ObjectiveData and quest.ObjectiveData[index]
    -- Native objectives can change by stage. Never match a different type just by index.
    if data and (data.Type == row.type or ((data.Type == "object" or data.Type == "killcredit") and row.type == "monster")) then
        if data.Type == "event" then addSpawns(result, seen, data.Coordinates, map)
        elseif data.Type == "monster" then entity(result, seen, "Npc", data.Id, map)
        elseif data.Type == "object" then entity(result, seen, "Object", data.Id, map)
        elseif data.Type == "item" then entity(result, seen, "Item", data.Id, map)
        elseif data.Type == "spell" then entity(result, seen, "Item", data.ItemSourceId, map)
        elseif data.Type == "killcredit" then
            for _, id in ipairs(data.IdList or {}) do entity(result, seen, "Npc", id, map) end
        end
    end
    -- Authored hidden objectives can supply otherwise missing event / spell destinations.
    if #result == 0 and quest then
        for _, extra in ipairs(quest.extraObjectives or {}) do
            if extra[4] == index then
                addSpawns(result, seen, extra[1], map)
                for _, ref in ipairs(extra[5] or {}) do
                    local kind = ({monster="Npc", object="Object", item="Item"})[ref[1]]
                    if kind then entity(result, seen, kind, ref[2], map) end
                end
            end
        end
    end
    -- Keep a spread of real spawn points for dense objectives; never invent a cluster centroid.
    if #result > 96 then
        local sampled = {}
        for i = 1, 96 do sampled[i] = result[math.floor((i - 1) * (#result - 1) / 95) + 1] end
        result = sampled
    end
    cache[key] = result
    return result
end

function Q.StartScan(map)
    if not lib or Q.scanning then return end
    Q.available, Q.scanReady, Q.scanDirty = {}, nil, false
    cache = {}
    Q.scanning = coroutine.create(function()
        local result, count = {}, 0
        for _, id in ipairs(lib.Quest.GetAllIds()) do
            -- Check cheap level bounds before decoding giver positions for the whole database.
            local level = lib.Quest.requiredLevel(id) or 0
            local maxLevel = lib.Quest.requiredMaxLevel(id) or 0
            if level <= UnitLevel("player") and (maxLevel == 0 or UnitLevel("player") <= maxLevel)
                and #Q.GiverPoints(id, "pickup", map) > 0 and Q.CanTake(id) then
                result[id] = true
            end
            count = count + 1
            if count % 25 == 0 then coroutine.yield() end
        end
        if Q.Position() == map then
            Q.available, Q.scanReady, Q.publish, Q.dirty = result, map, true, true
        else Q.scanDirty = true end
    end)
end

function Q.AdvanceScan()
    if not Q.scanning then return end
    local started = debugprofilestop()
    repeat
        local ok, err = coroutine.resume(Q.scanning)
        if not ok then
            Q.providerError, Q.scanning = tostring(err), nil
            return
        end
        if coroutine.status(Q.scanning) == "dead" then Q.scanning = nil; return end
    until debugprofilestop() - started > 2
end
