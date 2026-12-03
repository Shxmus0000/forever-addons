"""Two isolated Lua clients exchange actual addon packets through their event loops."""
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'work/lua-test-runtime'))
from lupa.lua51 import LuaRuntime

def client(name, friend, quest_id, leader, forever=False):
    lua = LuaRuntime(unpack_returned_tuples=True)
    for filename in ('wow_mock.lua', 'party_quest_mock.lua'):
        lua.execute((ROOT / 'addons/tests' / filename).read_text(encoding='utf-8'))
    for line in (ROOT / 'addons/ForeverPartyQuest/ForeverPartyQuest.toc').read_text().splitlines():
        if line.endswith('.lua'):
            lua.execute('assert(loadstring(...))("ForeverPartyQuest", PQ)',
                        (ROOT / 'addons/ForeverPartyQuest' / line).read_text(encoding='utf-8'))
    lua.globals().PLAYER_NAME, lua.globals().FRIEND_NAME = name, friend
    lua.globals().QUEST_ID, lua.globals().LEADER = quest_id, leader
    lua.globals().FOREVER_NAMES = forever
    lua.execute('''
        PARTY.player=PLAYER_NAME; PARTY.party1=FRIEND_NAME
        if FOREVER_NAMES then
            GetUnitName=function(unit) return PARTY[unit] end
            UnitFullName=function(unit) return PARTY[unit]:match('^(%S+) (.+)$') end
        end
        UnitIsGroupLeader=function(unit) return unit==(LEADER and 'player' or 'party1') end
        QUESTS={{questID=QUEST_ID,title='Quest',level=10}}
        OBJECTIVES[QUEST_ID]={{text='Kill creatures',type=QUEST_ID==1 and 'monster' or 'item',finished=false,numFulfilled=2,numRequired=10}}
        ELIGIBLE={[1]=true,[2]=true,[3]=true}
        for _,f in ipairs(FRAMES) do if f.scripts.OnUpdate and f.scripts.OnEvent then EVENT_FRAME=f end end
        EVENT_FRAME.scripts.OnEvent(EVENT_FRAME,'PLAYER_LOGIN')
        function tick() CLOCK=CLOCK+.2; EVENT_FRAME.scripts.OnUpdate(EVENT_FRAME,.2) end
        function receive(message,sender) EVENT_FRAME.scripts.OnEvent(EVENT_FRAME,'CHAT_MSG_ADDON',PQ.prefix,message,'PARTY',sender) end
    ''')
    return lua

alice, bob = client('Alice', 'Bob', 1, True), client('Bob', 'Alice', 2, False)
cursors = {id(alice): 1, id(bob): 1}
def ticks(count):
    for _ in range(count):
        for source, destination in ((alice, bob), (bob, alice)):
            sender = source.globals().PQ.me
            if source.globals().FOREVER_NAMES:
                source.execute("EVENT_FRAME.scripts.OnEvent(EVENT_FRAME,'GROUP_ROSTER_UPDATE')")
            source.globals().tick()
            sent = source.globals().SENT
            while cursors[id(source)] <= len(sent):
                packet = sent[cursors[id(source)]][1]
                destination.globals().receive(packet, sender)
                cursors[id(source)] += 1

ticks(300)
for lua in (alice, bob):
    lua.execute('''
        assert(PUSHES==1, 'each client should offer its own quest exactly once')
        assert(#PQ.Keys(PQ.peers)==2, 'both complete snapshots are present')
        assert(PQ.NextShare()==nil, 'declined/timed-out offers must release travel guidance')
        local ids={}; for _,stop in ipairs(PQ.route) do ids[stop.id]=true end
        assert(ids[1] and ids[2] and ids[3], 'both party objectives and missing pickup are routed')
    ''')

# The first client completes its own quest; the second still needs its own quest.
alice.execute("QUESTS.completed={[1]=true}; EVENT_FRAME.scripts.OnEvent(EVENT_FRAME,'QUEST_LOG_UPDATE')")
ticks(60)
for lua in (alice, bob):
    lua.execute('''
        local objective, turnin
        for i,stop in ipairs(PQ.route) do
            if stop.id==2 and stop.kind=='objective' then objective=i end
            if stop.id==1 and stop.kind=='turnin' then turnin=i end
        end
        assert(objective and turnin and objective<turnin, 'friend objective precedes completed personal turn-in')
        assert(PUSHES==1, 'periodic snapshots must not repeat sharing')
    ''')
print('Two-client integration passed: reciprocal share offers, atomic sync, shared route and mixed completion.')

for lua in (alice, bob):
    lua.execute('''
        ZoneDB.GetDungeons=function() return {[900]={'Test Dungeon',{901},10,{{10,50,60}}}} end
        DATA[3].zoneOrSort=900
    ''')
alice.execute('PQ.SelectDungeon(900)')
bob.execute('ELIGIBLE[3]=false')
ticks(150)
alice.execute('''
    local peer=PQ.peers['Bob-Realm']
    assert(peer.dungeon==nil, 'remote UI selection is not changed by the request')
    assert(peer.dungeonChecked[3], 'remote client checked the requested dungeon without opening its UI')
    assert(not peer.eligible[3], 'ineligible peer must not be reported as able to pick up the quest')
    local rows=PQ.DungeonQuestEntries(900,false)
    assert(#rows==1 and rows[1].ready[1]=='Alice-Realm' and #rows[1].ready==1)
''')
bob.execute("ELIGIBLE[3]=true; EVENT_FRAME.scripts.OnEvent(EVENT_FRAME,'QUEST_LOG_UPDATE')")
ticks(60)
alice.execute('''
    local rows=PQ.DungeonQuestEntries(900,false)
    assert(#rows[1].ready==2, 'party dungeon list updates when remote prerequisites change')
''')
print('Two-client dungeon integration passed: scoped requests, independent selections and refreshed eligibility.')

for lua in (alice, bob):
    lua.execute('''
        PQ.selectedDungeon=nil
        DATA[4].zoneOrSort=900
        ELIGIBLE[3]=false
        ELIGIBLE[4]=PLAYER_NAME=='Bob'
        PQ.RebuildDungeonIndex()
    ''')
ticks(150)
alice.execute('''
    assert(PQ.peers['Bob-Realm'].dungeon==nil)
    assert(PQ.peers['Bob-Realm'].eligible[4], 'remote eligibility must cover unselected instances outside the current zone')
    PQ.OpenDungeons(); PQ.frame.showUnavailable=false; PQ.RefreshUI()
    assert(PQ.frame.rows[1].title:GetText()=='Test Dungeon', 'friend-only pickup keeps the unselected instance visible')
''')
print('Two-client catalog integration passed: friend-only off-zone pickup reveals an unselected instance.')

alice, bob = client('Alex Oak', 'Alex Pine', 1, True, True), client('Alex Pine', 'Alex Oak', 2, False, True)
cursors = {id(alice): 1, id(bob): 1}
for lua in (alice, bob):
    lua.execute("OBJECTIVES[QUEST_ID][1].text=string.rep('A multipart quest objective ',30)")
ticks(300)
for lua in (alice, bob):
    lua.execute('''
        assert(PQ.me==PLAYER_NAME)
        assert(PQ.peers[FRIEND_NAME] and PQ.peers[FRIEND_NAME].quests[LEADER and 2 or 1], 'Forever full-name friend must sync')
        assert(#PQ.Keys(PQ.peers)==2, 'same first name with different surnames must remain separate')
        local ids={}; for _,stop in ipairs(PQ.route) do ids[stop.id]=true end
        assert(ids[1] and ids[2], 'both party members objectives must be routed')
    ''')
print('Two-client Forever integration passed: identical first names, distinct surnames, multipart snapshots and repeated roster events.')
