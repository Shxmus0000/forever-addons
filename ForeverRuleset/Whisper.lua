local _, R = ...
local public = R.public
local cache = {}

local function inBattleground()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    return public(inside) == true and public(kind) == "pvp"
end

local function isTeammate(unit)
    if not inBattleground() or not UnitInBattleground or not UnitIsUnit then return false end
    if public(UnitIsUnit(unit, "player")) ~= false then return false end
    local index = public(UnitInBattleground(unit))
    return type(index) == "number" and index > 0
end

local function hoveredTeammate()
    local tip = GameTooltip
    if not tip or (tip.IsForbidden and tip:IsForbidden()) or not tip:IsShown() then return end
    local unit = R.tooltipPlayer(tip)
    if unit and isTeammate(unit) then return unit end
end

local function hoveredGuid()
    local unit = hoveredTeammate()
    if unit and UnitGUID then return public(UnitGUID(unit)) end
end

local function refreshTooltip(guid)
    if hoveredGuid() == guid and GameTooltip.RefreshDataNextUpdate then
        GameTooltip:RefreshDataNextUpdate()
    end
end

function R.recentChat(unit)
    if not isTeammate(unit) then return end
    local guid = UnitGUID and public(UnitGUID(unit))
    local entry = cache[guid]
    if entry and GetTime() < entry.expires then return entry.text end
end

-- Match the client's localized error, including its punctuation, against a full name.
local function missingNamePattern(formatString)
    if type(formatString) ~= "string" then return end
    local prefix, suffix = formatString:gsub("%%1%$s", "%%s"):match("^(.-)%%s(.*)$")
    if prefix then
        return "^" .. prefix:gsub("(%W)", "%%%1") .. "(%S+ %S+)" .. suffix:gsub("(%W)", "%%%1") .. "$"
    end
end
local notFound = missingNamePattern(ERR_CHAT_PLAYER_NOT_FOUND_S)

local function matchesRecipient(unit, name, sent)
    local full = R.characterName(unit)
    if not full then return false end
    if full:lower() == name:lower() then return true end
    -- An outgoing chat echo can include the transport's realm suffix. An error
    -- for a mistyped or realm-suffixed address must not discredit the bare name.
    if sent and GetUnitName and name:sub(1, #full + 1) == full .. "-" then
        local ok, formatted = pcall(GetUnitName, unit, true)
        return ok and public(formatted) == name
    end
    return false
end

local function recordChatResult(name, sent)
    if type(name) ~= "string" or not name:match("^%S+ %S+$") or not inBattleground() or not UnitGUID then return end
    local unit = hoveredTeammate()
    if not unit or not matchesRecipient(unit, name, sent) then
        -- The player may have moved the mouse or sent the whisper from a chat window.
        unit = nil
        local category = LE_PARTY_CATEGORY_INSTANCE
        local count = GetNumGroupMembers and public(GetNumGroupMembers(category))
        if type(count) ~= "number" then return end
        local prefix = IsInRaid and public(IsInRaid(category)) and "raid" or "party"
        for i = 1, math.min(count, 40) do
            local member = prefix .. i
            if matchesRecipient(member, name, sent) and isTeammate(member) then
                unit = member
                break
            end
        end
    end
    local guid = unit and public(UnitGUID(unit))
    if type(guid) ~= "string" or guid == "" then return end
    local entry = {text = sent and "Whisper sent" or "Player not found", expires = GetTime() + 60}
    cache[guid] = entry
    refreshTooltip(guid)
    if C_Timer and C_Timer.After then
        C_Timer.After(60, function()
            if cache[guid] == entry then
                cache[guid] = nil
                refreshTooltip(guid)
            end
        end)
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
frame:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_SYSTEM" then
        local message = public(...)
        if notFound and type(message) == "string" then recordChatResult(message:match(notFound), false) end
    elseif event == "CHAT_MSG_WHISPER_INFORM" then
        recordChatResult(public(select(2, ...)), true)
    else
        cache = {}
    end
end)
