PQ = {}
PQ_TESTS = 0
getmetatable(UIParent).__index.EnableMouseWheel = function(self, enabled) self.mouseWheel = enabled end
PARTY = {player='Alice', party1='Bob'}
RAID, COMBAT, PUSHES, SELECTION = false, false, 0, 7
QUESTS, OBJECTIVES, ELIGIBLE = {}, {}, {}
POSITIONS = {player={map=100,x=.1,y=.1},party1={map=100,x=.1,y=.1}}
UnitFullName = function(unit) return PARTY[unit], 'Realm' end
GetNormalizedRealmName = function() return 'Realm' end
UnitIsGroupLeader = function(unit) return unit == 'player' end
UnitIsConnected = function() return true end
UnitIsDeadOrGhost = function() return false end
UnitLevel = function() return 20 end
GetNumSubgroupMembers = function() return PARTY.party1 and 1 or 0 end
IsInRaid = function() return RAID end
InCombatLockdown = function() return COMBAT end
GetServerTime = function() return 1000000 end
debugprofilestop = function() return 1 end
DEFAULT_CHAT_FRAME = {AddMessage=function() end}
C_Map = {
    GetBestMapForUnit=function(unit) return POSITIONS[unit].map end,
    GetPlayerMapPosition=function(_,unit) return {GetXY=function() return POSITIONS[unit].x, POSITIONS[unit].y end} end,
    GetMapInfo=function() return {name='Test zone'} end,
    GetMapWorldSize=function() return 1000,800 end,
}
C_QuestLog = {
    GetNumQuestLogEntries=function() return #QUESTS end,
    GetInfo=function(i) return QUESTS[i] end,
    GetQuestObjectives=function(id) return OBJECTIVES[id] or {} end,
    IsComplete=function(id) return QUESTS.completed and QUESTS.completed[id] or false end,
    IsFailed=function(id) return QUESTS.failed and QUESTS.failed[id] or false end,
    IsPushableQuest=function() return true end,
    IsOnQuest=function(id) for _,q in ipairs(QUESTS) do if q.questID==id then return true end end return false end,
    IsQuestFlaggedCompleted=function() return false end,
    GetLogIndexForQuestID=function(id) for i,q in ipairs(QUESTS) do if q.questID==id then return i end end end,
}
SENT = {}
C_ChatInfo = {RegisterAddonMessagePrefix=function() return true end,
    SendAddonMessage=function(_,message,channel) SENT[#SENT+1]={message,channel} end}
GetQuestLogSelection = function() return SELECTION end
SelectQuestLogEntry = function(i) SELECTION=i end
QuestLogPushQuest = function() PUSHES=PUSHES+1 end
DATA = {
 [1]={name='Wolf hunt', requiredLevel=1, startedBy={{101}}, finishedBy={{102}}, objectives={{ {201,'Wolves'} }}},
 [2]={name='Collect badges', requiredLevel=1, startedBy={{101}}, finishedBy={{102}}, objectives={nil,nil,{{301,'Badges'}}}},
 [3]={name='A new task', requiredLevel=1, startedBy={{101}}, finishedBy={{102}}},
 [4]={name='Other zone', requiredLevel=1, startedBy={{103}}, finishedBy={{103}}},
 [5]={name='Phased task', requiredLevel=1, startedBy={{104}}},
}
NPC = {[101]={ [10]={{10,10}} },[102]={ [10]={{12,12}} },[103]={ [20]={{20,20}} },
       [104]={ [10]={{30,30,194},{-1,-1}} },[201]={ [10]={{80,80},{79,79}} }}
LibQuestieDB = {
    RequireContract=function() return true end,
    Quest={GetAllIds=function() return {1,2,3,4,5} end,
      Get=function(id,key) return DATA[id] and DATA[id][key] end,
      name=function(id) return DATA[id] and DATA[id].name end,
      requiredLevel=function(id) return DATA[id].requiredLevel or 0 end,
      requiredMaxLevel=function() return 0 end},
    Npc={spawns=function(id) return NPC[id] end},
    Object={spawns=function() end},
    Item={npcDrops=function(id) return id==301 and {201} or nil end, objectDrops=function() end, itemDrops=function() end},
}
Questie={started=true,db={char={}}}
QDB={
    IsDoableVerbose=function(id,debug,text) assert(text); return 'status',false,ELIGIBLE[id] and 0 or 7 end,
    GetQuest=function(id)
        if id==1 then return {ObjectiveData={{Type='monster',Id=201}}} end
        if id==2 then return {ObjectiveData={{Type='item',Id=301}}} end
        return {ObjectiveData={}}
    end,
}
ZoneDB={GetUiMapIdByAreaId=function(_,area) return area==10 and 100 or 200 end}
QuestieLoader={ImportModule=function(_,name) return name=='QuestieDB' and QDB or ZoneDB end}
TomTom={AddWaypoint=function(_,map,x,y,options) return {map=map,x=x,y=y,title=options.title} end,
        RemoveWaypoint=function(_,uid) uid.removed=true end}

function pqtest(name,fn)
    fn(); PQ_TESTS=PQ_TESTS+1; print('PASS '..name)
end
function eq(a,b) assert(a==b,tostring(a)..' ~= '..tostring(b)) end
function quest(id, done, have, need)
    return {id=id,level=10,complete=done,failed=false,shareable=true,
        objectives={{type=id==2 and 'item' or 'monster',text='Collect | wolves\t100%\nnext',done=done,have=have or 0,need=need or 10}}}
end
function member(quests, available)
    return {map=100,x=.1,y=.1,level=20,quests=quests or {},eligible=available or {},available=available or {},
        attempts={},time=GetTime(),ready=true,batch=true,autoShare=true}
end
function resetPQ()
    PQ.db={batch=true,autoShare=true,follow=true}; PQ.deferred={}; PQ.attempts={}; PQ.nextShareAt=0
    PQ.peers={}; PQ.inbox={}; PQ.outbox={}; PQ.sequence=0; PQ.session=100; PQ.roster={}
    PQ.available={}; PQ.scanReady=100; PQ.scanning=nil; PQ.scanDirty=false; PQ.providerError=nil
    PQ.networkError=nil; PQ.route={}; PQ.shares={}; PQ.warnings={}; PQ.me='Alice-Realm'
    PQ.publish=false; PQ.dirty=false; PARTY.party1='Bob'; RAID=false; COMBAT=false
    PQ.RefreshRoster(); PQ.BindProvider(); CLOCK=1000
end
