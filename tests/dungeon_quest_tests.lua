local Q=PQ
local originalData, originalNPC, originalIDs, originalGet, originalMap, originalFlagged, originalEligible =
    DATA, NPC, LibQuestieDB.Quest.GetAllIds, LibQuestieDB.Npc.Get, ZoneDB.GetUiMapIdByAreaId, C_QuestLog.IsQuestFlaggedCompleted, ELIGIBLE
function DungeonFixture()
    resetPQ(); Q.providerReady=true; Q.dungeons=nil; Q.dungeonAreas=nil; Q.dungeonIndexReady=nil; Q.dungeonScan=nil
    Q.dungeonIssues=nil; Q.dungeonError=nil; Q.dungeonScanProgress=nil
    Q.selectedDungeon=nil; Q.selectedDungeonQuest=nil; Q.dungeonNavigation=nil
    QUESTS={}; OBJECTIVES={}; ELIGIBLE={[11]=true,[12]=true,[13]=true,[14]=true,[15]=true,[16]=true,[18]=true,[19]=true}
    DATA={
        [11]={name='Orders from the capital',zoneOrSort=900,startedBy={{501}},objectives={}},
        [12]={name='The missing relic',zoneOrSort=-61,startedBy={{502}},objectives={{{601}}}},
        [13]={name='Badges of the fallen',zoneOrSort=10,startedBy={{501}},objectives={nil,nil,{{701}}}},
        [14]={name='Inside the dungeon',zoneOrSort=901,startedBy={{601}},objectives={}},
        [15]={name='A dropped letter',zoneOrSort=900,startedBy={nil,nil,{702}},objectives={}},
        [16]={name='No recorded giver',zoneOrSort=900,objectives={}},
        [17]={name='Requires an earlier quest',zoneOrSort=900,startedBy={{501}},objectives={}},
        [18]={name='Already finished',zoneOrSort=900,startedBy={{501}},objectives={}},
        [19]={name='Unrelated outdoor quest',zoneOrSort=10,startedBy={{501}},objectives={}},
        [20]={name='Other wing',zoneOrSort=902,startedBy={{501}},objectives={}},
    }
    NPC={[501]={[20]={{30,40}}},[502]={[10]={{15,20}},[20]={{25,30}}},[601]={[901]={{-1,-1}}}}
    LibQuestieDB.Quest.GetAllIds=function() return Q.Keys(DATA) end
    LibQuestieDB.Npc.Get=function(id,field) if field=='spawns' then return NPC[id] elseif field=='name' then return id==601 and 'Dungeon Captive' or 'Quest Giver '..id end end
    LibQuestieDB.Item.Get=function(id,field)
        if field=='name' then return 'Sealed Letter' end
        if field=='npcDrops' then return id==701 and {601} or id==702 and {502} end
    end
    ZoneDB.GetUiMapIdByAreaId=function(_,area) return ({[10]=100,[20]=200})[area] end
    ZoneDB.GetDungeons=function() return {
        [900]={'The Test Dungeon',{901},10,{{10,50,60}}},
        [902]={'The Test Dungeon',nil,20,{{20,20,30}}},
        [950]={'Another Dungeon',nil,20,{{20,45,65}}},
        [2257]={'Deeprun Tram',nil,10,{{10,50,50}}},
    } end
    C_QuestLog.IsQuestFlaggedCompleted=function(id) return id==18 end
    Q.peers[Q.me]=member()
    Q.StartDungeonIndex(); Q.AdvanceDungeonIndex(); Q.SelectDungeon(900)
end

pqtest('dungeon catalog groups wings and lists dungeons with no quests',function()
    DungeonFixture(); eq(#Q.Keys(Q.dungeons),2); eq(Q.dungeonAreas[901],900); eq(Q.dungeonAreas[902],900)
    eq(Q.dungeons[2257],nil); eq(#Q.Keys(Q.dungeons[950].quests),0)
end)
pqtest('dungeon association includes category, alternate area, class and item-drop objectives',function()
    local ids=Q.dungeons[900].quests
    for _,id in ipairs({11,12,13,14,15,16,17,18,20}) do eq(ids[id],true) end
    eq(ids[19],nil)
end)
pqtest('attainable list excludes prerequisites and completed quests',function()
    local ids={}; for _,e in ipairs(Q.DungeonQuestEntries(900,false)) do ids[e.id]=true end
    eq(ids[11],true); eq(ids[17],nil); eq(ids[18],nil); eq(ids[20],nil)
    local locked={}; for _,e in ipairs(Q.DungeonQuestEntries(900,true)) do locked[e.id]=e end
    eq(locked[17].state,'locked'); eq(locked[18].state,'completed'); assert(locked[17].reason)
end)
pqtest('owned dungeon quests remain visible and are not pickup targets',function()
    QUESTS={{questID=11,title='Orders',level=10}}
    local rows=Q.DungeonQuestEntries(900,false); local found
    for _,e in ipairs(rows) do if e.id==11 then found=e end end
    eq(found.state,'owned'); eq(Q.DungeonTask(11),nil); QUESTS={}
end)
pqtest('remote-only attainable quests use explicit checked eligibility',function()
    local peer=member({}, {[17]=true}); peer.dungeonChecked={[17]=true}; Q.peers['Bob-Realm']=peer
    local found
    for _,e in ipairs(Q.DungeonQuestEntries(900,false)) do if e.id==17 then found=e end end
    eq(found.ready[1],'Bob-Realm'); assert(Q.DungeonTask(17))
    peer.dungeonChecked={}; peer.eligible={}
    for _,e in ipairs(Q.DungeonQuestEntries(900,false)) do assert(e.id~=17) end
end)
pqtest('stale party eligibility is unknown instead of attainable',function()
    Q.peers['Bob-Realm'].dungeonChecked={[17]=true}; Q.peers['Bob-Realm'].time=GetTime()-101
    for _,e in ipairs(Q.DungeonQuestEntries(900,false)) do assert(e.id~=17) end
    local e=Q.DungeonQuestEntries(900,true)[1]; eq(#e.unknown,1)
end)
pqtest('cross-zone pickup navigation resolves the actual quest starter',function()
    local task=Q.DungeonTask(11); eq(task.point.map,200); eq(task.point.x,.3); assert(task.text:find('Quest Giver 501',1,true))
    eq(Q.NavigateDungeonQuest(11),true); eq(Q.waypoint.map,200); eq(Q.dungeonNavigation.id,11)
end)
pqtest('same-map quest givers take priority without world-distance support',function()
    local points=Q.DungeonPickupPoints(12); eq(points[1].map,100); eq(points[1].x,.15)
end)
pqtest('inside-instance sentinels resolve to labelled outdoor entrances',function()
    local task=Q.DungeonTask(14); eq(task.point.map,100); eq(task.point.x,.5)
    assert(task.text:find('locate the quest giver inside',1,true))
end)
pqtest('item-started quests describe obtaining and using the starter item',function()
    local task=Q.DungeonTask(15); eq(task.point.map,100); assert(task.text:find('Obtain and use Sealed Letter',1,true))
end)
pqtest('unknown pickup coordinates never create a waypoint',function()
    local previous=Q.waypoint; eq(Q.NavigateDungeonQuest(16),false); eq(Q.waypoint,previous)
end)
pqtest('dungeon pickup retains share-first priority',function()
    Q.shares={{key='share:test',id=11,title='Orders',owner=Q.me,members={'Bob-Realm'}}}; Q.attempts={}
    local previous=Q.waypoint; eq(Q.NavigateDungeonQuest(11),false); eq(Q.waypoint,previous); Q.shares={}
end)
pqtest('dungeon selection and checked eligibility survive protocol round trip',function()
    local snap=Q.Snapshot(); eq(snap.dungeon,900); eq(snap.dungeonChecked[17],true); eq(snap.eligible[17],nil)
    local decoded=Q.Decode(Q.Encode(snap)); eq(decoded.dungeon,900); eq(decoded.dungeonChecked[17],true); eq(decoded.eligible[11],true)
end)
pqtest('peer dungeon selection requests checks without changing local selection',function()
    Q.selectedDungeon=nil; Q.peers['Bob-Realm']=member(); Q.peers['Bob-Realm'].dungeon=900
    local snap=Q.Snapshot(); eq(snap.dungeonChecked[17],true); eq(snap.dungeon,nil); eq(Q.selectedDungeon,nil)
end)
pqtest('full logs suppress attainable dungeon pickups',function()
    local maximum=C_QuestLog.GetMaxNumQuestsCanAccept
    C_QuestLog.GetMaxNumQuestsCanAccept=function() return 0 end
    eq(#Q.DungeonQuestEntries(900,false),0); C_QuestLog.GetMaxNumQuestsCanAccept=maximum
end)
pqtest('dungeon UI row opens quest list then navigates on click',function()
    Q.peers['Bob-Realm']=nil; Q.OpenDungeons(); eq(Q.frame.tab,'dungeons'); eq(Q.frame.total,1)
    eq(Q.frame.rows[1].title.text,'The Test Dungeon') -- Instances with data come first.
    Q.frame.rows[1].scripts.OnClick(Q.frame.rows[1]); eq(Q.selectedDungeon,900)
    assert(Q.frame.total>0); local row
    for _,r in ipairs(Q.frame.rows) do if r.title.text:find('Orders from the capital',1,true) then row=r end end
    assert(row); row.scripts.OnClick(row); eq(Q.dungeonNavigation.id,11)
    Q.frame.dungeonBack.scripts.OnClick(Q.frame.dungeonBack); eq(Q.selectedDungeon,nil)
end)
pqtest('dungeon navigation survives zone-route updates until pickup',function()
    Q.SelectDungeon(900); Q.NavigateDungeonQuest(11); local waypoint=Q.waypoint
    local f
    for _,frame in ipairs(FRAMES) do if frame.scripts.OnUpdate and frame.scripts.OnEvent then f=frame end end
    Q.initialized=true; Q.providerReady=true; Q.lastMap=100; Q.scanDirty=false; Q.publish=false; Q.dirty=true; Q.navigationCheckAt=0
    Q.peers['Bob-Realm']=member(); Q.peers['Bob-Realm'].dungeonChecked={[11]=true}
    CLOCK=CLOCK+4; f.scripts.OnUpdate(f,.6); eq(Q.waypoint,waypoint); eq(waypoint.removed,nil)
    QUESTS={{questID=11,title='Orders',level=10}}; Q.navigationCheckAt=0
    CLOCK=CLOCK+4; f.scripts.OnUpdate(f,.6); eq(Q.dungeonNavigation,nil); eq(waypoint.removed,true)
end)

pqtest('empty instance always has a working back control',function()
    DungeonFixture(); Q.OpenDungeons(); Q.frame.showUnavailable=true; Q.SelectDungeon(950)
    assert(Q.frame.rows[1].title.text:find('No quest records',1,true))
    assert(Q.frame.dungeonBack.enabled and Q.frame.previous.enabled)
    Click(Q.frame.previous); eq(Q.selectedDungeon,nil); eq(Q.frame.total,2)
    Q.SelectDungeon(950); Click(Q.frame.dungeonBack); eq(Q.selectedDungeon,nil)
end)
pqtest('unavailable quests are hidden by default and the toggle works in both browsers',function()
    DungeonFixture(); Q.frame.showUnavailable=nil; Q.OpenDungeons(); Q.SelectDungeon(900)
    eq(Q.frame.showUnavailable,false); eq(Q.frame.total,6)
    eq(Q.frame.dungeonFilter:GetText(),'Show unavailable')
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,9); eq(Q.frame.dungeonFilter:GetText(),'Hide unavailable')
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,6)
    Q.dungeons[900].kind='raids'; Q.OpenDungeons('raids'); Q.SelectDungeon(900)
    eq(Q.frame.showUnavailable,false); eq(Q.frame.total,6)
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,9)
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,6)
    ELIGIBLE={}; Q.RefreshUI()
    assert(Q.frame.rows[1].title.text:find('No quests match',1,true))
    Click(Q.frame.rows[1]); eq(Q.frame.showUnavailable,true); eq(Q.frame.total,9)
end)
pqtest('raids have their own catalog and use the same pickup eligibility and protocol',function()
    DungeonFixture()
    local records=ZoneDB.GetDungeons(); records[2717]={'Molten Core',nil,20,{{20,40,50}}}
    ZoneDB.GetDungeons=function() return records end
    DATA[21]={name='Raid orders',zoneOrSort=2717,startedBy={{501}},objectives={}}
    ELIGIBLE[21]=true
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    Q.OpenDungeons('raids'); eq(Q.frame.total,1); eq(Q.frame.rows[1].title.text,'Molten Core')
    Click(Q.frame.rows[1]); eq(Q.selectedDungeon,2717); eq(Q.frame.rows[1].title.text,'Raid orders')
    local task=Q.DungeonTask(21); eq(task.point.map,200)
    local decoded=Q.Decode(Q.Encode(Q.Snapshot())); eq(decoded.dungeon,2717); assert(decoded.dungeonChecked[21])
    Click(Q.frame.previous); eq(Q.selectedDungeon,nil); eq(Q.frame.tab,'raids')
    Q.OpenDungeons(); eq(Q.frame.total,2); assert(Q.frame.tabs.dungeons.selected and not Q.frame.tabs.raids.selected)
end)
pqtest('prerequisite and breadcrumb chains are indexed with cycle protection',function()
    DungeonFixture()
    DATA[11].preQuestGroup={30}; DATA[11].breadcrumbs={31}
    DATA[30]={name='Earlier step',preQuestSingle={-32}}
    DATA[31]={name='Breadcrumb'}
    DATA[32]={name='First step',preQuestSingle={30}}
    DATA[33]={name='Unrelated'}
    ELIGIBLE[32]=true
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    local d=Q.dungeons[900]
    assert(d.quests[30] and d.quests[31] and d.quests[32] and not d.quests[33])
    assert(not d.directQuests[32] and d.directQuests[11])
    for _,e in ipairs(Q.DungeonQuestEntries(900,true)) do if e.id==32 then eq(e.relation,'Prerequisite'); eq(e.state,'pickup') end end
end)
pqtest('instance subzones and NPC zone fallback link otherwise missing quests',function()
    DungeonFixture(); local parent=Q.ParentArea; local get=LibQuestieDB.Npc.Get
    Q.ParentArea=function(area) if area==12345 then return 900 end end
    LibQuestieDB.Npc.Get=function(id,field) if id==777 and field=='zoneID' then return 12345 end; return get(id,field) end
    DATA[21]={name='Subzone quest',zoneOrSort=12345}
    DATA[22]={name='Zone-only target',objectives={{{777}}}}
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    assert(Q.dungeons[900].quests[21] and Q.dungeons[900].quests[22])
    Q.ParentArea=parent
end)
pqtest('cyclic item containers do not cache incomplete associations',function()
    DungeonFixture()
    LibQuestieDB.Item.Get=function(id,field)
        if field=='npcDrops' and id==801 then return {601} end
        if field=='itemDrops' then return id==801 and {802} or id==802 and {801} end
    end
    DATA[21]={name='Container A',objectives={nil,nil,{{801}}}}
    DATA[22]={name='Container B',objectives={nil,nil,{{802}}}}
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    assert(Q.dungeons[900].quests[21] and Q.dungeons[900].quests[22])
end)
pqtest('hidden credit spell trigger source-item and vendor relations are all indexed',function()
    DungeonFixture(); local item=LibQuestieDB.Item.Get
    LibQuestieDB.Item.Get=function(id,field)
        if id==703 and field=='vendors' then return {601} end
        return item(id,field)
    end
    DATA[21]={name='Kill credit',objectives={[5]={{{601},601,'Credit',1}}}}
    DATA[22]={name='Spell target',objectives={[6]={{99,'Use spell',701}}}}
    DATA[23]={name='Trigger',triggerEnd={'Explore',{[901]={{-1,-1}}}}}
    DATA[24]={name='Hidden reference',extraObjectives={{nil,1,'Extra',1,{{'monster',601}}}}}
    DATA[25]={name='Source item',requiredSourceItems={701}}
    DATA[26]={name='Vendor letter',startedBy={nil,nil,{703}}}
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    for id=21,26 do assert(Q.dungeons[900].quests[id],'Missing association for '..id) end
    assert(#Q.DungeonPickupPoints(26)>0)
end)
pqtest('a damaged quest reports partial coverage without discarding every other quest',function()
    DungeonFixture(); local get=Q.QuestField
    Q.QuestField=function(id,field) if id==12 then error('Bad quest fixture') end; return get(id,field) end
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    eq(#Q.dungeonIssues,1); assert(Q.dungeons[900].quests[11] and Q.dungeonIndexReady)
    Q.QuestField=get; Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex()
    eq(#Q.dungeonIssues,0); assert(Q.dungeons[900].quests[12])
end)
pqtest('an empty provider catalog can become available later',function()
    DungeonFixture(); local records=ZoneDB.GetDungeons()
    ZoneDB.GetDungeons=function() return {} end
    Q.RebuildDungeonIndex(); eq(Q.dungeons,nil); eq(Q.dungeonIndexReady,nil)
    ZoneDB.GetDungeons=function() return records end
    Q.StartDungeonIndex(); Q.AdvanceDungeonIndex(); assert(Q.dungeonIndexReady and Q.dungeons[900].quests[11])
end)
pqtest('zero quest IDs are an explicit data error and a rescan recovers',function()
    DungeonFixture(); local ids=LibQuestieDB.Quest.GetAllIds
    LibQuestieDB.Quest.GetAllIds=function() return {} end
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex(); assert(Q.dungeonError and not Q.dungeonIndexReady)
    LibQuestieDB.Quest.GetAllIds=ids
    Q.OpenDungeons(); Click(Q.frame.sync); Q.AdvanceDungeonIndex()
    assert(Q.dungeonIndexReady and not Q.dungeonError)
end)
pqtest('Sync rescan rebuilds an already complete index',function()
    DungeonFixture(); Q.OpenDungeons()
    DATA[21]={name='Newly supplied quest',zoneOrSort=900}
    assert(not Q.dungeons[900].quests[21])
    Click(Q.frame.sync); Q.AdvanceDungeonIndex(); assert(Q.dungeons[900].quests[21])
end)
pqtest('returning from an empty result restores the catalog page',function()
    DungeonFixture(); local records=ZoneDB.GetDungeons()
    for id=1000,1010 do records[id]={'Extra instance '..id,nil,20,{{20,40,50}}} end
    ZoneDB.GetDungeons=function() return records end
    Q.RebuildDungeonIndex(); Q.AdvanceDungeonIndex(); Q.OpenDungeons(); Q.frame.showUnavailable=true; Q.RefreshUI()
    Click(Q.frame.nextPage); eq(Q.frame.offset,7)
    Q.SelectDungeon(950); eq(Q.frame.offset,0)
    Click(Q.frame.previous); eq(Q.selectedDungeon,nil); eq(Q.frame.offset,7)
end)

pqtest('duplicate unavailable quest names display once in dungeon and raid browsers',function()
    DungeonFixture()
    Q.dungeons[900].quests={}
    for id=31,35 do
        DATA[id]={name='A Donation of Wool',requiredLevel=12,startedBy={{501}}}
        Q.dungeons[900].quests[id]=true
    end
    eq(#Q.DungeonQuestEntries(900,true),5)
    local groups=Q.DungeonQuestGroups(900,true)
    eq(#groups,1); eq(#groups[1].variants,5); eq(Q.DungeonQuestCount(900),1)
    eq(#Q.DungeonQuestGroups(900,false),0)
    Q.OpenDungeons(); Q.SelectDungeon(900); Q.frame.showUnavailable=true; Q.RefreshUI()
    eq(Q.frame.total,1); eq(Q.frame.rows[1].title:GetText(),'A Donation of Wool')
    Q.dungeons[900].kind='raids'; Q.frame.tab='raids'; Q.RefreshUI(); eq(Q.frame.total,1)
end)

pqtest('a grouped row navigates to the available variant rather than the first ID',function()
    DungeonFixture()
    DATA[11].name='Duplicate quest'; DATA[12].name='Duplicate quest'; ELIGIBLE[11]=false
    local grouped
    for _,g in ipairs(Q.DungeonQuestGroups(900,true)) do if g.entry.title=='Duplicate quest' then grouped=g end end
    eq(grouped.entry.id,12); eq(#grouped.variants,2)
    local task=Q.DungeonTask(grouped.entry.id)
    eq(task.id,12); eq(task.point.map,100); eq(task.point.x,.15)
    eq(Q.DungeonTask(11),nil)
    QUESTS={{questID=12,title='Duplicate quest',level=10}}
    for _,g in ipairs(Q.DungeonQuestGroups(900,true)) do
        if g.entry.title=='Duplicate quest' then eq(g.entry.id,12); eq(g.entry.state,'owned') end
    end
end)

pqtest('grouped variants prefer local pickups without losing party-specific quest records',function()
    DungeonFixture(); DATA[11].name='Duplicate quest'; DATA[12].name='Duplicate quest'; ELIGIBLE[11]=false
    local peer=member({}, {[11]=true}); peer.dungeonChecked={[11]=true}; Q.peers['Bob-Realm']=peer
    for _,g in ipairs(Q.DungeonQuestGroups(900,true)) do
        if g.entry.title=='Duplicate quest' then eq(g.entry.id,12); eq(#g.variants,2) end
    end
    eq(Q.DungeonTask(11).members[1],'Bob-Realm')
    QUESTS={{questID=12,title='Duplicate quest',level=10}}
    for _,g in ipairs(Q.DungeonQuestGroups(900,true)) do
        if g.entry.title=='Duplicate quest' then eq(g.entry.id,11); eq(g.entry.ready[1],'Bob-Realm') end
    end
end)

pqtest('instance catalogs hide irrelevant entries and expose the full catalog with the toggle',function()
    DungeonFixture(); Q.OpenDungeons(); Q.frame.showUnavailable=false; Q.RefreshUI()
    eq(Q.frame.total,1); eq(Q.frame.rows[1].title:GetText(),'The Test Dungeon')
    assert(Q.frame.dungeonFilter.enabled)
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,2)
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,1)
    ELIGIBLE={}; Q.RefreshUI()
    assert(Q.frame.rows[1].title:GetText():find('No instances with',1,true))
    Click(Q.frame.dungeonFilter); eq(Q.frame.total,2)
end)

pqtest('friend-only pickups and active quests keep an instance visible without a selection',function()
    DungeonFixture(); ELIGIBLE={}; Q.OpenDungeons(); Q.frame.showUnavailable=false
    Q.peers['Bob-Realm']=member({}, {[17]=true}); Q.RefreshUI()
    eq(Q.frame.rows[1].title:GetText(),'The Test Dungeon')
    Q.peers['Bob-Realm']=member({[11]=quest(11)},{}); Q.RefreshUI()
    eq(Q.frame.rows[1].title:GetText(),'The Test Dungeon')
    Q.dungeons[900].kind='raids'; Q.OpenDungeons('raids')
    eq(Q.frame.rows[1].title:GetText(),'The Test Dungeon')
    Q.peers['Bob-Realm'].time=GetTime()-101; Q.RefreshUI()
    assert(Q.frame.rows[1].title:GetText():find('No instances with',1,true))
end)

pqtest('catalog eligibility is advertised before any instance has been selected',function()
    DungeonFixture(); Q.selectedDungeon=nil; Q.peers={}
    local snapshot=Q.Snapshot(); eq(snapshot.dungeon,nil)
    eq(snapshot.eligible[11],true); eq(snapshot.dungeonChecked[11],nil)
    local decoded=Q.Decode(Q.Encode(snapshot)); eq(decoded.eligible[11],true)
    eq(decoded.dungeon,nil)
end)

-- Keep the existing route preview and other tests independent of dungeon fixtures.
DATA,NPC,LibQuestieDB.Quest.GetAllIds,LibQuestieDB.Npc.Get,ZoneDB.GetUiMapIdByAreaId,C_QuestLog.IsQuestFlaggedCompleted,ELIGIBLE=
    originalData,originalNPC,originalIDs,originalGet,originalMap,originalFlagged,originalEligible
LibQuestieDB.Item.Get=nil
Q.selectedDungeon=nil; Q.dungeonNavigation=nil; Q.dungeons=nil; Q.dungeonIndexReady=nil; Q.dungeonScan=nil
