-- Canonical copy. Bundle this file in each standalone addon with tools/sync_suite_ui.py.
local addon, ns = ...
local UI = {}
ns.SuiteUI = UI
UI.logo = "Interface\\AddOns\\" .. addon .. "\\Media\\Logo"
UI.colors = {
    window = {.035, .044, .052, 1}, panel = {.055, .066, .075, 1},
    inset = {.035, .045, .052, 1}, header = {.095, .105, .112, 1},
    stripe = {.078, .091, .101, 1}, row = {.058, .070, .080, 1},
    selected = {.16, .155, .105, 1}, border = {.36, .31, .21, 1},
    heading = {223/255, 182/255, 107/255}, body = {220/255, 225/255, 229/255},
    muted = {171/255, 181/255, 191/255},
}

local backdrop = {bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1}
function UI.surface(frame, role)
    frame:SetBackdrop(backdrop)
    frame:SetBackdropColor(unpack(UI.colors[role or "window"]))
    frame:SetBackdropBorderColor(unpack(UI.colors.border))
end

function UI.region(parent, x, y, width, height, role)
    -- BackdropTemplate's opaque center occupies BACKGROUND. Place decoration
    -- above it, below icons/text and below the native border's edge artwork.
    local texture = parent:CreateTexture(nil, "BORDER", nil, -6)
    texture:SetPoint("TOPLEFT", x, y); texture:SetSize(width, height)
    texture:SetColorTexture(unpack(UI.colors[role or "inset"]))
    return texture
end

function UI.header(frame, height)
    local art = frame:CreateTexture(nil, "BORDER", nil, -5)
    art:SetPoint("TOPLEFT", 4, -4); art:SetPoint("TOPRIGHT", -4, -4); art:SetHeight(height)
    art:SetColorTexture(unpack(UI.colors.header))
    local line = frame:CreateTexture(nil, "BORDER", nil, -4)
    line:SetPoint("TOPLEFT", art, "BOTTOMLEFT"); line:SetPoint("TOPRIGHT", art, "BOTTOMRIGHT")
    line:SetHeight(1); line:SetColorTexture(unpack(UI.colors.border))
    return art
end

function UI.icon(frame, icon, size, x, y, fullTexture)
    local art = frame:CreateTexture(nil, "ARTWORK")
    art:SetSize(size, size); art:SetPoint("TOPLEFT", x, y)
    art:SetTexture(icon)
    if not fullTexture and icon ~= UI.logo then art:SetTexCoord(.07, .93, .07, .93) end
    return art
end

function UI.heading(frame, title, icon, height)
    UI.header(frame, height or 30)
    local art = UI.icon(frame, icon, 22, 14, -8)
    local caption = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    caption:SetPoint("LEFT", art, "RIGHT", 9, 0)
    caption:SetTextColor(unpack(UI.colors.heading)); caption:SetText(title)
    return art
end

function UI.selectButton(button, selected)
    button.selected = selected == true
    if selected then button:LockHighlight() else button:UnlockHighlight() end
    button:GetFontString():SetTextColor(unpack(selected and UI.colors.heading or UI.colors.muted))
end

-- Use the native tooltip frame so positioning, scale and text remain familiar.
function UI.iconText(texture, text, size)
    if not texture or texture == 0 or texture == "" then return text end
    size = size or 16
    if texture == UI.logo then return "|T" .. texture .. ":" .. size .. ":" .. size .. "|t " .. text end
    return "|T" .. texture .. ":" .. size .. ":" .. size .. ":0:0:64:64:4:60:4:60|t " .. text
end

function UI.beginTooltip(owner, anchor)
    local tip = GameTooltip
    if not tip or (tip.IsForbidden and tip:IsForbidden()) then return end
    tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if tip.ClearHandlerInfo then tip:ClearHandlerInfo() end
    if tip.ClearLines then tip:ClearLines() end
    return tip
end

function UI.tooltipTitle(tip, text, icon)
    local color = UI.colors.heading
    tip:SetText(UI.iconText(icon, text, 18), color[1], color[2], color[3], 1, true)
end

function UI.tooltipBody(tip, text, role)
    if not text or text == "" then return end
    local color = UI.colors[role or "body"]
    tip:AddLine(text, color[1], color[2], color[3], true)
end

function UI.tooltipRow(tip, label, value, labelColor, valueColor)
    labelColor = labelColor or UI.colors.muted
    tip:AddDoubleLine(label, value, labelColor[1], labelColor[2], labelColor[3], unpack(valueColor or UI.colors.body))
end

-- Both native item contributors may offer Shift details on the same planner card.
function UI.detailsHint(tip)
    if tip.foreverDetailsHint then return end
    if tip.HookScript then
        if not tip.foreverHintHooked then
            local function clear(self) self.foreverDetailsHint = nil end
            tip:HookScript("OnTooltipCleared", clear)
            tip:HookScript("OnHide", clear)
            tip.foreverHintHooked = true
        end
        tip.foreverDetailsHint = true
    end
    UI.tooltipBody(tip, "Hold Shift for full breakdown.", "muted")
end

function UI.hideTooltip(owner)
    if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == owner then GameTooltip:Hide() end
end

local function finite(n)
    return type(n) == "number" and n == n and math.abs(n) < math.huge
end

-- Read settings on use so a restored profile takes effect without replacing the button.
function UI.launcher(options)
    if not Minimap then return end
    local button = CreateFrame("Button", addon .. "MinimapButton", Minimap)
    button:SetSize(31, 31); button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local function texture(layer, file, size, x, y)
        local region = button:CreateTexture(nil, layer)
        region:SetTexture(file); region:SetSize(size, size); region:SetPoint("TOPLEFT", x, y)
        return region
    end
    button.background = texture("BACKGROUND", "Interface\\Minimap\\UI-Minimap-Background", 20, 7, -5)
    button.icon = texture("ARTWORK", options.icon, 17, 7, -6)
    if options.icon ~= UI.logo then button.icon:SetTexCoord(.05, .95, .05, .95) end
    button.border = texture("OVERLAY", "Interface\\Minimap\\MiniMap-TrackingBorder", 53, 0, 0)
    local function position()
        local db = options.settings()
        local x, y = db.minimapX, db.minimapY
        if not finite(x) or not finite(y) or math.abs(x) > 1 or math.abs(y) > 1 or x*x + y*y < .000001 then
            x, y = options.x, options.y
        end
        local length = math.sqrt(x*x + y*y)
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER", x/length * (Minimap:GetWidth()/2 + 6),
            y/length * (Minimap:GetHeight()/2 + 6))
    end
    local function drag()
        local cx, cy = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        local x, y = GetCursorPosition()
        if not finite(cx) or not finite(cy) or not finite(scale) or scale <= 0 or not finite(x) or not finite(y) then return end
        x, y = x/scale - cx, y/scale - cy
        local length = math.sqrt(x*x + y*y)
        if length < 1 then return end
        local db = options.settings()
        db.minimapX, db.minimapY = x/length, y/length
        position()
    end
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(self, mouse)
        if self.dragging or GetTime() < (self.ignoreClickUntil or 0) then return end
        if mouse == "RightButton" then options.rightClick()
        elseif options.shiftClick and IsShiftKeyDown and IsShiftKeyDown() then options.shiftClick()
        else options.click() end
    end)
    button:SetScript("OnDragStart", function(self)
        self.dragging = true; UI.hideTooltip(self); drag(); self:SetScript("OnUpdate", drag)
    end)
    local function stop(self)
        if self.dragging then self.ignoreClickUntil = GetTime() + .15 end
        self:SetScript("OnUpdate", nil); self.dragging = nil
    end
    button:SetScript("OnDragStop", function(self) drag(); stop(self) end)
    button:SetScript("OnHide", stop)
    button:SetScript("OnEnter", function(self)
        if self.dragging then return end
        local tip = UI.beginTooltip(self, "ANCHOR_LEFT")
        if not tip then return end
        UI.tooltipTitle(tip, options.title, options.icon)
        UI.tooltipRow(tip, "Left click", options.target)
        UI.tooltipRow(tip, "Right click", options.rightTarget)
        if options.shiftTarget then UI.tooltipRow(tip, "Shift-left click", options.shiftTarget) end
        UI.tooltipBody(tip, "Drag to move", "muted")
        tip:Show()
    end)
    button:SetScript("OnLeave", UI.hideTooltip)
    button.reposition = position
    Minimap:HookScript("OnSizeChanged", position)
    position()
    return button
end
