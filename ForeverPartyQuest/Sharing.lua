local _, Q = ...

function Q.ShareRosterChanged(old, roster)
    local changed = false
    for name in pairs(old) do if not roster[name] then changed = true end end
    for name in pairs(roster) do if not old[name] then changed = true end end
    if changed then Q.attempts = {}; Q.StopShareAll() end
end

function Q.StopShareAll()
    Q.shareAllQueue,Q.shareAllCurrent=nil,nil
    Q.dirty=true
end

function Q.StartShareAll()
    if Q.shareAllQueue then return false end
    if Q.raid or GetNumSubgroupMembers()==0 then Q.Say("Form a party to share your quests."); return false end
    local queue={}
    for _,id in ipairs(Q.Keys(Q.ReadLog())) do
        if C_QuestLog.IsPushableQuest(id) and not (C_QuestLog.IsFailed and C_QuestLog.IsFailed(id)) then
            queue[#queue+1]={id=id,owner=Q.me,title=Q.Title(id) or ("Quest #"..id),key="shareall:"..id,members={}}
        end
    end
    if #queue==0 then Q.Say("You have no shareable quests in your quest log."); return false end
    Q.shareAllQueue=queue; Q.shareAllTotal=#queue; Q.shareAllSent=0; Q.dirty=true
    Q.Say("Sharing "..#queue.." quests with the party, one at a time. Use Stop all to cancel.")
    Q.ShareAllTick() -- The first offer uses the initiating click when possible.
    return true
end

function Q.ShareAllTick()
    local queue=Q.shareAllQueue
    if not queue then return end
    if Q.raid or GetNumSubgroupMembers()==0 then Q.StopShareAll(); return end
    if InCombatLockdown() or UnitIsDeadOrGhost("player") or GetTime()<(Q.nextShareAt or 0) then return end
    -- Do not replace another party member's currently pending offer.
    for _,task in ipairs(Q.shares) do if Q.ShareState(task)=="waiting" then return end end
    while queue[1] do
        local task=queue[1]
        local index=C_QuestLog.GetLogIndexForQuestID(task.id)
        if not index or index==0 or not C_QuestLog.IsPushableQuest(task.id)
            or (C_QuestLog.IsFailed and C_QuestLog.IsFailed(task.id)) then
            table.remove(queue,1)
        else
            if Q.Share(task,true) then
                Q.dirty=true
            else
                -- Avoid retry loops if the client requires a fresh hardware click.
                Q.StopShareAll(); Q.Say("Share all stopped. Check Needs attention, then click Share all to retry.")
            end
            return
        end
    end
    local sent=Q.shareAllSent
    Q.StopShareAll(); Q.Say("Share all finished: "..sent.." quests offered. Acceptance is handled by the game.")
end

function Q.ShareState(task)
    local member = Q.peers[task.owner]
    local attempts = task.owner == Q.me and Q.attempts or member and member.attempts
    local attempt = attempts and attempts[task.id]
    if not attempt then return "ready" end
    if attempt.untilTime > GetTime() then return "waiting" end
    return "offered"
end

function Q.NextShare()
    if Q.shareAllQueue then
        if Q.shareAllCurrent and GetTime()<(Q.nextShareAt or 0) then return Q.shareAllCurrent end
        local task=Q.shareAllQueue[1]
        if task then return task end
    end
    for _, task in ipairs(Q.shares) do
        if Q.ShareState(task) == "waiting" then return task end
    end
    for _, task in ipairs(Q.shares) do
        if Q.ShareState(task) == "ready" then return task end
    end
end

function Q.Share(task, manual)
    if not task or task.owner ~= Q.me or Q.raid or GetNumSubgroupMembers() == 0 then return false end
    if InCombatLockdown() or UnitIsDeadOrGhost("player") then return false end
    if not manual and (not Q.db.autoShare or Q.ShareState(task) ~= "ready") then return false end
    if GetTime() < (Q.nextShareAt or 0) then return false end
    local index = C_QuestLog.GetLogIndexForQuestID(task.id)
    if not index or index == 0 then Q.publish = true; return false end
    if not C_QuestLog.IsPushableQuest(task.id) then Q.publish = true; return false end
    -- This client shares the currently selected quest. Restore selection even when the call fails.
    local previous = GetQuestLogSelection and GetQuestLogSelection()
    if not SelectQuestLogEntry or not QuestLogPushQuest then
        Q.networkError = "Sharing API unavailable. Select the quest and use Blizzard's Share Quest button."
        Q.db.autoShare = false
        return false
    end
    local ok, err = pcall(function()
        SelectQuestLogEntry(index)
        QuestLogPushQuest()
    end)
    if previous and previous > 0 then pcall(SelectQuestLogEntry, previous) end
    if not ok then
        Q.networkError = "Quest sharing needs a manual click: " .. tostring(err)
        Q.db.autoShare = false
        Q.dirty = true
        return false
    end
    Q.attempts[task.id] = {untilTime = GetTime() + 15}
    Q.nextShareAt = GetTime() + 16
    if Q.shareAllQueue and Q.shareAllQueue[1]==task then
        table.remove(Q.shareAllQueue,1); Q.shareAllCurrent=task; Q.shareAllSent=Q.shareAllSent+1
    end
    Q.publish, Q.dirty = true, true
    Q.Say("Offering " .. task.title .. ". Accept the normal quest dialog; Blizzard reports any rejection.")
    return true
end

function Q.ShareTick()
    if Q.shareAllQueue then Q.ShareAllTick(); return end
    local task = Q.NextShare()
    if task and task.owner == Q.me and Q.ShareState(task) == "ready" then Q.Share(task, false) end
    if Q.lastShareKey ~= (task and task.key) or Q.lastShareState ~= (task and Q.ShareState(task)) then
        Q.lastShareKey, Q.lastShareState, Q.dirty = task and task.key, task and Q.ShareState(task), true
    end
end
