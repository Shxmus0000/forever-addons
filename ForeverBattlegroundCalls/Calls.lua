local _, B = ...
local UI = B.SuiteUI
local objectives = {
    [529] = {"Stables", "Blacksmith", "Lumber Mill", "Gold Mine", "Farm"},
    [489] = {"Alliance flag room", "Horde flag room", "Midfield", "Tunnel", "Ramp"},
    [30] = {"Stonehearth", "Icewing", "Dun Baldar", "Snowfall", "Iceblood", "Tower Point", "Frostwolf"},
}
local counts = {"1", "2", "3", "4", "5", "6+"}
local panel, status, launcher, current, selected, sites
local inBattleground, leavingWorld
local siteButtons, callButtons = {}, {}

local function public(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function battleground()
    local instanceType
    if IsInInstance then
        local _, kind = IsInInstance()
        instanceType = public(kind)
    end
    local pvp = C_PvP and C_PvP.IsBattleground and public(C_PvP.IsBattleground())
    if not pvp and instanceType and instanceType ~= "pvp" then return false end
    if GetInstanceInfo then
        local _, kind, _, _, _, _, _, id = GetInstanceInfo()
        if public(kind) == "pvp" then return true, public(id) end
    end
    -- The client can report battleground presence before it supplies the map details.
    return pvp or instanceType == "pvp"
end

local function siteList(map)
    local list = {}
    for _, label in ipairs(objectives[map] or {}) do list[#list+1] = label end
    local here = GetSubZoneText and public(GetSubZoneText())
    if type(here) == "string" and here:find("%S") and not here:find("[|/%c]") then
        for _, site in ipairs(list) do if site == here then return list end end
        list[#list + 1] = here
    end
    return list
end

local function refresh()
    if not panel then return end
    sites = inBattleground and siteList(current) or {}
    local valid
    for _, site in ipairs(sites) do if selected == site then valid = true end end
    if not valid then selected = nil end
    for i, button in ipairs(siteButtons) do
        button:SetShown(sites[i] ~= nil)
        if sites[i] then
            button:SetText(sites[i])
            UI.selectButton(button, selected == sites[i])
        end
    end
    for _, button in ipairs(callButtons) do button:SetEnabled(selected ~= nil) end
    if selected then status:SetText(selected .. "  ·  Choose a call")
    elseif not inBattleground then status:SetText("Enter a battleground to prepare a call.")
    elseif #sites == 0 then status:SetText("Move into a named area to call it.")
    else status:SetText("Choose the location you are calling.") end
end

local function hasDraft(box)
    if not box then return false end
    -- OpenChat may have queued a draft that GetText won't see until the next frame.
    return box.setText == 1 or public(box:GetText()) ~= ""
end

local function prepare(count)
    local inside, map = battleground()
    if not selected or not inBattleground or not inside or (map and map ~= current) then refresh(); return end
    local location = selected
    refresh()
    if selected ~= location then return end
    if not IsInGroup or public(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) ~= true then
        status:SetText("Battleground chat is unavailable.")
        return
    end
    local chat = ChatFrameUtil
    if not chat or not chat.ChooseBoxForSend or not chat.OpenChat or not chat.GetActiveWindow then
        status:SetText("The chat editor is unavailable.")
        return
    end
    if C_SocialRestrictions and C_SocialRestrictions.CanSendChat and
        public(C_SocialRestrictions.CanSendChat()) ~= true then
        status:SetText("Chat is restricted.")
        return
    end
    local box = chat.ChooseBoxForSend(DEFAULT_CHAT_FRAME)
    if not box then status:SetText("The chat editor is unavailable."); return end
    if hasDraft(chat.GetActiveWindow()) or hasDraft(box) then
        status:SetText("Finish or cancel your current chat draft first.")
        return
    end
    -- Passing "" queues a clear on the next frame, erasing the call we insert below.
    chat.OpenChat(nil, DEFAULT_CHAT_FRAME)
    if chat.GetActiveWindow() ~= box then status:SetText("Select a regular chat window."); return end
    box:SetChatType("INSTANCE_CHAT")
    box:UpdateHeader()
    if box:GetChatType() ~= "INSTANCE_CHAT" then status:SetText("Battleground chat is unavailable."); return end
    local message = location .. (count and (" - " .. count .. " incoming") or " - Clear")
    box:SetText(message)
    box:SetCursorPosition(#message)
    status:SetText("Press Enter to send, or Escape to cancel.")
end

local function button(width, x, y, text, click)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(width, 23)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", click)
    return b
end

local function createPanel()
    panel = CreateFrame("Frame", "ForeverBattlegroundCallsFrame", UIParent, "BackdropTemplate")
    panel:Hide()
    panel:SetSize(348, 198)
    panel:SetPoint("RIGHT", UIParent, "RIGHT", -45, 25)
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    UI.surface(panel)
    UI.heading(panel, "Battleground Calls", UI.logo, 32)
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -3)
    close:SetScript("OnClick", function() panel:Hide() end)
    for i = 1, 8 do
        local index = i
        siteButtons[i] = button(106, 12 + (i-1)%3 * 109, -40 - math.floor((i-1)/3)*25, "", function()
            selected = sites[index]
            refresh()
        end)
    end
    local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 14, -119)
    label:SetText("Incoming")
    for i, value in ipairs(counts) do
        local count = value
        callButtons[i] = button(40, 12+(i-1)*44, -137, count, function() prepare(count) end)
    end
    callButtons[#counts + 1] = button(56, 280, -137, "Clear", function() prepare(nil) end)
    status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", 14, -171)
    status:SetPoint("RIGHT", panel, "RIGHT", -10, 0)
    status:SetJustifyH("LEFT")
    UISpecialFrames[#UISpecialFrames+1] = "ForeverBattlegroundCallsFrame"
end

local function toggle()
    if not panel then createPanel() end
    refresh()
    panel:SetShown(not panel:IsShown())
end

local function syncBattleground()
    local inside, map
    if not leavingWorld then inside, map = battleground() end
    if inside then
        if not inBattleground or (map and current and map ~= current) then
            selected = nil
            if not panel then createPanel() end
            panel:Show()
        end
        current = map or current
    elseif inBattleground then
        current, selected = nil, nil
        panel:Hide()
    end
    inBattleground = inside
    if panel and panel:IsShown() then refresh() end
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD",
    "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE",
    "UPDATE_BATTLEFIELD_STATUS", "PVP_MATCH_STATE_CHANGED",
}) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        if type(ForeverBattlegroundCallsDB) ~= "table" then ForeverBattlegroundCallsDB = {} end
        launcher = launcher or UI.launcher({title="Forever Battleground Calls", icon=UI.logo, x=.1045, y=.9945,
            settings=function() return ForeverBattlegroundCallsDB end,
            target="Battleground calls", rightTarget="Battleground calls", click=toggle, rightClick=toggle})
        SLASH_FOREVERBATTLEGROUNDCALLS1 = "/fbcalls"
        SlashCmdList.FOREVERBATTLEGROUNDCALLS = toggle
    elseif event == "PLAYER_LEAVING_WORLD" then
        leavingWorld = true
    elseif event == "PLAYER_ENTERING_WORLD" then
        leavingWorld = false
        -- Recheck once after zoning in case the first event still has the old instance data.
        C_Timer.After(1, syncBattleground)
    end
    syncBattleground()
end)
