local _, Meter = ...
local selected, panel
local names = {"Forever Meter · Primary", "Forever Meter · Secondary"}

local function round(value)
    return math.floor(value + 0.5)
end

local function updateButtons()
    local defaults = Meter.geometry(nil, selected.index)
    panel.revert:SetEnabled(Meter.hasLayoutChanges(selected))
    panel.reset:SetEnabled(selected.geometry.x ~= defaults.x or selected.geometry.y ~= defaults.y)
end

local function refreshPanel()
    panel.updating = true
    panel.widthSlider:SetValue(round(selected.geometry.width))
    panel.heightSlider:SetValue(round(selected.geometry.height))
    panel.updating = false
    updateButtons()
end

local function anchorPanel()
    -- Anchor to the screen so the slider stays under the mouse while resizing.
    local left, bottom, width, height = selected.frame:GetRect()
    local x, y = left + width + 12, bottom + height
    if x + panel:GetWidth() > UIParent:GetWidth() then x = left - panel:GetWidth() - 12 end
    if x < 0 then
        x = left
        y = bottom > panel:GetHeight() + 12 and bottom - 12 or bottom + height + panel:GetHeight() + 12
    end
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

local function sizeSlider(key, caption, y)
    local label = Meter.label(panel, "GameFontHighlightMedium")
    label:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, y)
    label:SetSize(100, 32)
    local slider = CreateFrame("Frame", nil, panel, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(200, 32)
    slider:SetPoint("LEFT", label, "RIGHT", 5, 0)
    label:SetText(caption)
    local low, high = unpack(Meter.sizeLimits[key])
    slider:Init(low, low, high, high - low, {[MinimalSliderWithSteppersMixin.Label.Right] = round})
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        if panel.updating or not selected then return end
        selected.geometry[key] = round(value)
        Meter.position(selected)
        Meter.markLayoutChanged()
        updateButtons()
    end, panel)
    return slider
end

local function selectMeter(view)
    if not view.editing or selected == view then return end
    EditModeManagerFrame:ClearSelectedSystem()
    selected = view
    view.preview = true
    view.frame:Show()
    view.editOverlay:SetFrameLevel(1020)
    view.editOverlay:ShowSelected()
    view.editOverlay.grip:Show()
    panel.title:SetText(names[view.index])
    panel.other:SetText(view.index == 1 and "Edit secondary" or "Edit primary")
    refreshPanel()
    anchorPanel()
    panel:Show()
end

function Meter.closeEditControls()
    if not selected then return end
    local view = selected
    selected = nil
    panel:Hide()
    Meter.cancelEditDrag(view)
    view.preview = nil
    view.editOverlay:SetFrameLevel(1000)
    view.editOverlay:ShowHighlighted()
    view.editOverlay.grip:Hide()
    view.frame:SetShown(view.saved.shown)
end

local arrows = {LEFT = {-1, 0}, RIGHT = {1, 0}, DOWN = {0, -1}, UP = {0, 1}}
local function onKeyDown(_, key)
    if InCombatLockdown() then return end
    local direction = arrows[key]
    panel:SetPropagateKeyboardInput(not direction and key ~= "ESCAPE")
    if key == "ESCAPE" then Meter.closeEditControls(); return end
    if not direction or not selected or selected.moving then return end
    local step = IsShiftKeyDown() and 10 or 1
    local geometry = selected.geometry
    local dx = UIParent:GetWidth() - geometry.width
    local dy = UIParent:GetHeight() - geometry.height
    if dx > 0 then geometry.x = geometry.x + direction[1] * step / dx end
    if dy > 0 then geometry.y = geometry.y + direction[2] * step / dy end
    Meter.reposition(selected, Meter.geometry(geometry, selected.index))
    Meter.markLayoutChanged()
    updateButtons()
end

local function createPanel()
    panel = CreateFrame("Frame", nil, UIParent)
    panel:Hide()
    panel:SetSize(383, 218)
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel(200)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:SetScript("OnKeyDown", onKeyDown)
    panel:SetMovable(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function() panel:StartMoving() end)
    panel:SetScript("OnDragStop", function() panel:StopMovingOrSizing(); panel:SetUserPlaced(false) end)
    CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
    panel.title = Meter.label(panel, "GameFontHighlightLarge", "CENTER")
    panel.title:SetPoint("TOP", panel, "TOP", 0, -15)
    panel.close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close:SetPoint("TOPRIGHT")
    panel.close:SetScript("OnClick", Meter.closeEditControls)
    panel.widthSlider = sizeSlider("width", HUD_EDIT_MODE_SETTING_CHAT_FRAME_WIDTH, -42)
    panel.heightSlider = sizeSlider("height", HUD_EDIT_MODE_SETTING_CHAT_FRAME_HEIGHT, -76)
    panel.revert = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.revert:SetSize(180, 28)
    panel.revert:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -122)
    panel.revert:SetText(HUD_EDIT_MODE_REVERT_CHANGES)
    panel.revert:SetScript("OnClick", function()
        Meter.revertWindow(selected)
        refreshPanel()
        anchorPanel()
    end)
    panel.other = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.other:SetSize(145, 28)
    panel.other:SetPoint("LEFT", panel.revert, "RIGHT", 6, 0)
    panel.other:SetScript("OnClick", function() selectMeter(Meter.windows[3 - selected.index]) end)
    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
    divider:SetSize(330, 16)
    divider:SetPoint("TOPLEFT", panel.revert, "BOTTOMLEFT", 0, -2)
    panel.reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.reset:SetSize(330, 28)
    panel.reset:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -2)
    panel.reset:SetText(HUD_EDIT_MODE_RESET_POSITION)
    panel.reset:SetScript("OnClick", function()
        local defaults = Meter.geometry(nil, selected.index)
        selected.geometry.x, selected.geometry.y = defaults.x, defaults.y
        Meter.position(selected)
        Meter.markLayoutChanged()
        updateButtons()
        anchorPanel()
    end)
end

-- Use Blizzard's grid and element measurements during the drag only. The
-- resulting rectangle is saved relative to UIParent like any other placement.
local function snapTarget(frame, overlay)
    local target = setmetatable({Selection = overlay}, {__index = EditModeSystemMixin})
    function target:GetScale() return frame:GetScale() end
    function target:GetCenter() return frame:GetCenter() end
    function target:ClearAllPoints() frame:ClearAllPoints() end
    function target:SetPoint(...) frame:SetPoint(...) end
    return target
end

local function stopDrag(view)
    if view.moving == "move" then EditModeManagerFrame:ClearSnapPreviewFrame() end
    view.frame:StopMovingOrSizing()
    view.frame:SetUserPlaced(false)
    view.frame:SetMovable(false)
    view.frame:SetResizable(false)
    view.moving = nil
end

function Meter.cancelEditDrag(view)
    if not view.moving then return end
    stopDrag(view)
    Meter.position(view)
end

local function finishDrag(view)
    if not view.moving then return end
    local frame, geometry, action = view.frame, view.geometry, view.moving
    stopDrag(view)
    if action == "move" and EditModeManagerFrame:IsSnapEnabled() then
        EditModeMagnetismManager:ApplyMagnetism(view.snapTarget)
    end
    local left, bottom, width, height = frame:GetRect()
    local sw, sh = UIParent:GetSize()
    if left and bottom and width > 0 and height > 0 then
        if action == "resize" then
            geometry.width, geometry.height = round(width), round(height)
        end
        if sw > width then geometry.x = left / (sw - width) end
        if sh > height then geometry.y = bottom / (sh - height) end
    end
    Meter.reposition(view, Meter.geometry(geometry, view.index))
    Meter.markLayoutChanged()
    refreshPanel()
    anchorPanel()
end

local function editOverlay(view)
    local frame = view.frame
    local overlay = CreateFrame("Frame", nil, frame, "EditModeSystemSelectionTemplate")
    overlay:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    overlay:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    overlay:SetSystem({GetSystemName = function() return names[view.index] end})
    view.snapTarget = snapTarget(frame, overlay)
    overlay:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then selectMeter(view) end
    end)
    overlay:SetScript("OnDragStart", function()
        if selected ~= view or view.moving then return end
        frame:SetMovable(true)
        frame:StartMoving()
        view.moving = "move"
        EditModeManagerFrame:SetSnapPreviewFrame(view.snapTarget)
    end)
    overlay:SetScript("OnDragStop", function() finishDrag(view) end)
    local grip = CreateFrame("Button", nil, overlay)
    overlay.grip = grip
    grip:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", -1, 1)
    grip:SetSize(26, 26)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or selected ~= view or view.moving then return end
        frame:SetMovable(true)
        frame:SetResizable(true)
        frame:StartSizing("BOTTOMRIGHT")
        view.moving = "resize"
    end)
    grip:SetScript("OnMouseUp", function() finishDrag(view) end)
    grip:Hide()
    return overlay
end

function Meter.updateEditOverlay(view)
    if view.editing then
        if not panel then createPanel() end
        view.editOverlay = view.editOverlay or editOverlay(view)
        view.editOverlay:ShowHighlighted()
    elseif view.editOverlay then
        view.editOverlay:Hide()
    end
end
