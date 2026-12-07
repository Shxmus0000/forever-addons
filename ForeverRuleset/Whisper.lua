local _, R = ...
local public = R.public
local cache = {}
local queuedGuid, hoverTimer
local timeout, cacheSeconds = 5, 20

local function isTeammate(unit)
    if not IsInInstance or not UnitInBattleground or not UnitIsUnit then return false end
    local inside, kind = IsInInstance()
    if public(inside) ~= true or public(kind) ~= "pvp" or public(UnitIsUnit(unit, "player")) ~= false then return false end
    local index = public(UnitInBattleground(unit))
    return type(index) == "number" and index > 0
end

local function hoveredGuid()
    local tip = GameTooltip
    if not tip or (tip.IsForbidden and tip:IsForbidden()) or not tip:IsShown() then return end
    local unit = R.tooltipPlayer(tip)
    if unit and isTeammate(unit) then return public(UnitGUID(unit)) end
end

local function finish(guid, entry, text)
    if entry ~= cache[guid] or entry.text then return end
    entry.text = text
    entry.expires = GetTime() + cacheSeconds
    if hoveredGuid() == guid and GameTooltip.RefreshDataNextUpdate then
        GameTooltip:RefreshDataNextUpdate()
    end
end

local function request(guid)
    if queuedGuid ~= guid then return end
    queuedGuid, hoverTimer = nil, nil
    if hoveredGuid() ~= guid then return end
    local now = GetTime()
    for id, entry in pairs(cache) do
        if entry.text and entry.expires <= now then cache[id] = nil end
    end
    local entry = {expires = now + timeout}
    cache[guid] = entry
    local ok = pcall(C_ChatInfo.RequestCanLocalWhisperTarget, guid)
    if not ok then finish(guid, entry, "Unknown"); return end
    C_Timer.After(timeout, function() finish(guid, entry, "Unknown") end)
end

function R.whisperStatus(unit)
    if not isTeammate(unit) then return end
    if C_SocialRestrictions and C_SocialRestrictions.CanSendChat then
        local allowed = public(C_SocialRestrictions.CanSendChat())
        if allowed == false then return "Unavailable (chat restricted)" end
        if allowed ~= true then return "Unknown" end
    end
    local guid = UnitGUID and public(UnitGUID(unit))
    if type(guid) ~= "string" or guid == "" then return "Unknown" end
    if not (C_ChatInfo and C_ChatInfo.RequestCanLocalWhisperTarget and Enum and Enum.ChatWhisperTargetStatus
        and C_Timer and C_Timer.NewTimer and C_Timer.After) then return "Unknown" end
    local entry = cache[guid]
    if entry and (not entry.text or entry.expires > GetTime()) then return entry.text or "Checking…" end
    if queuedGuid ~= guid then
        if hoverTimer then hoverTimer:Cancel() end
        queuedGuid = guid
        hoverTimer = C_Timer.NewTimer(0.4, function() request(guid) end)
    end
    return "Checking…"
end

local function response(guid, status)
    guid, status = public(guid), public(status)
    local entry = cache[guid]
    if not entry or entry.text then return end
    local values = Enum.ChatWhisperTargetStatus
    local text = "Unknown"
    if status ~= nil and GetTime() < entry.expires then
        if status == values.CanWhisper or status == values.CanWhisperGuild then text = "Available"
        elseif status == values.Offline then text = "Unavailable (offline)"
        elseif status == values.WrongFaction then text = "Unavailable (wrong faction)" end
    end
    finish(guid, entry, text)
end

local frame = CreateFrame("Frame")
if C_ChatInfo and C_ChatInfo.RequestCanLocalWhisperTarget then
    frame:RegisterEvent("CAN_LOCAL_WHISPER_TARGET_RESPONSE")
end
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "CAN_LOCAL_WHISPER_TARGET_RESPONSE" then
        response(...)
    else
        if hoverTimer then hoverTimer:Cancel() end
        queuedGuid, hoverTimer = nil, nil
        cache = {}
    end
end)
