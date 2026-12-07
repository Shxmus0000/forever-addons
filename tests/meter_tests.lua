local available, tracking, reads = true, true, 0
local history = {{sessionID = 33, name = "Gnomeregan", durationSeconds = 94},
    {sessionID = 91, name = "Mekgineer Thermaplugg", durationSeconds = 140}}
local participants = {}
for i = 1, 23 do
    participants[i] = {name = "Fighter " .. i, sourceGUID = "Player-" .. i, classFilename = "MAGE",
        totalAmount = (24 - i) * 1000, amountPerSecond = (24 - i) * 10, deathRecapID = 0}
end
local session = {combatSources = participants, maxAmount = 23000, totalAmount = 276000, durationSeconds = 100}
local spells = {combatSpells = {{spellID = 133, totalAmount = 750, amountPerSecond = 75},
    {spellID = 0, totalAmount = 250, amountPerSecond = 25}}, maxAmount = 750, totalAmount = 1000}
local last, sourceReads, recap = {}, 0
local function read(which, key, metric)
    reads = reads + 1
    last = {which, key, metric}
    return session
end
local function source(which, key, metric, guid, creature)
    assert(not issecretvalue(guid) and not issecretvalue(creature))
    last = {which, key, metric, guid, creature}
    sourceReads = sourceReads + 1
    return spells
end
C_DamageMeter = {
    IsDamageMeterAvailable = function() return available, "Meter unavailable in this area." end,
    GetAvailableCombatSessions = function() return history end,
    GetCombatSessionFromType = function(...) return read("type", ...) end,
    GetCombatSessionFromID = function(...) return read("id", ...) end,
    GetCombatSessionSourceFromType = function(...) return source("sourceType", ...) end,
    GetCombatSessionSourceFromID = function(...) return source("sourceID", ...) end,
}
C_CVar = {GetCVarBool = function() return tracking end}
C_Spell.GetSpellName = function(id) assert(id == 133); return "Fireball" end
OpenDeathRecapUI = function(id) recap = id end
RAID_CLASS_COLORS = {MAGE = {r = 0.25, g = 0.78, b = 0.92}}

local checks = 0
local function check(ok, what)
    assert(ok, what)
    checks = checks + 1
end
local function event(name, ...) events.dispatch(nil, name, ...) end
local function tick()
    for _, frame in ipairs(FRAMES) do
        local update = frame.scripts.OnUpdate
        if update then update(frame, 0.2) end
    end
end
local function run(frame, script, ...)
    assert(frame.scripts[script], script)(frame, ...)
end
local function pick(v, key)
    for _, row in ipairs(v.rows) do
        if row:IsShown() and row.item and row.item.key == key then Click(row); return end
    end
    error("missing menu item " .. key)
end

local ns = load_meter(meter_chunks)
event("ADDON_LOADED", "AnotherAddon")
check(#ns.windows == 0, "unrelated addon load")
event("ADDON_LOADED", "ForeverMeter")
local v, second = unpack(ns.windows)
check(ForeverMeterDB.colour == "Amber" and v.title.color[1] == ns.SuiteUI.colors.heading[1], "default matches the suite heading")
Click(v.menu)
pick(v, "colours")
for i, preset in ipairs(ns.presets) do
    local row = v.rows[i]
    check(row.item.key == preset.name and row.icon.color[2] == preset[2], "named swatch for " .. preset.name)
    pick(v, preset.name)
    check(row.item.selected and row.bar.amount == 1 and v.title.color[3] == preset[3]
        and second.title.color[1] == preset[1] and ForeverMeterDB.colour == preset.name, "apply " .. preset.name .. " to both windows")
end
pick(v, "Violet")
Click(v.back)
check(v.page == "options" and v.rows[2].value.text == "Violet", "Back returns to settings with the selected colour")
Click(v.back)
check(v.frame:IsShown() and not second.frame:IsShown(), "first-run visibility")
check(v.capacity == 7 and #v.rows == 7 and v.count == 23, "bounded first paint")
check(v.rows[1].rank.text == "1" and v.rows[1].label.text == "Fighter 1", "client order")
check(v.rows[1].value.text == "23.0k  (230 DPS)  8%" and v.rows[1].bar.amount == 23000, "damage, native DPS and share")
check(v.rows[1].bar.high == 23000 and v.rows[1].bar.barColor[3] == 0.92, "bar scale and class")
check(v.footer.text:find("1:40", 1, true), "fight duration")
check(v.footer.text:find("Total 276.0k  (2760 DPS)", 1, true), "group damage and DPS")
local created, oldReads = #FRAMES, reads
for i = 1, 50 do event("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.DamageDone) end
check(reads == oldReads, "burst coalesced until next refresh")
tick()
check(reads == oldReads + 1 and #FRAMES == created, "one read, zero new frames")
tick()
check(reads == oldReads + 1, "idle meter does no reads")
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.Hps)
tick()
check(reads == oldReads + 1, "unrelated metric ignored")
Click(v.next)
check(v.rows[1].rank.text == "8", "next ranking page")
Click(v.rows[1])
check(last[1] == "sourceType" and last[4] == "Player-8" and v.title.text == "Fighter 8", "select by GUID")
check(v.rows[1].label.text == "Fireball" and v.rows[2].label.text == "Melee", "spell labels")
check(v.rows[1].value.text == "750  (75 DPS)  75%", "spell damage and native spell DPS")
participants[8], participants[9] = participants[9], participants[8]
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.DamageDone)
tick()
check(last[4] == "Player-8", "live reordering keeps the selected source")
participants[8], participants[9] = participants[9], participants[8]
check(not v.rows[3]:IsShown() and not v.rows[3].entry, "stale entries released")
Click(v.back)
check(v.rows[1].rank.text == "8", "return to same ranking offset")
Click(v.fightButton)
check(v.rows[3].item.key == 91 and v.rows[3].value.text == "2:20", "newest historical fight and duration")
pick(v, 91)
check(last[1] == "id" and last[2] == 91 and v.saved.fight == "Current", "stable fight id, transient history")
Click(v.rows[1])
check(last[1] == "sourceID" and last[2] == 91, "historical spell lookup")
Click(v.menu)
pick(v, "report")
check(v.copyBox.focus and v.copyBox.highlighted and v.copyBox.text:find("Fireball", 1, true), "spell report ready to copy")
run(v.copyBox, "OnEscapePressed")
check(v.actor and v.page == "data" and not v.copyBox.focus, "report escape restores breakdown")
Click(v.back)
Click(v.metricButton)
pick(v, "Dps")
check(last[3] == Enum.DamageMeterType.Dps and v.rows[1].value.text == "230  8%", "native DPS field")
Click(v.fightButton)
pick(v, "Overall")
check(last[1] == "type" and last[2] == 0, "overall zero enum")
Click(v.menu)
pick(v, "report")
check(v.copyBox.text:find("5. Fighter 5", 1, true) and not v.copyBox.text:find("6. Fighter", 1, true), "top-five report")
event("PLAYER_REGEN_DISABLED")
tick()
check(v.page == "data" and v.copyBox.text == "", "combat closes stale copy buffer")
Click(v.menu)
pick(v, "other")
check(second.frame:IsShown() and second.metric == "HealingDone" and v.metric == "Dps", "independent second meter")
do
    local previous = spells
    local getName = C_Spell.GetSpellName
    C_Spell.GetSpellName = function(id)
        if id == 17 then return "Flash Heal" elseif id == 18 then return "Renew" else return getName(id) end
    end
    spells = {totalAmount = 3260, combatSpells = {
        {spellID = 17, totalAmount = 2700, amountPerSecond = 225.44},
        {spellID = 18, totalAmount = 560, amountPerSecond = 46.67},
    }}
    local before = sourceReads
    ns.render(second)
    check(sourceReads == before and not ns.breakdown, "unhovered rankings do not query spells or create a tooltip")
    ns.selectFight(second, 91, "Mekgineer Thermaplugg")
    run(second.rows[1], "OnEnter")
    local tip = ns.breakdown
    check(tip.title.text == "Fighter 1" and tip.amount.text == "Healing" and tip.rate.text == "HPS"
        and tip.rows[1].nameText.text == "Flash Heal" and tip.rows[2].rate.text == "47"
        and tip.rows[1].amountText.text == "2700" and tip.rows[1].share.text == "83%",
        "healing hover shows spell totals, rounded Blizzard HPS and share of player healing")
    check(last[1] == "sourceID" and last[2] == 91 and last[3] == Enum.DamageMeterType.HealingDone and last[4] == "Player-1",
        "tooltip uses the hovered player's historical session and selected metric")
    ns.selectFight(second, "Overall", "Overall")
    check(last[1] == "sourceType" and last[2] == 0, "an open hover follows the Overall selector")
    for i = 3, 15 do spells.combatSpells[i] = {spellID = 18, totalAmount = i, amountPerSecond = 0} end
    ns.render(second)
    IsShiftKeyDown = function() return true end
    run(second.frame, "OnMouseWheel", -1)
    check(tip.offset == 12 and tip.rows[3].amountText.text == "15" and tip.rows[3].rate.text == "0"
        and not tip.rows[4]:IsShown() and tip.hint.text:find("13–15 of 15", 1, true)
        and second.offset == 0 and not second.actor, "every ability is reachable from hover without moving the ranking")
    participants[1], participants[2] = participants[2], participants[1]
    ns.render(second)
    check(tip.title.text == "Fighter 2" and tip.offset == 0 and last[4] == "Player-2", "reranking updates the hovered player and resets the ability page")
    participants[1], participants[2] = participants[2], participants[1]
    spells.combatSpells[1].totalAmount, spells.combatSpells[1].amountPerSecond = opaque, opaque
    spells.totalAmount = opaque
    ns.render(second)
    check(tip.rows[1].amountText.text == "<restricted display>" and tip.rows[1].rate.text == "<restricted display>"
        and tip.rows[1].share.text == "—" and rawequal(tip.rows[1].high, opaque), "restricted values go directly to text and bar widgets")
    spells.combatSpells = {{spellID = 18, totalAmount = 560}}
    ns.render(second)
    check(tip.rows[1].rate.text == "6" and not tip.hint:IsShown() and not tip.rows[2]:IsShown(),
        "a missing rate uses readable fight time and a shrinking list releases stale lines")
    spells.combatSpells = {inaccessible = true}
    ns.render(second)
    check(tip.message:IsShown() and tip.message.text:find("accessible") and not tip.rows[1]:IsShown(), "restricted spell list replaces previous results")
    participants[1].sourceGUID = opaque
    before = sourceReads
    ns.render(second)
    check(tip.message.text:find("restrict") and sourceReads == before, "restricted identities are never submitted to the source API")
    participants[1].sourceGUID = "Player-1"
    run(second.rows[1], "OnLeave")
    ns.render(second)
    check(not tip:IsShown() and not tip.owner and sourceReads == before, "leaving hover closes it and stops spell reads")
    spells, C_Spell.GetSpellName, IsShiftKeyDown = previous, getName, nil
    ns.selectFight(second, "Current", "Current fight")
end
spells.combatSpells[1].creatureName = "Water Elemental"
spells.combatSpells[1].combatSpellDetails = {unitName = "Party mage"}
for _, metric in ipairs(ns.metrics) do
    Click(second.metricButton)
    local visible = false
    for _, row in ipairs(second.rows) do
        if row:IsShown() and row.item and row.item.key == metric[1] then visible = true end
    end
    if not visible then Click(second.next) end
    pick(second, metric[1])
    check(last[3] == Enum.DamageMeterType[metric[1]], "metric selector " .. metric[1])
    if metric[1] == "Hps" then
        Click(second.rows[1])
        check(second.rows[1].value.text == "75  75%" and second.rows[1].label.text == "Fireball (Water Elemental)", "pet healing rate and share")
        Click(second.back)
    elseif metric[1] == "EnemyDamageTaken" then
        Click(second.rows[1])
        check(second.rows[1].label.text == "Party mage", "enemy contributor")
        Click(second.back)
    end
end
spells.combatSpells[1].creatureName, spells.combatSpells[1].combatSpellDetails = nil, nil
Click(v.menu)
pick(v, "lock")
run(v.header, "OnDragStart")
check(not v.moving and not v.grip:IsShown(), "locked window rejects drag and resize")
Click(v.menu)
pick(v, "lock")
run(v.header, "OnDragStart")
check(v.moving and v.frame.moved, "drag unlocked")
v.frame:ClearAllPoints()
v.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 200, 300)
run(v.header, "OnDragStop")
local x, y = v.frame:GetRect()
check(math.abs(x - 200) < 0.001 and math.abs(y - 300) < 0.001 and not v.moving, "normalized drag roundtrip")
run(v.grip, "OnMouseDown", "LeftButton")
v.frame:SetSize(290, 185)
run(v.grip, "OnMouseUp")
run(v.frame, "OnSizeChanged")
tick()
check(v.saved.width == 290 and v.capacity == 4 and not v.rows[5]:IsShown(), "resize repaginates")
run(v.frame, "OnMouseWheel", -1)
check(v.rows[1].rank.text == "4", "wheel navigates")
SlashCmdList.FOREVERMETER("resetui")
check(v.frame.width == 340 and v.saved.height == 264 and v.metric == "Dps", "layout recovery preserves metric")
SlashCmdList.FOREVERMETER("hide")
SlashCmdList.FOREVERMETER("second")
oldReads = reads
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.Dps)
event("PLAYER_REGEN_ENABLED")
tick()
check(reads == oldReads and not second.frame:IsShown(), "hidden windows do no data reads")
SlashCmdList.FOREVERMETER("show")

local first = participants[1]
first.name, first.totalAmount, first.amountPerSecond, first.sourceGUID = opaque, opaque, opaque, opaque
session.maxAmount, session.totalAmount, session.durationSeconds = opaque, opaque, opaque
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.Dps)
tick()
check(v.rows[1].label.text == "<restricted display>" and v.rows[1].value.text == "<restricted display>", "opaque display sinks")
check(rawequal(v.rows[1].bar.amount, opaque) and rawequal(v.rows[1].bar.high, opaque), "opaque native bar")
local oldSourceReads = sourceReads
Click(v.rows[1])
check(sourceReads == oldSourceReads and v.page == "notice" and v.empty.text:find("restrict"), "restricted identity feedback")
Click(v.back)
Click(v.menu)
pick(v, "report")
check(v.page == "notice" and not v.copyBox:IsShown(), "restricted values never exported")
Click(v.back)
first.name, first.sourceGUID, first.totalAmount, first.amountPerSecond = "Arcane elemental", nil, 1000, 10
first.sourceCreatureID = 17
ns.render(v)
Click(v.rows[1])
check(last[5] == 17 and last[4] == nil, "creature-only breakdown")
event("ADDON_RESTRICTION_STATE_CHANGED")
tick()
check(not v.actor, "new restriction drops old drilldown")
Click(v.metricButton)
Click(v.next)
pick(v, "Deaths")
first.deathRecapID, first.deathTimeSeconds = 64, 76
ns.render(v)
check(v.rows[1].value.text == "1:16", "death time")
Click(v.rows[1])
check(recap == 64, "native death recap")
Click(v.fightButton)
pick(v, 91)
history[2] = nil
event("DAMAGE_METER_CURRENT_SESSION_UPDATED")
tick()
check(v.fight == "Current" and last[1] == "type", "expired history returns to current")
history[2] = {sessionID = opaque, name = opaque}
history[3] = {sessionID = 141, name = opaque, durationSeconds = opaque}
Click(v.fightButton)
check(v.count == 4 and v.rows[3].item.label == "Fight 141", "history restricts names and identities independently")
Click(v.back)
Click(v.fightButton)
pick(v, 33)
event("DAMAGE_METER_RESET")
tick()
check(v.fight == "Current" and not v.actor and v.offset == 0, "native reset clears selection")
session.combatSources = {}
tracking = false
event("CVAR_UPDATE", "damageMeterEnabled")
tick()
check(v.empty:IsShown() and v.empty.text:find("Enable Damage Meter") and not v.rows[1]:IsShown(), "empty meter guidance")
tracking = true
available = false
ns.render(v)
check(v.empty.text == "Meter unavailable in this area.", "client availability reason")
available = true
session.combatSources = {inaccessible = true}
ns.render(v)
check(v.empty.text:find("accessible"), "unreadable container")
session.combatSources = participants
session.durationSeconds = 100
session.totalAmount, session.maxAmount = 276000, 23000
UIParent:SetSize(330, 220)
event("DISPLAY_SIZE_CHANGED")
x, y = v.frame:GetRect()
check(x >= 0 and y >= 0 and x + v.frame.width <= 330.001 and y + v.frame.height <= 220.001, "resolution bounds")
UIParent:SetSize(1920, 1080)
event("DISPLAY_SIZE_CHANGED")
check(v.frame.width == 340 and v.saved.width == 340, "resolution restores preferred size")
local bad = ns.settings({x = 0/0, y = 9, metric = {}, width = -10, height = "wrong"}, 1)
check(bad.x == 0.98 and bad.y == 1 and bad.width == 280 and bad.height == 264 and bad.metric == "DamageDone", "invalid saved data")
Click(v.fightButton)
pick(v, "Overall")
Click(v.menu)
pick(v, "lock")
SlashCmdList.FOREVERMETER("hide")
ForeverMeterDB.overallStart = {actors = {secret = "old fight"}}
ForeverMeterDB.clearedFights = {[8] = true}
local native = {}
Settings = {
    VarType = {String = "string"},
    RegisterVerticalLayoutCategory = function(name) return {name = name} end,
    RegisterProxySetting = function(category, variable, kind, label, default, getter, setter)
        assert(kind == "string" and label == "UI colour" and default == "Amber")
        native.setting = {GetValue = getter, SetValue = function(_, value) setter(value) end}
        return native.setting
    end,
    CreateControlTextContainer = function()
        return {Add = function(self, key, label) self[#self + 1] = {key, label} end, GetData = function(self) return self end}
    end,
    CreateDropdown = function(category, setting, options) native.options = options end,
    RegisterAddOnCategory = function(category) native.category = category.name end,
}
local ns2 = load_meter(meter_chunks)
event("ADDON_LOADED", "ForeverMeter")
local restored = ns2.windows[1]
check(native.category == "Forever Meter" and native.setting:GetValue() == "Violet"
    and restored.title.color[1] == ns2.colour[1], "per-character colour restores to both settings surfaces on reload")
local choices = native.options()
check(#choices == #ns2.presets and choices[1][2]:find("Teal", 1, true) and choices[1][2]:find("|cff", 1, true),
    "native dropdown exposes the named colour swatches")
check(restored.metric == "Deaths" and restored.fight == "Overall" and restored.saved.locked and not restored.frame:IsShown(), "saved settings reload")
SlashCmdList.FOREVERMETER("resetui")
check(restored.frame:IsShown(), "hidden-window recovery")
Click(restored.menu)
pick(restored, "colours")
native.setting:SetValue("Amber")
check(restored.rows[5].item.selected and ForeverMeterDB.colour == "Amber", "native changes update the open meter picker")
pick(restored, "Blue")
check(native.setting:GetValue() == "Blue", "meter changes update the native setting")
Click(restored.back)
Click(restored.back)

-- Exercise Clear through the title bar on both windows. The native history is shared with other addons.
local resets = 0
C_DamageMeter.ResetAllCombatSessions = function() resets = resets + 1 end
history = {{sessionID = 8, name = "Training dummy"}, {sessionID = 9, name = "Training dummy"},
    {sessionID = 10, name = "Training dummy"}}
local peer = ns2.windows[2]
ns2.selectFight(restored, "Current", "Current fight")
Click(restored.metricButton)
pick(restored, "DamageDone")
ns2.setShown(peer, true)
Click(peer.fightButton)
pick(peer, 8)
local metric = Enum.DamageMeterType.DamageDone
check(restored.clear:IsVisible() and restored.clear.caption.text == "Clear", "clear directly on locked meter")
first.totalAmount, first.amountPerSecond = 23000, opaque
ns2.render(restored)
local value = restored.rows[1].value
check(value.displayFormat == "%s  (%s DPS)  %.0f%%" and value.displayArgs[1] == "23.0k"
    and rawequal(value.displayArgs[2], opaque), "restricted DPS uses native widget with public damage")
first.totalAmount, first.amountPerSecond = opaque, 230
session.totalAmount = opaque
ns2.render(restored)
check(value.displayFormat == "%s  (%s DPS)" and rawequal(value.displayArgs[1], opaque)
    and value.displayArgs[2] == "230", "restricted damage and public DPS without share")
first.amountPerSecond = opaque
ns2.render(restored)
check(rawequal(value.displayArgs[1], opaque) and rawequal(value.displayArgs[2], opaque), "both restricted figures displayed")
first.totalAmount, first.amountPerSecond = 23000, 0
session.totalAmount, session.durationSeconds = 276000, 0
ns2.render(restored)
check(value.text == "23.0k  (0 DPS)  8%" and not restored.footer.text:find("DPS"), "zero rate and zero fight duration")
session.durationSeconds, first.amountPerSecond = opaque, nil
ns2.render(restored)
check(value.text:find("— DPS", 1, true) and not restored.footer.text:find("DPS"), "missing rate and restricted duration")
session.durationSeconds, first.amountPerSecond = 100, 230
restored.frame:SetSize(280, 184)
ns2.render(restored)
check(restored.footer.text:find("Total 276.0k  (2760 DPS)", 1, true)
    and restored.footer:GetStringWidth() <= restored.footer:GetWidth(), "damage and group DPS fit minimum width with paging")
local compactRow = restored.rows[1]
check(compactRow:GetHeight() == 22 and compactRow.value.text == "23.0k (230 DPS)"
    and select(5, compactRow.label:GetPoint(1)) == 0 and select(5, compactRow.value:GetPoint(1)) == 0
    and compactRow.label:GetPoint(1) == "LEFT" and select(2, compactRow.label:GetPoint(1)) == compactRow.icon,
    "minimum width keeps icon, name, damage and DPS on one baseline")
check(compactRow.value.width == 0 and restored.capacity == 3, "numbers size to their content and compact rows retain ranking density")
do
    local name, amount, rate = first.name, first.totalAmount, first.amountPerSecond
    first.name, first.totalAmount, first.amountPerSecond = "Bool Sack", 1675, 139.58333333
    CLASS_ICON_TCOORDS = {MAGE = {0, 0.25, 0.25, 0.5}}
    ns2.render(restored)
    local room = restored.frame.width - 12 - 1 - compactRow.rank.width - 1 - compactRow.icon.width - 3 - 4 - compactRow.value:GetStringWidth() - 4
    check(compactRow.label:GetStringWidth() <= room and compactRow.value.text == "1675 (140 DPS)" and compactRow.icon.width == 16
        and compactRow.icon.texCoords[3] == 0.25, "screenshot name, class icon and both damage figures fit at minimum width")
    first.name, first.totalAmount, first.amountPerSecond = name, amount, rate
    CLASS_ICON_TCOORDS = nil
    ns2.render(restored)
end
check(not ForeverMeterDB.overallStart and not ForeverMeterDB.clearedFights, "obsolete saved combat data discarded on upgrade")
Click(restored.rows[1])
Click(peer.menu)
pick(peer, "report")
ns2.setShown(peer, false)
Click(restored.clear)
check(resets == 1 and not restored.actor and restored.count == 0 and not restored.rows[1].entry,
    "clear from a breakdown immediately releases visible data")
check(peer.fight == "Current" and peer.copyBox.text == "" and not peer.rows[1].entry,
    "native reset drops history selection, hidden bindings and copy buffer")
check(#ns2.fights() == 2 and ns2.report(restored) == nil, "no old history or report while reset is pending")
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", metric, 10)
tick()
check(restored.count == 0 and restored.footer.text == "", "late combat update cannot resurrect pending clear")
history, session.combatSources = {}, {}
event("DAMAGE_METER_RESET")
ns2.setShown(peer, true)
check(restored.count == 0 and peer.count == 0 and #ns2.fights() == 2, "both windows and native history empty after reset")
Click(restored.clear)
check(resets == 2 and not ns2.awaitingReset, "clearing an empty meter needs no event to start tracking again")
ns2.selectFight(peer, "Overall", "Overall")
session.combatSources = participants
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", metric, 11)
tick()
ns2.render(peer)
check(restored.count == 23 and peer.count == 23, "next native fight appears in Current and Overall")
Click(peer.clear)
check(resets == 3 and peer.fight == "Overall" and peer.count == 0 and restored.count == 0, "Overall clear also resets Current")
session.combatSources = {}
event("DAMAGE_METER_RESET")
local dbFields = 0
for key in pairs(ForeverMeterDB) do dbFields = dbFields + 1; check(key == "windows" or key == "colour", "only appearance preferences persisted") end
check(dbFields == 2 and ForeverMeterDB.colour == "Blue", "preferences-only database preserves colour through Clear")

local bg = true
C_PvP = {IsBattleground = function() return bg end}
IsInRaid = function() return true end
GetNumGroupMembers = function() return 2 end
local raidGUID = "Player-roster"
UnitGUID = function(unit)
    if unit == "player" then return "Player-me"
    elseif unit == "raid1" then return raidGUID
    elseif unit == "raid2" then return opaque end
end
local function combatant(name, total, guid, team)
    return {name = name, totalAmount = total, amountPerSecond = total / 10, sourceGUID = guid,
        sourceDisplayType = team, classFilename = "MAGE"}
end
local enemy = combatant("Opponent", 700, "Player-enemy", 2)
local ally = combatant("Cross-faction teammate", 300, "Player-ally", 1)
local member = combatant("Raid member", 120, raidGUID, 0)
local me = combatant("Me", 80, opaque, opaque)
me.isLocalPlayer = true
local stranger = combatant("Unverified", 50, opaque, opaque)
local pet = combatant("Pet", 50, "Pet-123", 1)
session.combatSources = {enemy, ally, member, me, stranger, pet}
session.durationSeconds, session.maxAmount, session.totalAmount = 10, 700, 1300
ns2.restore(restored)
history = {{sessionID = 12, name = "Warsong Gulch"}}
event("PLAYER_ENTERING_WORLD")
event("DAMAGE_METER_COMBAT_SESSION_UPDATED", metric, 12)
tick()
check(restored.count == 3 and restored.rows[1].entry == ally and restored.rows[2].entry == member and restored.rows[3].entry == me,
    "BG admits native ally, raid roster and local player and omits enemies, unknowns and pets")
check(restored.rows[1].value.text == "300  (30 DPS)  60%" and restored.rows[1].bar.high == 300
    and restored.footer.text:find("Total 500  (50 DPS)", 1, true), "friendly totals, rates, shares and bar maximum")
check(not ns2.report(restored):find("Opponent", 1, true) and peer.count == 3, "copy and Overall share the friendly filter")
ally.specIconID = opaque
ns2.render(restored)
check(rawequal(restored.rows[1].icon.texture, opaque), "specialization icon submitted to native texture")
run(restored.rows[1], "OnEnter")
local hover = ns2.breakdown
check(hover:IsShown() and hover.title.text == ally.name and hover.rows[1].nameText.text == "Fireball"
    and hover.rows[1].amountText.text == "750" and hover.rows[1].rate.text == "75" and hover.rate.text == "DPS"
    and hover.rows[2].nameText.text == "Melee" and hover.rows[2].share.text == "25%" and not restored.actor,
    "player hover shows individual spells and melee, damage, DPS and player-relative shares")
run(restored.rows[1], "OnLeave")
run(restored.rows[3], "OnEnter")
check(hover.title.text == "Me" and last[4] == "Player-me" and hover.rows[1]:IsShown(),
    "own battleground spells use the public player unit identity when the meter GUID is restricted")
run(restored.rows[3], "OnLeave")
run(restored.rows[1], "OnEnter")
Click(restored.rows[1])
spells.combatSpells[1].combatSpellDetails = {unitName = "Target", amount = 410, isMob = false}
spells.combatSpells[1].overkillAmount, spells.combatSpells[1].isDeadly = 35, false
run(restored.rows[1], "OnEnter")
check(GameTooltip.lines.Overkill == "35" and GameTooltip.lines.Deadly == nil and GameTooltip.lines["Unit amount"] == "410",
    "spell and nested unit fields including false and exact amounts")
check(not hover:IsShown(), "spell drilldown dismisses player tooltip")
oldSourceReads = sourceReads
ally.sourceDisplayType = 2
ns2.render(restored)
check(sourceReads == oldSourceReads and restored.count == 0, "a source that changes team cannot be inspected")
Click(restored.back)
ally.sourceDisplayType, ally.totalAmount = 1, opaque
ns2.render(restored)
check(not restored.footer.text:find("Total") and not restored.rows[2].value.text:find("%%") and rawequal(restored.rows[1].bar.high, opaque),
    "restricted friendly damage never falls back to a mixed-team denominator")
ally.totalAmount = 300
raidGUID = "Player-replacement"
event("GROUP_ROSTER_UPDATE")
tick()
check(restored.count == 2 and restored.rows[2].entry == me, "roster change invalidates previous affiliation")
local scoreFaction = 0
C_PvP.GetScoreInfoByPlayerGuid = function(guid)
    assert(not issecretvalue(guid))
    if guid == "Player-me" then return {faction = 0} end
    if guid == "Player-roster" then return {faction = scoreFaction} end
    return opaque
end
event("UPDATE_BATTLEFIELD_SCORE")
tick()
check(restored.count == 3 and restored.rows[2].entry == member, "scoreboard team 0 confirms a friendly outside the raid")
scoreFaction = 1
event("UPDATE_BATTLEFIELD_SCORE")
tick()
check(restored.count == 2, "updated opposing scoreboard team is removed")
bg = false
event("PLAYER_ENTERING_WORLD")
ns2.selectFight(restored, "Current", "Current fight")
check(restored.count == 2, "last BG remains friendly in Current after leaving")
ns2.selectFight(restored, 12, "Warsong Gulch")
check(restored.count == 2, "retained BG fight stays friendly after leaving")
ns2.selectFight(restored, "Overall", "Overall")
check(restored.count == 2 and not ns2.report(restored):find("Opponent", 1, true), "BG-only Overall keeps its friendly filter outside the instance")

-- Drive the character statistics window from the same UI and API as the player.
local counters = {
    [10] = {{id=61, name="Lifetime damage", value="123456", icon=132355}},
    [153] = {{id=52, name="Warsong Gulch battles", value="10"}, {id=105, name="Warsong Gulch victories", value=6},
        {id=53, name="Alterac Valley battles", value="0"}, {id=49, name="Alterac Valley victories", value="0"},
        {id=55, name="Arathi Basin battles", value="--"}, {id=51, name="Arathi Basin victories", value=2},
        {id=64179, name="Darkspear Islands battles", value=12}, {id=64176, name="Darkspear Island victories", value=7},
        {id=999, name="Hidden", value=100, skip=true}, {id=1001, name="Warsong Gulch flags returned", value=17},
        {id=1002, name="Warsong Gulch losses", value=3}, {id=1003, name="Warsong Gulch draws", value=1},
        {id=839, name="Battlegrounds played", value=30}, {id=840, name="Battlegrounds won", value=17}},
}
local names = {[10] = {"General", -1}, [141] = {"Combat", -1}, [21] = {"PvP", 141}, [153] = {"Battlegrounds", 21}}
local scans = 0
GetStatisticsCategoryList = function() scans = scans + 1; return {[2]=153, [5]=141, [7]=21, [9]=10} end
GetCategoryInfo = function(id) return unpack(names[id]) end
GetCategoryNumAchievements = function(id) return #(counters[id] or {}) end
GetStatistic = function(id, i) local s = counters[id][i]; return s.value, s.skip, s.id end
GetAchievementInfo = function(id)
    for _, category in pairs(counters) do for _, s in ipairs(category) do
        if s.id == id then return id, s.name, 0, false, nil, nil, nil, nil, 0, s.icon end
    end end
end
C_Item.GetItemIconByID = function(id) return ({[20558]=101, [20560]=102, [274895]=103})[id] end
local driverEvent = events.dispatch
Click(restored.menu)
pick(restored, "pvp")
local p = ns2.statistics
local function search(query) p.search:SetText(query); run(p.search, "OnTextChanged") end
check(p:IsShown() and p.tab == "pvp" and p.rows[1].entry.name == "All battlegrounds" and scans == 1, "menu opens lifetime BG table")
native.setting:SetValue("Rose")
check(p.bgButton.caption.color[1] == ns2.colour[1] and p.statsButton.caption.color[2] == 1
    and hover.rows[1].barColor[3] == ns2.colour.bar[3] and scans == 1, "statistics and existing spell bars recolour without refetching statistics")
search("warsong")
check(p.rows[1].icon.texture == 101 and p.rows[1].rateBar:IsShown() and p.rows[1].rateBar.amount == 60,
    "filtered battleground shows its Mark of Honor and exact win-rate fill")
check(p.rows[1].cells[1].text == "10" and p.rows[1].cells[2].text == "6" and p.rows[1].cells[3].text == "3"
    and p.rows[1].cells[4].text == "60.0%", "reported losses override inference with a drawn match")
search("darkspear")
check(p.rows[1].icon.texture == 103, "Darkspear uses its own Mark of Honor on the reused row")
check(p.rows[1].cells[3].text == "5*" and p.rows[1].cells[4].text == "58.3%", "Forever-specific battleground and inferred losses")
search("Alterac")
check(p.rows[1].icon.texture == 102 and not p.rows[1].rateBar:IsShown(), "unplayed battleground hides previous rate")
check(p.rows[1].cells[3].text == "0*" and p.rows[1].cells[4].text == "—", "zero plays are distinct from unavailable rate")
search("Arathi")
check(p.rows[1].icon.texture == "Interface\\Icons\\Ability_DualWield", "unavailable mark falls back to crossed swords")
check(p.rows[1].cells[3].text == "—" and p.rows[1].cells[4].text == "—", "absent counters never fabricated")
search("warsong")
SlashCmdList.FOREVERMETER("stats")
check(not p.rows[1].rateBar:IsShown(), "switching tabs clears the prior battleground's win-rate bar")
check(p.tab == "stats" and p.next:IsEnabled() and scans == 1, "all categories browsable without rescanning on filtering")
Click(p.next)
check(p.prev:IsEnabled() and p.status.text == "10–14 of 14", "all records reachable with pagination")
search("combat / pvp")
check(p.status.text == "1–9 of 13" and p.rows[1].path.text == "Combat / PvP / Battlegrounds", "sparse, nested categories searchable")
search("flags returned")
check(p.rows[1].icon.texture == "Interface\\Icons\\Ability_DualWield" and not p.rows[1].rateBar:IsShown(),
    "statistic inherits nearest parent category art with no win-rate bar")
check(p.rows[1].cells[7].text == "17" and not p.rows[2]:IsShown(), "objectives searchable outside W/L summary")
search("Hidden")
check(p.empty.text == "No matching statistics.", "native skipped rows omitted")
search("Lifetime damage")
check(p.rows[1].icon.texture == 132355, "unmapped category uses the statistic's own artwork")
check(p.rows[1].cells[7].text == "123456" and p.rows[1].cells[5].text == "" and p.headers[7].text == "Value",
    "non-PvP statistics keep a single value column")
counters[10][1].value = "123500"
counters[10][1].icon = nil
counters[153][3].value = "4"
for i = 1, 5 do run(p, "OnEvent", "CRITERIA_UPDATE") end
tick()
check(scans == 2 and p.rows[1].cells[7].text == "123500", "stat updates coalesced while open")
check(p.rows[1].icon.texture == "Interface\\Icons\\INV_Misc_Book_09", "missing art resets to the statistics book")
SlashCmdList.FOREVERMETER("pvp")
search("Alterac")
check(p.rows[1].rateBar:IsShown() and p.rows[1].rateBar.amount == 0 and p.rows[1].cells[4].text == "0.0%",
    "zero wins in played matches show a valid empty bar")
p:Hide()
run(p, "OnEvent", "CRITERIA_UPDATE")
tick()
check(scans == 2, "closed browser performs no statistics reads")
events.dispatch = driverEvent
Click(restored.clear)
history, session.combatSources = {}, {}
event("DAMAGE_METER_RESET")
SlashCmdList.FOREVERMETER("pvp")
search("Darkspear")
check(p.rows[1].cells[3].text == "5*" and restored.count == 0, "combat clear leaves lifetime statistics intact")
do
    -- Kill and death statistics are published in separate branches of the native tree.
    names[136], names[124] = {"Kills", -1}, {"Deaths", -1}
    GetStatisticsCategoryList = function() return {10, 153, 141, 21, 136, 124} end
    LARGE_NUMBER_SEPERATOR = ","
    counters[136] = {
        {id=1491, name="Battleground Killing Blows", value="1,600"},
        {id=1497, name="Coups fatals au goulet", value="1,234"},
        {id=1496, name="Arathi Basin Killing Blows", value="--"},
        {id=1495, name="Alterac Valley Killing Blows", value=0},
        {id=64181, name="Darkspear Islands Killing Blows", value=12},
        {id=99911, name="Warsong Gulch Honorable Kills", value=5000},
    }
    counters[124] = {
        {id=56, name="Morts au goulet", value=8}, {id=57, name="Deaths in Alterac Valley", value=5},
        {id=59, name="Deaths in Arathi Basin", value=0}, {id=64182, name="Deaths in Darkspear Islands", value=0},
        {id=99912, name="Deaths from Drek'Thar", value=100},
    }
    local function update() run(p, "OnEvent", "CRITERIA_UPDATE"); tick() end
    local function checkKD(query, kills, deaths, kd)
        search(query)
        local cells = p.rows[1].cells
        check(p.rows[1]:IsShown() and cells[5].text == kills and cells[6].text == deaths and cells[7].text == kd,
            query .. " shows " .. kills .. " kills, " .. deaths .. " deaths and " .. kd .. " K/D")
    end
    update()
    checkKD("All battlegrounds", "1600", "13", "123.08")
    checkKD("Warsong", "1234", "8", "154.25")
    checkKD("Darkspear", "12", "0", "—")
    checkKD("Alterac", "0", "5", "0.00")
    checkKD("Arathi", "—", "0", "—")
    counters[124][1].value = "--"
    update()
    checkKD("All battlegrounds", "1600", "—", "—")
    counters[124][6] = {id=14786, name="Total deaths in PvP battlegrounds", value=20}
    update()
    checkKD("All battlegrounds", "1600", "20", "80.00")
    counters[153] = {}
    update()
    checkKD("Warsong", "1234", "—", "—")
    counters[136][1].skip, counters[124][6].skip = true, true
    counters[124][1].value, counters[136][3].value = 7, 10
    update()
    checkKD("All battlegrounds", "1256", "12", "104.67")

    -- Only Warsong has activity. The other three rows show the client's blank counters.
    counters[153] = {
        {id=52, name="Warsong Gulch battles", value=11}, {id=105, name="Warsong Gulch victories", value=4},
        {id=53, name="Alterac Valley battles", value="--"}, {id=55, name="Arathi Basin battles", value="--"},
        {id=64179, name="Darkspear Islands battles", value="--"},
    }
    counters[136] = {{id=1491, name="Battleground Killing Blows", value=79},
        {id=1497, name="Warsong Gulch Killing Blows", value=79}}
    counters[124] = {{id=56, name="Deaths in Warsong Gulch", value=75},
        {id=57, name="Deaths in Alterac Valley", value="--"}}
    update()
    checkKD("All battlegrounds", "79", "75", "1.05")
    checkKD("Alterac", "—", "—", "—")
    -- Arathi has combat counters before the client reports a match count.
    table.insert(counters[136], {id=1496, name="Arathi Basin Killing Blows", value=5})
    table.insert(counters[124], {id=59, name="Deaths in Arathi Basin", value=25})
    update()
    checkKD("All battlegrounds", "84", "100", "0.84")
    counters[124][1].value, counters[124][3].value = 0, 0
    update()
    checkKD("All battlegrounds", "84", "0", "—")
    counters[153], counters[136], counters[124] = {}, {}, {{id=56, name="Deaths in Warsong Gulch", value="--"}}
    update()
    checkKD("All battlegrounds", "—", "—", "—")
end
do
    local function checkTotals(played, won, lost, rate)
        search("All battlegrounds")
        run(p, "OnEvent", "CRITERIA_UPDATE")
        tick()
        local row = p.rows[1]
        check(row:IsShown() and row.cells[1].text == played and row.cells[2].text == won
            and row.cells[3].text == lost and row.cells[4].text == rate,
            ("All battlegrounds should show %s played, %s won, %s lost, %s wins"):format(played, won, lost, rate))
    end
    -- The client-wide counters disagree with the map records, including across refreshes.
    local native = {{id=839, name="Battlegrounds played", value=80}, {id=840, name="Battlegrounds won", value=60}}
    counters[153] = {
        native[1], native[2], {id=52, name="Warsong Gulch battles", value=10},
        {id=105, name="Warsong Gulch victories", value=6}, {id=1002, name="Warsong Gulch losses", value=3},
        {id=64179, name="Darkspear Islands battles", value=12}, {id=64176, name="Darkspear Island victories", value=7},
        {id=1004, name="Darkspear Islands draws", value=1}, {id=53, name="Alterac Valley battles", value=0},
    }
    checkTotals("22", "13", "7*", "59.1%")
    local newMapWins = {id=1101, name="New map victories", value=2}
    table.insert(counters[153], {id=1100, name="New map battles", value=8})
    table.insert(counters[153], newMapWins)
    checkTotals("30", "15", "13*", "50.0%")
    newMapWins.value = "--"
    checkTotals("30", "—", "—", "—")
    table.insert(counters[153], {id=1102, name="New map losses", value=5})
    table.insert(counters[153], {id=1103, name="Darkspear Islands losses", value=4})
    checkTotals("30", "—", "12", "—")
    counters[153] = {native[1], native[2], {id=52, name="Warsong Gulch battles", value=0}}
    checkTotals("0", "0", "0", "—")
    counters[153] = native
    checkTotals("80", "60", "20*", "75.0%")
end
GetStatisticsCategoryList = nil
p:Hide()
SlashCmdList.FOREVERMETER("stats")
check(p.empty.text:find("unavailable") and not p.rows[1]:IsShown(), "missing statistics API handled")
C_DamageMeter.ResetAllCombatSessions = function() error("native reset unavailable") end
Click(restored.clear)
check(not ns2.awaitingReset and restored.page == "notice" and restored.empty.text:find("could not reset"),
    "unsuccessful native reset reports failure and permits retry")
Click(restored.back)
C_DamageMeter = nil
ns2.render(restored)
check(restored.empty.text:find("does not provide"), "unavailable meter API")
ForeverMeterDB.colour = "obsolete preset"
local recovered = load_meter(meter_chunks)
event("ADDON_LOADED", "ForeverMeter")
check(recovered.colour.name == "Amber" and ForeverMeterDB.colour == "Amber", "invalid saved preset recovers on login")
print(checks .. " Forever Meter regression checks passed under " .. _VERSION)
