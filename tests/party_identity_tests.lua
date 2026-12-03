local Q=PQ
local originalName, originalFullName = GetUnitName, UnitFullName
local function foreverNames()
    resetPQ()
    PARTY.player,PARTY.party1="Alex Oak","Alex Pine"
    GetUnitName=function(unit) return PARTY[unit] end
    UnitFullName=function(unit) return PARTY[unit]:match("^(%S+) (.+)$") end
    Q.RefreshRoster()
end
pqtest('Forever identity preserves first name and surname',function()
    foreverNames()
    eq(Q.me,"Alex Oak"); eq(Q.roster["Alex Pine"],"party1")
    eq(Q.roster["Alex-Pine"],nil)
end)
pqtest('Forever sender resolves to the correct full-name party member',function()
    foreverNames()
    eq(Q.ResolvePartySender("Alex Pine"),"Alex Pine")
    eq(Q.ResolvePartySender("alex pine"),"Alex Pine")
    eq(Q.ResolvePartySender("Alex Birch"),nil)
    eq(Q.ResolvePartySender("Alex"),nil)
    eq(Q.ResolvePartySender(nil),nil)
end)
pqtest('Forever multipart quest messages synchronize and ignore self and outsiders',function()
    foreverNames()
    local s=member({[1]=quest(1,false)})
    s.quests[1].objectives[1].text=string.rep("Quest progress ",60)
    Q.QueueSnapshot(s); assert(#Q.outbox>1)
    for _,packet in ipairs(Q.outbox) do
        Q.Receive(Q.prefix,packet,"PARTY","Alex Oak")
        Q.Receive(Q.prefix,packet,"PARTY","Alex Birch")
        Q.Receive(Q.prefix,packet,"PARTY","Alex Pine")
    end
    assert(Q.peers["Alex Pine"] and Q.peers["Alex Pine"].quests[1])
    eq(Q.peers["Alex Oak"],nil); eq(Q.peers["Alex Birch"],nil)
end)
pqtest('unchanged roster notifications preserve an unfinished snapshot',function()
    foreverNames(); Q.QueueSnapshot(member({[1]=quest(1,false)}))
    local packets=Q.outbox; local count=#packets; assert(count>0)
    Q.RefreshRoster(); eq(Q.outbox,packets); eq(#Q.outbox,count)
    PARTY.party1="Alex Birch"; Q.RefreshRoster(); eq(#Q.outbox,0)
end)
GetUnitName,UnitFullName=originalName,originalFullName
PARTY.player="Alice"; resetPQ()
pqtest('legacy local-realm addon senders still resolve',function()
    eq(Q.ResolvePartySender("Bob"),"Bob-Realm")
    eq(Q.ResolvePartySender("Bob-Realm"),"Bob-Realm")
    eq(Q.ResolvePartySender("Bob-OtherRealm"),nil)
end)
