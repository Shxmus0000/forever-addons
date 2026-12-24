-- The Forever manager prepends preset layouts and may rebuild its list inside
-- SaveLayouts before emitting EditMode.SavedLayouts. Timers run the next frame.
local pending = {}
C_Timer.After = function(_, fn) pending[#pending+1] = fn end
local function tick()
    local queued = pending
    pending = {}
    for _, fn in ipairs(queued) do fn() end
end
local function run(frame, name, ...)
    frame:GetScript(name)(frame, ...)
end

Enum.EditModeLayoutType = {Preset = 0, Account = 1, Character = 2}
HUD_EDIT_MODE_SETTING_CHAT_FRAME_WIDTH, HUD_EDIT_MODE_SETTING_CHAT_FRAME_HEIGHT = "Width", "Height"
HUD_EDIT_MODE_REVERT_CHANGES, HUD_EDIT_MODE_RESET_POSITION = "Revert Changes", "Reset To Default Position"
MinimalSliderWithSteppersMixin = {Label = {Right = 2}, Event = {OnValueChanged = "OnValueChanged"}}
local createFrame, panel = CreateFrame
function CreateFrame(kind, name, parent, template)
    local frame = createFrame(kind, name, parent, template)
    if template == "EditModeSystemSelectionTemplate" then
        function frame:SetSystem(system) self.system = system end
        function frame:ShowHighlighted() self.selected = false; self:Show() end
        function frame:ShowSelected() self.selected = true; self:Show() end
    elseif template == "MinimalSliderWithSteppersTemplate" then
        panel = parent
        function frame:SetValue(value)
            local previous = self.value
            self.value = math.max(self.low, math.min(value, self.high))
            if self.value ~= previous then self:TriggerEvent("OnValueChanged", self.value) end
        end
        function frame:GetValue() return self.value end
        function frame:Init(value, low, high, steps, formatters)
            assert(high - low == steps and formatters[2](333.1) == 333)
            self:SetMinMaxValues(low, high)
            self:SetValue(value)
        end
    end
    return frame
end
function widgets:SetMovable(movable) self.movable = movable end
function widgets:SetPropagateKeyboardInput(propagate) self.propagate = propagate end
local shift = false
function IsShiftKeyDown() return shift end
EventRegistry = CreateFrame("Frame")
local manager = {layoutInfo = nil}
function manager:ClearSelectedSystem() self.nativeSelected = false end
function manager:SelectSystem() self.nativeSelected = true end
function manager:SetSnapPreviewFrame(target) self.preview = target end
function manager:ClearSnapPreviewFrame() self.preview = nil end
function manager:IsSnapEnabled() return self.snap end
function manager:CanEnterEditMode() return not self.blocked end
EditModeMagnetismManager = {ApplyMagnetism = function(_, target)
    target:ClearAllPoints()
    target:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 100)
end}
function manager:IsInitialized() return self.layoutInfo ~= nil end
function manager:IsEditModeActive() return self.editing end
function manager:GetLayouts() return self.layoutInfo.layouts end
function manager:UpdateLayoutInfo(info) self.layoutInfo = info; self.dirty = false end
function manager:SetHasActiveChanges(changed) self.dirty = changed end
function manager:CheckForSystemActiveChanges() self:SetHasActiveChanges(self.nativeDirty or false) end
function manager:ShowNewLayoutDialog() end
local function saved()
    manager:UpdateLayoutInfo(manager.layoutInfo)
    EventRegistry:TriggerEvent("EditMode.SavedLayouts")
    tick()
end
local function selectLayout(index)
    manager.layoutInfo.activeLayout = index
    manager:UpdateLayoutInfo(manager.layoutInfo)
    tick()
end
local function editing(on)
    manager.editing = on
    EventRegistry:TriggerEvent(on and "EditMode.Enter" or "EditMode.Exit")
end
function ShowUIPanel(frame) assert(frame == manager); editing(true) end

ForeverMeterDB = {windows = {{width = 450, x = 0.4, locked = true}, {width = 300, shown = false}}}
local meter = load_meter(meter_chunks)
events.dispatch(nil, "ADDON_LOADED", "ForeverMeter")
local first, second = unpack(meter.windows)
assert(first.frame.width == 450 and not second.frame:IsShown(), "legacy layout before manager load")
EditModeManagerFrame = manager
events.dispatch(nil, "ADDON_LOADED", "Blizzard_EditMode")
local layouts = {
    {layoutType = 0, layoutIndex = 1, layoutName = "Modern"},
    {layoutType = 1, layoutName = "Raid"},
    {layoutType = 2, layoutName = "Solo"},
}
manager:UpdateLayoutInfo({layouts = layouts, activeLayout = 2})
tick()
assert(first.geometry.width == 450 and first.geometry.x == 0.4, "adopt original placement")
editing(true)
assert(first.editOverlay:IsVisible() and not second.frame:IsShown() and not panel:IsShown(), "only visible meters highlighted on entry")
local function selectMeter(view)
    run(view.editOverlay, "OnMouseDown", "LeftButton")
    assert(panel:IsShown() and view.editOverlay.selected and view.editOverlay.grip:IsVisible())
    assert(panel.title.text == view.editOverlay.system:GetSystemName())
end
selectMeter(first)
assert(not panel.revert.enabled and not manager.dirty, "opening the inspector does not change the layout")
assert(panel.widthSlider:GetValue() == 450 and panel.heightSlider:GetValue() == 264, "sliders show saved dimensions")
local startX, startY = first.frame:GetRect()
run(panel, "OnKeyDown", "LEFT")
shift = true
run(panel, "OnKeyDown", "UP")
shift = false
local nudgedX, nudgedY = first.frame:GetRect()
assert(math.abs(nudgedX - startX + 1) < 0.001 and math.abs(nudgedY - startY - 10) < 0.001, "arrow key and Shift nudges")
Click(panel.revert)
run(panel, "OnKeyDown", "ESCAPE")
assert(not panel:IsShown() and not manager.dirty and not first.editOverlay.selected, "Escape deselects only the meter")
selectMeter(first)
panel.widthSlider:SetValue(510)
panel.heightSlider:SetValue(202)
assert(first.frame.width == 510 and first.frame.height == 202 and panel.revert.enabled, "slider preview updates live")
assert(ForeverMeterLayouts.Raid[1].width == 450, "preview isolated from saved layout")
Click(panel.reset)
assert(first.geometry.x == 0.98 and first.frame.width == 510 and not panel.reset.enabled, "reset position preserves size")
Click(panel.revert)
assert(first.geometry.x == 0.4 and first.frame.width == 450 and not manager.dirty and not panel.revert.enabled, "local revert")
manager.nativeDirty = true
panel.widthSlider:SetValue(444)
Click(panel.revert)
assert(manager.dirty, "meter revert preserves native changes")
manager.nativeDirty = false
manager:CheckForSystemActiveChanges()
Click(panel.other)
assert(second.frame:IsVisible() and second.editOverlay.selected and not second.saved.shown, "select hidden meter without enabling it")
assert(panel.widthSlider:GetValue() == 300 and not manager.dirty, "switching meters does not write dimensions")
Click(panel.close)
assert(not second.frame:IsShown() and not panel:IsShown(), "close restores hidden meter")
meter.setShown(second, true)
selectMeter(first)
Click(panel.other)
assert(second.editOverlay:GetFrameLevel() > first.editOverlay:GetFrameLevel(), "switch brings overlapping meter to the front")
Click(panel.close)
meter.setShown(second, false)

local function place(view, left, bottom, width, height)
    local overlay = view.editOverlay
    if not view.frame:IsShown() then Click(panel.other) end
    selectMeter(view)
    run(overlay, "OnDragStart")
    assert(view.moving and manager.preview == view.snapTarget, "native snap preview while dragging")
    view.frame:ClearAllPoints()
    view.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    run(overlay, "OnDragStop")
    assert(not view.frame.movable and not manager.preview, "drag releases the HUD preview")
    run(overlay.grip, "OnMouseDown", "LeftButton")
    assert(view.moving, "resize handle")
    view.frame:SetSize(width, height)
    run(overlay.grip, "OnMouseUp")
    assert(panel.widthSlider:GetValue() == width and panel.heightSlider:GetValue() == height, "grip syncs sliders")
end
place(first, 250, 175, 500, 250)
place(second, 320, 80, 360, 300)
Click(panel.revert)
assert(manager.dirty and not panel.revert.enabled and first.frame.width == 500, "revert affects only selected meter")
place(second, 320, 80, 360, 300)
Click(panel.other)
assert(first.editOverlay.selected and not second.frame:IsShown(), "switch selection when windows overlap")
assert(manager.dirty and ForeverMeterLayouts.Raid[1].width == 450, "draft enables native Save without committing")
manager:CheckForSystemActiveChanges()
assert(manager.dirty, "native recheck retains pending meter edits")
saved()
assert(ForeverMeterLayouts.Raid[1].width == 500 and ForeverMeterLayouts.Raid[2].height == 300, "save both meters")
place(first, 0, 0, 400, 410)
manager:UpdateLayoutInfo(manager.layoutInfo)
tick()
local x, y = first.frame:GetRect()
assert(first.frame.width == 500 and math.abs(x - 250) < 0.001 and math.abs(y - 175) < 0.001, "Revert restores rectangle")
selectMeter(first)
place(second, 0, 0, 400, 200)
editing(false)
assert(not second.frame:IsShown() and not first.editOverlay:IsShown() and not panel:IsShown(), "exit restores normal controls")
assert(second.frame.width == 360, "discarded edit to hidden window")
run(first.editOverlay, "OnDragStart")
assert(not first.moving and not first.frame.movable and not first.frame.resizable and not first.grip, "fixed outside HUD editor")
manager.blocked = true
SlashCmdList.FOREVERMETER("resetui")
assert(first.frame.width == 500 and not manager.editing, "blocked editor cannot overwrite placement")
manager.blocked = false
SlashCmdList.FOREVERMETER("resetui")
assert(manager.editing and manager.dirty and first.frame.width == 340 and ForeverMeterLayouts.Raid[1].width == 500, "reset is a HUD draft")
editing(false)
selectLayout(3)
assert(first.frame.width == 450 and second.frame.width == 300, "independent character layout")
editing(true)
selectMeter(first)
manager.snap = true
run(first.editOverlay, "OnDragStart")
run(first.editOverlay, "OnDragStop")
assert(first.geometry.x == 0 and math.abs(first.frame:GetRect()) < 0.001, "snap applied on drop")
manager.snap = false
Click(panel.other)
panel.widthSlider:SetValue(333)
panel.heightSlider:SetValue(211)
manager:SelectSystem()
assert(not panel:IsShown() and not second.frame:IsVisible(), "selecting Blizzard UI closes meter settings")
saved()
assert(ForeverMeterDB.layouts.Solo[2].width == 333, "saved slider sizes")
selectMeter(first)
run(first.editOverlay, "OnDragStart")
selectLayout(2)
assert(not first.moving and not manager.preview and not panel:IsShown(), "switch cancels active drag")
assert(first.frame.width == 500 and second.frame.width == 360, "switch restores both meters")

-- Renaming an inactive native layout preserves its profile. Copying an
-- inactive layout uses the selected source, not the layout on screen.
editing(true)
layouts[3].layoutName = "Quests"
saved()
assert(not ForeverMeterDB.layouts.Solo and ForeverMeterDB.layouts.Quests[2].width == 333, "inactive rename")
manager:ShowNewLayoutDialog(layouts[3])
table.insert(layouts, {layoutType = 2, layoutName = "Dungeons"})
saved()
selectLayout(4)
assert(second.frame.width == 333, "copy of inactive layout")
table.remove(layouts, 3)
manager.layoutInfo.activeLayout = 3
saved()
assert(not ForeverMeterDB.layouts.Quests and ForeverMeterDB.layouts.Dungeons, "delete and reindex")

selectLayout(1)
place(first, 25, 30, 555, 330)
manager:ShowNewLayoutDialog()
-- MakeNewLayout first reverts the preset, then inserts and saves the copy.
manager:UpdateLayoutInfo(manager.layoutInfo)
table.insert(layouts, 2, {layoutType = 1, layoutName = "Healing"})
saved()
selectLayout(2)
assert(first.frame.width == 555 and ForeverMeterDB.layouts[1][1].width == 450, "preset Save As preserves original")
editing(false)

-- Another character opens the same account layout with its own visibility,
-- and legacy geometry. Simulate a fresh UI manager on that login.
ForeverMeterDB = {windows = {{width = 320, shown = false}}}
EventRegistry = CreateFrame("Frame")
local another = load_meter(meter_chunks)
events.dispatch(nil, "ADDON_LOADED", "ForeverMeter")
assert(another.windows[1].frame.width == 555 and not another.windows[1].frame:IsShown(), "account layout across characters")
print("Forever Meter Edit Mode layout tests passed")
