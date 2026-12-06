local addon, ns = ...
local UI = ns.SuiteUI
local icon = "Interface\\Icons\\INV_Misc_Spyglass_02"
local launcher, popup, empty
local sources, rows = {}, {}
local roster, members = {}, {}

-- Read only the suite roster shipped in this addon's manifest.
local metadata = C_AddOns.GetAddOnMetadata
for name in metadata(addon, "X-Forever-Launchers"):gmatch("[^,%s]+") do
    roster[#roster + 1] = name
    members[name] = true
end

local function discover()
    for _, name in ipairs(roster) do
        local source = _G[name .. "MinimapButton"]
        if source and source ~= sources[name] and source:GetScript("OnClick") then
            sources[name] = source
            source:HookScript("OnShow", function(self) self:Hide() end)
            source:Hide()
        end
    end
end

local function activate(row, mouse)
    popup:Hide()
    local source = row.source
    source:GetScript("OnClick")(source, mouse)
end

local function createRow(name, source)
    local row = CreateFrame("Button", nil, popup)
    row:SetSize(208, 26)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    UI.icon(row, source.icon:GetTexture(), 18, 5, -4)
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", row, "LEFT", 30, 0)
    label:SetText(metadata(name, "Title") or name)
    row:SetScript("OnClick", activate)
    return row
end

local function refresh()
    discover()
    if not popup or not popup:IsShown() then return end
    local count = 0
    for _, name in ipairs(roster) do
        local source = sources[name]
        if source then
            local row = rows[name] or createRow(name, source)
            rows[name] = row
            row.source = source
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", popup, "TOPLEFT", 5, -6 - count * 26)
            count = count + 1
        end
    end
    empty:SetShown(count == 0)
    popup:SetHeight(12 + math.max(count, 1) * 26)
end

local function toggle()
    if popup:IsShown() then popup:Hide(); return end
    local x, y = launcher:GetCenter()
    local scale = launcher:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local right = x and x * scale > UIParent:GetWidth() / 2
    local top = y and y * scale > UIParent:GetHeight() / 2
    local edge = right and "RIGHT" or "LEFT"
    popup:ClearAllPoints()
    popup:SetPoint((top and "TOP" or "BOTTOM") .. edge, launcher,
        (top and "BOTTOM" or "TOP") .. edge, 0, top and -2 or 2)
    popup:Show()
end

local function setup()
    if launcher or not Minimap then return end
    ForeverMinimapMenuDB = ForeverMinimapMenuDB or {}
    launcher = UI.launcher({
        title = "Forever Minimap Menu", icon = icon, x = 0, y = 1,
        settings = function() return ForeverMinimapMenuDB end,
        target = "Addon menu", rightTarget = "Addon menu", click = toggle, rightClick = toggle,
    })
    popup = CreateFrame("Frame", "ForeverMinimapMenuDropdown", UIParent, "BackdropTemplate")
    popup:Hide()
    popup:SetWidth(218)
    popup:SetClampedToScreen(true)
    popup:SetFrameStrata("DIALOG")
    popup:EnableMouse(true)
    UI.surface(popup, "panel")
    empty = popup:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER")
    empty:SetText("No other Forever addons loaded")
    popup:SetScript("OnShow", function(self)
        UI.hideTooltip(launcher)
        refresh()
        self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end)
    popup:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
    popup:SetScript("OnEvent", function(self)
        if not self:IsMouseOver() and not launcher:IsMouseOver() then self:Hide() end
    end)
    UISpecialFrames[#UISpecialFrames + 1] = "ForeverMinimapMenuDropdown"
    launcher:HookScript("OnHide", function() popup:Hide() end)
    launcher:HookScript("OnDragStart", function() popup:Hide() end)
end

-- The next frame includes launchers created by another addon's login handler,
-- regardless of handler order. Opening the menu also picks up new buttons.
local pending
local function reconcile()
    pending = nil
    setup()
    if launcher then refresh() end
end
local initialized
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == addon then initialized = true
        elseif not members[name] then return end
    end
    if initialized and not pending then
        pending = true
        C_Timer.After(0, reconcile)
    end
end)

SLASH_FOREVERMINIMAPMENU1 = "/fmenu"
SlashCmdList.FOREVERMINIMAPMENU = function()
    if initialized then
        setup()
        if launcher then toggle() end
    end
end
