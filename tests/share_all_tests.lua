local Q=PQ
local originalPush,originalPushable=QuestLogPushQuest,C_QuestLog.IsPushableQuest
local offers={}
local function setup()
    resetPQ(); Q.StopShareAll(); Q.db.autoShare=false; offers={}; SELECTION=7
    QUESTS={{questID=1,title='Wolves',level=10},{questID=2,title='Badges',level=10},{questID=4,title='Other zone',level=10}}
    C_QuestLog.IsPushableQuest=originalPushable
    QuestLogPushQuest=function() offers[#offers+1]=QUESTS[SELECTION].questID end
    Q.shares={}; Q.peers={}; ELIGIBLE={}
end
pqtest('Share all offers the complete log once with auto-share off and no addon peers',function()
    setup(); assert(Q.StartShareAll()); eq(#offers,1); eq(offers[1],1); eq(SELECTION,7)
    assert(not Q.StartShareAll()); Q.ShareTick(); eq(#offers,1)
    CLOCK=CLOCK+16; Q.ShareTick(); eq(#offers,2); eq(offers[2],2)
    CLOCK=CLOCK+16; Q.ShareTick(); eq(#offers,3); eq(offers[3],4)
    assert(Q.NextShare() and Q.shareAllQueue)
    CLOCK=CLOCK+16; Q.ShareTick(); eq(Q.shareAllQueue,nil); eq(SELECTION,7)
    Q.ShareTick(); eq(#offers,3); eq(Q.db.autoShare,false)
end)
pqtest('Share all excludes unshareable and failed quests and rechecks abandoned quests',function()
    setup(); QUESTS.failed={[2]=true}
    C_QuestLog.IsPushableQuest=function(id) return id~=4 end
    assert(Q.StartShareAll()); eq(Q.shareAllTotal,1); eq(#offers,1)
    Q.StopShareAll(); setup(); Q.StartShareAll()
    QUESTS={{questID=1,title='Wolves',level=10}}; CLOCK=CLOCK+16; Q.ShareTick()
    eq(#offers,1); eq(Q.shareAllQueue,nil)
end)
pqtest('Share all pauses for combat and can be cancelled without changing auto-share',function()
    setup(); COMBAT=true; Q.StartShareAll(); eq(#offers,0)
    Q.ShareTick(); eq(#offers,0); COMBAT=false; Q.ShareTick(); eq(#offers,1)
    Q.StopShareAll(); CLOCK=CLOCK+17; Q.ShareTick(); eq(#offers,1); eq(Q.db.autoShare,false)
end)
pqtest('Share all stops when the party changes and never runs in a raid or solo',function()
    setup(); Q.StartShareAll(); PARTY.party1=nil; Q.RefreshRoster(); eq(Q.shareAllQueue,nil)
    eq(Q.StartShareAll(),false); eq(#offers,1)
    PARTY.party1='Bob'; Q.RefreshRoster(); Q.raid=true; eq(Q.StartShareAll(),false); Q.raid=false
end)
pqtest('Share all waits for another pending share and stops on API failure',function()
    setup(); local task={id=3,owner='Bob-Realm',title='Pending',key='remote',members={Q.me}}
    Q.peers['Bob-Realm']=member(); Q.peers['Bob-Realm'].attempts={[3]={untilTime=GetTime()+15}}; Q.shares={task}
    Q.StartShareAll(); eq(#offers,0)
    CLOCK=CLOCK+16; Q.ShareTick(); eq(#offers,1)
    QuestLogPushQuest=function() error('Requires click') end
    CLOCK=CLOCK+16; Q.ShareTick(); eq(Q.shareAllQueue,nil); eq(SELECTION,7); assert(Q.networkError)
end)
pqtest('Share all button starts and stops the queue and is hidden on the party status page',function()
    setup(); if not Q.frame then Q.CreateUI() end
    Q.frame:Show(); Q.frame.tab='route'; Q.RefreshUI()
    assert(Q.frame.shareAll:IsShown() and Q.frame.shareAll.enabled)
    Click(Q.frame.shareAll); eq(#offers,1); eq(Q.frame.shareAll:GetText(),'Stop all'); assert(not Q.frame.share.enabled)
    Click(Q.frame.shareAll); eq(Q.shareAllQueue,nil); eq(Q.frame.shareAll:GetText(),'Share all')
    Click(Q.frame.tabs.group); assert(not Q.frame.shareAll:IsShown() and not Q.frame.tabs.talents)
end)
QuestLogPushQuest,C_QuestLog.IsPushableQuest=originalPush,originalPushable
Q.StopShareAll(); resetPQ()
