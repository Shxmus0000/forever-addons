local widgets=getmetatable(UIParent).__index
function widgets:SetPassThroughButtons(...) self.passthrough={...} end
function widgets:GetTop() return self.top end
function widgets:GetBottom() return self.bottom end
local prior=issecretvalue
secret=setmetatable({},{__tostring=function() error("Read secret message") end})
issecretvalue=function(v) return rawequal(v,secret) or prior(v) end
IsControlKeyDown=function() return ctrl==true end
IsShiftKeyDown=function() return shift==true end
IsAltKeyDown=function() return false end
IsModifiedClick=function() return shift or ctrl end
IsLoggingOut=function() return leaving end
UnitName=function() return "Oak" end
InCombatLockdown=function() return combat end
local messages={}
function SetItemRef(...) messages[#messages+1]={...} end
opened=messages
function CopyToClipboard() error("Protected clipboard call") end
function SendChatMessage() error("Unrequested outgoing message") end
function nativeClick() clicks=(clicks or 0)+1 end
function makeChat(name)
    local frame=CreateFrame("Frame",name,UIParent)
    CreateFrame("Button",name.."Tab",UIParent)
    frame.Background=frame:CreateTexture(nil,"BACKGROUND")
    frame.editBox=CreateFrame("EditBox",name.."EditBox",frame)
    frame.editBox:SetText("Keep this draft")
    frame:SetScript("OnHyperlinkClick",nativeClick)
    frame.history={}
    function frame:GetNumMessages() return #self.history end
    function frame:GetMessageInfo(i)
        local row=self.history[i]
        if row.failing then error("restricted") end
        return row.message,1,1,1,8,0,0,row.event
    end
    function frame:GetScaledCursorPosition() return 200,cursorY end
    function frame:AddMessage(s) notice=s end
    frame.visibleLines={}
    for i=1,3 do
        local line=frame:CreateFontString(nil,"ARTWORK")
        line.top,line.bottom=100-i*48+48,100-i*48
        frame.visibleLines[i]=line
    end
    return frame
end
CHAT_FRAMES={"ChatFrame1","ChatFrame2","ChatFrame3"}
DEFAULT_CHAT_FRAME=makeChat("ChatFrame1")
makeChat("ChatFrame2")
makeChat("ChatFrame3")
function fire(e,...)
    assert(C.events:IsEventRegistered(e),e)
    C.events:GetScript("OnEvent")(C.events,e,...)
end
