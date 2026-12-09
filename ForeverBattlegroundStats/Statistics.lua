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
S.scopes = {"You", "Your team", "Opponents", "Both teams"}
S.limit = 250

function S.personal(match)
    return match.players[match.selfKey]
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
function S.value(match, scope, key)
    if scope == 1 then return S.rowValue(match, S.personal(match), key) end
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

function S.history(matches, map)
    if not map then return matches end
    local filtered = {}
    for _, m in ipairs(matches) do
        if m.name == map then filtered[#filtered+1] = m end
    end
    return filtered
end

function S.summary(matches, scope, key, limit)
    local sum, count, best = 0, 0, nil
    local games = math.min(#matches, limit or #matches)
    for i=1,games do
        local value = S.value(matches[i],scope,key)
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
