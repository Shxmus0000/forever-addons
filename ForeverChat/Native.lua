local _, C=...
local UI=C.SuiteUI
C.overlays={}

function C.activeChat()
    return SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME or ChatFrame1
end

-- A visible FontString can have several wrapped lines. Its backing entry is
-- the exact whole message, even after scrolling or two identical posts.
local function underCursor(chat)
    local lines=C.readable(chat.visibleLines)
    if not lines or not chat.GetScaledCursorPosition then return end
    local _,y=chat:GetScaledCursorPosition()
    if type(C.readable(y))~="number" then return end
    for _,line in ipairs(lines) do
        if line:IsShown() then
            local top,bottom=C.readable(line:GetTop()),C.readable(line:GetBottom())
            if top and bottom and y<=top and y>bottom then
                local info=C.readable(line.messageInfo)
                if not info then return end
                -- Extra values are infoID, accessID, typeID, event and event arguments.
                local extra=C.readable(info.extraData)
                return C.parse(info.message,extra and extra[4],extra and extra[5])
            end
        end
    end
end

local function copyLine(chat)
    if not IsControlKeyDown() or not chat:IsVisible() then return end
    local ok,entry=pcall(underCursor,chat)
    if ok and entry then C.copy(entry)
    else C.notice("No readable message here. Try another line or open /fchat.") end
end

local function attach(chat,name)
    if not chat or C.overlays[chat] or chat==ChatFrame2 or chat.isCombatLog or not chat.GetMessageInfo then return end
    if chat.IsForbidden and chat:IsForbidden() then return end
    C.skin(chat,name)
    -- Chat frames may be click-through. Accept only Ctrl + left click on the
    -- text area, without replacing OnHyperlinkClick or the native edit box.
    local cover=CreateFrame("Button",nil,chat)
    cover:Hide()
    cover:SetPoint("TOPLEFT")
    cover:SetPoint("BOTTOMRIGHT",-12,0)
    cover:SetFrameLevel(chat:GetFrameLevel()+7)
    cover:RegisterForClicks("LeftButtonDown")
    if cover.SetPassThroughButtons then cover:SetPassThroughButtons("RightButton","MiddleButton","Button4","Button5") end
    cover:SetScript("OnClick",function(_,button)
        if button=="LeftButton" then copyLine(chat) end
    end)
    local tools=CreateFrame("Frame",nil,chat)
    tools:SetPoint("TOPLEFT",chat,"TOPRIGHT",18,2)
    tools:SetSize(55,48)
    local find=C.button(tools,"Find",55,22,function() C.show("history",chat) end)
    find:SetPoint("TOPLEFT")
    local pins=C.button(tools,"Pins",55,22,function() C.show("pins",chat) end)
    pins:SetPoint("BOTTOMLEFT")
    local function explain(self)
        local tip=UI.beginTooltip(self)
        if not tip then return end
        UI.tooltipTitle(tip,"Forever Chat",UI.logo)
        UI.tooltipBody(tip,"Ctrl-click a message to copy it or pin a profession.")
        UI.tooltipBody(tip,"Find searches this tab. Pins opens saved professions.","muted")
        tip:Show()
    end
    for _,b in ipairs({find,pins}) do
        b:SetScript("OnEnter",explain)
        b:SetScript("OnLeave",UI.hideTooltip)
    end
    C.overlays[chat]={cover=cover,tools=tools,pins=pins,find=find}
end

function C.updateControls()
    local count=0
    for _ in pairs(C.pins) do count=count+1 end
    local ctrl=IsControlKeyDown and IsControlKeyDown() and not IsShiftKeyDown() and not IsAltKeyDown()
    local editing=EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive and EditModeManagerFrame:IsEditModeActive()
    for _,ui in pairs(C.overlays) do
        ui.cover:SetShown(not editing and ctrl==true)
        ui.tools:SetShown(not editing and C.db.tools~=false)
        ui.pins.caption:SetText(count>0 and ("Pins "..count) or "Pins")
        ui.pins.mark:SetShown(count>0)
    end
end

function C.attach()
    if InCombatLockdown and InCombatLockdown() then return end
    for _,name in ipairs(CHAT_FRAMES or {}) do
        if type(name)=="string" then attach(_G[name],name) end
    end
    for i=1,(NUM_CHAT_WINDOWS or 10) do
        local name="ChatFrame"..i
        attach(_G[name],name)
    end
    C.updateControls()
end
