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
EventRegistry = CreateFrame("Frame")
local manager = {layoutInfo = nil}
function manager:IsInitialized() return self.layoutInfo ~= nil end
function manager:IsEditModeActive() return self.editing end
function manager:GetLayouts() return self.layoutInfo.layouts end
function manager:UpdateLayoutInfo(info) self.layoutInfo = info; self.dirty = false end
function manager:SetHasActiveChanges(changed) self.dirty = changed end
function manager:CheckForSystemActiveChanges() self:SetHasActiveChanges(false) end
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
assert(second.frame:IsShown() and not second.saved.shown and second.editOverlay:IsShown(), "preview hidden meter")

local function place(view, left, bottom, width, height)
    local overlay = view.editOverlay
    run(overlay, "OnDragStart")
    assert(view.moving, "Edit Mode can move a locked meter")
    view.frame:ClearAllPoints()
    view.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    run(overlay, "OnDragStop")
    run(overlay.grip, "OnMouseDown", "LeftButton")
    assert(view.moving, "resize handle")
    view.frame:SetSize(width, height)
    run(overlay.grip, "OnMouseUp")
end
place(first, 250, 175, 500, 250)
place(second, 320, 80, 360, 300)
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
place(second, 0, 0, 400, 200)
editing(false)
assert(not second.frame:IsShown() and first.saved.locked and not first.editOverlay:IsShown(), "exit restores normal controls")
assert(second.frame.width == 360, "discarded edit to hidden window")
selectLayout(3)
assert(first.frame.width == 450 and second.frame.width == 300, "independent character layout")
run(second.grip, "OnMouseDown", "LeftButton")
second.frame:SetSize(333, 211)
run(second.grip, "OnMouseUp")
assert(ForeverMeterDB.layouts.Solo[2].width == 333, "ordinary resize updates active layout")
selectLayout(2)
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
-- locks and legacy geometry. Simulate a fresh UI manager on that login.
ForeverMeterDB = {windows = {{width = 320, shown = false}}}
EventRegistry = CreateFrame("Frame")
local another = load_meter(meter_chunks)
events.dispatch(nil, "ADDON_LOADED", "ForeverMeter")
assert(another.windows[1].frame.width == 555 and not another.windows[1].frame:IsShown(), "account layout across characters")
print("Forever Meter Edit Mode layout tests passed")
