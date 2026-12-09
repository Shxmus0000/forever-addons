local _, R = ...
local prefix = "ForeverRuleset1"
local labels = {normal = "Normal", pvp = "PvP", rp = "RP", rppvp = "RP-PvP", hardcore = "Hardcore"}
R.labels = labels
local db, registered, pending, enteredWorld, announcedRoster
local askPeers = false
local lastSend = -math.huge
local ttl, cap = 30 * 86400, 512

function R.public(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local public = R.public

local function characterName(unit)
    -- On Forever these two returns are the character's first name and surname.
    if not UnitNameUnmodified then return end
    local first, surname = UnitNameUnmodified(unit)
    first, surname = public(first), public(surname)
    if type(first) ~= "string" or first == "" then return end
    if first:match("^%S+ %S+$") then return first end
    if type(surname) ~= "string" or surname == "" then return end
    return first .. " " .. surname
end
R.characterName = characterName

local function openWorld()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    return public(inside) == false and public(kind) == "none"
end

local function detectHome()
    local api, flags = C_GameRules, Enum and Enum.GameRule
    if not api or not api.IsGameRuleActive or not flags then return end
    local function check(flag)
        if flag ~= nil then return public(api.IsGameRuleActive(flag)) end
    end
    local hc, rp, pvp = check(flags.HardcoreRuleset), check(flags.RPRuleset), check(flags.PvPRuleset)
    if hc == true then return "hardcore" end
    if hc ~= false or type(rp) ~= "boolean" or type(pvp) ~= "boolean" then return end
    if rp and pvp then return "rppvp" end
    if rp then return "rp" end
    if pvp then return "pvp" end
    return "normal"
end

local strength = {world = 1, peer = 2, group = 3, presence = 3}
local function remember(entries, name, rule, source)
    if not name or not labels[rule] then return end
    local now = time()
    local previous = entries[name]
    if previous and previous.at + ttl >= now then
        if strength[previous.source] > strength[source] then return end
        if previous.rule == rule and previous.source == source and previous.at + 300 > now then return end
    end
    if not previous then
        local count, oldest, oldestTime = 0, nil, math.huge
        for key, entry in pairs(entries) do
            count = count + 1
            if entry.at < oldestTime then oldest, oldestTime = key, entry.at end
        end
        if count >= cap then entries[oldest] = nil end
    end
    entries[name] = {rule = rule, at = now, source = source}
end

function R.home()
    return db and (db.override or db.home)
end

local function forgetInferences()
    db.guilds = {}
    for name, entry in pairs(db.known) do
        if entry.source ~= "peer" and entry.source ~= "presence" then db.known[name] = nil end
    end
end

local function roster(visitor)
    if not GetNumGroupMembers then return end
    local raid = IsInRaid and public(IsInRaid())
    local count = public(GetNumGroupMembers()) or 0
    for i = 1, math.min(raid and count or count - 1, 40) do
        local unit = (raid and "raid" or "party") .. i
        local name = characterName(unit)
        if name then visitor(unit, name) end
    end
end

local function homeParty()
    return openWorld() and IsInGroup and LE_PARTY_CATEGORY_HOME and LE_PARTY_CATEGORY_INSTANCE
        and public(IsInGroup(LE_PARTY_CATEGORY_HOME)) == true and public(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) == false
end

local function collectGroup()
    local home = R.home()
    if home and homeParty() then
        roster(function(_, name) remember(db.known, name, home, "group") end)
    end
end

local function unitGuild(unit)
    if not GetGuildInfo then return end
    local ok, guild = pcall(GetGuildInfo, unit)
    guild = public(guild)
    if ok and type(guild) == "string" and guild ~= "" and guild ~= UNKNOWN then return guild end
end

local function phase(unit)
    if not UnitPhaseReason then return false end
    local ok, reason = pcall(UnitPhaseReason, unit)
    if not ok or (issecretvalue and issecretvalue(reason)) then return false end
    return true, reason
end

local function recordSighting(unit, name, home, phaseReadable, reason)
    if not home or reason ~= nil or not openWorld() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if UnitPhaseReason and not phaseReadable then return end
    if phaseReadable and UnitIsVisible then
        if public(UnitIsVisible(unit)) ~= true then return end
    else
        -- Older API combinations can still establish a friendly sighting at trade range.
        if not UnitCanCooperate or public(UnitCanCooperate("player", unit)) ~= true then return end
        if not CheckInteractDistance or public(CheckInteractDistance(unit, 2)) ~= true then return end
    end
    remember(db.known, name, home, "world")
    remember(db.guilds, unitGuild(unit), home, "world")
    return true
end

local function observeNearby(unit)
    unit = public(unit)
    if not unit or not UnitIsPlayer or public(UnitIsPlayer(unit)) ~= true then return end
    local name = characterName(unit)
    if name then recordSighting(unit, name, R.home(), phase(unit)) end
end

local presenceRules = {normal = "normal", pve = "normal", pvp = "pvp", rp = "rp", roleplay = "rp",
    roleplaying = "rp", rppvp = "rppvp", roleplaypvp = "rppvp", roleplayingpvp = "rppvp", hardcore = "hardcore"}

local function friendRuleset(guid)
    if not guid or not C_BattleNet or not C_BattleNet.GetGameAccountInfoByGUID then return end
    local ok, info = pcall(C_BattleNet.GetGameAccountInfoByGUID, guid)
    info = public(info)
    if not ok or type(info) ~= "table" or (canaccesstable and not canaccesstable(info)) then return end
    if public(info.clientProgram) ~= "WoW" or public(info.isOnline) ~= true then return end
    local project = public(info.wowProjectID)
    if project and project ~= 0 and project ~= WOW_PROJECT_ID then return end
    local accountGuid = info.playerGuid
    if issecretvalue and issecretvalue(accountGuid) then return end
    if accountGuid and accountGuid ~= guid then return end
    local status = public(info.richPresence)
    if type(status) ~= "string" then return end
    -- Battle.net formats Forever status as product, ruleset, and an optional zone.
    status = status:gsub(" · ", " - ")
    local product, details = status:match("^(.-) %- (.+)$")
    if product ~= "Forever" and product ~= "WoW: Forever" and product ~= "World of Warcraft: Forever" then return end
    local label = details:match("^(.-) %- ") or details
    return presenceRules[label:lower():gsub("[%s%-]", ""):gsub("‑", "")]
end

function R.forUnit(unit)
    if not db then return end
    local home = R.home()
    if UnitIsUnit and public(UnitIsUnit(unit, "player")) == true then return home, "self" end
    local name = characterName(unit)
    local phaseReadable, reason = phase(unit)
    local mismatch = Enum and Enum.PhaseReason and Enum.PhaseReason.RuleSet
    local different = mismatch ~= nil and reason == mismatch
    local guid = UnitGUID and public(UnitGUID(unit))
    local friend = friendRuleset(guid)
    if different then
        local guild = unitGuild(unit)
        if guild then db.guilds[guild] = nil end
        if not friend or friend == home then
            local previous = db.known[name]
            if not friend and previous and home and previous.rule ~= home and previous.at + ttl >= time() then
                return previous.rule, previous.source
            end
            if name then db.known[name] = nil end
            return nil, "mismatch"
        end
    end
    if friend then
        remember(db.known, name, friend, "presence")
        return friend, "presence"
    end
    local relation
    if UnitIsInMyGuild and public(UnitIsInMyGuild(unit)) == true then
        relation = "guild"
    elseif guid and LE_PARTY_CATEGORY_HOME and C_PartyInfo and C_PartyInfo.IsGUIDInGroup
        and public(C_PartyInfo.IsGUIDInGroup(guid, LE_PARTY_CATEGORY_HOME)) == true then
        relation = "premade"
    end
    if relation and home then
        remember(db.known, name, home, "group")
        return home, relation
    end
    if not name and not guid then return nil, relation end
    local seen = recordSighting(unit, name, home, phaseReadable, reason)
    local entry = db.known[name]
    if entry and entry.at + ttl >= time() then return entry.rule, entry.source end
    if seen then return home, "world" end
    if relation then return nil, relation end
    local guildEntry = db.guilds[unitGuild(unit)]
    if guildEntry and guildEntry.at + ttl >= time() then return guildEntry.rule, "seenGuild" end
end

local function channel()
    if not registered or not IsInGroup or not C_ChatInfo.SendAddonMessage then return end
    if C_ChatInfo.InChatMessagingLockdown and public(C_ChatInfo.InChatMessagingLockdown()) ~= false then return end
    if LE_PARTY_CATEGORY_INSTANCE and public(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) == true then return "INSTANCE_CHAT" end
    if public(IsInGroup()) == true then return IsInRaid and public(IsInRaid()) and "RAID" or "PARTY" end
end

local function rosterKey(dest, rule)
    local members = {}
    roster(function(_, name) members[#members + 1] = name end)
    table.sort(members)
    return dest .. ":" .. rule .. ":" .. table.concat(members, "/")
end

local function announce()
    pending = nil
    local dest, rule = channel(), R.home()
    if not dest or (not rule and not askPeers) then return end
    lastSend = GetTime()
    local message = askPeers and ("?" .. (rule or "")) or rule
    askPeers = false
    local result = C_ChatInfo.SendAddonMessage(prefix, message, dest)
    local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success
    if result == nil or result == true or result == success then announcedRoster = rosterKey(dest, rule or "") end
end

local function schedule(reply)
    local dest, rule = channel(), R.home()
    if not dest or (not rule and not askPeers) then announcedRoster = nil; return end
    if pending or not C_Timer or not C_Timer.After then return end
    if not reply and not askPeers and announcedRoster == rosterKey(dest, rule) then return end
    pending = true
    C_Timer.After(math.max(1, lastSend + 12 - GetTime()), announce)
end

local function receive(tag, msg, distribution, sender)
    tag, msg, distribution, sender = public(tag), public(msg), public(distribution), public(sender)
    if tag ~= prefix or type(msg) ~= "string" or type(sender) ~= "string" or not distribution or distribution ~= channel() then return end
    local request = msg:sub(1, 1) == "?"
    if request then msg = msg:sub(2) end
    if not labels[msg] and not (request and msg == "") then return end
    -- Validate the game-supplied sender against a full two-part roster name.
    -- Accept the transport's optional realm suffix only after a complete name.
    roster(function(unit, name)
        local formatted
        if sender ~= name and GetUnitName then
            local ok, value = pcall(GetUnitName, unit, true)
            if ok then formatted = public(value) end
        end
        if (sender == name or (type(formatted) == "string" and formatted:sub(1, #name + 1) == name .. "-" and sender == formatted))
            and (not UnitIsUnit or public(UnitIsUnit(unit, "player")) == false) then
            remember(db.known, name, msg, "peer")
            if request then schedule(true) end
        end
    end)
end

local function init()
    if type(ForeverRulesetDB) ~= "table" then ForeverRulesetDB = {} end
    db = ForeverRulesetDB
    if not labels[db.home] then db.home = nil end
    if not labels[db.override] then db.override = nil end
    local now = time()
    for _, key in ipairs({"known", "guilds"}) do
        if type(db[key]) ~= "table" then db[key] = {} end
        for name, entry in pairs(db[key]) do
            if type(name) ~= "string" or type(entry) ~= "table" or not labels[entry.rule]
                or not strength[entry.source] or (key == "guilds" and entry.source ~= "world")
                or type(entry.at) ~= "number" or entry.at > now or entry.at + ttl < now then db[key][name] = nil end
        end
    end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(prefix)
        registered = not C_ChatInfo.IsAddonMessagePrefixRegistered or C_ChatInfo.IsAddonMessagePrefixRegistered(prefix)
    end
end

local frame = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED",
    "CHAT_MSG_ADDON", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED"}) do
    frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then init(); return end
    if not db then return end
    if event == "PLAYER_ENTERING_WORLD" then enteredWorld, askPeers = true, true end
    if not enteredWorld then return end
    if event == "CHAT_MSG_ADDON" then receive(...); return end
    if event == "UPDATE_MOUSEOVER_UNIT" then observeNearby("mouseover"); return end
    if event == "NAME_PLATE_UNIT_ADDED" then observeNearby(...); return end
    if event ~= "PLAYER_REGEN_ENABLED" then
        if openWorld() then
            local rule = detectHome()
            if rule and rule ~= db.home then
                db.home = rule
                if not db.override then forgetInferences() end
            end
        end
        collectGroup()
    end
    schedule()
end)

SLASH_FOREVERRULESET1 = "/frules"
SlashCmdList.FOREVERRULESET = function(input)
    if not db then return end
    local key = (input or ""):lower():gsub("[%s%-]", "")
    if labels[key] or key == "auto" then
        local old = R.home()
        db.override = labels[key] and key or nil
        if old ~= R.home() then forgetInferences() end
        collectGroup()
        schedule()
    end
    print("Forever Ruleset: " .. (labels[R.home()] or "Unknown") .. (db.override and " (set by you)." or " (automatic).")
        .. " /frules normal, pvp, rp, rp-pvp, hardcore or auto.")
end
