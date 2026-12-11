local addonName, Meter = ...
local driver = CreateFrame("Frame")
Meter.windows = {}
local pending = {}
local scheduled, elapsed = false, 0

local function flush(_, seconds)
    elapsed = elapsed + seconds
    if elapsed < 0.15 then return end
    scheduled, elapsed = false, 0
    driver:SetScript("OnUpdate", nil)
    for view in pairs(pending) do
        pending[view] = nil
        Meter.render(view)
    end
end

function Meter.queueRefresh(view)
    if not view.frame:IsVisible() then return end
    pending[view] = true
    if scheduled then return end
    scheduled = true
    driver:SetScript("OnUpdate", flush)
end

local function resetSelection(v)
    v.actor, v.page, v.offset, v.rankingOffset, v.dataOffset, v.message = nil, "data", 0, 0, 0, nil
    v.copyBox:SetText("")
    v.copyBox:ClearFocus()
end

local function resetWindows()
    for _, v in ipairs(Meter.windows) do
        resetSelection(v)
        if type(v.fight) == "number" then
            v.fight, v.fightLabel, v.saved.fight = "Current", "Current fight", "Current"
        end
        for _, row in ipairs(v.rows) do
            row.entry, row.item = nil, nil
            row.label:SetText("")
            row.value:SetText("")
            row.rank:SetText("")
            row.icon:SetTexture(nil)
            row.bar:SetMinMaxValues(0, 1)
            row.bar:SetValue(0)
            row:Hide()
        end
        v.count = 0
        v.total, v.duration = nil, nil
        v.title:SetText("Forever Meter")
        v.footer:SetText("")
        Meter.render(v)
    end
end

function Meter.clearData(origin)
    if Meter.awaitingReset then return end
    local ok, reason = Meter.available()
    if not ok or not C_DamageMeter.ResetAllCombatSessions then
        Meter.clearRecaps()
        origin.page, origin.message = "notice", reason or "Combat reset is unavailable on this client."
        Meter.render(origin)
        return
    end
    Meter.awaitingReset = true
    resetWindows()
    if not pcall(C_DamageMeter.ResetAllCombatSessions) then
        Meter.awaitingReset = nil
        origin.page, origin.message = "notice", "WoW could not reset the combat meter. Try Clear again after combat."
        for _, v in ipairs(Meter.windows) do Meter.render(v) end
        return
    end
    -- A native reset of an already empty meter may produce no reset event.
    if Meter.awaitingReset then
        Meter.clearRecaps()
        local sessions = C_DamageMeter.GetAvailableCombatSessions()
        if Meter.readableTable(sessions) and #sessions == 0 then
            local overall = C_DamageMeter.GetCombatSessionFromType(Enum.DamageMeterSessionType.Overall, Meter.metricValue("DamageDone"))
            if Meter.readableTable(overall) and Meter.readableTable(overall.combatSources) and #overall.combatSources == 0 then
                Meter.awaitingReset = nil
                Meter.updateTeam("DAMAGE_METER_RESET")
            end
        end
    end
end

local function validateHistory(v)
    if type(v.fight) ~= "number" or not Meter.available() then return end
    for _, item in ipairs(Meter.fights()) do
        if item.key == v.fight then return end
    end
    resetSelection(v)
    v.fight, v.fightLabel, v.saved.fight = "Current", "Current fight", "Current"
    v.message = "Previous fight expired"
end

local function createLauncher()
    Meter.launcher = Meter.launcher or Meter.SuiteUI.launcher({
        title = "Forever Meter", icon = Meter.SuiteUI.logo, x = -.105, y = -.995,
        settings = function() return ForeverMeterDB end, target = "Primary meter",
        click = function() local view = Meter.windows[1]; Meter.setShown(view, not view.saved.shown) end,
        rightTarget = "Character statistics", rightClick = function() Meter.openStatistics("stats") end,
    })
end

local function initialize()
    local old = type(ForeverMeterDB) == "table" and ForeverMeterDB or {}
    ForeverMeterDB = {windows = {}, layouts = type(old.layouts) == "table" and old.layouts or nil,
        minimapX = old.minimapX, minimapY = old.minimapY}
    Meter.initColours(old.colour)
    for i = 1, 2 do
        local saved = Meter.settings(type(old.windows) == "table" and old.windows[i], i)
        ForeverMeterDB.windows[i] = saved
        Meter.windows[i] = Meter.createWindow(i, saved)
    end
    for _, v in ipairs(Meter.windows) do Meter.setShown(v, v.saved.shown) end
    createLauncher()
end

local recapEvents = {
    PLAYER_LEAVING_WORLD=true, PVP_MATCH_ACTIVE=true, PVP_MATCH_COMPLETE=true, PLAYER_DEAD=true,
    PLAYER_ALIVE=true, PLAYER_UNGHOST=true, PVP_MATCH_STATE_CHANGED=true,
    ENCOUNTER_START=true, ENCOUNTER_END=true, BOSS_KILL=true, LFG_COMPLETION_REWARD=true,
    CHALLENGE_MODE_COMPLETED=true,
}

local function handleEvent(_, event, ...)
    local arg, sessionID = ...
    if event == "ADDON_LOADED" then
        if arg == addonName then
            initialize()
        end
        if Meter.windows[1] and (arg == addonName or arg == "Blizzard_EditMode") and Meter.bindEditMode() then
            driver:UnregisterEvent("ADDON_LOADED")
        end
        return
    end
    if not Meter.windows[1] then return end
    if event == "PLAYER_LOGIN" then
        createLauncher()
        driver:UnregisterEvent("PLAYER_LOGIN")
        return
    end
    Meter.recapEvent(event, ...)
    if recapEvents[event] then return end
    if event == "CVAR_UPDATE" and tostring(arg):lower() ~= "damagemeterenabled" then return end
    if event == "DAMAGE_METER_RESET" then
        Meter.awaitingReset = nil
        Meter.clearRecaps()
        Meter.updateTeam(event)
        resetWindows()
        return
    elseif event == "UPDATE_BATTLEFIELD_SCORE" and not Meter.inBattleground() then return
    elseif event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" or event == "GROUP_ROSTER_UPDATE"
        or event == "PLAYER_ENTERING_WORLD" or event == "UPDATE_BATTLEFIELD_SCORE" or event == "DAMAGE_METER_CURRENT_SESSION_UPDATED" then
        Meter.updateTeam(event, sessionID)
    end
    for _, v in ipairs(Meter.windows) do
        if event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
            Meter.reposition(v)
        elseif event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
            if v.page == "data" and Meter.metricValue(v.metric) == arg then Meter.queueRefresh(v) end
        else
            if event == "PLAYER_ENTERING_WORLD" or (event == "GROUP_ROSTER_UPDATE" and Meter.inBattleground()) then
                if v.page == "report" or v.actor then resetSelection(v) end
            end
            if event == "DAMAGE_METER_CURRENT_SESSION_UPDATED" or event == "PLAYER_ENTERING_WORLD" then
                validateHistory(v)
                if v.fight == "Current" then
                    v.actor, v.offset, v.rankingOffset = nil, 0, nil
                end
            elseif event == "PLAYER_REGEN_DISABLED" or event == "ADDON_RESTRICTION_STATE_CHANGED" then
                if v.page == "report" or v.actor then resetSelection(v) end
            end
            Meter.queueRefresh(v)
        end
    end
end

driver:SetScript("OnEvent", handleEvent)
for event in pairs(recapEvents) do
    if not C_EventUtils or C_EventUtils.IsEventValid(event) then driver:RegisterEvent(event) end
end
for _, event in ipairs({"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    "PLAYER_REGEN_DISABLED", "CVAR_UPDATE", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "GROUP_ROSTER_UPDATE",
    "ADDON_RESTRICTION_STATE_CHANGED", "DAMAGE_METER_COMBAT_SESSION_UPDATED", "UPDATE_BATTLEFIELD_SCORE",
    "DAMAGE_METER_CURRENT_SESSION_UPDATED", "DAMAGE_METER_RESET"}) do
    if not C_EventUtils or C_EventUtils.IsEventValid(event) then driver:RegisterEvent(event) end
end

SLASH_FOREVERMETER1, SLASH_FOREVERMETER2 = "/fm", "/forevermeter"
SlashCmdList.FOREVERMETER = function(input)
    local cmd = (input or ""):lower():match("^%s*(.-)%s*$")
    local first, second = unpack(Meter.windows)
    if not first then return end
    if cmd == "resetui" then
        for _, v in ipairs(Meter.windows) do Meter.restore(v) end
        Meter.setShown(first, true)
    elseif cmd == "pvp" or cmd == "stats" then Meter.openStatistics(cmd)
    elseif cmd == "recap" then Meter.openRecap()
    elseif cmd == "second" then Meter.setShown(second, not second.saved.shown)
    elseif cmd == "hide" then Meter.setShown(first, false)
    elseif cmd == "show" then Meter.setShown(first, true)
    elseif cmd == "" then Meter.setShown(first, not first.saved.shown)
    else print("Forever Meter  /fm show, hide, second, pvp, stats, recap, resetui") end
end
