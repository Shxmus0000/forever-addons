local _, Q = ...
-- Questie's instance catalog also contains portals, PvP halls and battlegrounds.
local nonDungeons = {[2257]=true,[2597]=true,[2917]=true,[2918]=true,[3277]=true,[3358]=true,
    [5733]=true,[5861]=true,[6298]=true,[6618]=true}
-- AreaTable IDs, independent of localized instance names. Unknown/new entries
-- stay browsable as dungeons until the catalog's classification is updated.
local raidAreas = {}
for _, id in ipairs({1977,2159,2677,2717,3428,3429,3456,3457,3606,3607,3805,3836,3845,3923,3959,4075,
    4273,4493,4500,4603,4722,4812,4987,5094,5334,5600,5638,5723,5892,6067,6125,6297,6622,6738,16236}) do raidAreas[id]=true end

function Q.LoadDungeonCatalog()
    if Q.dungeons then return true end
    if not Q.providerReady then return false end
    local catalog, byName, areas = {}, {}, {}
    local records = Q.DungeonRecords()
    if type(records)~="table" or not next(records) then return false end
    for _, area in ipairs(Q.Keys(records)) do
        local record = records[area]
        if not nonDungeons[area] and type(record[1]) == "string" then
            local dungeon = byName[record[1]]
            if not dungeon then
                dungeon = {id=area, name=record[1], kind=raidAreas[area] and "raids" or "dungeons", areas={}, entrances={}, quests={}}
                byName[record[1]], catalog[area] = dungeon, dungeon
            end
            dungeon.areas[area], areas[area] = true, dungeon.id
            if raidAreas[area] then dungeon.kind="raids" end
            for _, alternate in ipairs(record[2] or {}) do dungeon.areas[alternate], areas[alternate] = true, dungeon.id end
            for _, entrance in ipairs(record[4] or {}) do
                local map = Q.MapForArea(entrance[1])
                if map and C_Map.GetMapInfo(map) and entrance[2] >= 0 and entrance[2] <= 100 and entrance[3] >= 0 and entrance[3] <= 100 then
                    dungeon.entrances[#dungeon.entrances+1] = {map=map,x=entrance[2]/100,y=entrance[3]/100,
                        hint="Enter " .. dungeon.name .. "; locate the quest giver inside."}
                end
            end
        end
    end
    Q.dungeons, Q.dungeonAreas = catalog, areas
    return true
end

function Q.InstanceForArea(area)
    local seen={}
    while area and not seen[area] do
        if Q.dungeonAreas[area] then return Q.dungeonAreas[area] end
        seen[area]=true; area=Q.ParentArea and Q.ParentArea(area)
    end
end

function Q.RebuildDungeonIndex()
    Q.instanceMessage=nil
    Q.dungeonScan,Q.dungeonIndexReady,Q.dungeonError,Q.dungeons,Q.dungeonAreas=nil,nil,nil,nil,nil
    Q.dungeonScanProgress,Q.dungeonIssues=nil,nil; Q.StartDungeonIndex()
    Q.publish,Q.dirty=true,true
end

local function merge(target, source) for id in pairs(source or {}) do target[id] = true end end

function Q.StartDungeonIndex()
    if Q.dungeonIndexReady or Q.dungeonScan or not Q.LoadDungeonCatalog() then return end
    Q.dungeonError = nil
    Q.dungeonScan = coroutine.create(function()
        local entityCache = {}
        local function spawnAreas(spawns, into)
            for area in pairs(spawns or {}) do
                local dungeon = Q.InstanceForArea(area)
                if dungeon then into[dungeon] = true end
            end
        end
        local function entity(kind, id, seen)
            if not id or id <= 0 then return {} end
            local key = kind .. ":" .. id
            if entityCache[key] then return entityCache[key] end
            seen = seen or {}
            if seen[key] then return {},true end
            seen[key] = true
            local result,cyclic = {},false
            if kind == "Item" then
                for _, spec in ipairs({{"npcDrops","Npc"},{"objectDrops","Object"},{"itemDrops","Item"},{"vendors","Npc"}}) do
                    for _, source in ipairs(Q.EntityField(kind,id,spec[1]) or {}) do
                        local found,cycle=entity(spec[2],source,seen)
                        merge(result,found); cyclic=cyclic or cycle
                    end
                end
            else
                spawnAreas(Q.EntityField(kind,id,"spawns"), result)
                local dungeon=Q.InstanceForArea(Q.EntityField(kind,id,"zoneID"))
                if dungeon then result[dungeon]=true end
            end
            seen[key] = nil
            if not cyclic then entityCache[key] = result end
            return result,cyclic
        end
        local index = {}
        for dungeon in pairs(Q.dungeons) do index[dungeon] = {} end
        local ids=Q.QuestIDs()
        if #ids==0 then error("Quest database has not supplied any quest IDs. Use Sync / rescan after Questie finishes loading.") end
        local known, prerequisites, issues = {}, {}, {}
        for _,id in ipairs(ids) do known[id]=true end
        Q.dungeonScanProgress={done=0,total=#ids}
        for n, id in ipairs(ids) do
            local related = {}
            local ok,err=pcall(function()
            local area = Q.QuestField(id,"zoneOrSort")
            local instance=Q.InstanceForArea(area)
            if instance then related[instance] = true end
            for _, field in ipairs({"startedBy","finishedBy"}) do
                local givers = Q.QuestField(id,field) or {}
                for i, kind in ipairs({"Npc","Object","Item"}) do
                    for _, giver in ipairs(givers[i] or {}) do merge(related,entity(kind,giver)) end
                end
            end
            local objectives = Q.QuestField(id,"objectives") or {}
            for i, kind in ipairs({"Npc","Object","Item"}) do
                for _, objective in ipairs(objectives[i] or {}) do merge(related,entity(kind,objective[1])) end
            end
            for _, credit in ipairs(objectives[5] or {}) do
                for _, npc in ipairs(credit[1] or {}) do merge(related,entity("Npc",npc)) end
            end
            for _, spell in ipairs(objectives[6] or {}) do merge(related,entity("Item",spell[3])) end
            local trigger = Q.QuestField(id,"triggerEnd")
            if trigger then spawnAreas(trigger[2],related) end
            for _, extra in ipairs(Q.QuestField(id,"extraObjectives") or {}) do
                spawnAreas(extra[1],related)
                for _, ref in ipairs(extra[5] or {}) do
                    local kind = ({monster="Npc",object="Object",item="Item"})[ref[1]]
                    if kind then merge(related,entity(kind,ref[2])) end
                end
            end
            for _, source in ipairs(Q.QuestField(id,"requiredSourceItems") or {}) do merge(related,entity("Item",source)) end
            local before={}
            for _,field in ipairs({"preQuestGroup","preQuestSingle","breadcrumbs"}) do
                for _,quest in ipairs(Q.QuestField(id,field) or {}) do
                    if type(quest)=="number" and known[math.abs(quest)] then before[math.abs(quest)]=true end
                end
            end
            for _,field in ipairs({"parentQuest","availableStartingWith"}) do
                local quest=Q.QuestField(id,field)
                if type(quest)=="number" and quest>0 and known[quest] then before[quest]=true end
            end
            prerequisites[id]=before
            end)
            if not ok then issues[#issues+1]="Quest "..id..": "..tostring(err) end
            for dungeon in pairs(related) do index[dungeon][id] = true end
            Q.dungeonScanProgress.done=n
            -- Index every quest, including ones above the player's level, so levelling never needs a rebuild.
            if n % 10 == 0 then coroutine.yield() end
        end
        for dungeon, quests in pairs(index) do
            local direct, pending={},Q.Keys(quests)
            merge(direct,quests)
            local cursor=1
            while pending[cursor] do
                for before in pairs(prerequisites[pending[cursor]] or {}) do
                    if not quests[before] then quests[before]=true; pending[#pending+1]=before end
                end
                cursor=cursor+1
                if cursor%50==0 then coroutine.yield() end
            end
            Q.dungeons[dungeon].quests,Q.dungeons[dungeon].directQuests=quests,direct
        end
        Q.dungeonIssues=issues
        Q.dungeonIndexReady, Q.publish, Q.dirty = true, true, true
    end)
end

function Q.AdvanceDungeonIndex()
    if not Q.dungeonScan then return end
    local started = debugprofilestop()
    repeat
        local ok, err = coroutine.resume(Q.dungeonScan)
        if not ok then Q.dungeonError, Q.dungeonScan, Q.dirty = tostring(err), nil, true; return end
        if coroutine.status(Q.dungeonScan) == "dead" then Q.dungeonScan = nil; return end
    until debugprofilestop() - started > 2
end

function Q.SelectDungeon(id)
    if not Q.LoadDungeonCatalog() or not Q.dungeons[id] then return end
    if Q.frame and not Q.selectedDungeon then
        Q.frame.catalogOffsets=Q.frame.catalogOffsets or {}
        Q.frame.catalogOffsets[Q.frame.tab]=Q.frame.offset
    end
    Q.selectedDungeon, Q.selectedDungeonQuest = id, nil
    Q.instanceMessage=nil
    Q.StartDungeonIndex()
    Q.publish, Q.dirty = true, true
    if Q.frame then Q.frame.offset=0; Q.RefreshUI() end
end

function Q.DungeonCandidates()
    local result, requested = {}, {}
    if Q.selectedDungeon then requested[Q.selectedDungeon] = true end
    for _, member in pairs(Q.Members()) do if member.dungeon then requested[member.dungeon] = true end end
    -- Build the catalog even before a selection so peers can advertise pickups
    -- for instances that would otherwise be hidden from the filtered browser.
    if not Q.dungeonError then Q.StartDungeonIndex() end
    if Q.dungeonIndexReady then
        for dungeon in pairs(requested) do
            if Q.dungeons[dungeon] then merge(result,Q.dungeons[dungeon].quests) end
        end
    end
    return result
end

function Q.DungeonCatalogCandidates()
    local result={}
    if Q.dungeonIndexReady then
        for _,dungeon in pairs(Q.dungeons or {}) do merge(result,dungeon.quests) end
    end
    return result
end

function Q.DungeonQuestEntries(dungeonID, showUnavailable)
    local dungeon = Q.dungeons and Q.dungeons[dungeonID]
    if not dungeon or not Q.dungeonIndexReady then return {} end
    local members, entries = Q.Members(), {}
    local log = Q.ReadLog()
    local _, count = C_QuestLog.GetNumQuestLogEntries()
    local maximum = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
    local full = maximum and (count or #Q.Keys(log)) >= maximum
    for _, id in ipairs(Q.Keys(dungeon.quests)) do
        local ready, owned, unknown = {}, {}, {}
        if log[id] then owned[#owned+1] = Q.me
        elseif not full and Q.CanTake(id) then ready[#ready+1] = Q.me end
        for _, name in ipairs(Q.Keys(Q.roster)) do
            if name ~= Q.me then
                local member = members[name]
                if not member then unknown[#unknown+1] = name
                elseif member.quests[id] then owned[#owned+1] = name
                elseif member.eligible[id] then
                    if Q.MemberCanTake(id,name,member) then ready[#ready+1] = name end
                elseif member.dungeonChecked and member.dungeonChecked[id] then
                    -- Explicitly checked and unavailable for this member.
                else unknown[#unknown+1] = name end
            end
        end
        local completed = C_QuestLog.IsQuestFlaggedCompleted(id)
        local state = #ready > 0 and "pickup" or #owned > 0 and "owned" or completed and "completed" or "locked"
        if #ready > 0 or #owned > 0 or showUnavailable then
            entries[#entries+1] = {id=id,title=Q.Title(id),ready=ready,owned=owned,unknown=unknown,state=state,
                level=Q.QuestField(id,"requiredLevel"),relation=dungeon.directQuests and not dungeon.directQuests[id] and "Prerequisite" or "Related quest",
                reason=completed and "Already completed on this character." or full and not log[id] and "Your quest log is full." or
                    state=="locked" and Q.AvailabilityReason(id) or #unknown>0 and "Some party eligibility is still unknown." or nil}
        end
    end
    local order = {pickup=1,owned=2,locked=3,completed=4}
    table.sort(entries,function(a,b)
        if a.state~=b.state then return order[a.state]<order[b.state] end
        if a.title~=b.title then return a.title<b.title end
        return a.id<b.id
    end)
    return entries
end

local function questTitleKey(title, id)
    return type(title)=="string" and title~="" and title:lower():gsub("%s+"," "):match("^%s*(.-)%s*$") or ("#"..id)
end

-- Collapse the browser presentation only. Distinct quest IDs must retain their
-- own eligibility, giver locations, party progress and navigation lifecycle.
function Q.DungeonQuestGroups(dungeonID, showUnavailable)
    local groups, byTitle = {}, {}
    for _, entry in ipairs(Q.DungeonQuestEntries(dungeonID,showUnavailable)) do
        local key=questTitleKey(entry.title,entry.id)
        local group=byTitle[key]
        if not group then
            group={entry=entry,variants={}}; byTitle[key]=group; groups[#groups+1]=group
        end
        group.variants[#group.variants+1]=entry
        -- Entries are already ordered pickup > in-log > unavailable > completed.
        -- Among available versions, prefer one this character can pick up.
        if entry.state=="pickup" and group.entry.state=="pickup" then
            local localReady,chosenLocal=false,false
            for _,name in ipairs(entry.ready) do if name==Q.me then localReady=true end end
            for _,name in ipairs(group.entry.ready) do if name==Q.me then chosenLocal=true end end
            if localReady and not chosenLocal then group.entry=entry end
        end
    end
    return groups
end

function Q.DungeonQuestCount(dungeonID)
    local titles, count = {}, 0
    for id in pairs(Q.dungeons and Q.dungeons[dungeonID] and Q.dungeons[dungeonID].quests or {}) do
        local key=questTitleKey(Q.Title(id),id)
        if not titles[key] then titles[key]=true; count=count+1 end
    end
    return count
end

function Q.DungeonPickupPoints(id)
    local points, seen = {}, {}
    local function append(p, name, item)
        local key = p.map .. ":" .. p.x .. ":" .. p.y .. ":" .. (name or "")
        if not seen[key] then
            seen[key] = true
            points[#points+1] = {map=p.map,x=p.x,y=p.y,hint=p.hint,source=name,item=item}
        end
    end
    local function entity(kind, entityID, item, visited)
        local key = kind .. ":" .. entityID
        if visited[key] then return end
        visited[key]=true
        if kind=="Item" then
            local name = Q.EntityField(kind,entityID,"name") or ("item #" .. entityID)
            for _, spec in ipairs({{"npcDrops","Npc"},{"objectDrops","Object"},{"itemDrops","Item"},{"vendors","Npc"}}) do
                for _, source in ipairs(Q.EntityField(kind,entityID,spec[1]) or {}) do entity(spec[2],source,item or name,visited) end
            end
        else
            local name=Q.EntityField(kind,entityID,"name") or (kind .. " #" .. entityID)
            local spawns=Q.EntityField(kind,entityID,"spawns") or {}
            for _, area in ipairs(Q.Keys(spawns)) do
                local coords = spawns[area]
                local dungeon = Q.dungeons and Q.dungeons[Q.InstanceForArea(area)]
                local inside=false
                for _, xy in ipairs(coords) do
                    if not xy[3] or xy[3]==0 then
                        if xy[1]==-1 and xy[2]==-1 then inside=true
                        elseif xy[1]>=0 and xy[1]<=100 and xy[2]>=0 and xy[2]<=100 then
                            local map=Q.MapForArea(area)
                            if map and C_Map.GetMapInfo(map) then append({map=map,x=xy[1]/100,y=xy[2]/100},name,item)
                            elseif dungeon then inside=true end
                        end
                    end
                end
                if inside and dungeon then for _, p in ipairs(dungeon.entrances) do append(p,name,item) end end
            end
        end
        visited[key]=nil
    end
    local givers=Q.QuestField(id,"startedBy") or {}
    for i, kind in ipairs({"Npc","Object","Item"}) do
        for _, giver in ipairs(givers[i] or {}) do entity(kind,giver,nil,{}) end
    end
    local map,x,y=Q.Position()
    local hbd=LibStub and LibStub("HereBeDragons-2.0",true)
    for _, p in ipairs(points) do
        local distance
        if hbd and hbd.GetZoneDistance then distance=hbd:GetZoneDistance(map,x,y,p.map,p.x,p.y) end
        p.distance = distance or (p.map==map and Q.Distance({x=x,y=y},p)*10000 or 1000000000)
    end
    table.sort(points,function(a,b)
        if a.distance~=b.distance then return a.distance<b.distance end
        if a.map~=b.map then return a.map<b.map end
        if a.x~=b.x then return a.x<b.x end
        return a.y<b.y
    end)
    return points
end

function Q.DungeonTask(id, dungeonID)
    dungeonID = dungeonID or Q.selectedDungeon
    local entry
    for _, row in ipairs(Q.DungeonQuestEntries(dungeonID,true)) do if row.id==id then entry=row; break end end
    if not entry or #entry.ready==0 then return nil, entry and entry.reason or "No synced member needs to pick up this quest." end
    local points=Q.DungeonPickupPoints(id)
    if #points==0 then return nil,"No verified quest-giver coordinates. Check the quest text or Questie's map." end
    local p=points[1]
    local info=C_Map.GetMapInfo(p.map)
    local instruction=p.item and ("Obtain and use " .. p.item .. " from " .. p.source) or ("Speak to / interact with " .. p.source)
    if p.hint then instruction=instruction .. ". " .. p.hint end
    instruction=instruction .. " - " .. (info and info.name or ("Map " .. p.map)) .. string.format(" (%.1f, %.1f)",p.x*100,p.y*100)
    return {key="dungeon:" .. id,kind="pickup",id=id,title=entry.title,point=p,points=points,members=entry.ready,
        progress={},text=instruction,dungeon=true,dungeonID=dungeonID}
end

function Q.NavigateDungeonQuest(id)
    Q.selectedDungeonQuest=id
    local task,reason=Q.DungeonTask(id)
    if not task then Q.instanceMessage=reason; Q.Say(reason); return false end
    Q.instanceMessage=task.text
    if Q.Navigate(task) then Q.Say(task.text); return true end
    return false
end
