local _, S = ...

-- Stable identifiers keep map objectives separate even when their labels coincide.
S.fields = {
    {"damageDone", "Damage"}, {"healingDone", "Healing"}, {"killingBlows", "Killing blows"},
    {"honorableKills", "Honourable kills"}, {"deaths", "Deaths"}, {"honorGained", "Honour gained"},
}
S.ratings = {
    {"rating", "Rating"}, {"ratingChange", "Rating change"}, {"prematchMMR", "Starting MMR"},
    {"mmrChange", "MMR change"}, {"postmatchMMR", "Ending MMR"},
}
S.scopes = {"You", "Your team", "Opponents", "Both teams", "You + selected"}
S.limit = 250

function S.personal(match)
    return match.players[match.selfKey]
end

local function fullName(name, realm)
    if not name then return end
    if not name:find("-",1,true) and realm then name = name.."-"..realm end
    local short, server = name:match("^([^-]+)%-(.+)$")
    if server then return short.."-"..server:gsub("%s","") end
    return name
end

function S.identity(match, key, row)
    local mine = S.personal(match)
    local realm = match.realm or (mine and mine.name and mine.name:match("^[^-]+%-(.+)$"))
    return {guid=key ~= row.name and key or nil,name=fullName(row.name,realm)}
end

function S.identityKey(person)
    return person.guid or ("name:"..(person.name or ""):lower())
end

local function samePerson(a,b)
    if a.guid and b.guid then return a.guid == b.guid end
    return a.name and b.name and a.name:lower() == b.name:lower()
end

function S.findPlayer(match, person)
    if person.guid and match.players[person.guid] then return match.players[person.guid],person.guid end
    local found, foundKey
    for key,row in pairs(match.players) do
        if samePerson(person,S.identity(match,key,row)) then
            if found then return end
            found,foundKey = row,key
        end
    end
    return found,foundKey
end

function S.playedWith(match, selected, relation)
    for _,person in ipairs(selected or {}) do
        if relation == "queued" then
            local found = false
            for _,member in ipairs(match.queuedGroup and match.queuedGroup.members or {}) do
                if samePerson(person,member) then found = true; break end
            end
            if not found then return false end
        else
            local row,key = S.findPlayer(match,person)
            if not row or key == match.selfKey or match.team == nil or row.faction ~= match.team then return false end
        end
    end
    return true
end

function S.companions(matches, relation)
    local people, aliases = {},{}
    local function add(person)
        if not person.guid and not person.name then return end
        people[S.identityKey(person)] = people[S.identityKey(person)] or person
        if person.name and person.guid then
            local name = person.name:lower()
            if aliases[name] and aliases[name] ~= person.guid then aliases[name] = false
            elseif aliases[name] == nil then aliases[name] = person.guid end
        end
    end
    for _,match in ipairs(matches) do
        if relation == "queued" then
            for _,member in ipairs(match.queuedGroup and match.queuedGroup.members or {}) do add(member) end
        else
            for key,row in pairs(match.players) do
                if key ~= match.selfKey and match.team ~= nil and row.faction == match.team then
                    add(S.identity(match,key,row))
                end
            end
        end
    end
    local list = {}
    for key,person in pairs(people) do
        if person.guid or not aliases[(person.name or ""):lower()] then list[#list+1] = person end
    end
    table.sort(list,function(a,b)
        local left,right = (a.name or a.guid):lower(),(b.name or b.guid):lower()
        if left == right then return S.identityKey(a) < S.identityKey(b) end
        return left < right
    end)
    return list
end

function S.result(match)
    if match.winner == 2 or match.winner == 255 then return "Draw" end
    if match.winner ~= 0 and match.winner ~= 1 then return "Unknown" end
    if match.team == 0 or match.team == 1 then
        return match.team == match.winner and "Win" or "Loss"
    end
    return "Unknown"
end

function S.faction(match, scope)
    if scope == 2 then return match.team end
    if scope == 3 and match.team ~= nil then return 1 - match.team end
end

function S.includes(match, scope, key, row)
    if scope == 1 then return key == match.selfKey end
    if scope == 4 then return true end
    return row.faction ~= nil and row.faction == S.faction(match, scope)
end

function S.metrics(matches)
    local list, extra = {}, {}
    for _, field in ipairs(S.fields) do list[#list+1] = field end
    list[#list+1] = {"damagePerMin", "Damage / min"}
    list[#list+1] = {"healingPerMin", "Healing / min"}
    list[#list+1] = {"killDeathRatio", "Killing blows / death"}
    for _, m in ipairs(matches) do
        for key, name in pairs(m.objectives) do extra[key] = name end
    end
    local keys = {}
    for key in pairs(extra) do keys[#keys+1] = key end
    table.sort(keys, function(a,b)
        if extra[a] == extra[b] then return a < b end
        return extra[a] < extra[b]
    end)
    for _, key in ipairs(keys) do list[#list+1] = {key,extra[key]} end
    return list
end

function S.rowValue(match, row, key)
    if not row then return end
    if key == "killDeathRatio" then
        if row.killingBlows and row.deaths and row.deaths > 0 then return row.killingBlows / row.deaths end
        return
    end
    if key == "damagePerMin" or key == "healingPerMin" then
        local value = row[key == "damagePerMin" and "damageDone" or "healingDone"]
        if value and match.seconds and match.seconds > 0 then return value * 60 / match.seconds end
        return
    end
    return row[key]
end

-- A team sum enters the averages only when its entire roster and column are known.
-- Also return the observed subtotal and coverage for inspection in the match view.
function S.value(match, scope, key, selected)
    if scope == 1 then return S.rowValue(match, S.personal(match), key) end
    if scope == 5 then
        if key == "killDeathRatio" then
            local kills = S.value(match,scope,"killingBlows",selected)
            local deaths = S.value(match,scope,"deaths",selected)
            if kills and deaths and deaths > 0 then return kills/deaths end
            return
        end
        local value = S.rowValue(match,S.personal(match),key)
        if value == nil then return end
        local seen = {[match.selfKey]=true}
        for _,person in ipairs(selected or {}) do
            local row,id = S.findPlayer(match,person)
            if not row or match.team == nil or row.faction ~= match.team then return end
            if not seen[id] then
                local nextValue = S.rowValue(match,row,key)
                if nextValue == nil then return end
                value,seen[id] = value+nextValue,true
            end
        end
        return value
    end
    if key == "killDeathRatio" then
        local kills = S.value(match,scope,"killingBlows")
        local deaths = S.value(match,scope,"deaths")
        if kills and deaths and deaths > 0 then return kills / deaths end
        return
    end
    local team = S.faction(match, scope)
    if scope ~= 4 and team == nil then return end
    local sum, known, counts = 0, 0, {[0]=0, [1]=0}
    local unknownFaction = false
    for id, row in pairs(match.players) do
        if S.includes(match,scope,id,row) then
            if counts[row.faction] then counts[row.faction] = counts[row.faction] + 1 else unknownFaction = true end
            local value = S.rowValue(match,row,key)
            if value ~= nil then sum, known = sum + value, known + 1 end
        end
    end
    local expected, complete = 0, true
    for side=0,1 do
        if scope == 4 or team == side then
            local size = match.teams[side] and match.teams[side].size
            if not size or counts[side] ~= size then complete = false end
            expected = expected + (size or 0)
        end
    end
    if complete and not unknownFaction and known == expected and known > 0 then return sum, sum, known end
    return nil, known > 0 and sum or nil, known
end

function S.history(matches, map, selected, relation)
    if not map and (not selected or #selected == 0) then return matches end
    local filtered = {}
    for _, m in ipairs(matches) do
        if (not map or m.name == map) and S.playedWith(m,selected,relation) then filtered[#filtered+1] = m end
    end
    return filtered
end

function S.summary(matches, scope, key, limit, selected)
    local sum, count, best = 0, 0, nil
    local games = math.min(#matches, limit or #matches)
    for i=1,games do
        local value = S.value(matches[i],scope,key,selected)
        if value ~= nil then
            sum, count = sum + value, count + 1
            if not best or value > best then best = value end
        end
    end
    return {count=count, games=games, total=count>0 and sum or nil,
            mean=count>0 and sum/count or nil, best=best}
end

function S.outcomes(matches, limit)
    local w,l,d,unk = 0,0,0,0
    for i=1,math.min(#matches,limit or #matches) do
        local result = S.result(matches[i])
        if result == "Win" then w=w+1 elseif result == "Loss" then l=l+1
        elseif result == "Draw" then d=d+1 else unk=unk+1 end
    end
    return w,l,d,unk
end

function S.rankRows(match,scope,field)
    local rows = {}
    for key, row in pairs(match.players) do
        if S.includes(match,scope,key,row) then
            rows[#rows+1] = {key=key,row=row,value=S.rowValue(match,row,field)}
        end
    end
    table.sort(rows,function(a,b)
        if a.value == b.value then return (a.row.name or a.key)..a.key < (b.row.name or b.key)..b.key end
        if a.value == nil then return false end
        return b.value == nil or a.value > b.value
    end)
    return rows
end
