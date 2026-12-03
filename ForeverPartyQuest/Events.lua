local _, Q = ...
local frame = CreateFrame("Frame")
local elapsed, sendElapsed, lastPublish, lastHeartbeat = 0, 0, -100, -100
local function initialize()
    ForeverPartyQuestDB = ForeverPartyQuestDB or {}
    Q.db = ForeverPartyQuestDB
    Q.FollowedTalentPlan() -- Migrate a legacy guide into the active spec when ready.
    if Q.db.autoShare == nil then Q.db.autoShare = true end
    if Q.db.batch == nil then Q.db.batch = true end
    if Q.db.follow == nil then Q.db.follow = true end
    Q.deferred, Q.attempts = {}, {}
    Q.session = math.floor(GetServerTime() % 1000000000)
    C_ChatInfo.RegisterAddonMessagePrefix(Q.prefix)
    Q.RefreshRoster()
    Q.initialized = true
    Q.HookTalentWindow()
    Q.CreateMinimapButton()
    Q.Say("Ready. Click the map icon beside your minimap to open Forever Party Quest.")
end
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then initialize(); return end
    if not Q.initialized then return end
    if event == "ADDON_LOADED" then Q.HookTalentWindow(); return end
    if event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED"
        or event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_SPECIALIZATION_CHANGED" then Q.RefreshTalentOverlay(); Q.RefreshUI(); return end
    if event == "CHAT_MSG_ADDON" then Q.Receive(...); return end
    if event == "GROUP_ROSTER_UPDATE" then Q.RefreshRoster(); return end
    if event == "ZONE_CHANGED_NEW_AREA" then
        Q.scanning, Q.scanReady, Q.available = nil, nil, {}
        Q.scanDirty = true
    end
    if event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED"
        or event == "PLAYER_LEVEL_UP" or event == "UPDATE_FACTION" or event == "SKILL_LINES_CHANGED"
        or event == "SPELLS_CHANGED" then Q.scanDirty = true end
    Q.publish, Q.dirty = true, true
end)
for _, event in ipairs({"PLAYER_LOGIN", "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "QUEST_LOG_UPDATE",
    "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP",
    "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "ADDON_LOADED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "UPDATE_FACTION", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED"}) do frame:RegisterEvent(event) end

frame:SetScript("OnUpdate", function(_, dt)
    if not Q.initialized then return end
    Q.TalentTick(dt)
    sendElapsed = sendElapsed + dt
    if sendElapsed >= .12 then sendElapsed = 0; Q.SendNext() end
    if not Q.providerReady then
        elapsed = elapsed + dt
        if elapsed < 2 then return end
        elapsed = 0
        Q.providerReady = Q.BindProvider()
        if not Q.providerReady then return end
    end
    if not InCombatLockdown() then Q.AdvanceScan(); Q.AdvanceDungeonIndex() end
    elapsed = elapsed + dt
    if elapsed < .5 then return end
    elapsed = 0
    local now, map = GetTime(), Q.Position()
    if Q.lastMap ~= map then
        Q.lastMap, Q.scanning, Q.scanReady, Q.available = map, nil, nil, {}
        Q.scanDirty, Q.publish = true, true
    end
    if Q.scanDirty and not Q.scanning and map > 0 and not InCombatLockdown() then Q.StartScan(map) end
    if now - lastHeartbeat >= 30 then
        lastHeartbeat, Q.publish, Q.dirty = now, true, true
        Q.ExpirePackets()
    end
    if Q.publish and now - lastPublish >= 3 then
        Q.publish, lastPublish = false, now
        Q.QueueSnapshot(Q.Snapshot())
        Q.dirty = true
    end
    if Q.dirty then Q.Replan() end
    Q.ShareTick()
    -- Remove only our own obsolete arrow. Completing an objective never skips another member's progress.
    if Q.dungeonNavigation then
        if now >= (Q.navigationCheckAt or 0) then
            Q.navigationCheckAt = now + 3
            local needed = false
            for _, entry in ipairs(Q.DungeonQuestEntries(Q.dungeonNavigation.dungeonID, true)) do
                if entry.id == Q.dungeonNavigation.id and (#entry.ready > 0 or #entry.unknown > 0) then needed = true end
            end
            if not needed then
                if Q.waypoint and TomTom and TomTom.RemoveWaypoint then TomTom:RemoveWaypoint(Q.waypoint) end
                Q.waypoint, Q.navigatedKey, Q.dungeonNavigation = nil, nil, nil
            end
        end
    elseif Q.navigatedKey then
        local exists = false
        for _, task in ipairs(Q.route) do if task.key == Q.navigatedKey then exists = true end end
        if not exists then
            if Q.waypoint and TomTom and TomTom.RemoveWaypoint then TomTom:RemoveWaypoint(Q.waypoint) end
            Q.waypoint, Q.navigatedKey = nil, nil
            if Q.db.follow and not Q.NextShare() then Q.Navigate(Q.route[1]) end
        end
    end
end)

SLASH_FOREVERPARTYQUEST1 = "/fpq"
SlashCmdList.FOREVERPARTYQUEST = function(message)
    local command = (message or ""):lower():match("^%s*(.-)%s*$")
    if not Q.initialized then return end
    if command == "dungeons" then Q.OpenDungeons()
    elseif command == "raids" then Q.OpenDungeons("raids")
    elseif command == "talents" then Q.OpenTalents()
    elseif command == "sync" then
        Q.RefreshRoster(); Q.publish, Q.scanDirty, Q.dirty = true, true, true
        if Q.frame and (Q.frame.tab=="dungeons" or Q.frame.tab=="raids") then Q.RebuildDungeonIndex() end
    elseif command == "share" then
        local task = Q.NextShare()
        if not Q.Share(task, true) then Q.Say("No local share ready. Open /fpq for the queue.") end
    elseif command == "retry" then Q.attempts = {}; Q.publish, Q.dirty = true, true
    elseif command == "follow" then Q.db.follow = not Q.db.follow; Q.Say("Advance navigation: " .. tostring(Q.db.follow))
    elseif command == "help" then
        Q.Say("Use the minimap icon and tabs. Optional commands: /fpq, /fpq talents, /fpq dungeons, /fpq raids, /fpq sync, /fpq share, /fpq retry, /fpq follow.")
    else Q.Toggle() end
end
