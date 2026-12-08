"""Use the shipped controls to prepare and cancel instance chat drafts under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
lua.execute("""
kind, map, subzone, grouped='none', 1, '', true
GetInstanceInfo=function() return "Test",kind,nil,nil,nil,nil,nil,map end
GetSubZoneText=function() return subzone end
LE_PARTY_CATEGORY_INSTANCE=2
IsInGroup=function(category) assert(category==2); return grouped end
DEFAULT_CHAT_FRAME={}
box=CreateFrame('EditBox')
function box:SetText(text) self.visibleText=text end
function box:GetText() return self.visibleText or '' end
function box:SetChatType(c) self.channel=c end
function box:GetChatType() return self.channel end
function box:UpdateHeader() if redirect then self.channel='PARTY' end end
function box:SetCursorPosition(p) self.cursor=p end
ChatFrameUtil={ChooseBoxForSend=function(frame) assert(frame==DEFAULT_CHAT_FRAME); return box end,
               GetActiveWindow=function() return active end,
               OpenChat=function(text,frame,cursor)
                   assert(frame==DEFAULT_CHAT_FRAME)
                   active=box
                   box.desiredCursorPosition=cursor
                   if text then box.text=text; box.setText=1 end
                   return box
               end}
-- The native edit box applies OpenChat's text (including '') on its next OnUpdate.
function updateChat()
    if box.setText==1 then
        box:SetText(box.text)
        box.setText=0
        if box.desiredCursorPosition then box:SetCursorPosition(box.desiredCursorPosition) end
        box.desiredCursorPosition=nil
    end
end
SendChatMessage=function() error("unexpected automated send") end
C_ChatInfo={SendChatMessage=SendChatMessage}
C_SocialRestrictions={CanSendChat=function() return not restricted end}
""")
folder = root / "ForeverBattlegroundCalls"
ns = lua.table()
for file in (folder / (folder.name + ".toc")).read_text().splitlines():
    if file.endswith(".lua"):
        lua.execute((folder / file).read_text("utf-8"), folder.name, ns, name=file)
lua.execute("""
local dispatch=events.dispatch
local function fire(e) assert(events[e], 'Missing event registration: '..e); dispatch(nil,e) end
ForeverBattlegroundCallsDB="broken"; fire("PLAYER_LOGIN"); assert(ForeverBattlegroundCallsMinimapButton)
assert(not ForeverBattlegroundCallsFrame)
kind,map,subzone='pvp',529,'Lumber Mill'; fire("PLAYER_ENTERING_WORLD")
local panel=assert(ForeverBattlegroundCallsFrame)
local function btn(text) return assert(FindButton(panel,text),text) end
assert(panel:IsShown() and not btn('3'):IsEnabled())
Click(btn('Lumber Mill')); Click(btn('3'))
updateChat()
assert(active==box and box.channel=='INSTANCE_CHAT')
assert(box:GetText()=='Lumber Mill - 3 incoming', 'Incoming draft disappeared after the chat frame updated')
assert(box.cursor==#box:GetText())
Click(btn('Clear')); assert(box:GetText()=='Lumber Mill - 3 incoming')
box:SetText(''); Click(btn('Clear')); updateChat()
assert(box:GetText()=='Lumber Mill - Clear' and box.cursor==#box:GetText())
box:SetText(''); box:SetChatType('WHISPER')
ChatFrameUtil.OpenChat('an opening whisper', DEFAULT_CHAT_FRAME)
Click(btn('1')); updateChat()
assert(box.channel=='WHISPER' and box:GetText()=='an opening whisper')
box:SetText(''); active=CreateFrame('EditBox'); active:SetText('an unrelated whisper')
Click(btn('1')); assert(active:GetText()=='an unrelated whisper' and box:GetText()=='')
active=nil; restricted=true; Click(btn('1')); assert(not active)
restricted=false; grouped=false; Click(btn('1')); assert(not active)
grouped=true; redirect=true; Click(btn('2')); updateChat(); assert(box:GetText()==''); redirect=false
kind='none'; Click(btn('3')); assert(box:GetText()==''); fire("PLAYER_ENTERING_WORLD"); assert(not panel:IsShown())
kind,map,subzone='pvp',999,'East Dock'; fire("PLAYER_ENTERING_WORLD")
assert(panel:IsShown() and not btn('1'):IsEnabled())
Click(btn('East Dock')); subzone='West Dock'; Click(btn('2')); assert(box:GetText()=='')
fire("ZONE_CHANGED"); Click(btn('West Dock')); Click(btn('6+')); assert(box:GetText()=='West Dock - 6+ incoming')
box:SetText(''); subzone=''; fire("ZONE_CHANGED"); assert(not btn('1'):IsEnabled())
SlashCmdList.FOREVERBATTLEGROUNDCALLS(); assert(not panel:IsShown())
Click(ForeverBattlegroundCallsMinimapButton); assert(panel:IsShown())

-- All eight objective slots and all seven calls fit the compact panel together.
map,subzone=30,'Field of Strife'; fire("ZONE_CHANGED_NEW_AREA")
local left,bottom,width,height=panel:GetRect()
assert(width<368 and height<242)
local controls={}
for _,control in ipairs(panel.children) do
    if control.template=='UIPanelButtonTemplate' and control:IsShown() then
        local x,y,w,h=control:GetRect()
        assert(x>=left and y>=bottom and x+w<=left+width and y+h<=bottom+height)
        for _,other in ipairs(controls) do
            local ox,oy,ow,oh=other:GetRect()
            assert(x+w<=ox or ox+ow<=x or y+h<=oy or oy+oh<=y, 'Overlapping call panel buttons')
        end
        controls[#controls+1]=control
    end
end
assert(#controls==15)

-- World departure can precede the instance data changing. Ignore stale events in transit.
Click(btn('Icewing')); assert(btn('2'):IsEnabled())
fire("PLAYER_LEAVING_WORLD"); assert(not panel:IsShown())
fire("GROUP_ROSTER_UPDATE"); assert(not panel:IsShown())
local locationType='none'
IsInInstance=function() return locationType~='none', locationType end
local bg=false
C_PvP={IsBattleground=function() return bg end}
local recheck
C_Timer.After=function(_,fn) recheck=fn end
fire("PLAYER_ENTERING_WORLD"); assert(not panel:IsShown(), 'Stale map reopened the panel outside')
kind,map,subzone='none',nil,''
fire("UPDATE_BATTLEFIELD_STATUS"); assert(not panel:IsShown(), 'A queue update opened the panel outside')

-- Enter before map details arrive, then dismiss and keep it dismissed as those details fill in.
bg=true; fire("UPDATE_BATTLEFIELD_STATUS")
assert(panel:IsShown() and not btn('2'):IsEnabled())
local close
for _,control in ipairs(panel.children) do if control.template=='UIPanelCloseButton' then close=control end end
Click(assert(close))
kind,map='pvp',529; fire("PVP_MATCH_STATE_CHANGED"); recheck(); assert(not panel:IsShown())
Click(ForeverBattlegroundCallsMinimapButton); Click(btn('Farm'))
assert(panel:IsShown() and btn('2'):IsEnabled())

-- Leave and re-enter the same map. A late location update alone can open the next match.
fire("PLAYER_LEAVING_WORLD"); recheck(); assert(not panel:IsShown())
bg=false; kind,map='none',nil; fire("PLAYER_ENTERING_WORLD"); assert(not panel:IsShown())
locationType='pvp'; recheck(); assert(panel:IsShown() and not btn('2'):IsEnabled())
kind,map='pvp',529; fire("ZONE_CHANGED_NEW_AREA"); assert(btn('Farm'):IsShown())
locationType='arena'; fire("PVP_MATCH_STATE_CHANGED"); assert(not panel:IsShown())
""")
print("Passed compact layout, automatic battleground entry and exit, manual dismissal, and editable call drafts.")
