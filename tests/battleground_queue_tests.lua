-- Queues retain the roster at signup, including across reloads and multiple slots.
local status, names, together, waited = {},{},{},{}
local kind, zone, map="none","Town",0
local party={player={"A","Tester","TestRealm"},party1={"B","Ally","TestRealm"},party2={"C","Friend","OtherRealm"}}
local count, raid, instance = 3,false,false
local classic=true
LE_PARTY_CATEGORY_HOME,LE_PARTY_CATEGORY_INSTANCE=1,2
GetInstanceInfo=function() return zone,kind,nil,nil,nil,nil,nil,map end
GetMaxBattlefieldID=function() return 3 end
GetBattlefieldStatus=function(i)
    if classic then return status[i] or "none",names[i],0,10,19,0,false,true,false,"BATTLEGROUND","",nil,together[i] end
    return status[i] or "none",names[i],0,false,false,"BATTLEGROUND","",nil,together[i],"Random battleground",nil,false
end
GetBattlefieldTimeWaited=function(i) return waited[i] or 0 end
GetNumGroupMembers=function(category) assert(category==1); return count end
IsInGroup=function(category) return category==2 and instance or false end
IsInRaid=function(category) assert(category==1); return raid end
UnitGUID=function(unit) return party[unit] and party[unit][1] end
UnitFullName=function(unit) if party[unit] then return party[unit][2],party[unit][3] end end
UnitIsUnit=function(unit,other) return UnitGUID(unit)==UnitGUID(other) end
local function fire(event,...) events.dispatch(nil,event,...) end
ForeverBattlegroundStatsDB={matches={}}
fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
local db=ForeverBattlegroundStatsDB
status[1],names[1],together[1]="queued","Random battleground",true
fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group.complete and #db.queues[1].group.members==2)
assert(db.queues[1].group.members[2].name=="Friend-OtherRealm")
-- New party members after signup do not alter the frozen queue roster.
party.party2={"E","NewFriend","TestRealm"}
waited[1]=1000; fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group.members[2].guid=="C")
-- A second queue can be solo even while the player belongs to a party.
status[2],names[2],together[2]="queued","Arathi Basin",false
fire("UPDATE_BATTLEFIELD_STATUS",2)
assert(db.queues[2].group.complete and #db.queues[2].group.members==0)
-- Login in an existing queue preserves a saved snapshot.
fire("PLAYER_LOGIN")
assert(db.queues[1].group.members[2].guid=="C")
status[1]="confirm"; fire("UPDATE_BATTLEFIELD_STATUS",1)
fire("PLAYER_LEAVING_WORLD")
kind,zone,map="pvp","Warsong Gulch",489
status[1],names[1]="active","Warsong Gulch"
instance=true
-- Active queue labels can change from Random battleground to the actual map.
fire("PLAYER_ENTERING_WORLD",false,false); fire("PVP_MATCH_ACTIVE")
C_PvP={GetScoreInfo=function() return nil end}
GetNumBattlefieldScores=function() return 0 end
fire("PVP_MATCH_COMPLETE",0,300)
local completed=db.matches[1]
assert(completed.queuedGroup.members[2].guid=="C" and #db.matches==1)
-- Clearing the active slot or reloading must not discard the attached group.
status[1]="none"; fire("UPDATE_BATTLEFIELD_STATUS",1)
fire("PLAYER_LEAVING_WORLD"); fire("PLAYER_ENTERING_WORLD",false,true)
fire("PVP_MATCH_COMPLETE",0,300)
assert(#db.matches==1 and completed.queuedGroup.members[2].guid=="C")
fire("PLAYER_LEAVING_WORLD")
kind,zone,map="none","Town",0; instance=false
fire("PLAYER_ENTERING_WORLD")
assert(db.queueSession==nil)
-- The accepted second slot supplies a solo roster, even if it becomes active
-- after the loading screen and disappears before the completion event.
fire("PLAYER_LEAVING_WORLD")
kind,zone,map="pvp","Arathi Basin",529
fire("PLAYER_ENTERING_WORLD",false,false)
assert(db.queueSession.group==nil)
status[2]="active"; fire("UPDATE_BATTLEFIELD_STATUS",2)
assert(db.queueSession.group.complete and #db.queueSession.group.members==0)
status[2]="none"; fire("UPDATE_BATTLEFIELD_STATUS",2)
fire("PVP_MATCH_ACTIVE"); fire("PVP_MATCH_COMPLETE",1,300)
assert(#db.matches==2 and #db.matches[1].queuedGroup.members==0)
fire("PLAYER_LEAVING_WORLD")
kind,zone,map="none","Town",0; fire("PLAYER_ENTERING_WORLD")
-- Cancelling and reusing a queue slot takes a new snapshot.
status[1],names[1],together[1]="queued","Random battleground",true
fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group.members[2].guid=="E")
waited[1]=2000; fire("UPDATE_BATTLEFIELD_STATUS",1)
party.party2={"F","Replacement","TestRealm"}
waited[1]=0; fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group.members[2].guid=="F")
status[1]="confirm"; fire("UPDATE_BATTLEFIELD_STATUS",1)
party.party2={"G","NextFriend","TestRealm"}
status[1]="queued"; fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group.members[2].guid=="G")
-- A queue already in progress at first install has unknown signup membership.
db.queues={}; fire("PLAYER_LOGIN")
assert(db.queues[1].group==nil)
fire("UPDATE_BATTLEFIELD_STATUS",1); assert(db.queues[1].group==nil)
-- Current-client signatures and inaccessible identities also remain safe.
status[1]="none"; fire("UPDATE_BATTLEFIELD_STATUS",1)
classic=false; status[1]="queued"
local secret={}
issecretvalue=function(v) return v==secret end
party.party2={secret,secret,secret}
fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(not db.queues[1].group.complete and #db.queues[1].group.members==1)
status[1]="none"; fire("UPDATE_BATTLEFIELD_STATUS",1)
instance=true; status[1]="queued"; fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group==nil)
-- Raid groups include their members once and exclude the recording character.
instance=false; status[1]="none"; fire("UPDATE_BATTLEFIELD_STATUS",1)
raid=true
party.raid1,party.raid2,party.raid3=party.player,party.party1,{"C","Friend","OtherRealm"}
status[1]="queued"; fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group.complete and #db.queues[1].group.members==2)
-- Missing API data cannot turn an unknown group into a recorded solo queue.
status[1]="none"; fire("UPDATE_BATTLEFIELD_STATUS",1)
together[1]=nil; status[1]="queued"; fire("UPDATE_BATTLEFIELD_STATUS",1)
assert(db.queues[1].group==nil)
print("Battleground queue signup, multiple slots, solo queues, reloads, partial rosters and client signatures passed.")
