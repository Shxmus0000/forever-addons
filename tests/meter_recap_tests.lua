local name, kind, map = "Elwynn", "none", 0
local score, teamSize, winner, requests = {}, nil, nil, 0
local history, pulls, units = {}, {}, {player="Player-me", party1="Player-friend"}
local empty = {combatSources={}, totalAmount=0, maxAmount=0}
local bossTotal, bossKills, ghost
GetInstanceInfo = function() return name, kind, 1, "Normal", 5, nil, nil, map end
IsInInstance = function() return kind ~= "none", kind end
IsInRaid = function() return kind == "raid" end
UnitGUID = function(unit) return units[unit] end
UnitIsDeadOrGhost = function() return ghost end
GetNumGroupMembers = function() return 2 end
GetInstanceLockTimeRemaining = function() return 0, false, bossTotal, bossKills end
GetBattlefieldArenaFaction = function() return 0 end
GetBattlefieldWinner = function() return winner end
RequestBattlefieldScoreData = function() requests = requests + 1 end
GetNumBattlefieldScores = function() return #score end
C_PvP = {
    IsBattleground = function() return kind == "pvp" end,
    GetScoreInfo = function(i) return score[i] end,
    GetTeamInfo = function() return {size=teamSize} end,
    GetMatchPVPStatColumn = function(id) if id == 22 then return {name="Flag returns"} end end,
    GetActiveMatchDuration = function() return 300 end,
}
C_DamageMeter = {
    GetCombatSessionFromType = function() return empty end,
    GetAvailableCombatSessions = function() return history end,
    GetCombatSessionFromID = function(id, metric) return pulls[id] and pulls[id][metric] end,
    ResetAllCombatSessions = function() history, pulls = {}, {} end,
}
local ns = load_meter(meter_chunks)
local function event(eventName, ...)
    assert(events[eventName], "unregistered " .. eventName)
    events.dispatch(nil, eventName, ...)
end
local function tick(seconds)
    CLOCK = CLOCK + seconds
    for _, f in ipairs(FRAMES) do
        if f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end
    end
end
local function zone(n, k, m)
    event("PLAYER_LEAVING_WORLD")
    name, kind, map = n, k, m
    event("PLAYER_ENTERING_WORLD")
end
local checks = 0
local function check(ok, label)
    assert(ok, label)
    checks = checks + 1
end
local function row(i, label, value, rank)
    local r = ForeverMeterActivityRecap.rows[i]
    check(r:IsShown() and r.label.text == label and r.value.text == value and r.rank.text == (rank or ""),
        label .. " expected " .. value .. " " .. (rank or "") .. ", got " .. r.value.text .. " " .. r.rank.text)
end
event("ADDON_LOADED", "ForeverMeter")
local view = ns.windows[1]
Click(view.menu)
for _, r in ipairs(view.rows) do
    if r.item and r.item.key == "recap" then Click(r); break end
end
local p = ForeverMeterActivityRecap
check(p and p:IsShown() and p.nameText.text == "No recap yet", "menu opens empty recap")
p:Hide()
zone("Warsong Gulch", "pvp", 489)
event("PVP_MATCH_ACTIVE")
event("UPDATE_BATTLEFIELD_SCORE")
check(not p:IsShown(), "active match does not open recap")
event("PVP_MATCH_COMPLETE", 0, 625)
check(p:IsShown() and p.nameText.text == "Warsong Gulch" and p.result.text == "Victory   ·   10:25", "automatic victory")
row(1, "Damage", "—")
local me = {name="Tester-TestRealm", guid=units.player, faction=0, honorGained=137, killingBlows=3,
    deaths=0, damageDone=100, healingDone=40, stats={{pvpStatID=22, pvpStatValue=0}}}
score = {
    {guid="Player-enemy", faction=1, damageDone=9000, healingDone=8000},
    {guid="Player-tie", faction=0, damageDone=100, healingDone=0},
    me, {guid="Player-higher", faction=0, damageDone=150, healingDone=10},
}
teamSize = 3
event("UPDATE_BATTLEFIELD_SCORE")
tick(1)
row(1, "Damage", "100", "#2 of 3")
row(2, "Healing", "40", "#1 of 3")
row(3, "Honour gained", "137")
row(4, "Killing blows", "3")
row(5, "Deaths", "0")
row(6, "Flag returns", "0")
score[4].damageDone = opaque
event("UPDATE_BATTLEFIELD_SCORE")
tick(1)
row(1, "Damage", "100")
row(2, "Healing", "40", "#1 of 3")
teamSize, score[4].damageDone = 4, 150
tick(1)
row(2, "Healing", "40")
teamSize = 3
for i=2,7 do me.stats[i] = {name="Objective " .. i, pvpStatValue=i} end
tick(1)
Click(p.next)
row(3, "Objective 7", "7")
Click(p.prev)
p:Hide()
event("PVP_MATCH_COMPLETE", nil, nil)
tick(1)
check(not p:IsShown() and requests == 1, "duplicate finish and late scores respect dismissal")
score = {}
zone("Elwynn", "none", 0)
SlashCmdList.FOREVERMETER("recap")
row(1, "Damage", "100", "#2 of 3")
check(p.result.text == "Victory   ·   10:25", "result survives scoreboard teardown")

-- The built-in scoreboard can be displaying its enemy-only tab at match end.
zone("Warsong Gulch", "pvp", 489)
local ally = {guid=units.party1, faction=0, damageDone=150, healingDone=10}
C_PvP.GetScoreInfoByPlayerGuid = function(id)
    if id == units.player then return me elseif id == units.party1 then return ally end
end
score, teamSize = {{guid="Player-enemy", faction=1, damageDone=1000, healingDone=1000}}, 2
local opened, previousRequests = 0, requests
ForeverBattlegroundStatsAPI = {OpenLatest=function() opened=opened+1 end}
event("PVP_MATCH_COMPLETE", 0, 500)
check(p.stats:IsShown() and requests==previousRequests, "companion owns final scoreboard request")
Click(p.stats)
check(opened==1, "full stats opens the companion match report")
ForeverBattlegroundStatsAPI = nil
row(1, "Damage", "100", "#2 of 2")
row(2, "Healing", "40", "#1 of 2")
C_PvP.GetScoreInfoByPlayerGuid = nil
zone("Arathi Basin", "pvp", 529)
winner = 1
C_PvP.GetScoreInfo = nil
GetNumBattlefieldScores = function() return 2 end
GetBattlefieldScore = function(i)
    if i == 1 then return "Tester-TestRealm", 1, 22, 2, 70, 0, nil, nil, nil, 50, 0 end
    return "Tester-OtherRealm", 9, 20, 4, 60, 1, nil, nil, nil, 100, 1
end
GetNumBattlefieldStats = function() return 1 end
GetBattlefieldStatInfo = function() return "Bases assaulted" end
GetBattlefieldStatData = function(i, j) assert(i == 1 and j == 1); return 2 end
teamSize = 1
event("UPDATE_BATTLEFIELD_SCORE")
check(p.result.text == "Defeat   ·   5:00", "legacy victory signal and scoreboard duration")
row(1, "Damage", "50", "#1 of 1")
row(6, "Bases assaulted", "2")
Click(view.clear)
tick(5)
event("UPDATE_BATTLEFIELD_SCORE")
check(not p:IsShown() and p.rows[1].value.text == "", "clear discards displayed data and pending updates")
SlashCmdList.FOREVERMETER("recap")
check(p.nameText.text == "No recap yet", "clear also forgets latest recap")
event("PVP_MATCH_ACTIVE")
winner = 2
event("UPDATE_BATTLEFIELD_SCORE")
check(p.result.text:find("Draw"), "distinct match on same map can record a draw after clear")

local function sources(personal, friendly)
    return {combatSources={{isLocalPlayer=true, sourceGUID=units.player, totalAmount=personal},
        {sourceGUID="Player-friend", totalAmount=friendly},
        {sourceGUID="Creature-0-0-0-0-1234-x", sourceCreatureID=1234, totalAmount=99999}}}
end
local function pull(id, mine, ally, heal, allyHeal)
    if not pulls[id] then history[#history+1] = {sessionID=id, name="Pull " .. id} end
    pulls[id] = {[Enum.DamageMeterType.DamageDone]=sources(mine, ally),
        [Enum.DamageMeterType.HealingDone]=sources(heal, allyHeal)}
    event("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.DamageDone, id)
end
p:Hide()
pull(9, 5000, 2000, 3000, 1000)
zone("The Deadmines", "party", 36)
pull(10, 60, 70, 0, 60)
tick(1)
pull(10, 110, 70, 0, 75)
tick(1)
table.remove(history, 2)
event("PLAYER_DEAD")
event("ENCOUNTER_END", 162, "Sneed", 1, 2, 0)
event("ENCOUNTER_END", 162, "Sneed", 1, 2, 1)
event("BOSS_KILL", 162, "Sneed")
tick(1)
check(not p:IsShown(), "intermediate bosses and trash never end the run")
pull(11, 90, 70, 5, 100)
event("ENCOUNTER_END", 167, "Edwin VanCleef", 1, 2, 1)
event("BOSS_KILL", 167, "Edwin VanCleef")
tick(1)
check(p:IsShown() and p.title.text == "Dungeon recap" and p.result.text:find("Completed"), "dungeon final boss opens recap")
row(1, "Damage", "200", "#1 of 2")
row(2, "Healing", "5", "#2 of 2")
row(3, "Deaths", "1")
row(4, "Bosses defeated", "2")
row(5, "Failed boss attempts", "1")
row(6, "Last boss defeated", "Edwin VanCleef")
pull(12, 90000, 90000, 400, 700)
tick(1)
row(1, "Damage", "200", "#1 of 2")
pull(11, 94, 70, 5, 100)
tick(1)
row(1, "Damage", "204", "#1 of 2")
units.raid1, units.raid2 = units.player, units.party1
zone("Molten Core", "raid", 409)
p:Hide()
pull(20, 300, 350, 10, 10)
tick(1)
event("PLAYER_DEAD")
ghost = true
zone("Burning Steppes", "none", 0)
check(not p:IsShown(), "releasing outside a raid keeps its recap in progress")
ghost = false
zone("Molten Core", "raid", 409)
pull(21, 220, 110, 0, 5)
event("ENCOUNTER_END", 672, "Ragnaros", 1, 2, 1)
tick(1)
check(p:IsShown() and p.title.text == "Raid recap" and p.nameText.text == "Molten Core", "raid after corpse run")
row(1, "Damage", "520", "#1 of 2")
row(2, "Healing", "10", "#2 of 2")
row(3, "Deaths", "1")

zone("Unknown dungeon", "party", 5)
p:Hide()
pull(30, 15, 30, 0, 0)
Click(view.clear)
pull(31, 5, opaque, 20, 1)
zone("Elwynn", "none", 0)
check(p:IsShown() and p.result.text:find("Left instance"), "partial run publishes on departure")
row(1, "Damage", "5")
row(2, "Healing", "20", "#1 of 2")
row(3, "Deaths", "0")
zone("Another dungeon", "party", 6)
event("LFG_COMPLETION_REWARD")
tick(1)
event("ENCOUNTER_END", 99999, "Late boss", 1, 2, 1)
tick(1)
row(4, "Bosses defeated", "1")
check(p.result.text:find("Completed"), "completion reward can precede the encounter event")
pull(40, 300, 200, 0, 100)
history[#history].name = "Late boss"
tick(1)
row(1, "Damage", "300", "#1 of 2")
event("PLAYER_REGEN_DISABLED")
pull(41, 500, 600, 0, 0)
tick(1)
row(1, "Damage", "300", "#1 of 2")
zone("Unknown raid", "raid", 7)
bossTotal, bossKills = 4, 4
event("BOSS_KILL", 123456, "Lockout boss")
tick(1)
check(p.title.text == "Raid recap" and p.result.text:find("Completed"), "fully cleared native lockout")
event("DAMAGE_METER_RESET")
SlashCmdList.FOREVERMETER("recap")
check(p.nameText.text == "No recap yet" and not p.rows[1]:IsShown(), "external meter reset also clears latest recap")
check(ForeverMeterDB.recap == nil and ForeverMeterDB.pulls == nil, "recaps never enter SavedVariables")
print(checks .. " activity recap regression checks passed under " .. _VERSION)
