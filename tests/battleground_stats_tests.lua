local send=events.dispatch
local kind,zone,map="none","Town",0
local winner,requests=nil,0
local board, sizes = {},{[0]=2,[1]=1}
GetInstanceInfo=function() return zone,kind,nil,nil,nil,nil,nil,map end
UnitGUID=function(u) if u=="player" then return "A" end end
GetNumBattlefieldScores=function() return #board end
GetBattlefieldWinner=function() return winner end
RequestBattlefieldScoreData=function() requests=requests+1 end
local hidden,blocked={},{}
issecretvalue=function(v) return v==hidden end
canaccesstable=function(v) return v~=blocked end
local me={guid="A",name="Tester-TestRealm",faction=0,damageDone=100,healingDone=0,deaths=0,killingBlows=2,
    honorGained=8,stats={{pvpStatID=9,pvpStatValue=0}},honorLevel=3,ratingChange=-10}
local ally={guid="B",name="Ally",faction=0,damageDone=100,healingDone=80,deaths=3,killingBlows=1}
local foe={guid="C",name="Enemy",faction=1,damageDone=400,healingDone=hidden,deaths=1}
C_PvP={
    GetScoreInfo=function(i) return board[i] end,
    GetTeamInfo=function(side) return {size=sizes[side]} end,
    GetMatchPVPStatColumn=function(id) assert(id==9); return {name="Flags returned"} end,
    GetScoreInfoByPlayerGuid=function(guid) return guid=="A" and me end,
    IsRatedBattleground=function() return true end,
}
local function fire(e,...) assert(events[e],e); send(nil,e,...) end
local function tick()
    for _,f in ipairs(FRAMES) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f,1) end end
end
ForeverBattlegroundStatsDB="invalid"
fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD"); fire("PVP_MATCH_COMPLETE",0,300)
local db=ForeverBattlegroundStatsDB
assert(#db.matches==0)
ForeverBattlegroundStatsAPI.OpenLatest()
local f=ForeverBattlegroundStatsFrame
assert(f:IsShown() and f.empty.text:find("first match")); f:Hide()
kind,zone,map="arena","Arena",4; fire("PLAYER_ENTERING_WORLD"); fire("PVP_MATCH_COMPLETE",0,180)
assert(#db.matches==0)
kind,zone,map="pvp","Warsong Gulch",489
fire("PLAYER_ENTERING_WORLD"); fire("PVP_MATCH_ACTIVE"); fire("UPDATE_BATTLEFIELD_SCORE")
assert(#db.matches==0)
board={foe,blocked,hidden}
fire("PVP_MATCH_COMPLETE",0,300)
local game=db.matches[1]
assert(S.result(game)=="Win" and game.seconds==300 and requests==1)
assert(S.value(game,1,"healingDone")==0 and S.value(game,1,"stat:9")==0 and S.value(game,1,"ratingChange")==-10)
local all,sub,n=S.value(game,2,"damageDone")
assert(all==nil and sub==100 and n==1 and S.value(game,3,"damageDone")==400)
board={ally,me,ally}; fire("UPDATE_BATTLEFIELD_SCORE"); tick()
assert(S.value(game,4,"damageDone")==600 and S.value(game,4,"healingDone")==nil)
assert(S.value(game,2,"killDeathRatio")==1 and not S.value(game,1,"killDeathRatio"))
assert(S.value(game,2,"damagePerMin")==40)
assert(#S.rankRows(game,4,"damageDone")==3 and S.rankRows(game,4,"damageDone")[1].key=="C")
board={}; fire("PVP_MATCH_COMPLETE",0,300); tick()
assert(#db.matches==1 and requests==1 and S.value(game,4,"damageDone")==600)
fire("PLAYER_LEAVING_WORLD"); fire("PLAYER_ENTERING_WORLD",false,true); fire("PVP_MATCH_COMPLETE",0,300)
assert(#db.matches==1)
for i=2,12 do
    NOW=NOW+1000
    fire("PVP_MATCH_ACTIVE")
    me.damageDone=i; me.healingDone=i==11 and hidden or 0
    fire("PVP_MATCH_COMPLETE",i%2,350)
end
assert(#db.matches==12)
assert(S.summary(db.matches,1,"damageDone",5).mean==10)
assert(S.summary(db.matches,1,"damageDone",10).mean==7.5)
local avg=S.summary(db.matches,1,"healingDone",5); assert(avg.count==4 and avg.mean==0)
local w,l=S.outcomes(db.matches,5); assert(w==3 and l==2)
-- The live controls drive filtering, graphs, history and player drill-down.
local choice
MenuUtil={CreateContextMenu=function(owner,build)
    local root={CreateButton=function(_,text,fn) if text==choice then fn() end end}
    build(owner,root)
end}
local function btn(s) return assert(FindButton(f,s),s) end
SlashCmdList.FOREVERBATTLEGROUNDSTATS()
Click(btn("Overview")); assert(f.rows[2].cells[2].text=="177" and f.rows[2].cells[3].text=="10")
Click(f.rows[2]); assert(f.plot:IsShown() and f.bars[1]:IsShown() and f.bars[10].value.text=="12")
choice="Healing";Click(f.metric)
assert(f.bars[9].value.text=="—" and not f.bars[9].fill:IsShown() and f.bars[10].value.text=="0")
Click(f.bars[10]); assert(f.tabs.Players.selected)
Click(f.rows[1]); assert(f.tabs["Player detail"].selected and f.subtitle.text:find("Tester"))
Click(btn("Teams")); assert(f.headers[5].text=="Both teams")
Click(btn("History")); assert(f.next:IsShown()); Click(f.next); assert(f.prev:IsShown())
Click(btn("Battlegrounds")); Click(f.rows[1]); assert(f.map.text=="Warsong Gulch")
-- Legacy API, realm disambiguation, map-specific column and a draw.
fire("PLAYER_LEAVING_WORLD")
kind="none";fire("PLAYER_ENTERING_WORLD")
kind,zone,map="pvp","Arathi Basin",529
C_PvP=nil; winner=2; GetNumBattlefieldScores=function() return 2 end
GetBattlefieldScore=function(i)
    return i==1 and "Tester-OtherRealm" or "Tester-TestRealm",1,2,3,4,i-1,"Orc","Hunter","HUNTER",50,10
end
GetNumBattlefieldStats=function() return 1 end
GetBattlefieldStatInfo=function() return "Bases assaulted" end
GetBattlefieldStatData=function(i) return i end
NOW=NOW+1000; fire("PLAYER_ENTERING_WORLD")
local m=db.matches[1]
assert(S.result(m)=="Draw" and S.value(m,1,"map:529:Bases assaulted")==2)
assert(S.personal(m).name=="Tester-TestRealm" and not S.value(m,2,"damageDone"))
assert(#S.history(db.matches,zone)==1)
for i=1,255 do
    fire("PVP_MATCH_ACTIVE"); NOW=NOW+50; fire("PVP_MATCH_COMPLETE",1,40)
end
assert(#db.matches==S.limit and db.matches[1].ended==NOW)
print("Battleground Stats passed final score capture, coverage, saved history, rolling windows, map objectives, charts and drill-down checks.")
