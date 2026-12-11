local _, Q = ...
local MAX_CHUNKS, CHUNK = 480, 210
local function escape(s)
    return (tostring(s or ""):gsub("[%%\t\r\n]", function(c) return string.format("%%%02X", string.byte(c)) end))
end
local function unescape(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local function split(s, sep)
    local out = {}
    for value in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = value end
    return out
end
local function integer(s, min, max)
    local n = tonumber(s)
    if n and n == math.floor(n) and n >= min and n <= max then return n end
end
local function coord(s)
    local n = tonumber(s)
    if n and n >= 0 and n <= 1 then return n end
end

function Q.Encode(s)
    local lines = {table.concat({"H", s.map, string.format("%.4f", s.x), string.format("%.4f", s.y),
        s.level, s.ready and 1 or 0, s.batch and 1 or 0, s.autoShare and 1 or 0, s.freeSlots or 255}, "\t")}
    for _, id in ipairs(Q.Keys(s.quests)) do
        local quest = s.quests[id]
        lines[#lines + 1] = table.concat({"Q", id, quest.complete and 1 or 0, quest.failed and 1 or 0,
            quest.shareable and 1 or 0, quest.level}, "\t")
        for index, row in ipairs(quest.objectives) do
            lines[#lines + 1] = table.concat({"O", id, index, escape(row.type), row.done and 1 or 0,
                row.have, row.need, escape(row.text)}, "\t")
        end
    end
    for _, id in ipairs(Q.Keys(s.available)) do lines[#lines + 1] = "A\t" .. id end
    for _, id in ipairs(Q.Keys(s.eligible)) do lines[#lines + 1] = "E\t" .. id end
    if s.dungeon then lines[#lines+1] = "D\t" .. s.dungeon end
    for _, id in ipairs(Q.Keys(s.dungeonChecked)) do lines[#lines+1] = "K\t" .. id end
    for _, id in ipairs(Q.Keys(s.attempts)) do
        lines[#lines + 1] = "T\t" .. id .. "\t" .. math.max(0, math.ceil(s.attempts[id].untilTime - GetTime()))
    end
    return table.concat(lines, "\n")
end

function Q.Decode(payload)
    if type(payload) ~= "string" or #payload > CHUNK * MAX_CHUNKS then return end
    local result = {quests = {}, available = {}, eligible = {}, attempts = {}, dungeonChecked = {}}
    local header, count, candidates = false, 0, 0
    for _, line in ipairs(split(payload, "\n")) do
        local f = split(line, "\t")
        if f[1] == "H" and not header and #f == 9 then
            result.map, result.x, result.y = integer(f[2], 0, 100000), coord(f[3]), coord(f[4])
            result.level = integer(f[5], 1, 255)
            result.freeSlots = integer(f[9], 0, 255)
            if not result.map or not result.x or not result.y or not result.level or not result.freeSlots then return end
            if not integer(f[6], 0, 1) or not integer(f[7], 0, 1) or not integer(f[8], 0, 1) then return end
            result.ready, result.batch, result.autoShare = f[6] == "1", f[7] == "1", f[8] == "1"
            header = true
        elseif f[1] == "Q" and header and #f == 6 then
            local id, level = integer(f[2], 1, 10000000), integer(f[6], -1, 255)
            if not id or not level or result.quests[id] or not integer(f[3], 0, 1)
                or not integer(f[4], 0, 1) or not integer(f[5], 0, 1) then return end
            count = count + 1
            if count > 100 then return end
            result.quests[id] = {id = id, level = level, complete = f[3] == "1", failed = f[4] == "1",
                shareable = f[5] == "1", objectives = {}}
        elseif f[1] == "O" and header and #f == 8 then
            local id, index = integer(f[2], 1, 10000000), integer(f[3], 1, 32)
            local have, need = integer(f[6], 0, 100000000), integer(f[7], 0, 100000000)
            local quest = result.quests[id]
            if not quest or not index or index ~= #quest.objectives + 1 or not have or not need
                or not integer(f[5], 0, 1) or #f[4] > 40 or #f[8] > 2000 then return end
            quest.objectives[index] = {type = unescape(f[4]), done = f[5] == "1", have = have,
                need = need, text = unescape(f[8])}
        elseif f[1] == "T" and header and #f == 3 then
            local id, seconds = integer(f[2], 1, 10000000), integer(f[3], 0, 15)
            if not id or not seconds then return end
            result.attempts[id] = {untilTime = GetTime() + seconds}
        elseif f[1] == "D" and header and #f == 2 and not result.dungeon then
            result.dungeon = integer(f[2],1,100000)
            if not result.dungeon then return end
        elseif (f[1] == "A" or f[1] == "E" or f[1] == "K") and header and #f == 2 then
            local id = integer(f[2], 1, 10000000)
            if not id then return end
            candidates = candidates + 1
            if candidates > 4000 then return end
            result[f[1] == "A" and "available" or f[1] == "K" and "dungeonChecked" or "eligible"][id] = true
        else return end
    end
    if header then return result end
end

function Q.QueueSnapshot(s)
    if Q.raid or GetNumSubgroupMembers() == 0 then return end
    if #Q.outbox > 0 then Q.publish = true; return end
    local data = Q.Encode(s)
    local total = math.ceil(#data / CHUNK)
    if total > MAX_CHUNKS then Q.networkError = "Quest snapshot too large to send."; return end
    Q.sequence = (Q.sequence or 0) + 1
    local sequence = Q.sequence
    for i = 1, total do
        Q.outbox[#Q.outbox + 1] = table.concat({"1", Q.session, sequence, i, total,
            data:sub((i - 1) * CHUNK + 1, i * CHUNK)}, "|")
    end
end

function Q.Receive(prefix, message, channel, sender)
    -- Restricted fields cannot be compared, parsed or used as peer table keys.
    if issecretvalue and (issecretvalue(prefix) or issecretvalue(message)
        or issecretvalue(channel) or issecretvalue(sender)) then return end
    if prefix ~= Q.prefix or channel ~= "PARTY" or Q.raid or type(message) ~= "string" or #message > 255 then return end
    sender = Q.ResolvePartySender(sender)
    if not sender or sender == Q.me then return end
    local session, seq, index, total, chunk = message:match("^1|(%d+)|(%d+)|(%d+)|(%d+)|(.*)$")
    session, seq = integer(session, 1, 9999999999), integer(seq, 1, 99999999)
    index, total = integer(index, 1, MAX_CHUNKS), integer(total, 1, MAX_CHUNKS)
    if not session or not seq or not index or not total or index > total or #chunk > CHUNK then return end
    local current = Q.peers[sender]
    if current and current.session == session and seq <= (current.sequence or 0) then return end
    local inbox = Q.inbox[sender]
    if inbox and inbox.session == session and seq < inbox.seq then return end
    if not inbox or inbox.session ~= session or inbox.seq ~= seq then
        inbox = {session = session, seq = seq, total = total, chunks = {}, count = 0, started = GetTime()}
        Q.inbox[sender] = inbox
    end
    if inbox.total ~= total then return end
    if not inbox.chunks[index] then inbox.count = inbox.count + 1 end
    inbox.chunks[index] = chunk
    Q.dirty = true
    if inbox.count == total then
        local snap = Q.Decode(table.concat(inbox.chunks))
        Q.inbox[sender] = nil
        if snap then
            snap.time, snap.session, snap.sequence = GetTime(), session, seq
            -- Only re-send eligibility when the peer introduces a previously unknown quest.
            local introduced = false
            for id in pairs(snap.quests) do
                if not current or not current.quests[id] then introduced = true end
            end
            Q.peers[sender], Q.dirty = snap, true
            if introduced or (snap.dungeon ~= (current and current.dungeon)) then Q.publish = true end
        end
    end
end

function Q.SendNext()
    if #Q.outbox == 0 then return end
    if GetTime() < (Q.sendAfter or 0) then return end
    if Q.raid or GetNumSubgroupMembers() == 0 then Q.outbox = {}; return end
    local message = Q.outbox[1]
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, Q.prefix, message, "PARTY")
    if ok and (result == nil or result == 0) then
        table.remove(Q.outbox, 1)
        Q.networkError = nil
    elseif ok and (result == 3 or result == 8) then
        Q.sendAfter = GetTime() + 1 -- Keep the packet when Blizzard throttles addon/channel traffic.
    else
        Q.outbox = {}
        Q.networkError = "Party sync failed (" .. tostring(result) .. "); use /fpq sync to retry."
    end
end

function Q.ExpirePackets()
    for sender, packet in pairs(Q.inbox) do
        if GetTime() - packet.started > 90 then Q.inbox[sender] = nil end
    end
end
