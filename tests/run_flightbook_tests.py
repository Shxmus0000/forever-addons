"""Exercise native destination hovers, takeoffs and confirmed landings under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
lua.execute("""
function point(x,y) return {GetXY=function() return x,y end} end
names={"Harbour","Crossroads","Summit"}
ids={100,200,300}
origin, via, map = 1, true, 42
GetTaxiMapID=function() return map end
TaxiNodeName=function(i) return names[i] end
TaxiNodeGetType=function(i) return i==origin and "CURRENT" or "REACHABLE" end
TaxiNodePosition=function(i) return .1*i,.2*i end
NumTaxiNodes=function() return #ids end
GetNumRoutes=function(i) return via and i==3 and origin==1 and 2 or 1 end
TaxiGetNodeSlot=function(i,hop,src)
    if GetNumRoutes(i)==2 then return src and hop or hop+1 end
    return src and origin or i
end
C_TaxiMap={GetAllTaxiNodes=function()
    local rows={}
    for i,id in ipairs(ids) do rows[i]={nodeID=id,slotIndex=i,position=point(i*1000,20)} end
    return rows
end}
C_Map={GetPlayerMapPosition=function() if position then return point(position,20) end end,
       GetWorldPosFromMapPos=function(m,p) return m,p end}
GameTooltip=CreateFrame('Frame'); GameTooltip.lines={}
function GameTooltip:AddLine(t) table.insert(self.lines,t) end
function GameTooltip:NumLines() return #self.lines end
function GameTooltip:GetOwner() return self.owner end
TaxiButton3=CreateFrame('Button'); TaxiButton3:SetID(3)
pin=CreateFrame('Button'); pin.taxiNodeData={slotIndex=3,nodeID=300}
function hover(owner)
    GameTooltip:Hide(); GameTooltip.lines={'Native destination'}
    GameTooltip.owner=owner; GameTooltip:Show(); GameTooltip:Show()
    return table.concat(GameTooltip.lines,';')
end
local frameHook=hooksecurefunc
function hooksecurefunc(obj,key,fn)
    if type(obj)=='string' then frameHook(_G,obj,key) else frameHook(obj,key,fn) end
end
C_Timer.After=function(_,fn) deferred=fn end
UnitOnTaxi=function() return airborne end
TakeTaxiNode=function() fire('TAXIMAP_CLOSED') end
TaxiRequestEarlyLanding=function() end
""")
folder = root / "ForeverFlightbook"
ns = lua.table()
for file in (folder / (folder.name + ".toc")).read_text().splitlines():
    if file.endswith(".lua"):
        lua.execute((folder / file).read_text("utf-8"), folder.name, ns, name=file)
lua.execute("""
local timer=ForeverFlightbookTimer
local events=FRAMES[1]
for _, f in ipairs(FRAMES) do if f:IsEventRegistered('TAXIMAP_OPENED') then events=f end end
function fire(e) events:GetScript('OnEvent')(events,e) end
function tick(n) CLOCK=CLOCK+n; local fn=events:GetScript('OnUpdate'); if fn then fn(events,n) end end
function open() fire('TAXIMAP_OPENED') end
function depart(slot)
    TakeTaxiNode(slot); deferred(); airborne=true; tick(.25)
    assert(timer:IsShown())
end
function land(seconds, x)
    position=x; airborne=false; tick(seconds); assert(not timer:IsShown())
end
function shown(text)
    for _, f in ipairs(timer.children) do if f:GetText()==text then return true end end
end
ForeverFlightbookDB=false; fire('PLAYER_LOGIN'); open()
assert(hover(pin):find("No completed ride") and #GameTooltip.lines==2)
assert(hover(TaxiButton3):find("No completed ride") and #GameTooltip.lines==2)
depart(3); assert(shown("Timing this trip")); land(252,3000)
open(); assert(hover(pin):find("Last ride took 4m 12s.") and #GameTooltip.lines==2)
depart(3); assert(shown("About 4m 12s remaining")); tick(12); assert(shown("About 4m 00s remaining"))
tick(243); assert(shown("Arriving soon")); land(1,3000)
assert(ForeverFlightbookDB['100>200>300']==256)
open(); depart(3); TaxiRequestEarlyLanding(); land(40,2000); assert(ForeverFlightbookDB['100>200>300']==256)
open(); depart(3); land(80,2000); assert(ForeverFlightbookDB['100>200>300']==256)
open(); depart(3); fire('PLAYER_LEAVING_WORLD'); land(40,3000); assert(ForeverFlightbookDB['100>200>300']==256)
via=false; open(); assert(hover(pin):find('No completed')); TakeTaxiNode(3); deferred(); tick(13)
airborne=true; tick(2); assert(not timer:IsShown()); airborne=false
open(); depart(3); land(230,nil); assert(not ForeverFlightbookDB['100>300'])
origin=3; open(); assert(ForeverFlightbookDB['100>300']==230)
depart(1); assert(shown("Timing this trip")); land(150,1000)
assert(ForeverFlightbookDB['300>100']==150)
origin=1; open(); depart(2); land(66,nil); tick(121); origin=2; open()
assert(not ForeverFlightbookDB['100>200'])
C_TaxiMap=nil; origin=1; open(); depart(3); land(152,nil); origin=3; open(); origin=1; open()
assert(hover(TaxiButton3):find('2m 32s'))
C_Map.GetBestMapForUnit=function() return 101 end
C_TaxiMap={GetTaxiNodesForMap=function() return {{name='Summit',nodeID=300,position=point(3000,20)}} end}
depart(3); land(146,3000); open(); assert(hover(TaxiButton3):find('2m 26s'))
""")
print("Passed flight hovers, first rides, directional routes, changed stops, countdowns and interrupted or unconfirmed landings.")
