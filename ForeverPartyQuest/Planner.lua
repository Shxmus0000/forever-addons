local _, Q = ...

local function distance(a, b, width, height)
    local dx, dy = (a.x - b.x) * (width or 1), (a.y - b.y) * (height or 1)
    return math.sqrt(dx * dx + dy * dy)
end
Q.Distance = distance

local function nearest(task, origin, width, height)
    local best, cost
    for _, p in ipairs(task.points) do
        local d = distance(origin, p, width, height)
        if not cost or d < cost then best, cost = p, d end
    end
    return best, cost
end

-- Multi-destination greedy tour with a shared-objective bonus. Keeps precedence phases strict.
function Q.OrderTasks(tasks, origin, width, height)
    local start = origin
    local remaining, ordered = {}, {}
    for _, task in ipairs(tasks) do remaining[#remaining + 1] = task end
    table.sort(remaining, function(a, b) return a.key < b.key end)
    while #remaining > 0 do
        local bestIndex, bestPoint, bestScore
        for i, task in ipairs(remaining) do
            local point, cost = nearest(task, origin, width, height)
            if point then
                local score = cost / (1 + math.max(0, #task.members - 1) * 0.18)
                if not bestScore or score < bestScore then bestIndex, bestPoint, bestScore = i, point, score end
            end
        end
        if not bestIndex then break end
        local task = table.remove(remaining, bestIndex)
        task.point = bestPoint
        ordered[#ordered + 1], origin = task, bestPoint
    end
    -- Two bounded 2-opt passes remove avoidable crossings without changing pickup/turn-in precedence.
    if #ordered <= 120 then
        for pass = 1, 2 do
            local improved = false
            for first = 1, #ordered - 1 do
                for last = first + 1, #ordered do
                    local before = first > 1 and ordered[first - 1].point or start
                    local after = ordered[last + 1] and ordered[last + 1].point
                    local a, b = ordered[first].point, ordered[last].point
                    local old = distance(before, a, width, height) + (after and distance(b, after, width, height) or 0)
                    local new = distance(before, b, width, height) + (after and distance(a, after, width, height) or 0)
                    if new + .00001 < old then
                        local l, r = first, last
                        while l < r do ordered[l], ordered[r] = ordered[r], ordered[l]; l, r = l + 1, r - 1 end
                        improved = true
                    end
                end
            end
            if not improved then break end
        end
    end
    return ordered, ordered[#ordered] and ordered[#ordered].point or origin
end

function Q.BuildPlan(members, map, origin, batch, width, height)
    local tasks, unresolved, shares = {}, {}, {}
    local names = Q.Keys(members)
    local function add(key, kind, id, index, name, points, text, progress)
        if Q.IsDeferred(key) then return end
        local task = tasks[key]
        if not task then
            task = {key = key, kind = kind, id = id, index = index, title = Q.Title(id), text = text,
                points = points, members = {}, progress = {}}
            tasks[key] = task
        end
        task.members[#task.members + 1] = name
        if progress then task.progress[#task.progress + 1] = progress end
    end
    -- All active party quests are included, even when the local player has never accepted them.
    for _, name in ipairs(names) do
        local s = members[name]
        for _, id in ipairs(Q.Keys(s.quests)) do
            local quest = s.quests[id]
            if quest.failed then
                unresolved[#unresolved + 1] = name .. ": failed " .. Q.Title(id) .. "; reaccept manually."
            elseif quest.complete then
                add("turnin:" .. id, "turnin", id, nil, name, Q.GiverPoints(id, "turnin", map), "Hand in")
            else
                local count = 0
                for index, row in ipairs(quest.objectives) do
                    if not row.done then
                        count = count + 1
                        add("objective:" .. id .. ":" .. index, "objective", id, index, name,
                            Q.ObjectivePoints(id, index, row, map), row.text,
                            name .. ": " .. row.have .. "/" .. row.need)
                    end
                end
                if count == 0 then
                    unresolved[#unresolved + 1] = name .. ": " .. Q.Title(id) .. " has no mapped unfinished objective; check quest text."
                end
            end
        end
        if s.map == map then
            for _, id in ipairs(Q.Keys(s.available)) do
                if not s.quests[id] and s.eligible[id] and Q.MemberCanTake(id,name,s) then
                    add("pickup:" .. id, "pickup", id, nil, name, Q.GiverPoints(id, "pickup", map), "Pick up")
                end
            end
        end
    end
    local allQuests = {}
    for _, member in pairs(members) do for id in pairs(member.quests) do allQuests[id] = true end end
    for _, id in ipairs(Q.Keys(allQuests)) do
        local owner, recipients = nil, {}
        for _, name in ipairs(names) do
            local s, quest = members[name], members[name].quests[id]
            if quest and quest.shareable and not quest.failed and s.map == map and not owner then owner = name end
            if not quest and s.eligible[id] and s.map == map and Q.MemberCanTake(id,name,s) then recipients[#recipients + 1] = name end
        end
        if owner and #recipients > 0 then
            local key = "share:" .. id .. ":" .. owner .. ":" .. table.concat(recipients, ",")
            if not Q.IsDeferred(key) then
                shares[#shares + 1] = {key = key, kind = "share", id = id, title = Q.Title(id), owner = owner,
                    members = recipients, text = "Share before travelling", points = {}}
            end
        end
    end
    local stages = {pickup = {}, objective = {}, turnin = {}}
    for _, key in ipairs(Q.Keys(tasks)) do
        local task = tasks[key]
        if #task.points > 0 then stages[task.kind][#stages[task.kind] + 1] = task
        else unresolved[#unresolved + 1] = task.title .. " (" .. task.kind .. "): no verified location in this zone."
        end
    end
    local route = {}
    local function append(list)
        local ordered
        ordered, origin = Q.OrderTasks(list, origin, width, height)
        for _, task in ipairs(ordered) do route[#route + 1] = task end
    end
    append(stages.pickup)
    if not batch then
        for _, task in ipairs(stages.turnin) do stages.objective[#stages.objective + 1] = task end
        append(stages.objective)
    else
        append(stages.objective)
        append(stages.turnin)
    end
    return route, shares, unresolved
end

function Q.Replan()
    local members, warnings = Q.Members()
    local map, x, y = Q.Position()
    local anchor = members[Q.leader]
    if not anchor or anchor.map ~= map then anchor = {x = x, y = y} end
    local batch = members[Q.leader] and members[Q.leader].batch
    if batch == nil then batch = Q.db.batch end
    local width, height = 1, 1
    if C_Map.GetMapWorldSize and map > 0 then
        width, height = C_Map.GetMapWorldSize(map)
        width, height = width and width > 0 and width or 1, height and height > 0 and height or 1
    end
    local route, shares, unresolved = Q.BuildPlan(members, map, anchor, batch, width, height)
    Q.route, Q.shares, Q.warnings, Q.batch = route, shares, warnings, batch
    for _, text in ipairs(unresolved) do warnings[#warnings + 1] = text end
    if Q.raid then warnings[#warnings + 1] = "Raid detected. Party sharing/sync is paused; switch to a normal party." end
    for _, name in ipairs(Q.Keys(members)) do
        if members[name].freeSlots == 0 then
            warnings[#warnings + 1] = name .. ": quest log full; finish objectives or turn in a completed quest before more pickups."
        end
        if not members[name].ready then warnings[#warnings + 1] = name .. ": scanning available quests." end
        if members[name].map ~= map then warnings[#warnings + 1] = name .. ": in another zone; only objectives here are routed." end
    end
    if Q.providerError then warnings[#warnings + 1] = "Quest data error: " .. Q.providerError end
    if Q.networkError then warnings[#warnings + 1] = Q.networkError end
    Q.dirty = false
    if Q.RefreshUI then Q.RefreshUI() end
end
