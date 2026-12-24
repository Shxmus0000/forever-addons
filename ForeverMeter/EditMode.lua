local _, Meter = ...
local manager, active, editing, dirty
local roster, copyFromDialog, refreshQueued

local function layoutRef(info)
    if type(info) ~= "table" then return end
    if info.layoutType == Enum.EditModeLayoutType.Preset then
        if type(info.layoutIndex) == "number" then return ForeverMeterDB.layouts, info.layoutIndex end
    elseif type(info.layoutName) == "string" and info.layoutName ~= "" then
        if info.layoutType == Enum.EditModeLayoutType.Account then return ForeverMeterLayouts, info.layoutName end
        if info.layoutType == Enum.EditModeLayoutType.Character then return ForeverMeterDB.layouts, info.layoutName end
    end
end

local function snapshot(source)
    local result = {}
    for i, view in ipairs(Meter.windows) do
        result[i] = Meter.geometry(source and source[i] or view.saved, i)
    end
    return result
end

local function profile(info)
    local store, key = layoutRef(info)
    if not store then return end
    if type(store[key]) ~= "table" then store[key] = snapshot() end
    return store[key]
end

local function applyLayout()
    if not manager:IsInitialized() then return end
    Meter.closeEditControls()
    active = profile(manager:GetLayouts()[manager.layoutInfo.activeLayout])
    for i, view in ipairs(Meter.windows) do
        local geometry = view.saved
        if active then
            active[i] = Meter.geometry(active[i] or view.saved, i)
            geometry = editing and Meter.geometry(active[i], i) or active[i]
        end
        view.editing = editing and active ~= nil
        Meter.reposition(view, geometry)
        Meter.updateEditOverlay(view)
    end
    dirty = false
end

function Meter.hasLayoutChanges(view)
    local saved, draft = active[view.index], view.geometry
    return saved.width ~= draft.width or saved.height ~= draft.height
        or math.abs(saved.x - draft.x) > 0.000001 or math.abs(saved.y - draft.y) > 0.000001
end

function Meter.markLayoutChanged()
    dirty = Meter.hasLayoutChanges(Meter.windows[1]) or Meter.hasLayoutChanges(Meter.windows[2])
    if dirty then manager:SetHasActiveChanges(true)
    else manager:CheckForSystemActiveChanges() end
end

function Meter.revertWindow(view)
    Meter.reposition(view, Meter.geometry(active[view.index], view.index))
    Meter.markLayoutChanged()
end

function Meter.resetLayout()
    if not manager then return end
    if not editing and manager:CanEnterEditMode() then ShowUIPanel(manager) end
    if not editing or not active then
        print("Forever Meter · Open HUD Edit Mode to reset the meter layout.")
        return
    end
    manager:ClearSelectedSystem()
    for i, view in ipairs(Meter.windows) do Meter.reposition(view, Meter.geometry(nil, i)) end
    Meter.markLayoutChanged()
end

local function readRoster()
    local entries = {}
    for i, info in ipairs(manager:GetLayouts()) do
        local store, key = layoutRef(info)
        entries[i] = {store = store, key = key}
    end
    return entries
end

local function contains(entries, ref)
    for _, entry in ipairs(entries) do
        if entry.store == ref.store and entry.key == ref.key then return true end
    end
    return false
end

local function displayedGeometry()
    local result = {}
    for i, view in ipairs(Meter.windows) do result[i] = Meter.geometry(view.geometry, i) end
    return result
end

local function savedLayouts()
    local current = readRoster()
    for i, old in ipairs(roster or {}) do
        if old.store and not contains(current, old) then
            -- The native rename operation preserves both slot and layout type.
            local new = current[i]
            if #current == #roster and new and new.store == old.store and not contains(roster, new) then
                new.store[new.key] = old.store[old.key]
            end
            old.store[old.key] = nil
        end
    end
    for _, new in ipairs(current) do
        if new.store and not contains(roster or {}, new) then
            if copyFromDialog then new.store[new.key] = copyFromDialog end
        end
    end
    -- A rename also saves pending edits. Saving a preset as a new layout
    -- copies the draft to the new profile and leaves the preset untouched.
    if dirty and active and roster and #roster == #current then
        local saved = displayedGeometry()
        for i, geometry in ipairs(saved) do active[i] = geometry end
    end
    copyFromDialog, roster = nil, current
    applyLayout()
end

local function onLayoutUpdate()
    -- Save, rename and copy can synchronously rebuild the native list before
    -- EditMode.SavedLayouts fires. Keep the draft and old names until then.
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0, function()
        refreshQueued = false
        if manager:IsInitialized() then
            roster = readRoster()
            applyLayout()
        end
    end)
end

function Meter.bindEditMode()
    if manager then return true end
    if not (EditModeManagerFrame and EditModeManagerFrame.GetLayouts and EventRegistry and Enum.EditModeLayoutType) then return end
    manager = EditModeManagerFrame
    ForeverMeterDB.layouts = ForeverMeterDB.layouts or {}
    if type(ForeverMeterLayouts) ~= "table" then ForeverMeterLayouts = {} end
    EventRegistry:RegisterCallback("EditMode.Enter", function()
        editing = true
        applyLayout()
    end, Meter)
    EventRegistry:RegisterCallback("EditMode.Exit", function()
        editing, copyFromDialog = false, nil
        applyLayout()
    end, Meter)
    EventRegistry:RegisterCallback("EditMode.SavedLayouts", savedLayouts, Meter)
    EventRegistry:RegisterCallback("EditMode.NewLayoutCancel", function() copyFromDialog = nil end, Meter)
    hooksecurefunc(manager, "UpdateLayoutInfo", onLayoutUpdate)
    hooksecurefunc(manager, "SelectSystem", Meter.closeEditControls)
    hooksecurefunc(manager, "ClearSelectedSystem", Meter.closeEditControls)
    hooksecurefunc(manager, "ShowNewLayoutDialog", function(_, info)
        local source = info and profile(info) or active
        copyFromDialog = source == active and displayedGeometry() or snapshot(source)
    end)
    hooksecurefunc(manager, "CheckForSystemActiveChanges", function()
        if editing and dirty then manager:SetHasActiveChanges(true) end
    end)
    if manager:IsInitialized() then
        roster = readRoster()
        editing = manager:IsEditModeActive()
        applyLayout()
    end
    return true
end
