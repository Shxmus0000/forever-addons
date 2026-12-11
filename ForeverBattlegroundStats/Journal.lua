local addon, S = ...
local frame = CreateFrame("Frame")
local db, current, retry, elapsed, dirty, inWorld
local public, number, str = S.public, S.number, S.stringValue

local function location()
    local name, kind, _, map
    if GetInstanceInfo then
        local n,k,_,_,_,_,_,m = GetInstanceInfo()
        name,kind,map = str(n),str(k),number(m)
    end
    if kind == "arena" then return end
    if kind == "pvp" or (C_PvP and C_PvP.IsBattleground and public(C_PvP.IsBattleground())) or
        (IsInInstance and public(select(2,IsInInstance())) == "pvp") then
        return name or "Battleground", map
    end
end

local function winner()
    local legacy = GetBattlefieldWinner and number(GetBattlefieldWinner())
    if legacy ~= nil then return legacy, true end
    local p = C_PvP or {}
    local states = Enum and Enum.PvPMatchState
    if (p.IsMatchComplete and public(p.IsMatchComplete())) or
        (states and states.Complete and p.GetActiveMatchState and number(p.GetActiveMatchState()) == states.Complete) then
        return p.GetActiveMatchWinner and number(p.GetActiveMatchWinner()), true
    end
end

local function capture()
    if not current or not inWorld then return end
    current.queuedGroup = current.queuedGroup or S.queueForMatch(db,current.name,current.map)
    S.capture(current)
    if S.refresh then S.refresh() end
end

local function tick(_,dt)
    elapsed = elapsed + dt
    if elapsed < 1 then return end
    elapsed = 0
    if retry > 0 or dirty then capture() end
    retry, dirty = math.max(0,retry-1), false
    if retry == 0 then frame:SetScript("OnUpdate",nil) end
end

local function stop()
    retry, elapsed, dirty = 0,0,false
    frame:SetScript("OnUpdate",nil)
end

local function finish(won,seconds)
    local name,map = location()
    if not name or not inWorld then return end
    if current and (current.map ~= map or current.name ~= name) then current = nil end
    local new = not current
    if new then
        current = {name=name,map=map,ended=time(),players={},byName={},objectives={},teams={},realm=S.realm()}
        table.insert(db.matches,1,current)
        if #db.matches > S.limit then table.remove(db.matches) end
        db.activeEnd = current.ended
    end
    current.winner = number(won) or current.winner
    seconds = number(seconds) or current.seconds
    if not seconds and C_PvP and C_PvP.GetActiveMatchDuration then seconds = number(C_PvP.GetActiveMatchDuration()) end
    if seconds and seconds > 0 then current.seconds = seconds end
    if new then
        capture()
        -- Meter normally requests a final score as well. Its recap defers to this recorder.
        if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
        retry,elapsed = 8,0
    end
    dirty = true
    frame:SetScript("OnUpdate",tick)
end

local function enter(reloading)
    stop()
    inWorld = true
    local name,map = location()
    S.updateQueues(db,false,name ~= nil)
    if name then S.queueForMatch(db,name,map) else db.queueSession = nil end
    local prior = db.matches[1]
    local won, complete
    if name then won,complete = winner() end
    -- A UI reload inside the finished instance should enrich the same log entry.
    current = nil
    if name and (complete or reloading) and prior and db.activeEnd == prior.ended and prior.map == map and prior.name == name then
        current = prior
    end
    if not current then db.activeEnd = nil end
    if complete then finish(won) end
end

for _,event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD","PVP_MATCH_ACTIVE",
        "PVP_MATCH_COMPLETE","PVP_MATCH_STATE_CHANGED","UPDATE_BATTLEFIELD_SCORE","UPDATE_BATTLEFIELD_STATUS"}) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent",function(_,event,a,b)
    if event == "PLAYER_LOGIN" then
        if type(ForeverBattlegroundStatsDB) ~= "table" then ForeverBattlegroundStatsDB = {} end
        db = ForeverBattlegroundStatsDB
        if type(db.matches) ~= "table" then db.matches = {} end
        if type(db.queues) ~= "table" then db.queues = {} end
        S.updateQueues(db,false,location() ~= nil)
        S.initWindow(db)
        return
    end
    if not db then return end
    if event == "UPDATE_BATTLEFIELD_STATUS" then
        local name,map = location()
        S.updateQueues(db,true,name ~= nil)
        if inWorld and name then
            S.queueForMatch(db,name,map)
            capture()
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then enter(b); return end
    if event == "PLAYER_LEAVING_WORLD" then
        if current and location() then capture() end
        stop(); inWorld = false; return
    end
    if not inWorld or not location() then return end
    if event == "PVP_MATCH_ACTIVE" then stop(); current,db.activeEnd = nil,nil
    elseif event == "PVP_MATCH_COMPLETE" then finish(a,b)
    elseif not current then
        local won,complete = winner()
        if complete then finish(won) end
    else
        local result = winner()
        current.winner = result or current.winner
        dirty = true
        frame:SetScript("OnUpdate",tick)
    end
end)
