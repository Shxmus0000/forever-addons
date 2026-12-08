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
local function fire(e) dispatch(nil,e) end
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
""")
print("Passed objective selection, manual counts, Clear, editable instance chat, draft preservation and match changes.")
