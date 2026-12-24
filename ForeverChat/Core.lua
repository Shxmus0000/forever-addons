local addon,C=...
local events=CreateFrame("Frame")
C.events=events

function C.notice(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffdfb66bForever Chat|r  "..msg)
    end
end

local function init()
    if C.db then return end
    if type(ForeverChatDB)~="table" then ForeverChatDB={} end
    local db=ForeverChatDB
    C.db=db
    if not C.colours[db.accent] then db.accent=1 end
    if db.opacity~=.42 and db.opacity~=.7 and db.opacity~=.94 then db.opacity=.7 end
    C.previous=db.reloadPins
    db.reloadPins=nil
    C.attach()
    if hooksecurefunc and FCF_OpenTemporaryWindow then hooksecurefunc("FCF_OpenTemporaryWindow",C.attach) end
    if EventRegistry then
        EventRegistry:RegisterCallback("EditMode.Enter",C.updateControls,C)
        EventRegistry:RegisterCallback("EditMode.Exit",C.updateControls,C)
    end
    C.launcher=C.SuiteUI.launcher({
        title="Forever Chat",icon=C.SuiteUI.logo,x=-.9063,y=-.4226,
        settings=function() return db end,target="Search chat",click=function() C.toggle("history") end,
        rightTarget="Pinned professions",rightClick=function() C.toggle("pins") end,
    })
    SLASH_FOREVERCHAT1="/fchat"
    SLASH_FOREVERCHAT2="/foreverchat"
    SlashCmdList.FOREVERCHAT=function(s)
        local mode=(s or ""):lower():match("^%s*(%a+)")
        if mode=="pins" or mode=="links" or mode=="mentions" then C.show(mode)
        else C.toggle("history") end
    end
end

events:SetScript("OnEvent",function(_,e,first,reload)
    if e=="PLAYER_LOGIN" then init(); return end
    if not C.db then return end
    if e=="PLAYER_LOGOUT" then
        -- A UI reload uses logout too. Only an explicitly confirmed reload
        -- may recover selected links. A fresh login always discards them.
        if not (IsLoggingOut and IsLoggingOut()) then C.db.reloadPins=C.pins end
        C.pins={}
    elseif e=="PLAYER_ENTERING_WORLD" then
        if reload and not first then C.restorePins(C.previous) end
        C.previous=nil
        C.attach()
    elseif e=="MODIFIER_STATE_CHANGED" then C.updateControls()
    else C.attach() end
end)
for _,e in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_LOGOUT","UPDATE_CHAT_WINDOWS",
    "PLAYER_REGEN_ENABLED","MODIFIER_STATE_CHANGED"}) do events:RegisterEvent(e) end
