local _, L=...
local manager,roster,copySource,dirty,queued
L.sizeLimits={
    {width={300,600},height={252,510}},
    {width={640,1200},height={452,900}},
}
local defaults={
    {width=360,height=284,x=.025,y=.56},
    {width=692,height=492,x=.025,y=.56},
}

local function clamp(n,lo,hi,fallback)
    if type(n)~="number" or n~=n then return fallback end
    return math.max(lo,math.min(hi,n))
end

function L.geometry(i,g)
    local d,limits=defaults[i],L.sizeLimits[i]
    if type(g)~="table" then g={} end
    return {
        width=clamp(g.width,limits.width[1],limits.width[2],d.width),
        height=clamp(g.height,limits.height[1],limits.height[2],d.height),
        x=clamp(g.x,0,1,d.x), y=clamp(g.y,0,1,d.y),
    }
end

local function snapshot(source)
    return {L.geometry(1,source and source[1]),L.geometry(2,source and source[2])}
end

local function ref(info)
    local types=Enum.EditModeLayoutType
    if type(info)~="table" then return end
    if info.layoutType==types.Preset and type(info.layoutIndex)=="number" then return L.db.layouts,info.layoutIndex end
    if type(info.layoutName)~="string" or info.layoutName=="" then return end
    if info.layoutType==types.Account then return ForeverLifelineLayouts,info.layoutName end
    if info.layoutType==types.Character then return L.db.layouts,info.layoutName end
end

local function activeInfo()
    if manager and manager:IsInitialized() then return manager:GetLayouts()[manager.layoutInfo.activeLayout] end
end

local function profile(info)
    local store,key=ref(info)
    if not store or not key then return defaults end
    if type(store[key])~="table" then store[key]=snapshot() end
    return store[key]
end

function L.hasLayoutChanges(index)
    local saved,g=L.panels[index].geometry,L.editDraft[index]
    return saved.width~=g.width or saved.height~=g.height
        or math.abs(saved.x-g.x)>.000001 or math.abs(saved.y-g.y)>.000001
end

function L.markLayoutChanged()
    dirty=L.hasLayoutChanges(1) or L.hasLayoutChanges(2)
    if dirty then manager:SetHasActiveChanges(true)
    else manager:CheckForSystemActiveChanges() end
end

function L.applyLayout()
    if L.locked() then return end
    local saved=snapshot(profile(activeInfo()))
    for i,panel in ipairs(L.panels) do L.place(panel,saved[i]) end
end

function L.endEdit()
    if not L.editDraft then return end
    L.hideEditPreview()
    copySource,L.editDraft,dirty=nil,nil,nil
    L.applyLayout()
    L.visibility()
end

local function reset()
    local wasEditing=L.editDraft~=nil
    L.hideEditPreview()
    L.editDraft,dirty=nil,nil
    L.applyLayout()
    if manager:IsInitialized() and manager:IsEditModeActive() and not L.locked() and ref(activeInfo()) then
        L.editDraft=snapshot(profile(activeInfo()))
        L.showPreview(wasEditing and L.preview.index or (L.read(IsInRaid) and 2 or 1))
    end
    if wasEditing~=(L.editDraft~=nil) then L.visibility() end
end

local function refs()
    local list={}
    for i,info in ipairs(manager:GetLayouts()) do
        local store,key=ref(info)
        list[i]={store=store,key=key}
    end
    return list
end

local function contains(list,entry)
    for _,v in ipairs(list) do
        if v.store==entry.store and v.key==entry.key then return true end
    end
end

local function save()
    local now=refs()
    for i,old in ipairs(roster) do
        if old.store and old.key and not contains(now,old) then
            local new=now[i]
            if new and new.key and new.store==old.store and #now==#roster and not contains(roster,new) then
                new.store[new.key]=old.store[old.key]
            end
            old.store[old.key]=nil
        end
    end
    if copySource then
        for _,v in ipairs(now) do
            if v.store and v.key and not contains(roster,v) then v.store[v.key]=snapshot(copySource) end
        end
    elseif dirty and L.editDraft and #roster==#now then
        local store,key=ref(activeInfo())
        if store and key then store[key]=snapshot(L.editDraft) end
    end
    roster,copySource=now,nil
    reset()
end

function L.bindEditMode()
    if manager or not (EditModeManagerFrame and EditModeManagerFrame.GetLayouts and EventRegistry and Enum.EditModeLayoutType) then return end
    manager=EditModeManagerFrame
    roster=manager:IsInitialized() and refs() or {}
    EventRegistry:RegisterCallback("EditMode.Enter",reset,L)
    EventRegistry:RegisterCallback("EditMode.Exit",L.endEdit,L)
    hooksecurefunc(manager,"SelectSystem",L.closeEditControls)
    hooksecurefunc(manager,"ClearSelectedSystem",L.closeEditControls)
    EventRegistry:RegisterCallback("EditMode.SavedLayouts",save,L)
    EventRegistry:RegisterCallback("EditMode.NewLayoutCancel",function() copySource=nil end,L)
    hooksecurefunc(manager,"ShowNewLayoutDialog",function(_,info)
        local from=profile(info or activeInfo())
        copySource=snapshot(from==profile(activeInfo()) and L.editDraft or from)
    end)
    hooksecurefunc(manager,"CheckForSystemActiveChanges",function()
        if dirty then manager:SetHasActiveChanges(true) end
    end)
    -- Save can rebuild the list before SavedLayouts. Defer revert/switch
    -- handling until after the native save callbacks have used the draft.
    hooksecurefunc(manager,"UpdateLayoutInfo",function()
        if queued then return end
        queued=true
        C_Timer.After(0,function()
            queued=nil
            if manager:IsInitialized() then roster=refs(); reset() end
        end)
    end)
    reset()
end
