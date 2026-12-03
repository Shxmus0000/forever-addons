local _, Meter = ...

-- The client orders the entries and owns fight boundaries, pet attribution and rates.
Meter.metrics = {
    {"DamageDone", "Damage done"}, {"Dps", "Damage per second"},
    {"HealingDone", "Healing done"}, {"Hps", "Healing per second"},
    {"Absorbs", "Absorbs"}, {"DamageTaken", "Damage taken"},
    {"AvoidableDamageTaken", "Avoidable damage"}, {"EnemyDamageTaken", "Enemy damage taken"},
    {"Interrupts", "Interrupts"}, {"Dispels", "Dispels"}, {"Deaths", "Deaths"},
}
Meter.labels = {}
for _, entry in ipairs(Meter.metrics) do Meter.labels[entry[1]] = entry[2] end
local extra = {}
for key, value in pairs(Enum and Enum.DamageMeterType or {}) do
    if type(key) == "string" and type(value) == "number" and key ~= "NumValues" and not Meter.labels[key] then
        extra[#extra + 1] = key
    end
end
table.sort(extra)
for _, key in ipairs(extra) do
    Meter.labels[key] = key:gsub("(%l)(%u)", "%1 %2")
    Meter.metrics[#Meter.metrics + 1] = {key, Meter.labels[key]}
end

local function secret(value)
    return issecretvalue and issecretvalue(value)
end

local function readableTable(value)
    return not secret(value) and type(value) == "table" and (not canaccesstable or canaccesstable(value))
end

local function public(value)
    if not secret(value) then return value end
    return nil
end

function Meter.metricValue(key)
    return Enum and Enum.DamageMeterType and Enum.DamageMeterType[key]
end

function Meter.available()
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionFromType or
        not (Enum and Enum.DamageMeterSessionType) then
        return false, "This client does not provide the damage meter."
    end
    if C_DamageMeter.IsDamageMeterAvailable then
        local available, reason = C_DamageMeter.IsDamageMeterAvailable()
        if not available then
            reason = public(reason)
            return false, reason and reason ~= "" and reason or "Damage meter unavailable here."
        end
    end
    return true
end

function Meter.duration(value)
    value = public(value)
    if type(value) ~= "number" or value < 0 then return nil end
    return ("%d:%02d"):format(math.floor(value / 60), math.floor(value % 60))
end

function Meter.fights()
    local choices = {{key = "Current", label = "Current fight"}, {key = "Overall", label = "Overall"}}
    if Meter.awaitingReset or not Meter.available() then return choices end
    local sessions = C_DamageMeter.GetAvailableCombatSessions()
    if not readableTable(sessions) then return choices end
    for i = #sessions, 1, -1 do
        local session = sessions[i]
        if readableTable(session) and type(public(session.sessionID)) == "number" then
            local id = session.sessionID
            local name = public(session.name)
            local note = Meter.duration(session.durationSeconds)
            choices[#choices + 1] = {
                key = id, label = name and name ~= "" and name or ("Fight " .. id),
                note = note,
            }
        end
    end
    return choices
end

local empty = {}
local roster, scoreboard, myTeam
local battlegroundFights = {}
local currentWasBattleground, allWereBattlegrounds, lastUpdateID
function Meter.inBattleground()
    if C_PvP and C_PvP.IsBattleground and C_PvP.IsBattleground() then return true end
    return IsInInstance and select(2, IsInInstance()) == "pvp"
end

function Meter.updateTeam(event, id)
    if event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
        id = public(id)
        if type(id) == "number" and id > 0 then
            if id ~= lastUpdateID then currentWasBattleground, allWereBattlegrounds, lastUpdateID = nil, nil, id end
            if Meter.inBattleground() then battlegroundFights[id] = true end
        end
    else
        roster, scoreboard, myTeam = nil, nil, nil
        if event == "DAMAGE_METER_RESET" then
            battlegroundFights, currentWasBattleground, allWereBattlegrounds, lastUpdateID = {}, nil, nil, nil
        elseif event == "PLAYER_ENTERING_WORLD" or event == "DAMAGE_METER_CURRENT_SESSION_UPDATED" then
            currentWasBattleground, allWereBattlegrounds = nil, nil
        end
    end
end

local function battlegroundView(view, byID)
    if Meter.inBattleground() then return true end
    if byID then return battlegroundFights[view.fight] end
    if not next(battlegroundFights) then return false end
    if currentWasBattleground == nil then
        local sessions = C_DamageMeter.GetAvailableCombatSessions()
        local last = readableTable(sessions) and sessions[#sessions]
        currentWasBattleground = readableTable(last) and battlegroundFights[public(last.sessionID)] == true or false
        allWereBattlegrounds = currentWasBattleground
        if allWereBattlegrounds then
            for _, fight in ipairs(sessions) do
                if not readableTable(fight) or not battlegroundFights[public(fight.sessionID)] then
                    allWereBattlegrounds = false
                    break
                end
            end
        end
    end
    if view.fight == "Overall" then return allWereBattlegrounds end
    return currentWasBattleground
end

local function friendlyRoster()
    if roster then return roster end
    roster = {}
    if UnitGUID then
        local function add(unit)
            local guid = public(UnitGUID(unit))
            if guid then roster[guid] = true end
        end
        add("player")
        local prefix = IsInRaid and IsInRaid() and "raid" or "party"
        local count = GetNumGroupMembers and GetNumGroupMembers() or 0
        for i = 1, (prefix == "raid" and count or math.max(0, count - 1)) do add(prefix .. i) end
    end
    return roster
end

local function sameScoreboardTeam(guid)
    if not guid or not C_PvP or not C_PvP.GetScoreInfoByPlayerGuid or not Meter.inBattleground() then return false end
    if not scoreboard then
        scoreboard = {}
        local player = UnitGUID and public(UnitGUID("player"))
        local info = player and C_PvP.GetScoreInfoByPlayerGuid(player)
        if readableTable(info) then myTeam = public(info.faction) end
    end
    if type(myTeam) ~= "number" then return false end
    if scoreboard[guid] == nil then
        local info = C_PvP.GetScoreInfoByPlayerGuid(guid)
        scoreboard[guid] = readableTable(info) and public(info.faction) == myTeam or false
    end
    return scoreboard[guid]
end

local function visibleSource(source, strict)
    local types = Enum.DamageMeterSourceDisplayType
    local team, guid = public(source.sourceDisplayType), public(source.sourceGUID)
    local creature = public(source.sourceCreatureID)
    local nonPlayer = (creature and creature ~= 0) or (guid and not guid:match("^Player%-"))
    if not strict then
        -- Retained battleground players can still appear in Overall after leaving the instance.
        return nonPlayer or not (types and team == types.Enemy)
    end
    if nonPlayer or (types and team == types.Enemy) then return false end
    if public(source.isLocalPlayer) then return true end
    if types and team == types.Ally then
        return guid ~= nil or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[public(source.classFilename)] ~= nil)
    end
    return guid and Meter.inBattleground() and (friendlyRoster()[guid] or sameScoreboardTeam(guid))
end

local function rankings(data, strict)
    local list = data.combatSources
    if not strict then
        local mixed = false
        for _, entry in ipairs(list) do
            if not readableTable(entry) or not visibleSource(entry, false) then mixed = true; break end
        end
        if not mixed then return list, data end
    end
    local filtered, total, maximum = {}, 0, 0
    for _, entry in ipairs(list) do
        if readableTable(entry) and visibleSource(entry, strict) then
            filtered[#filtered + 1] = entry
            local amount = public(entry.totalAmount)
            if type(amount) == "number" then
                if total then total = total + amount end
                maximum = math.max(maximum, amount)
            else total = nil end
        end
    end
    if not total and #filtered > 0 then maximum = filtered[1].totalAmount end
    return filtered, {totalAmount = total, maxAmount = maximum, durationSeconds = data.durationSeconds}
end

function Meter.read(view)
    local ok, message = Meter.available()
    if not ok then return empty, nil, message end
    if Meter.awaitingReset then return empty, nil, "Waiting for new fight data." end
    local kind = Meter.metricValue(view.metric)
    if not kind then return empty, nil, "This metric is unavailable on this client." end
    local byID = type(view.fight) == "number"
    local key = byID and view.fight or Enum.DamageMeterSessionType[view.fight]
    local strict = battlegroundView(view, byID)
    local data, list
    if not view.actor or strict then
        local read = byID and C_DamageMeter.GetCombatSessionFromID or C_DamageMeter.GetCombatSessionFromType
        data = read(key, kind)
        if not readableTable(data) or not readableTable(data.combatSources) then
            return empty, nil, "Waiting for accessible fight data."
        end
        list, data = rankings(data, strict)
        if view.actor then
            local found = false
            for _, entry in ipairs(list) do
                if (view.actor.guid and public(entry.sourceGUID) == view.actor.guid)
                    or (view.actor.isLocalPlayer and public(entry.isLocalPlayer)) then found = true; break end
            end
            if not found then return empty, nil, "No friendly player breakdown available." end
        end
    end
    if view.actor then
        local read = byID and C_DamageMeter.GetCombatSessionSourceFromID or C_DamageMeter.GetCombatSessionSourceFromType
        data = read(key, kind, view.actor.guid, view.actor.creature)
        if not readableTable(data) or not readableTable(data.combatSpells) then return empty, nil, "Waiting for accessible spell data." end
        list = data.combatSpells
    end
    if #list == 0 and not message then
        if view.actor then message = "No breakdown available for this source."
        elseif C_CVar and not C_CVar.GetCVarBool("damageMeterEnabled") then
            message = "No entries. Enable Damage Meter in WoW Options if tracking is off."
        elseif strict then message = "No friendly players with data for this metric."
        else message = "No entries for this fight and metric." end
    end
    return list, data, message
end

function Meter.actor(source)
    -- A secret identifier is display-only. Never feed one back to an API or match by row index.
    local guid, creature = public(source.sourceGUID), public(source.sourceCreatureID)
    local isLocalPlayer = public(source.isLocalPlayer)
    if not guid and isLocalPlayer and UnitGUID then guid = public(UnitGUID("player")) end
    if not guid and (not creature or creature == 0) then return nil end
    return {guid = guid, creature = creature, name = source.name, isLocalPlayer = isLocalPlayer}
end

function Meter.entryName(view, entry)
    if not view.actor then return entry.name end
    if view.metric == "EnemyDamageTaken" and readableTable(entry.combatSpellDetails) then
        return entry.combatSpellDetails.unitName
    end
    local id = public(entry.spellID)
    if id == 0 then return MELEE_ATTACK or "Melee" end
    if id then
        local name = C_Spell.GetSpellName(id)
        if secret(name) then return name end
        name = name or ("Spell " .. id)
        local unit = readableTable(entry.combatSpellDetails) and public(entry.combatSpellDetails.unitName)
        local pet = public(entry.creatureName)
        local detail = pet and pet ~= "" and pet or unit
        if detail and detail ~= "" then return name .. " (" .. detail .. ")" end
        return name
    end
    return "Unknown spell"
end

local function primary(view, entry)
    if view.metric == "Dps" or view.metric == "Hps" then return entry.amountPerSecond end
    return entry.totalAmount
end

local function compact(value)
    if type(value) ~= "number" then return "—" end
    if value >= 1000000000 then return ("%.2fB"):format(value / 1000000000) end
    if value >= 1000000 then return ("%.2fM"):format(value / 1000000) end
    if value >= 10000 then return ("%.1fk"):format(value / 1000) end
    return ("%.0f"):format(value)
end

function Meter.totalLabel(value, duration)
    value = public(value)
    if type(value) ~= "number" then return nil end
    local text = "Total " .. compact(value)
    duration = public(duration)
    if type(duration) == "number" and duration > 0 then
        return text .. "  (" .. compact(value / duration) .. " DPS)"
    end
    return text
end

local function displayNumber(value)
    if secret(value) then return AbbreviateLargeNumbers(value) end
    return compact(value)
end

function Meter.paintEntry(view, row, entry, data)
    row.label:SetText(Meter.entryName(view, entry))
    if view.metric == "Deaths" then
        row.value:SetText(Meter.duration(entry.deathTimeSeconds) or "")
        row.bar:SetMinMaxValues(0, 1)
        row.bar:SetValue(1)
    else
        local value = primary(view, entry)
        local amount, total = public(entry.totalAmount), public(data.totalAmount)
        if view.metric == "DamageDone" then
            local damage, dps = displayNumber(entry.totalAmount), displayNumber(entry.amountPerSecond)
            if not view.compact and amount and total and total > 0 then
                row.value:SetFormattedText("%s  (%s DPS)  %.0f%%", damage, dps, amount / total * 100)
            elseif view.compact then row.value:SetFormattedText("%s (%s DPS)", damage, dps)
            else row.value:SetFormattedText("%s  (%s DPS)", damage, dps) end
        elseif secret(value) then
            row.value:SetFormattedText("%.0f", value)
        else
            if amount and total and total > 0 then
                row.value:SetFormattedText("%s  %.0f%%", compact(value), amount / total * 100)
            else row.value:SetText(compact(value)) end
        end
        -- Native status bars accept restricted amounts. Use the same total/max units for both ends.
        row.bar:SetMinMaxValues(0, data.maxAmount)
        row.bar:SetValue(entry.totalAmount)
    end
    local class = public(entry.classFilename)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then row.bar:SetStatusBarColor(color.r, color.g, color.b, 0.38)
    else
        local rgb = Meter.colour.bar
        row.bar:SetStatusBarColor(rgb[1], rgb[2], rgb[3], 0.45)
    end
end

function Meter.report(view)
    local list, _, message = Meter.read(view)
    if #list == 0 then return nil, message end
    local heading = Meter.labels[view.metric] .. " | " .. view.fightLabel
    if view.actor then
        local name = public(view.actor.name)
        if not name then return nil, "This report is restricted during this fight." end
        heading = heading .. " | " .. name
    end
    local lines = {heading}
    for i = 1, math.min(5, #list) do
        local entry = list[i]
        if not readableTable(entry) then return nil, "This report is restricted during this fight." end
        local name = public(Meter.entryName(view, entry))
        local value = primary(view, entry)
        if view.metric == "Deaths" then value = entry.deathTimeSeconds end
        if not name or secret(value) then return nil, "This report is restricted during this fight." end
        local amount = compact(value)
        if view.metric == "Deaths" then amount = Meter.duration(value) or "" end
        lines[#lines + 1] = ("%d. %s  %s"):format(i, name, amount)
    end
    return table.concat(lines, "\n")
end

local metricColumns = {
    DamageDone = {"Damage", "DPS"}, Dps = {"Damage", "DPS"},
    HealingDone = {"Healing", "HPS"}, Hps = {"Healing", "HPS"},
    Absorbs = {"Absorbed", "Per sec"}, DamageTaken = {"Taken", "DTPS"},
    AvoidableDamageTaken = {"Taken", "DTPS"}, EnemyDamageTaken = {"Damage", "DPS"},
}

function Meter.columns(metric)
    local columns = metricColumns[metric]
    if columns then return columns[1], columns[2] end
    return Meter.labels[metric] or "Total"
end

function Meter.paintNumber(text, value)
    if secret(value) then text:SetFormattedText("%.0f", value)
    elseif type(value) == "number" then
        local whole = math.floor(value + 0.5)
        text:SetText(BreakUpLargeNumbers and BreakUpLargeNumbers(whole) or tostring(whole))
    else text:SetText("—") end
end

function Meter.shareText(amount, total)
    amount, total = public(amount), public(total)
    if type(amount) == "number" and type(total) == "number" and total > 0 then
        return ("%.0f%%"):format(100 * amount / total)
    end
end

function Meter.paintSpellRate(text, spell, duration)
    local rate = spell.amountPerSecond
    if not secret(rate) and rate == nil then
        local amount, seconds = public(spell.totalAmount), public(duration)
        if type(amount) == "number" and type(seconds) == "number" and seconds > 0 then rate = amount / seconds end
    end
    Meter.paintNumber(text, rate)
end

local spellFields = {
    {"Spell ID", "spellID"}, {"Creature", "creatureName"}, {"Overkill", "overkillAmount"},
    {"Avoidable", "isAvoidable"}, {"Deadly", "isDeadly"},
}
local targetFields = {
    {"Unit", "unitName"}, {"Unit amount", "amount"}, {"Unit class", "unitClassFilename"},
    {"Unit classification", "classification"}, {"Pet", "isPet"}, {"Mob", "isMob"},
}
local function addField(label, value)
    if secret(value) then value = "Restricted"
    elseif value == nil or value == "" then return
    elseif type(value) == "boolean" then value = value and "Yes" or "No"
    else value = tostring(value) end
    GameTooltip:AddDoubleLine(label, value, 0.7, 0.84, 0.85, 1, 1, 1)
end

function Meter.inspectDetail(view, row)
    local entry = row.entry
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(public(Meter.entryName(view, entry)) or "Combat details")
    if view.metric == "Deaths" then
        addField("Time", Meter.duration(entry.deathTimeSeconds))
        if entry.deathRecapID and entry.deathRecapID ~= 0 then GameTooltip:AddLine("Click for death recap.") end
        GameTooltip:Show()
        return
    end
    local amountLabel, rateLabel = Meter.columns(view.metric)
    addField(amountLabel, entry.totalAmount)
    local rate = public(entry.amountPerSecond)
    if rateLabel and type(rate) == "number" then addField(rateLabel, ("%.0f"):format(rate)) end
    for _, field in ipairs(spellFields) do addField(field[1], entry[field[2]]) end
    local target = entry.combatSpellDetails
    if readableTable(target) then
        for _, field in ipairs(targetFields) do addField(field[1], target[field[2]]) end
    end
    addField("Share", Meter.shareText(entry.totalAmount, view.total))
    GameTooltip:Show()
end

local function spellIcon(entry)
    local id = public(entry.spellID)
    if id == 0 then return "Interface\\Icons\\INV_Sword_04" end
    if id and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
end

function Meter.setEntryIcon(texture, view, entry)
    local icon, coords
    if view.actor then
        local target = entry.combatSpellDetails
        if view.metric == "EnemyDamageTaken" and readableTable(target) then icon = target.specIconID end
        if not secret(icon) and (not icon or icon == 0) then icon = spellIcon(entry) end
    else
        icon = entry.specIconID
        if not secret(icon) and (not icon or icon == 0) and CLASS_ICON_TCOORDS then
            coords = CLASS_ICON_TCOORDS[public(entry.classFilename)]
            if coords then icon = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES" end
        end
    end
    if coords then texture:SetTexCoord(unpack(coords)) else texture:SetTexCoord(0, 1, 0, 1) end
    texture:SetWidth((secret(icon) or (icon and icon ~= 0)) and 16 or 1)
    texture:SetTexture(icon)
end

Meter.readableTable = readableTable
Meter.publicValue = public
