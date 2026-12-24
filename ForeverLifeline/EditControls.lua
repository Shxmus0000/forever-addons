local _, L = ...
local preview, panel
local names = {"Forever Lifeline · Party", "Forever Lifeline · Raid"}

local function round(n)
    return math.floor(n + .5)
end

local function canEdit()
    return L.editDraft and panel and panel:IsShown() and not L.locked() and not preview.dragging
end

local function updateButtons()
    local index = preview.index
    local g, defaults = L.editDraft[index], L.geometry(index)
    panel.revert:SetEnabled(L.hasLayoutChanges(index))
    panel.reset:SetEnabled(g.x ~= defaults.x or g.y ~= defaults.y)
end

local function refreshPanel()
    local g = L.editDraft[preview.index]
    panel.updating = true
    panel.widthSlider:SetValue(round(g.width))
    panel.heightSlider:SetValue(round(g.height))
    panel.updating = false
    updateButtons()
end

-- Keep the dialog still under the pointer while a slider changes the preview.
local function anchorPanel()
    local left, bottom, w, h = preview:GetRect()
    if not left then return end
    local x, y = left + w + 12, bottom + h
    if x + panel:GetWidth() > UIParent:GetWidth() then x = left - panel:GetWidth() - 12 end
    if x < 0 then
        x = left
        y = bottom > panel:GetHeight() + 12 and bottom - 12 or bottom + h + panel:GetHeight() + 12
    end
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

local function changed(reanchor)
    local i = preview.index
    L.editDraft[i] = L.geometry(i, L.editDraft[i])
    L.place(preview, L.editDraft[i])
    L.markLayoutChanged()
    refreshPanel()
    if reanchor then anchorPanel() end
end

local function sizeSlider(parent, index, key, caption, y)
    local label = L.text(parent, "GameFontHighlightMedium")
    label:SetPoint("TOPLEFT", 20, y)
    label:SetSize(100, 32)
    label:SetText(caption)
    local slider = CreateFrame("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(200, 32)
    slider:SetPoint("LEFT", label, "RIGHT", 5, 0)
    local low, high = unpack(L.sizeLimits[index][key])
    slider:Init(low, low, high, high - low, {[MinimalSliderWithSteppersMixin.Label.Right] = round})
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        if panel.updating or not canEdit() or index ~= preview.index then return end
        L.editDraft[index][key] = round(value)
        changed(false)
    end, parent)
    return slider
end

local arrows = {LEFT = {-1, 0}, RIGHT = {1, 0}, DOWN = {0, -1}, UP = {0, 1}}
local function onKeyDown(_, key)
    if L.locked() then return end
    local dir = arrows[key]
    panel:SetPropagateKeyboardInput(not dir and key ~= "ESCAPE")
    if key == "ESCAPE" then L.closeEditControls(); return end
    if not dir or not canEdit() then return end
    local step = IsShiftKeyDown() and 10 or 1
    local g = L.editDraft[preview.index]
    local dx, dy = UIParent:GetWidth() - g.width, UIParent:GetHeight() - g.height
    if dx > 0 then g.x = g.x + dir[1] * step / dx end
    if dy > 0 then g.y = g.y + dir[2] * step / dy end
    changed(false)
end

local function showControls()
    local index = preview.index
    preview.overlay:SetFrameLevel(1020)
    preview.overlay:ShowSelected()
    preview.grip:Show()
    panel.title:SetText(names[index])
    panel.other:SetText(index == 1 and "Edit raid" or "Edit party")
    for i, group in ipairs(panel.sizes) do group:SetShown(i == index) end
    panel.widthSlider, panel.heightSlider = panel.sizes[index].widthSlider, panel.sizes[index].heightSlider
    refreshPanel()
    anchorPanel()
    panel:Show()
end

local function action(label, w, fn)
    local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    button:SetSize(w, 28)
    button:SetText(label)
    button:SetScript("OnClick", function()
        if canEdit() then fn(preview.index) end
    end)
    return button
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
    panel.title = L.text(panel, "GameFontHighlightLarge", "CENTER")
    panel.title:SetPoint("TOP", 0, -15)
    panel.close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close:SetPoint("TOPRIGHT")
    panel.close:SetScript("OnClick", L.closeEditControls)
    -- Initialize the two different step ranges once, without re-registering
    -- native slider callbacks each time the player switches the preview.
    panel.sizes = {}
    for i = 1, 2 do
        local group = CreateFrame("Frame", nil, panel)
        group:SetAllPoints()
        group.widthSlider = sizeSlider(group, i, "width", HUD_EDIT_MODE_SETTING_CHAT_FRAME_WIDTH, -42)
        group.heightSlider = sizeSlider(group, i, "height", HUD_EDIT_MODE_SETTING_CHAT_FRAME_HEIGHT, -76)
        panel.sizes[i] = group
    end
    panel.revert = action(HUD_EDIT_MODE_REVERT_CHANGES, 180, function(i)
        L.editDraft[i] = L.geometry(i, L.panels[i].geometry)
        changed(true)
    end)
    panel.revert:SetPoint("TOPLEFT", 20, -122)
    panel.other = action("", 145, function(i)
        L.showPreview(3 - i)
        showControls()
    end)
    panel.other:SetPoint("LEFT", panel.revert, "RIGHT", 6, 0)
    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
    divider:SetSize(330, 16)
    divider:SetPoint("TOPLEFT", panel.revert, "BOTTOMLEFT", 0, -2)
    panel.reset = action(HUD_EDIT_MODE_RESET_POSITION, 330, function(i)
        local g, defaults = L.editDraft[i], L.geometry(i)
        g.x, g.y = defaults.x, defaults.y
        changed(true)
    end)
    panel.reset:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -2)
end

-- Only the detached preview participates in native grid and element snapping.
-- We store the resulting screen position, never a link to a protected frame.
local function snapTarget()
    local target = setmetatable({Selection = preview.overlay}, {__index = EditModeSystemMixin})
    function target:GetScale() return preview:GetScale() end
    function target:GetCenter() return preview:GetCenter() end
    function target:ClearAllPoints() preview:ClearAllPoints() end
    function target:SetPoint(...) preview:SetPoint(...) end
    return target
end

local function stopDrag()
    if preview.dragging == "move" then EditModeManagerFrame:ClearSnapPreviewFrame() end
    preview:StopMovingOrSizing()
    preview:SetUserPlaced(false)
    preview:SetMovable(false)
    preview:SetResizable(false)
    preview.dragging = nil
end

local function finishDrag()
    local drag = preview.dragging
    if not drag then return end
    stopDrag()
    if not canEdit() then return end
    if drag == "move" and EditModeManagerFrame:IsSnapEnabled() then
        EditModeMagnetismManager:ApplyMagnetism(preview.snapTarget)
    end
    local x, y, w, h = preview:GetRect()
    local sw, sh = UIParent:GetSize()
    local g = L.editDraft[preview.index]
    if x and y and w > 0 and h > 0 then
        if drag == "resize" then g.width, g.height = round(w), round(h) end
        if sw > w then g.x = x / (sw - w) end
        if sh > h then g.y = y / (sh - h) end
    end
    changed(true)
end

function L.closeEditControls()
    if not panel or not panel:IsShown() then return end
    panel:Hide()
    if preview.dragging then
        stopDrag()
        if L.editDraft then L.place(preview, L.editDraft[preview.index]) end
    end
    preview.grip:Hide()
    preview.overlay:SetFrameLevel(1000)
    preview.overlay:ShowHighlighted()
end

local function createPreview()
    preview = CreateFrame("Frame", "ForeverLifelineEditPreview", UIParent)
    L.preview = preview
    preview:Hide()
    preview:SetFrameStrata("MEDIUM")
    preview:SetClampedToScreen(true)
    L.previewArt(preview)
    createPanel()
    preview.controls = panel
    local overlay = CreateFrame("Frame", nil, preview, "EditModeSystemSelectionTemplate")
    preview.overlay = overlay
    overlay:SetPoint("TOPLEFT", preview, "TOPLEFT", 0, 0)
    overlay:SetPoint("BOTTOMRIGHT", preview, "BOTTOMRIGHT", 0, 0)
    overlay:SetSystem({GetSystemName = function() return names[preview.index] end})
    preview.snapTarget = snapTarget()
    overlay:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" or not L.editDraft or L.locked() or panel:IsShown() then return end
        EditModeManagerFrame:ClearSelectedSystem()
        showControls()
    end)
    overlay:SetScript("OnDragStart", function()
        if not canEdit() then return end
        preview.dragging = "move"
        preview:SetMovable(true)
        preview:StartMoving()
        EditModeManagerFrame:SetSnapPreviewFrame(preview.snapTarget)
    end)
    overlay:SetScript("OnDragStop", finishDrag)
    local grip = CreateFrame("Button", nil, overlay)
    preview.grip = grip
    grip:SetSize(26, 26)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" or not canEdit() then return end
        preview.dragging = "resize"
        preview:SetMovable(true)
        preview:SetResizable(true)
        preview:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", finishDrag)
    grip:Hide()
    preview:SetScript("OnSizeChanged", function(self, w, h)
        if self.dragging == "resize" then L.layoutRows(self, w, h) end
    end)
end

function L.hideEditPreview()
    L.closeEditControls()
    if preview then preview:Hide() end
end

function L.showPreview(index)
    if not L.editDraft or L.locked() then return end
    if not preview then createPreview() end
    preview.index, preview.raid = index, index == 2
    preview.mode:SetText(preview.raid and "Raid" or "Party")
    local sw, sh = UIParent:GetSize()
    local limits = L.sizeLimits[index]
    preview:SetResizeBounds(math.min(sw, limits.width[1]), math.min(sh, limits.height[1]),
        math.min(sw, limits.width[2]), math.min(sh, limits.height[2]))
    L.place(preview, L.editDraft[index])
    preview.overlay:ShowHighlighted()
    preview:Show()
end

function L.refreshEditPreview()
    if not L.editDraft or L.locked() then return end
    local selected = panel:IsShown()
    L.closeEditControls()
    L.showPreview(preview.index)
    if selected then showControls() end
end
