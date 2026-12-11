-- Exercise identity matching, filtered aggregates and the real dashboard controls.
local function game(name, winner, allyDamage, queued)
    return {name=name,map=489,ended=100000,seconds=120,realm="Test Realm",selfKey="A",team=0,winner=winner,
        players={
            A={name="Tester-TestRealm",faction=0,damageDone=100,healingDone=0,killingBlows=2,deaths=1},
            B={name="Ally-TestRealm",faction=0,damageDone=allyDamage,healingDone=20,killingBlows=4,deaths=2},
            C={name="Friend-OtherRealm",faction=0,damageDone=40,healingDone=10,killingBlows=1,deaths=0},
            D={name="Ally-OtherRealm",faction=1,damageDone=900},
        },byName={},objectives={},teams={[0]={size=3},[1]={size=1}},queuedGroup=queued}
end
local ally={guid="B",name="Ally-TestRealm"}
local friend={guid="C",name="Friend-OtherRealm"}
local group={members={ally,friend},complete=true}
local recent=game("Warsong Gulch",0,200,group)
local old=game("Arathi Basin",1,50,nil)
local partial=game("Warsong Gulch",0,nil,{members={ally},complete=false})
local history={recent,old,partial}
assert(#S.history(history,nil,{ally},"team")==3)
assert(#S.history(history,nil,{ally},"queued")==2)
assert(#S.history(history,nil,{ally,friend},"queued")==1)
assert(#S.history(history,"Arathi Basin",{ally},"queued")==0)
assert(#S.history(history,nil,{{guid="D",name="Ally-OtherRealm"}},"team")==0)
assert(not S.playedWith(recent,{{guid="different",name=ally.name}},"team"))
assert(not S.playedWith(recent,{{guid="A",name="Tester-TestRealm"}},"team"))
assert(S.value(recent,5,"damageDone",{ally})==300)
assert(S.value(recent,5,"damageDone",{ally,ally})==300)
assert(S.value(recent,5,"damageDone",{ally,friend})==340)
assert(S.value(recent,5,"damagePerMin",{ally})==150)
assert(S.value(recent,5,"killDeathRatio",{ally})==2)
assert(S.value(recent,5,"healingDone",{ally})==20)
assert(S.value(partial,5,"damageDone",{ally})==nil)
local avg=S.summary(history,5,"damageDone",nil,{ally})
assert(avg.total==450 and avg.mean==225 and avg.count==2 and avg.games==3)
local wins,losses=S.outcomes(S.history(history,nil,{ally},"queued"))
assert(wins==2 and losses==0)
local legacy=game("Arathi Basin",0,50,nil)
legacy.realm=nil
legacy.players.B=nil
legacy.players.Ally={name="Ally",faction=0,damageDone=60}
assert(S.findPlayer(legacy,ally)==legacy.players.Ally)
assert(S.value(legacy,5,"damageDone",{ally})==160)
assert(#S.companions({recent,legacy},"team")==2)
legacy.players.duplicate={name="Ally-TestRealm",faction=0,damageDone=70}
assert(not S.findPlayer(legacy,{name="Ally-TestRealm"}))
recent.players.B.name="Renamed-TestRealm"
assert(S.playedWith(recent,{ally},"team"))
recent.players.B.name=ally.name
local companions=S.companions(history,"queued")
assert(#companions==2 and companions[1].guid=="B")
recent.players.C=nil
assert(S.playedWith(recent,{ally,friend},"queued") and not S.value(recent,5,"damageDone",{ally,friend}))
recent.players.C={name=friend.name,faction=0,damageDone=40}

ForeverBattlegroundStatsDB={matches=history}
events.dispatch(nil,"PLAYER_LOGIN")
ForeverBattlegroundStatsAPI.OpenLatest()
local f=ForeverBattlegroundStatsFrame
local choice
MenuUtil={CreateContextMenu=function(owner,build)
    build(owner,{CreateButton=function(_,text,fn) if text==choice then fn() end end})
end}
Click(f.tabs.Overview)
Click(f.playedWith)
local panel=f.people
panel.search:SetText("Ally")
panel.search:GetScript("OnTextChanged")(panel.search)
assert(panel.rows[1]:IsShown() and panel.rows[1].text=="[ ] Ally-TestRealm")
Click(panel.rows[1])
assert(f.scope.text=="You + selected" and f.subtitle.text:find("3 games",1,true))
assert(f.rows[2].cells[2].text=="450" and f.rows[2].cells[3].text:find("225",1,true))
assert(f.playedWith.text=="Played with (1)")
Click(FindButton(panel,"Done"))
choice="Queued together"; Click(f.relation)
assert(f.subtitle.text:find("2 games",1,true) and f.rows[2].cells[2].text=="300")
Click(f.rows[2])
assert(f.tabs.Trends.selected and f.bars[2].value.text=="300" and not f.bars[1].fill:IsShown())
Click(f.tabs.History)
assert(f.headers[4].text=="Group damage" and f.rows[1].cells[4].text=="300")
Click(f.rows[1]); assert(f.queueInfo.text:find("Queued with",1,true))
Click(f.tabs.Battlegrounds)
assert(f.rows[1].cells[1].text=="Warsong Gulch" and f.rows[1].cells[2].text=="2" and not f.rows[2]:IsShown())
Click(f.playedWith)
panel.search:SetText("Friend"); panel.search:GetScript("OnTextChanged")(panel.search)
Click(panel.rows[1]); assert(f.subtitle.text:find("1 games",1,true))
Click(FindButton(panel,"Done"))
Click(f.rows[1])
assert(f.map.text=="Warsong Gulch" and f.rows[2].cells[2].text=="340")
choice="Arathi Basin"; Click(f.map)
assert(f.empty.text=="No saved matches match these filters." and not f.rows[1]:IsShown())
-- Latest-match integration opens the actual latest report even under an empty filter.
ForeverBattlegroundStatsAPI.OpenLatest()
assert(f.tabs.Teams.selected and f.subtitle.text:find("Warsong Gulch",1,true))
Click(f.tabs.Overview); Click(f.playedWith); Click(FindButton(panel,"Clear"))
assert(f.scope.text=="You" and f.playedWith.text=="Played with — anyone")
assert(f.rows[2].cells[2].text=="100")
Click(FindButton(panel,"Done"))
-- A searchable, paged picker remains bounded with a full history of teammates.
for i=1,20 do old.players["extra"..i]={name="Player"..i.."-TestRealm",faction=0} end
choice="Same team"; Click(f.relation); Click(f.playedWith)
panel.search:SetText("Player"); panel.search:GetScript("OnTextChanged")(panel.search)
assert(#panel.rows==8 and panel.next:IsEnabled())
Click(panel.next); assert(panel.prev:IsEnabled())
panel.search:SetText("no such player"); panel.search:GetScript("OnTextChanged")(panel.search)
assert(panel.empty.text~="" and not panel.rows[1]:IsShown())
print("Battleground companion identities, combined totals, filters, graphs and dashboard controls passed.")
