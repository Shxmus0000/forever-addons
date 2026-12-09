local _, Meter = ...
local public = Meter.publicValue
local run, match, latest, panel
local timer = CreateFrame("Frame")
local wait, attempts
local PAGE, WIDTH = 9, 360

function Meter.recapRank(mine, values, count)
    if type(mine) ~= "number" or count < 1 then return end
    local rank = 1
    for i = 1, count do
        if type(values[i]) ~= "number" then return end
        if values[i] > mine then rank = rank + 1 end
    end
    return rank
end

local function draw()
    local rows = latest and latest.rows or {}
    panel.offset = math.min(panel.offset, math.floor(math.max(0, #rows - 1) / PAGE) * PAGE)
    local visible = math.min(PAGE, #rows - panel.offset)
    panel.title:SetText(latest and latest.kind .. " recap" or "Activity recap")
    panel.nameText:SetText(latest and latest.name or "No recap yet")
    if latest then
        local duration = Meter.duration(latest.seconds)
        if duration and latest.kind ~= "Battleground" then duration = duration .. " tracked" end
        panel.result:SetText(latest.result .. (duration and "   ·   " .. duration or ""))
    else panel.result:SetText("Finish a battleground, dungeon or raid.") end
    panel.scope:SetShown(latest ~= nil and panel.offset == 0)
    if latest then
        panel.scope:SetText(latest.kind == "Battleground" and "Damage and healing ranks among friendlies" or "Damage and healing ranks among group members")
    else panel.scope:SetText("") end
    panel:SetHeight(93 + visible * 23 + (latest and 18 or 0) + (#rows > PAGE and 27 or 0))
    panel:SetScale(math.min(1, UIParent:GetWidth() / WIDTH, UIParent:GetHeight() / panel:GetHeight()))
    panel.next:SetShown(panel.offset + PAGE < #rows)
    panel.prev:SetShown(panel.offset > 0)
    panel.stats:SetShown(latest ~= nil and latest.kind == "Battleground" and ForeverBattlegroundStatsAPI ~= nil)
    for i, row in ipairs(panel.rows) do
        local item = rows[panel.offset + i]
        row:SetShown(item ~= nil)
        if item then
            row.label:SetText(item[1])
            local value = item[2]
            if type(value) == "number" and BreakUpLargeNumbers then value = BreakUpLargeNumbers(value) end
            row.value:SetText(value or "—")
            row.rank:SetText(item[3] and ("#%d of %d"):format(item[3], item[4]) or "")
            row.value:SetWidth(item[3] and 92 or 166)
            row.value:ClearAllPoints()
            row.value:SetPoint("RIGHT", row, "RIGHT", item[3] and -79 or -6, 0)
        else
            row.label:SetText("")
            row.value:SetText("")
            row.rank:SetText("")
        end
    end
end

local function createPanel()
    local p = CreateFrame("Frame", "ForeverMeterActivityRecap", UIParent, "BackdropTemplate")
    p:Hide()
    p:SetSize(WIDTH, 90)
    p:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -100)
    p:SetClampedToScreen(true)
    p:SetFrameStrata("DIALOG")
    p:EnableMouse(true)
    p:EnableMouseWheel(true)
    p:SetMovable(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", p.StartMoving)
    p:SetScript("OnDragStop", p.StopMovingOrSizing)
    table.insert(UISpecialFrames, "ForeverMeterActivityRecap")
    Meter.SuiteUI.surface(p)
    Meter.SuiteUI.header(p, 28)
    p.title = Meter.label(p, "GameFontNormal")
    p.title:SetPoint("TOPLEFT", 12, -10)
    Meter.accentText(p.title)
    local close = Meter.button(p, "Close", function() p:Hide() end)
    close:SetSize(48, 22)
    close:SetPoint("TOPRIGHT", -8, -5)
    p.stats = Meter.button(p, "Full stats", function()
        if ForeverBattlegroundStatsAPI then ForeverBattlegroundStatsAPI.OpenLatest() end
    end)
    p.stats:SetSize(69, 22)
    p.stats:SetPoint("RIGHT", close, "LEFT", -4, 0)
    p.nameText = Meter.label(p, "GameFontNormalLarge")
    p.nameText:SetPoint("TOPLEFT", 12, -34)
    p.nameText:SetWidth(WIDTH - 24)
    p.result = Meter.label(p, "GameFontHighlight")
    p.result:SetPoint("TOPLEFT", 12, -61)
    p.scope = Meter.label(p, "GameFontHighlightSmall")
    p.scope:SetPoint("TOPLEFT", 12, -81)
    p.offset, p.rows = 0, {}
    for i = 1, PAGE do
        local row = CreateFrame("Frame", nil, p)
        row:SetSize(WIDTH - 16, 22)
        row:SetPoint("TOPLEFT", 8, -100 - (i - 1) * 23)
        Meter.colourFill(row, "BACKGROUND", "row", i % 2 == 1 and 1 or 0.6)
        row.label = Meter.label(row, "GameFontHighlight")
        row.label:SetPoint("LEFT", 5, 0)
        row.label:SetWidth(161)
        row.value = Meter.label(row, "GameFontHighlight", "RIGHT")
        row.rank = Meter.label(row, "GameFontHighlightSmall", "RIGHT")
        row.rank:SetPoint("RIGHT", -5, 0)
        Meter.accentText(row.rank)
        p.rows[i] = row
    end
    local function page(step) p.offset = math.max(0, p.offset + step * PAGE); draw() end
    p.prev = Meter.button(p, "Previous", function() page(-1) end)
    p.prev:SetSize(62, 20)
    p.prev:SetPoint("BOTTOMLEFT", 8, 5)
    p.next = Meter.button(p, "Next", function() page(1) end)
    p.next:SetSize(48, 20)
    p.next:SetPoint("BOTTOMRIGHT", -8, 5)
    p:SetScript("OnMouseWheel", function(_, delta) page(delta > 0 and -1 or 1) end)
    return p
end

function Meter.openRecap()
    panel = panel or createPanel()
    panel.offset = 0
    draw()
    panel:Show()
end

local function publish(activity, summary)
    latest = summary
    if not activity.shown then
        activity.shown = true
        Meter.openRecap()
    elseif panel and panel:IsShown() then draw() end
end

local function stop()
    wait, attempts = nil, 0
    timer:SetScript("OnUpdate", nil)
end

local function refresh()
    if match and match.ended and not match.cleared then
        if match.winner == nil then match.winner = Meter.battlegroundResult() end
        publish(match, Meter.scoreRecap(match))
    elseif run and not run.suspended then
        Meter.sampleRun(run)
        if not run.finish and Meter.instanceCleared(run) then run.finish = GetTime() end
        if run.finish then
            run.sealed = true
            publish(run, Meter.runRecap(run, "Completed"))
        end
    end
end

local function update(_, elapsed)
    wait = wait - elapsed
    if wait > 0 then return end
    refresh()
    attempts = attempts - 1
    if attempts <= 0 then stop() else wait = 1 end
end

local function schedule(retries)
    attempts = math.max(attempts or 0, retries or 1)
    if wait then return end
    wait = 0.4
    timer:SetScript("OnUpdate", update)
end

local function endMatch(winner, duration)
    if not match or match.cleared then return end
    match.winner = public(winner) or match.winner
    match.duration = public(duration) or match.duration
    if not match.duration and C_PvP and C_PvP.GetActiveMatchDuration then
        match.duration = public(C_PvP.GetActiveMatchDuration())
    end
    local first = not match.ended
    match.ended = true
    if first and not ForeverBattlegroundStatsAPI and RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
    refresh()
    schedule(8)
end

local function enterWorld()
    local name, kind, difficulty, map
    if GetInstanceInfo then
        local n, k, d, _, _, _, _, m = GetInstanceInfo()
        name, kind, difficulty, map = public(n), public(k), public(d), public(m)
    end
    if Meter.inBattleground() then kind = "pvp" end
    if match and (kind ~= "pvp" or match.map ~= map) then match = nil; stop() end
    if run then
        if run.kind == kind and run.map == map and run.difficulty == difficulty then
            run.suspended = nil
            Meter.runRoster(run)
            return
        end
        if kind ~= "pvp" and kind ~= "party" and kind ~= "raid" and UnitIsDeadOrGhost and public(UnitIsDeadOrGhost("player")) then
            run.suspended = true
            stop()
            return
        end
        if not run.shown and (run.finish or run.kills > 0 or run.wipes > 0 or run.deaths > 0 or next(run.pulls)) then
            publish(run, Meter.runRecap(run, run.finish and "Completed" or "Left instance"))
        end
        run = nil
        stop()
    end
    if kind == "pvp" then
        match = match or {name=name or "Battleground", map=map}
        local winner = Meter.battlegroundResult()
        if winner ~= nil and not match.ended then endMatch(winner) end
    elseif kind == "party" or kind == "raid" then
        run = Meter.beginRun(kind, name or "Instance", map, difficulty)
    end
end

function Meter.clearRecaps()
    latest = nil
    stop()
    if panel then panel:Hide(); panel.offset = 0; draw() end
    if match and match.ended then match.cleared, match.snapshot = true, nil end
    if run then
        if run.finish then run = nil
        else
            local suspended = run.suspended
            run = Meter.beginRun(run.kind, run.name, run.map, run.difficulty)
            run.suspended = suspended
        end
    end
end

function Meter.recapEvent(event, a, b, c, d, e)
    if event == "PLAYER_ENTERING_WORLD" then enterWorld(); return end
    if run and run.suspended and (event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST") then enterWorld(); return end
    if event == "PLAYER_LEAVING_WORLD" then
        if run and not run.suspended then Meter.sampleRun(run) end
        if match and match.ended and not match.cleared then refresh() end
        return
    end
    if event == "PVP_MATCH_ACTIVE" then
        if match then match = {name=match.name, map=match.map}; stop() end
    elseif event == "PVP_MATCH_COMPLETE" then
        if not match and Meter.inBattleground() then enterWorld() end
        endMatch(a, b)
    elseif (event == "UPDATE_BATTLEFIELD_SCORE" or event == "PVP_MATCH_STATE_CHANGED") and match and not match.cleared then
        if match.ended then schedule()
        else
            local winner = Meter.battlegroundResult()
            if winner ~= nil then endMatch(winner) end
        end
    elseif run and not run.suspended then
        if event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
            local id = public(b)
            if not run.sealed or (id and run.pulls[id]) then
                Meter.markPull(run, id)
                if not (InCombatLockdown and InCombatLockdown()) then schedule() end
            end
        elseif event == "PLAYER_REGEN_DISABLED" and run.finish then run.nextCombat = true
        elseif run.finish and (GetTime() - run.finish > 3 or (event ~= "BOSS_KILL" and event ~= "ENCOUNTER_END")) then return
        elseif event == "GROUP_ROSTER_UPDATE" then Meter.runRoster(run)
        elseif event == "PLAYER_DEAD" then run.deaths = run.deaths + 1
        elseif event == "PLAYER_REGEN_ENABLED" or event == "DAMAGE_METER_CURRENT_SESSION_UPDATED" then schedule()
        elseif event == "ENCOUNTER_START" then Meter.startEncounter(run, public(a))
        elseif event == "ENCOUNTER_END" or event == "BOSS_KILL" then
            local id, name = public(a), public(b)
            if event == "BOSS_KILL" or public(e) == 1 then
                if id and not run.bosses[id] then
                    run.bosses[id] = true
                    run.kills, run.lastBoss = run.kills + 1, name
                end
                if not run.finish and Meter.instanceCleared(run, id) then run.finish = GetTime() end
            elseif public(e) == 0 then run.wipes = run.wipes + 1 end
            schedule(3)
        elseif event == "LFG_COMPLETION_REWARD" or event == "CHALLENGE_MODE_COMPLETED" then
            run.finish = GetTime()
            schedule(3)
        end
    end
end
