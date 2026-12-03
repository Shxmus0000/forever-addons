local _, Q = ...
ForeverPartyQuest = Q
Q.version, Q.prefix = "0.6.0", "FPQuest2"
Q.peers, Q.roster, Q.outbox, Q.inbox = {}, {}, {}, {}
Q.route, Q.shares, Q.warnings = {}, {}, {}
Q.dirty, Q.publish, Q.scanDirty = true, true, true

function Q.Say(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff65d9bcForever Party Quest:|r " .. tostring(text))
end

function Q.Keys(t)
    local keys = {}
    for k in pairs(t or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

function Q.Name(unit)
    -- Forever names include a surname. Its native formatter produces the same
    -- identity used by addon chat; do not interpret a surname as a realm.
    if GetUnitName then
        local full = GetUnitName(unit, true)
        if full and full ~= "" then return full end
    end
    local name, realm = UnitFullName(unit)
    if not name then return end
    if not realm or realm == "" then realm = GetNormalizedRealmName() end
    return name .. "-" .. realm:gsub("%s", "")
end

function Q.ResolvePartySender(sender)
    if type(sender) ~= "string" or sender == "" then return end
    if Q.roster[sender] then return sender end
    local key, match = sender:lower(), nil
    for name, unit in pairs(Q.roster) do
        local short = GetUnitName and GetUnitName(unit, false)
        -- Legacy clients sometimes omit their local realm in addon chat.
        local legacy = not GetUnitName and (sender .. "-" .. GetNormalizedRealmName():gsub("%s", ""))
        if key == name:lower() or (short and key == short:lower()) or (legacy and legacy:lower() == name:lower()) then
            if match and match ~= name then return end -- Never guess between identical first names.
            match = name
        end
    end
    return match
end

function Q.Position(unit)
    local map = C_Map.GetBestMapForUnit(unit or "player")
    local p = map and C_Map.GetPlayerMapPosition(map, unit or "player")
    local x, y
    if p then x, y = p:GetXY() end
    return map or 0, x or 0, y or 0
end

function Q.RefreshRoster()
    local old, roster = Q.roster, {}
    local previousRaid = Q.raid
    Q.me = Q.Name("player")
    roster[Q.me] = "player"
    Q.leader = Q.me
    if IsInRaid() then
        Q.raid = true
    else
        Q.raid = false
        for i = 1, GetNumSubgroupMembers() do
            local unit = "party" .. i
            local name = Q.Name(unit)
            if name then
                roster[name] = unit
                if UnitIsGroupLeader(unit) then Q.leader = name end
            end
        end
    end
    Q.roster = roster
    for name in pairs(Q.peers) do
        if not roster[name] then Q.peers[name], Q.inbox[name] = nil, nil end
    end
    if Q.ShareRosterChanged then Q.ShareRosterChanged(old, roster) end
    local changed = previousRaid ~= Q.raid
    for name in pairs(old) do if not roster[name] then changed = true end end
    for name in pairs(roster) do if not old[name] then changed = true end end
    -- Repeated roster events also occur without a membership change. Preserve
    -- unfinished multipart snapshots in that case so they can reach the peer.
    if changed then Q.outbox = {} end
    Q.dirty, Q.publish, Q.scanDirty = true, true, true
end

function Q.ReadLog()
    local quests = {}
    local n = C_QuestLog.GetNumQuestLogEntries()
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID and info.questID > 0 and not info.isHidden then
            local id = info.questID
            local q = {id = id, title = info.title, level = info.level or 0,
                complete = C_QuestLog.IsComplete(id) == true,
                failed = C_QuestLog.IsFailed and C_QuestLog.IsFailed(id) == true,
                shareable = C_QuestLog.IsPushableQuest and C_QuestLog.IsPushableQuest(id) == true,
                objectives = {}}
            for j, o in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
                q.objectives[j] = {text = o.text or "Objective", type = o.type or "",
                    done = o.finished == true, have = o.numFulfilled or 0, need = o.numRequired or 0}
            end
            quests[id] = q
        end
    end
    return quests
end

function Q.Snapshot()
    local map, x, y = Q.Position()
    local quests = Q.ReadLog()
    local _, count = C_QuestLog.GetNumQuestLogEntries()
    local maximum = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
    local freeSlots = maximum and math.max(0, maximum - (count or #Q.Keys(quests))) or 255
    local eligible = {}
    local candidates = {}
    for id in pairs(Q.available or {}) do candidates[id] = true end
    for _, member in pairs(Q.peers) do
        for id in pairs(member.quests) do candidates[id] = true end
    end
    local dungeonChecked = Q.DungeonCandidates and Q.DungeonCandidates() or {}
    for id in pairs(dungeonChecked) do candidates[id] = true end
    for id in pairs(Q.DungeonCatalogCandidates and Q.DungeonCatalogCandidates() or {}) do candidates[id] = true end
    for id in pairs(candidates) do
        if freeSlots > 0 and not quests[id] and Q.CanTake(id) then eligible[id] = true end
    end
    local snap = {map = map, x = x, y = y, level = UnitLevel("player"), quests = quests,
        eligible = eligible, available = {}, time = GetTime(), ready = Q.scanReady == map,
        batch = Q.db.batch, autoShare = Q.db.autoShare, attempts = {}, freeSlots = freeSlots,
        dungeon = Q.selectedDungeon, dungeonChecked = dungeonChecked}
    for id, attempt in pairs(Q.attempts or {}) do
        snap.attempts[id] = {untilTime = attempt.untilTime}
    end
    for id in pairs(Q.available or {}) do
        if eligible[id] then snap.available[id] = true end
    end
    Q.peers[Q.me] = snap
    return snap
end

function Q.Members()
    local members, warnings = {}, {}
    for _, name in ipairs(Q.Keys(Q.roster)) do
        local snap = Q.peers[name]
        if not UnitIsConnected(Q.roster[name]) then
            warnings[#warnings + 1] = name .. ": offline; objectives excluded."
        elseif not snap or GetTime() - snap.time > 100 then
            warnings[#warnings + 1] = name .. ": waiting for addon sync; quest log unknown."
        else members[name] = snap end
    end
    return members, warnings
end

function Q.Defer(key)
    Q.deferred[key] = GetTime() + 600
    Q.dirty = true
end

function Q.IsDeferred(key)
    return Q.deferred[key] and Q.deferred[key] > GetTime()
end
