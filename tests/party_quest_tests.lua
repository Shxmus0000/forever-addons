local Q=PQ
resetPQ()
pqtest('native log reads header, completion, progress and failure',function()
    QUESTS={{isHeader=true},{questID=1,title='Wolves',level=10},{questID=2,title='Badges',level=10}}
    QUESTS.completed={[1]=true}; QUESTS.failed={[2]=true}
    OBJECTIVES[1]={{text='Wolves',type='monster',finished=true,numFulfilled=10,numRequired=10}}
    local log=Q.ReadLog(); eq(#Q.Keys(log),2); eq(log[1].complete,true); eq(log[2].failed,true); eq(log[1].objectives[1].have,10)
end)
pqtest('provider checks recipient prerequisites rather than absence alone',function()
    QUESTS={}; ELIGIBLE[1]=false; eq(Q.CanTake(1),false); ELIGIBLE[1]=true; eq(Q.CanTake(1),true)
    QUESTS={{questID=1}}; eq(Q.CanTake(1),false)
end)
pqtest('zone giver mapping and phased coordinates',function()
    eq(#Q.GiverPoints(1,'pickup',100),1); eq(#Q.GiverPoints(4,'pickup',100),0)
    eq(#Q.GiverPoints(5,'pickup',100),0)
end)
pqtest('item objectives resolve through drop sources',function()
    eq(#Q.ObjectivePoints(2,1,{type='item'},100),2)
    eq(#Q.ObjectivePoints(1,1,{type='event'},100),0)
end)
pqtest('incremental discovery finds unaccepted quests in current zone',function()
    QUESTS={}; ELIGIBLE={[1]=true,[2]=true,[3]=true,[4]=true,[5]=true}
    Q.StartScan(100); Q.AdvanceScan(); eq(Q.scanReady,100); eq(Q.available[3],true); eq(Q.available[4],nil); eq(Q.available[5],nil)
end)
pqtest('party-only quest remains when local member has completed it',function()
    local m={Alice=member({[1]=quest(1,true)}),Bob=member({[1]=quest(1,false,4)})}
    local route=Q.BuildPlan(m,100,{x=.1,y=.1},true)
    eq(route[1].kind,'objective'); eq(route[1].members[1],'Bob'); eq(route[2].kind,'turnin')
end)
pqtest('unowned quest is routed to help a friend',function()
    local route=Q.BuildPlan({Alice=member(),Bob=member({[1]=quest(1,false)})},100,{x=.1,y=.1},true)
    eq(#route,1); eq(route[1].id,1); eq(route[1].members[1],'Bob')
end)
pqtest('shared objective aggregates members without duplicate travel',function()
    local route=Q.BuildPlan({Alice=member({[1]=quest(1,false,9)}),Bob=member({[1]=quest(1,false,2)})},100,{x=.1,y=.1},true)
    eq(#route,1); eq(#route[1].members,2); eq(#route[1].progress,2)
end)
pqtest('last member completion removes objective',function()
    local route=Q.BuildPlan({Alice=member({[1]=quest(1,true)}),Bob=member({[1]=quest(1,true)})},100,{x=.1,y=.1},true)
    eq(#route,1); eq(route[1].kind,'turnin')
end)
pqtest('pickups precede objectives and turn-ins despite short hand-in distance',function()
    local route=Q.BuildPlan({Alice=member({[1]=quest(1,true),[2]=quest(2,false)},{[3]=true})},100,{x=.1,y=.1},true)
    eq(route[1].kind,'pickup'); eq(route[2].kind,'objective'); eq(route[3].kind,'turnin')
end)
pqtest('batch override allows nearby turn-ins earlier',function()
    local route=Q.BuildPlan({Alice=member({[1]=quest(1,true),[2]=quest(2,false)})},100,{x=.1,y=.1},false)
    eq(route[1].kind,'turnin'); eq(route[2].kind,'objective')
end)
pqtest('share queue chooses one owner and eligible recipients only',function()
    local _,shares=Q.BuildPlan({Alice=member({[1]=quest(1,false)}),Bob=member({[1]=quest(1,false)}),
        Cara=member({}, {[1]=true}),Dan=member()},100,{x=.1,y=.1},true)
    eq(#shares,1); eq(shares[1].owner,'Alice'); eq(#shares[1].members,1); eq(shares[1].members[1],'Cara')
end)
pqtest('unshareable quests never enter share queue',function()
    local q=quest(1,false); q.shareable=false
    local _,shares=Q.BuildPlan({Alice=member({[1]=q}),Bob=member({}, {[1]=true})},100,{x=.1,y=.1},true)
    eq(#shares,0)
end)
pqtest('off-zone pickups excluded and unavailable objectives reported',function()
    local b=member({}, {[3]=true}); b.map=200
    local q=quest(4,false)
    local route,_,warnings=Q.BuildPlan({Alice=member({[4]=q}),Bob=b},100,{x=.1,y=.1},true)
    eq(#route,0); eq(#warnings,1)
end)
pqtest('deferred stop returns after ten minutes',function()
    Q.Defer('objective:1:1')
    local route=Q.BuildPlan({Alice=member({[1]=quest(1,false)})},100,{x=.1,y=.1},true); eq(#route,0)
    CLOCK=CLOCK+601
    route=Q.BuildPlan({Alice=member({[1]=quest(1,false)})},100,{x=.1,y=.1},true); eq(#route,1)
end)
pqtest('protocol round trip preserves delimiters and objective progress',function()
    local s=member({[1]=quest(1,false,4)},{[3]=true}); s.attempts[1]={untilTime=GetTime()+10}
    local d=Q.Decode(Q.Encode(s)); eq(d.quests[1].objectives[1].text,s.quests[1].objectives[1].text)
    eq(d.quests[1].objectives[1].have,4); eq(d.eligible[3],true); eq(d.attempts[1].untilTime,GetTime()+10)
end)
pqtest('protocol rejects invalid IDs, counts, coordinates and records',function()
    eq(Q.Decode('H\t100\tnan\t0.1\t20\t1\t1\t1'),nil)
    eq(Q.Decode('H\t100\t0.1\t0.1\t20\t1\t1\t1\nQ\t-1\t0\t0\t1\t10'),nil)
    eq(Q.Decode('H\t100\t0.1\t0.1\t20\t1\t1\t1\nE\t1e999'),nil)
    eq(Q.Decode('print("bad")'),nil)
end)
pqtest('snapshot chunks respect addon message byte limit',function()
    resetPQ(); local s=member({[1]=quest(1,false),[2]=quest(2,false)},{[3]=true})
    s.quests[1].objectives[1].text=string.rep('A long objective description ',15)
    Q.QueueSnapshot(s)
    assert(#Q.outbox>1); for _,line in ipairs(Q.outbox) do assert(#line<=255) end
end)
pqtest('out-of-order packets publish atomically and ignore duplicates',function()
    local packets=Q.outbox; Q.outbox={}
    for i=#packets,2,-1 do Q.Receive(Q.prefix,packets[i],'PARTY','Bob-Realm') end
    eq(Q.peers['Bob-Realm'],nil)
    Q.Receive(Q.prefix,packets[1],'PARTY','Bob-Realm'); assert(Q.peers['Bob-Realm'])
    local first=Q.peers['Bob-Realm']; Q.Receive(Q.prefix,packets[1],'PARTY','Bob-Realm'); eq(Q.peers['Bob-Realm'],first)
end)
pqtest('restricted addon fields leave party snapshots intact and public traffic resumes', function()
    resetPQ()
    local oldSecret, initialized = issecretvalue, Q.initialized
    local restricted
    Q.initialized = true
    issecretvalue = function(value) return restricted ~= nil and rawequal(value, restricted) end
    local packet = {Q.prefix, '1|123|1|1|1|' .. Q.Encode(member()), 'PARTY', 'Bob-Realm'}
    Q.dirty, Q.publish = false, false
    for index = 1, #packet do
        restricted = packet[index]
        events.dispatch(nil, 'CHAT_MSG_ADDON', unpack(packet))
        Q.Receive(unpack(packet))
        assert(not Q.peers['Bob-Realm'] and not Q.inbox['Bob-Realm'], 'restricted addon field '..index)
        assert(not Q.dirty and not Q.publish)
    end
    restricted = nil
    events.dispatch(nil, 'CHAT_MSG_ADDON', unpack(packet))
    local received = Q.peers['Bob-Realm']
    assert(received and received.sequence == 1 and received.session == 123)
    packet[2] = '1|123|2|1|1|' .. Q.Encode(member())
    restricted = packet[2]
    events.dispatch(nil, 'CHAT_MSG_ADDON', unpack(packet))
    assert(Q.peers['Bob-Realm'] == received and not Q.inbox['Bob-Realm'])
    issecretvalue = nil
    events.dispatch(nil, 'CHAT_MSG_ADDON', unpack(packet))
    assert(Q.peers['Bob-Realm'].sequence == 2)
    issecretvalue, Q.initialized = oldSecret, initialized
end)
pqtest('nonparty and wrong channel packets are ignored',function()
    local s=member({[1]=quest(1,false)}); Q.QueueSnapshot(s)
    for _,p in ipairs(Q.outbox) do Q.Receive(Q.prefix,p,'PARTY','Stranger-Realm'); Q.Receive(Q.prefix,p,'WHISPER','Bob-Realm') end
    eq(Q.peers['Stranger-Realm'],nil)
end)
pqtest('abandoned quests removed by replacement snapshots',function()
    Q.outbox={}; Q.QueueSnapshot(member())
    for _,p in ipairs(Q.outbox) do Q.Receive(Q.prefix,p,'PARTY','Bob-Realm') end
    eq(Q.peers['Bob-Realm'].quests[1],nil)
end)
pqtest('expired partial snapshots discarded',function()
    Q.inbox['Bob-Realm']={started=GetTime()-91}; Q.ExpirePackets(); eq(Q.inbox['Bob-Realm'],nil)
end)
pqtest('throttled sends retain the packet and retry after backoff',function()
    local send=C_ChatInfo.SendAddonMessage
    Q.outbox={'one'}; Q.sendAfter=0
    C_ChatInfo.SendAddonMessage=function() return 3 end
    Q.SendNext(); eq(#Q.outbox,1)
    C_ChatInfo.SendAddonMessage=function() return 0 end
    Q.SendNext(); eq(#Q.outbox,1); CLOCK=CLOCK+1.1; Q.SendNext(); eq(#Q.outbox,0)
    C_ChatInfo.SendAddonMessage=send
end)
pqtest('provider waits for Questie initialization',function()
    Questie.started=false; eq(Q.BindProvider(),false); Questie.started=true; eq(Q.BindProvider(),true)
end)
pqtest('full quest logs suppress pickups and shares without dropping active quests',function()
    local maximum=C_QuestLog.GetMaxNumQuestsCanAccept
    C_QuestLog.GetMaxNumQuestsCanAccept=function() return 1 end
    QUESTS={{questID=1,title='Wolves',level=10}}; Q.available={[3]=true}; ELIGIBLE[3]=true
    local s=Q.Snapshot(); eq(s.freeSlots,0); eq(s.eligible[3],nil); eq(s.available[3],nil); assert(s.quests[1])
    local decoded=Q.Decode(Q.Encode(s)); eq(decoded.freeSlots,0)
    C_QuestLog.GetMaxNumQuestsCanAccept=maximum
end)
pqtest('stale and disconnected players do not drive the route',function()
    Q.peers['Bob-Realm']=member({[1]=quest(1,false)}); Q.peers['Bob-Realm'].time=GetTime()-101
    local members,warnings=Q.Members(); eq(members['Bob-Realm'],nil); assert(#warnings>0)
end)
pqtest('leaving party purges peer data and unsent packets',function()
    PARTY.party1=nil; Q.RefreshRoster(); eq(Q.peers['Bob-Realm'],nil); eq(#Q.outbox,0)
end)
pqtest('automatic sharing restores selection and waits once',function()
    resetPQ(); QUESTS={{questID=1,title='Wolves',level=10}}; SELECTION=7; PUSHES=0
    local task={id=1,owner=Q.me,title='Wolves',key='share:1',members={'Bob-Realm'}}
    Q.shares={task}; eq(Q.Share(task,false),true); eq(PUSHES,1); eq(SELECTION,7); eq(Q.ShareState(task),'waiting')
    eq(Q.Share(task,false),false); CLOCK=CLOCK+17; eq(Q.ShareState(task),'offered'); eq(Q.NextShare(),nil)
    eq(Q.Share(task,false),false); eq(PUSHES,1)
end)
pqtest('combat and disabled auto-share do not invoke push',function()
    Q.attempts={}; Q.nextShareAt=0; local task=Q.shares[1]
    COMBAT=true; eq(Q.Share(task,true),false); COMBAT=false; Q.db.autoShare=false; eq(Q.Share(task,false),false)
end)
pqtest('manual share failure restores selection and disables automation',function()
    local push=QuestLogPushQuest; QuestLogPushQuest=function() error('hardware action required') end
    SELECTION=7; eq(Q.Share(Q.shares[1],true),false); eq(SELECTION,7); eq(Q.db.autoShare,false); QuestLogPushQuest=push
end)
pqtest('navigation is blocked until share queue resolved',function()
    Q.attempts={}; Q.waypoint=nil
    Q.Navigate({point={map=100,x=.2,y=.2},kind='objective',title='Wolves',key='objective:1:1'})
    eq(Q.waypoint,nil)
end)
pqtest('TomTom navigation removes only our previous waypoint',function()
    Q.shares={}; local t={point={map=100,x=.2,y=.2},kind='objective',title='Wolves',key='objective:1:1'}
    Q.Navigate(t); local old=Q.waypoint; Q.Navigate(t); eq(old.removed,true); eq(Q.waypoint.map,100)
end)
pqtest('all UI views render and paginate with real Lua controls',function()
    resetPQ(); Q.peers[Q.me]=member({[1]=quest(1,false)}); Q.peers['Bob-Realm']=member({[2]=quest(2,false)})
    Q.Replan(); Q.Toggle(); eq(Q.frame:IsShown(),true)
    for _,tab in ipairs({'route','group','warnings'}) do Q.frame.tab=tab; Q.RefreshUI(); assert(Q.frame.total>=1) end
    Q.frame.tab='route'; Q.RefreshUI(); Q.Toggle(); eq(Q.frame:IsShown(),false)
end)
pqtest('event loop initializes, scans and sends real snapshots',function()
    local eventFrame
    for _,f in ipairs(FRAMES) do if f.scripts.OnUpdate and f.scripts.OnEvent then eventFrame=f end end
    assert(eventFrame); eventFrame.scripts.OnEvent(eventFrame,'PLAYER_LOGIN')
    for i=1,100 do CLOCK=CLOCK+.2; eventFrame.scripts.OnUpdate(eventFrame,.2) end
    assert(Q.peers[Q.me]); assert(Q.providerReady); eq(Q.scanReady,100); assert(#SENT>0)
    eventFrame.scripts.OnEvent(eventFrame,'QUEST_TURNED_IN'); eq(Q.scanDirty,true)
end)
