local _, R = ...
local evidenceText = {
    guild = "Same as you (guildmate)",
    premade = "Same as you (premade group)",
    mismatch = "Not on your ruleset",
}
local function addRuleset(tip, data)
    if not tip.GetUnit or (tip.IsForbidden and tip:IsForbidden()) then return end
    if issecretvalue and issecretvalue(data) then return end
    if data and canaccesstable and not canaccesstable(data) then return end
    if data and tip.GetPrimaryTooltipData and R.public(tip:GetPrimaryTooltipData()) ~= data then return end
    if data and issecretvalue and issecretvalue(data.guid) then return end
    local ok, _, unit = pcall(tip.GetUnit, tip)
    if not ok then return end
    unit = R.public(unit)
    if not unit or not UnitIsPlayer or R.public(UnitIsPlayer(unit)) ~= true then return end
    local rule, source = R.forUnit(unit)
    local text = R.labels[rule] or evidenceText[source] or "Unknown"
    local home = R.home()
    local same = rule and rule == home and source ~= "self"
    if source == "world" then text = "Seen on " .. text
    elseif source == "seenGuild" then text = "Guild seen on " .. text
    elseif rule and home and rule ~= home then text = "Not on your ruleset (" .. text .. ")"
    elseif same then text = text .. " (same as you)" end
    if source == "peer" then text = text .. " · shared" end
    if source == "presence" then text = text .. " · Battle.net" end
    R.SuiteUI.tooltipRow(tip, "Ruleset", text, nil, same and {.4, .86, .52, 1} or nil)
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, addRuleset)
elseif GameTooltip and GameTooltip.HookScript and GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetUnit") then
    GameTooltip:HookScript("OnTooltipSetUnit", addRuleset)
end
