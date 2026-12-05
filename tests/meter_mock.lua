-- Extend the common frame mock only for facilities used by this addon.
local widgets = getmetatable(UIParent).__index
function widgets:GetSize() return self.width, self.height end
widgets.GetUnboundedStringWidth = widgets.GetStringWidth
function widgets:SetResizeBounds(...) self.bounds = {...} end
function widgets:SetResizable(b) self.resizable = b end
function widgets:SetUserPlaced(b) self.userPlaced = b end
function widgets:StartMoving() self.moved = true end
function widgets:StartSizing(side) self.sizing = side end
function widgets:EnableMouseWheel(b) self.wheel = b end
function widgets:SetMultiLine(b) self.multiline = b end
function widgets:SetFontObject(f) self.font = f end
function widgets:SetFocus() self.focus = true end
function widgets:ClearFocus() self.focus = false end
function widgets:HighlightText() self.highlighted = true end
function widgets:SetStatusBarTexture(tex) self.texture = tex end
function widgets:SetMinMaxValues(low, high) self.low, self.high = low, high end
function widgets:SetValue(value) self.amount = value end
function widgets:SetStatusBarColor(...) self.barColor = {...} end
function SetPortraitTexture(texture, unit) assert(texture.kind == "Texture" and unit == "player"); texture.portraitUnit = unit end

-- Secret leaves may only be submitted to the widget sinks. Formatting one in ordinary Lua fails.
local opaque = setmetatable({}, {__tostring = function() error("tried to stringify a secret") end})
issecretvalue = function(value) return rawequal(value, opaque) end
AbbreviateLargeNumbers = function(value) assert(issecretvalue(value)); return opaque end
canaccesstable = function(t) return not t.inaccessible end
local originalText = widgets.SetText
function widgets:SetText(value)
    if issecretvalue(value) then self.text = "<restricted display>" else originalText(self, value) end
end
function widgets:SetFormattedText(fmt, ...)
    self.displayFormat, self.displayArgs = fmt, {...}
    for i = 1, select("#", ...) do
        if issecretvalue(select(i, ...)) then self.text = "<restricted display>"; return end
    end
    self.text = string.format(fmt, ...)
end

local metricNames = {"DamageDone","Dps","HealingDone","Hps","Absorbs","Interrupts","Dispels",
    "DamageTaken","AvoidableDamageTaken","Deaths","EnemyDamageTaken"}
Enum.DamageMeterType, Enum.DamageMeterSessionType = {}, {Current = 1, Overall = 0}
for i, name in ipairs(metricNames) do Enum.DamageMeterType[name] = i - 1 end
Enum.DamageMeterType.ShieldsBroken = 11
Enum.DamageMeterSourceDisplayType = {None = 0, Ally = 1, Enemy = 2}
GameTooltip = {
    SetOwner = function(self, owner) self.owner = owner; self.lines = {} end,
    GetOwner = function(self) return self.owner end,
    SetText = function(self, value) self.title = value end,
    AddDoubleLine = function(self, label, value) self.lines[label] = value end,
    AddLine = function(self, value) table.insert(self.lines, value) end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.owner = nil; self.shown = false end,
}
